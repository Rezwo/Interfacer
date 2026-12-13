--!strict
--[[
Hosts for floating UI: one `ScreenGui` per category under `PlayerGui`, created on first use with `DisplayOrder` bound
to the layer's base offset plus a 3-bucket stride (`0` content, `1` topbar, `2` overlays).

```luau
local menu = LayerHost.Portal("dropdown", Interfacer.New "Frame" { ... }) -- mounts into the host and follows LayerHost.Root
```

Set `LayerHost.Root` (or `LayerHost.Provide`) to render inside a plugin widget or `SurfaceGui`: hosts become full-size
frames ordered by `ZIndex`, since `LayerCollector`s cannot nest. Hosts scale by `LayerHost.Scale` and inset by
`LayerHost.Margin` for TV overscan and VR panels; layouts read host dimensions in unscaled offset units via
`Geometry.Measure`, and screen positions divide by `Geometry.ScaleOf(parent)`.
]]

const Interfacer = require("../Core")
const Geometry = require("./Geometry")
const Handles = require("./Handles")
const PluginHost = require("./PluginHost")
const Testing = require("./Testing")

const Warn: (string) -> () = (warn :: any) or print

const Enum = Interfacer.Compat.Enum
const UDim2 = Interfacer.Compat.UDim2
const Vector2 = Interfacer.Compat.Vector2

--[[
Named Z-order tier accepted by `LayerHost.Get`, `LayerHost.Portal`, and `LayerHost.Backdrop`.
]]
export type LayerName =
	| "base"
	| "sticky"
	| "window"
	| "dropdown"
	| "topbar"
	| "scrim"
	| "modal"
	| "popover"
	| "toast"
	| "tooltip"
	| "drag"

--[[
Options passed to `LayerHost.Get` and `LayerHost.Portal`.
]]
export type Options = {
	--[[
	Base `DisplayOrder` / `ZIndex` offset added to the layer's tier offset. When targeting a `BasePlayerGui`,
	`LayerHost` creates up to 3 `ScreenGui` collectors at `DisplayOrder = base`, `base + 1`, and `base + 2` (content,
	topbar, overlays), so separate host groups should space `base` by at least `3`.
	]]
	Base: Interfacer.Reactive<number>?,
	--[[
	Safe-area screen insets mode overriding `LayerHost.Insets` for this host.
	]]
	Insets: Enum.ScreenInsets?,
}

--[[
Edge inset distances in pixels (`left`, `top`, `right`, `bottom`).
]]
export type Edges = { Left: number, Top: number, Right: number, Bottom: number }

--[[
Scoped options passed to `LayerHost.Provide`.
]]
export type ProvideOptions = {
	--[[
	Scoped base order override active within the `provide` callback.
	]]
	Base: Interfacer.Reactive<number>?,
}

--[[
Reserved edge padding in pixels set on `LayerHost.Reserve`.
]]
export type Reserve = { Top: number, Bottom: number, Left: number, Right: number }

--[[
Full-bleed frame position, size, and inset margin emitted by `LayerHost.Fill`.
]]
export type Fill = { Position: UDim2, Size: UDim2, Inset: number }

--[[
Topbar-aware fullscreen viewport bounds returned by `LayerHost.FullscreenBounds`.
]]
export type FullscreenBounds = {
	read Position: Vector2,
	read Size: Vector2,
	read TopbarHeight: number,
	read TopbarLeft: number,
	read TopbarRight: number,
}

const LAYERS: { [LayerName]: number } = table.freeze({
	base = 0,
	sticky = 10,
	window = 50,
	dropdown = 100,
	topbar = 180,
	scrim = 190,
	modal = 200,
	popover = 300,
	toast = 400,
	tooltip = 500,
	drag = 600,
}) :: any

const LayerHost = {
	--[[
	Frozen map from `LayerName` to its relative order offset (`base = 0` through `drag = 600`).
	]]
	LAYERS = LAYERS,
}

--[[
Global root `Instance` where hosts are created (`nil` uses the local player's `PlayerGui`).
]]
LayerHost.Root = Interfacer.WithOwner(nil, function(): Interfacer.State<Instance?>
	return Interfacer.Signal(nil :: Instance?)
end)

-- Scoped root override for embedded surfaces such as Studio `DockWidgetPluginGui`s or `SurfaceGui`s.
const RootContext: Interfacer.Context<Instance?> = Interfacer.Context(nil :: Instance?)

-- Scoped base order override (e.g. a design system's theme layerBase).
const BaseContext: Interfacer.Context<Interfacer.Reactive<number>?> =
	Interfacer.Context(nil :: Interfacer.Reactive<number>?)

const function ProvideWithArgs<T, R..., A...>(ContextValue: Interfacer.Context<T>, Value: T, Callback: (A...) -> R..., ...: A...): R...
	if select("#", ...) == 0 then
		return ContextValue:Provide(Value, Callback :: () -> R...)
	end
	const Arguments = (table.pack :: (...any) -> { n: number, [number]: any })(...)
	return ContextValue:Provide(Value, function(): R...
		return (Callback :: any)(table.unpack(Arguments, 1, Arguments.n))
	end)
end

--[[
Provides a scoped host `root` (and optional `base` order) while calling `fn(...)`, then restores the previous context
values.
]]
function LayerHost.Provide<R..., A...>(Root: Instance?, Callback: (A...) -> R..., OptionsLocal: ProvideOptions?, ...: A...): R...
	const BaseLocal = if OptionsLocal ~= nil then OptionsLocal.Base else nil
	if BaseLocal == nil then
		return ProvideWithArgs(RootContext, Root, Callback, ...)
	end
	if select("#", ...) == 0 then
		return RootContext:Provide(Root, function(): R...
			return BaseContext:Provide(BaseLocal, Callback :: () -> R...)
		end)
	end
	const Arguments = (table.pack :: (...any) -> { n: number, [number]: any })(...)
	return RootContext:Provide(Root, function(): R...
		return BaseContext:Provide(BaseLocal, function(): R...
			return (Callback :: any)(table.unpack(Arguments, 1, Arguments.n))
		end)
	end)
end

--[[
Returns the currently scoped host root from `LayerHost.Provide`, or `nil` when none is active.
]]
function LayerHost.ScopedRoot(): Instance?
	return RootContext:Get()
end

--[[
Returns the active host root: the innermost `LayerHost.Provide` root if present, otherwise `LayerHost.Root:get()`.
]]
function LayerHost.CurrentRoot(): Instance?
	return RootContext:Get() or LayerHost.Root:Get()
end

--[[
Provides a scoped base order offset `base` while calling `fn(...)`, then restores the previous base context.
]]
function LayerHost.ProvideBase<R..., A...>(BaseLocal: Interfacer.Reactive<number>, Callback: (A...) -> R..., ...: A...): R...
	return ProvideWithArgs(BaseContext, BaseLocal, Callback, ...)
end

--[[
Returns the currently scoped base order source from `LayerHost.Provide` or `LayerHost.ProvideBase`.
]]
function LayerHost.CurrentBase(): Interfacer.Reactive<number>?
	return BaseContext:Get()
end

local TopbarNode: Interfacer.Node<Rect>? = nil
const function SafeGuiInset(GuiServiceLocal: GuiService): Vector2
	const Succeeded, Corner = pcall(GuiServiceLocal.GetGuiInset, GuiServiceLocal)
	return if Succeeded and Corner ~= nil then Corner else Vector2.zero
end

--[[
Returns `(freeRect, guiOrigin)` for Roblox's topbar where layers render: `GuiService.TopbarInset` (or `nil` in VR or
when absent) and the top-left `GuiInset` origin. Under a custom root, returns the scoped display override's topbar
relative to the root's corner.
]]
function LayerHost.Topbar(): (Rect?, Vector2)
	const Root = LayerHost.CurrentRoot()
	if Root ~= nil then
		const Display = Testing.CurrentDisplay()
		const Inset = if Display ~= nil then Display.Topbar else nil
		const Origin = if Inset ~= nil and Root:IsA("GuiBase2d")
			then -(Root :: GuiBase2d).AbsolutePosition
			else Vector2.zero
		return Inset, Origin
	end
	if game == nil then
		return nil, Vector2.zero
	end
	const GuiService = game:GetService("GuiService")
	-- VR: Roblox's buttons are on its bar below the GUI's panel, and `TopbarInset` isn't in the GUI's pixels.
	if Interfacer.Responsive.Platform:Get() == "vr" then
		return nil, SafeGuiInset(GuiService)
	end
	if TopbarNode == nil then
		TopbarNode = Interfacer.WithOwner(nil, function(): Interfacer.Node<Rect>
			return Interfacer.Property(GuiService, "TopbarInset")
		end)
	end
	const Inset = (TopbarNode :: Interfacer.Node<Rect>):Get()
	const Corner = SafeGuiInset(GuiService)
	return if Inset.Width > 0 and Inset.Height > 0 then Inset else nil, Corner
end

--[[
Computes fullscreen overlay bounds that expand seamlessly into Roblox's topbar while reporting the left/right CoreGui
button clearance (`topbarLeft`, `topbarRight`) and effective `topbarHeight` (clamped to at least `minTopbarHeight`,
default `44`).
]]
function LayerHost.FullscreenBounds(MinTopbarHeight: number?): FullscreenBounds
	const Vp = Interfacer.Responsive.Viewport:Get()
	const Free, Origin = LayerHost.Topbar()
	const MinH = MinTopbarHeight or 44
	const TopY = -Origin.Y
	const FullW = math.max(1, Vp.X)
	const FullH = math.max(1, Vp.Y + Origin.Y)
	local TopbarH = math.max(MinH, Origin.Y)
	local TopbarL = 0
	local TopbarR = 0
	if Free ~= nil then
		TopbarH = math.max(MinH, Free.Height)
		TopbarL = math.max(0, Free.Min.X)
		TopbarR = math.max(0, FullW - Free.Max.X)
	end
	return table.freeze({
		Position = Vector2.new(0, TopY),
		Size = Vector2.new(FullW, FullH),
		TopbarHeight = TopbarH,
		TopbarLeft = TopbarL,
		TopbarRight = TopbarR,
	})
end

--[[
Writable signal controlling the default `Enum.ScreenInsets` mode applied to non-modal host frames (defaults to
`Enum.ScreenInsets.CoreUISafeInsets`).
]]
LayerHost.Insets = Interfacer.WithOwner(nil, function(): Interfacer.State<Enum.ScreenInsets>
	return Interfacer.Signal((if Enum ~= nil then Enum.ScreenInsets.CoreUISafeInsets else nil) :: any)
end)

const NO_RESERVE: Reserve = table.freeze({ Top = 0, Bottom = 0, Left = 0, Right = 0 }) :: any
--[[
Writable signal specifying minimum reserved pixel insets (`top`, `bottom`, `left`, `right`) applied to non-modal,
non-topbar host frames.
]]
LayerHost.Reserve = Interfacer.WithOwner(nil, function(): Interfacer.State<Reserve>
	return Interfacer.Signal(NO_RESERVE, function(ALocal: Reserve, B: Reserve): boolean
		return ALocal.Top == B.Top and ALocal.Bottom == B.Bottom and ALocal.Left == B.Left and ALocal.Right == B.Right
	end)
end)

const TV_SAFE = 0.05
const VR_SAFE = 0.05
const TV_LAYOUT_WIDTH, TV_LAYOUT_HEIGHT = 1280, 720

--[[
Read-only node returning the overscan safe-area fraction (`0.05` on `"console"` and `"vr"`, `0` elsewhere).
]]
LayerHost.Margin = Interfacer.WithOwner(nil, function(): Interfacer.Node<number>
	return Interfacer.Computed(function(): number
		const Platform = Interfacer.Responsive.Platform:Get()
		return if Platform == "console" then TV_SAFE elseif Platform == "vr" then VR_SAFE else 0
	end)
end) :: Interfacer.Node<number>

const ScaleOverride = Interfacer.WithOwner(nil, function(): Interfacer.State<number?>
	return Interfacer.Signal(nil :: number?)
end)

--[[
Read-only node returning the `UIScale` factor applied to host frames (scales up from `1280x720` safe bounds on console;
`1` elsewhere).
]]
LayerHost.Scale = Interfacer.WithOwner(nil, function(): Interfacer.Node<number>
	return Interfacer.Computed(function(): number
		const Ov = ScaleOverride:Get()
		if Ov ~= nil then
			return Ov
		end
		if Interfacer.Responsive.Platform:Get() ~= "console" then
			return 1
		end
		const Viewport = Interfacer.Responsive.Viewport:Get()
		const SafeLocal = 1 - 2 * TV_SAFE
		return math.max(
			1,
			math.min(Viewport.X * SafeLocal / TV_LAYOUT_WIDTH, Viewport.Y * SafeLocal / TV_LAYOUT_HEIGHT)
		)
	end)
end) :: Interfacer.Node<number>

Geometry.BindScale(LayerHost.Scale)

--[[
Returns a caller-owned node tracking the unscaled viewport size of `target` (defaulting to `LayerHost.CurrentRoot()` or
`Interfacer.Responsive.Viewport`).
]]
function LayerHost.Viewport(Target: Instance?): Interfacer.Node<Vector2>
	if Target ~= nil then
		return Geometry.Viewport(Target)
	end
	const Root = LayerHost.CurrentRoot()
	if Root ~= nil and Root:IsA("GuiBase2d") then
		return Geometry.Measure(Root)
	end
	return Geometry.Viewport(Root)
end

-- root → baseNum → layerKey → host
const HostsLocal: { [Instance]: { [number]: { [string]: Instance } } } = Handles.New() :: any
const IsHost = Handles.New<<Instance, boolean>>()
const Pinned = Handles.New<<Instance, boolean>>()
const OwnGui = Handles.New<<Instance, boolean>>()
const Collectors: { [Instance]: { [number]: { [string]: ScreenGui } } } = Handles.New() :: any
const Warned = Handles.New<<Instance, boolean>>()
const PluginWatches = Handles.New<<Instance, () -> ()>>()
const ActivePortalHosts: { [Instance]: number } = {}

local PlayerGuiSignal: Interfacer.State<Instance?>? = nil
local PlayerGuiConn: RBXScriptConnection? = nil
local PlayerGuiWatched: Player? = nil

const function ClearPlayerGuiWatch()
	if PlayerGuiConn ~= nil then
		PlayerGuiConn:Disconnect()
		PlayerGuiConn = nil
	end
	PlayerGuiWatched = nil
end

const function ReadPlayerGuiReactive(): Instance?
	const PlayerLocal = if game ~= nil then game:GetService("Players").LocalPlayer else nil
	if PlayerLocal == nil then
		return nil
	end
	const Existing = PlayerLocal:FindFirstChildOfClass("PlayerGui")
	if Existing ~= nil then
		ClearPlayerGuiWatch()
		return Existing
	end
	if PlayerGuiSignal == nil then
		PlayerGuiSignal = Interfacer.WithOwner(nil, function(): Interfacer.State<Instance?>
			return Interfacer.Signal(nil :: Instance?)
		end)
	end
	if PlayerGuiWatched ~= PlayerLocal then
		ClearPlayerGuiWatch()
		PlayerGuiWatched = PlayerLocal
		PlayerGuiConn = PlayerLocal.ChildAdded:Connect(function(ChildLocal: Instance)
			if ChildLocal:IsA("PlayerGui") then
				ClearPlayerGuiWatch()
				if PlayerGuiSignal ~= nil then
					PlayerGuiSignal:Set(ChildLocal)
				end
			end
		end)
	end
	return (PlayerGuiSignal :: Interfacer.State<Instance?>):Get()
end

const function PlayerGuiLocal(): Instance
	const PlayerLocal = game:GetService("Players").LocalPlayer
	if not PlayerLocal then
		error("LayerHost needs a LocalPlayer or a LayerHost.root", 3)
	end
	const Existing = PlayerLocal:FindFirstChildOfClass("PlayerGui")
	if Existing ~= nil then
		return Existing
	end
	if Interfacer.GetOwner() ~= nil or Interfacer.IsTracking() or not coroutine.isyieldable() then
		error(
			"LayerHost: PlayerGui is not ready yet; use LayerHost.portal or set LayerHost.root inside reactive scopes",
			3
		)
	end
	return PlayerLocal:WaitForChild("PlayerGui")
end

const function ResolveBase(Explicit: Interfacer.Reactive<number>?): Interfacer.Reactive<number>?
	return if Explicit ~= nil then Explicit else BaseContext:Get()
end

const function ReadBase(Source: Interfacer.Reactive<number>?): (boolean, number)
	if Source == nil then
		return true, 0
	elseif type(Source) == "number" then
		return true, Source
	end
	const Succeeded, Value = pcall(Interfacer.Read, Source)
	if Succeeded and type(Value) == "number" then
		return true, Value
	end
	return false, 0
end

const function IsBasePlayerGui(Root: Instance): boolean
	const IsALocal = (Root :: any).IsA
	if type(IsALocal) ~= "function" then
		return false
	end
	const Succeeded, Result = pcall(IsALocal, Root, "BasePlayerGui")
	return Succeeded and Result == true
end

const function PrunePluginWatch(Root: Instance)
	if HostsLocal[Root] == nil and Collectors[Root] == nil then
		const Stop = PluginWatches[Root]
		if Stop ~= nil then
			Stop()
		end
	end
end

const function RemoveHostEntry(Root: Instance, BaseNum: number, Key: string, Host: Instance)
	const ByBase = HostsLocal[Root]
	if ByBase ~= nil then
		const ByLayer = ByBase[BaseNum]
		if ByLayer ~= nil and ByLayer[Key] == Host then
			ByLayer[Key] = nil
			if next(ByLayer) == nil then
				ByBase[BaseNum] = nil
			end
			if next(ByBase) == nil then
				HostsLocal[Root] = nil :: any
			end
		end
	end
end

const function WatchCustomRoot(Root: Instance)
	if not IsBasePlayerGui(Root) and PluginWatches[Root] == nil then
		const SyncPlugin, StopPlugin = PluginHost.Watch(Root)
		local AncestryConn: any = nil
		const OkAncestry, ConnOrErr = pcall(function()
			const AncestrySig = (Root :: any).AncestryChanged
			return if AncestrySig ~= nil then AncestrySig:Connect(SyncPlugin) else nil
		end)
		if OkAncestry then
			AncestryConn = ConnOrErr
		end
		local DestroyingConn: any = nil
		local Stopped = false
		const function Stop()
			if Stopped then
				return
			end
			Stopped = true
			PluginWatches[Root] = nil
			if AncestryConn ~= nil then
				AncestryConn:Disconnect()
				AncestryConn = nil
			end
			if DestroyingConn ~= nil then
				DestroyingConn:Disconnect()
				DestroyingConn = nil
			end
			StopPlugin()
		end
		const OkDestroy, DestroyConn = pcall(function()
			const DestroySig = (Root :: any).Destroying
			if DestroySig ~= nil then
				const OnceFn: any = DestroySig.Once
				return if type(OnceFn) == "function"
					then (OnceFn :: (any, () -> ()) -> any)(DestroySig, Stop)
					else DestroySig:Connect(Stop)
			end
			return nil
		end)
		if OkDestroy then
			DestroyingConn = DestroyConn
		end
		PluginWatches[Root] = Stop
	end
end

const function Collector(Root: Instance, Layer: string, BaseNum: number): ScreenGui
	local ByBase = Collectors[Root]
	if not ByBase then
		ByBase = {}
		Collectors[Root] = ByBase
	end
	local Group = ByBase[BaseNum]
	if not Group then
		Group = {}
		ByBase[BaseNum] = Group
	end
	const Category = if Layer == "topbar"
		then "topbar"
		elseif
			Layer == "scrim"
			or Layer == "modal"
			or Layer == "popover"
			or Layer == "toast"
			or Layer == "tooltip"
			or Layer == "drag"
		then "overlays"
		else "content"
	-- Native VR projects collectors onto a world panel; keep one Sibling collector in VR so ZIndex orders cleanly.
	const Kind = if (Category == "content" or Category == "topbar")
			and Interfacer.Responsive.Platform:Peek() == "vr"
		then "overlays"
		else Category
	local Gui = Group[Kind]
	if Gui and Gui.Parent ~= nil then
		Gui.Enabled = true
		return Gui
	end
	Gui = Interfacer.New "ScreenGui" {
		Name = if Kind == "topbar"
			then "InterfacerPrimitives.topbar"
			elseif Kind == "content" then "InterfacerPrimitives.Surface"
			else "InterfacerPrimitives",
		DisplayOrder = BaseNum + (if Kind == "topbar" then 1 elseif Kind == "overlays" then 2 else 0),
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		ResetOnSpawn = false,
		ScreenInsets = Interfacer.Computed(function(): Enum.ScreenInsets
			return if Kind ~= "topbar"
				then Enum.ScreenInsets.None
				elseif Interfacer.Responsive.Platform:Get() == "vr" then Enum.ScreenInsets.DeviceSafeInsets
				else Enum.ScreenInsets.TopbarSafeInsets
		end),
		SafeAreaCompatibility = Enum.SafeAreaCompatibility.None,
		ClipToDeviceSafeArea = false,
		Parent = Root,
	} :: ScreenGui
	OwnGui[Gui] = true
	Group[Kind] = Gui
	return Gui
end

const function PruneCollector(Root: Instance, Gui: ScreenGui)
	OwnGui[Gui] = nil
	const ByBase = Collectors[Root]
	if ByBase ~= nil then
		for BaseNum, Group in ByBase do
			for Kind, Candidate in Group do
				if Candidate == Gui then
					Group[Kind] = nil
				end
			end
			if next(Group) == nil then
				ByBase[BaseNum] = nil
			end
		end
		if next(ByBase) == nil then
			Collectors[Root] = nil :: any
		end
	end
	Gui.Enabled = false
	Gui:Destroy()
end

--- @ignore
type Canvas = {
	Frame: Frame,
	Layer: string,
	Custom: boolean,
	Gui: ScreenGui?,
	BaseNum: number,
	Scale: UIScale?,
	Backdrop: boolean?,
	Insets: Enum.ScreenInsets?,
	Display: Interfacer.Reactive<Testing.DisplayOverride?>?,
	DisplayWatch: Interfacer.Node<nil>?,
	Dead: boolean?,
}
local Canvases: { Canvas } = {}
local PlacingAll = false

const function Place(Entry: Canvas)
	if Entry.Backdrop then
		return
	end
	const FrameLocal = Entry.Frame
	if FrameLocal.Parent == nil then
		return
	end
	const Modal = Entry.Layer == "modal"
	const NativeLocal = Entry.Layer == "topbar"
	const Margin = if Modal or NativeLocal then 0 else LayerHost.Margin:Peek()
	const ReserveLocal = if Modal or NativeLocal then NO_RESERVE else LayerHost.Reserve:Peek()
	const Insets = Entry.Insets or LayerHost.Insets:Peek()
	const Display: Testing.DisplayOverride? = if Entry.Custom
			and not Modal
			and Entry.Display ~= nil
		then Interfacer.Untrack(function(): Testing.DisplayOverride?
			return Interfacer.Read(Entry.Display :: Interfacer.Reactive<Testing.DisplayOverride?>)
		end)
		else nil
	const SafeLocal: Edges = if Display ~= nil and Display.Safe ~= nil then Display.Safe else NO_RESERVE
	local Top = SafeLocal.Top
	if Display ~= nil and Display.TopbarHeight ~= nil and Insets == Enum.ScreenInsets.CoreUISafeInsets then
		Top = math.max(Top, Display.TopbarHeight)
	end
	local Left, Right, Bottom = SafeLocal.Left, SafeLocal.Right, SafeLocal.Bottom
	if
		Entry.Gui ~= nil
		and not Modal
		and Insets ~= nil
		and (not NativeLocal or Interfacer.Responsive.Platform:Peek() == "vr")
	then
		const Service = game:GetService("GuiService")
		const OkFull, FullLocal = pcall(Service.GetInsetArea, Service, Enum.ScreenInsets.None)
		const OkArea, Area =
			pcall(Service.GetInsetArea, Service, if NativeLocal then Enum.ScreenInsets.DeviceSafeInsets else Insets)
		if OkFull and OkArea and FullLocal ~= nil and Area ~= nil then
			Left = math.max(Area.Min.X - FullLocal.Min.X, 0)
			Top = math.max(Area.Min.Y - FullLocal.Min.Y, 0)
			Right = math.max(FullLocal.Max.X - Area.Max.X, 0)
			Bottom = math.max(FullLocal.Max.Y - Area.Max.Y, 0)
		end
	end
	if ReserveLocal ~= NO_RESERVE then
		const ParentLocal = FrameLocal.Parent
		const Area = if ParentLocal and ParentLocal:IsA("GuiBase2d") then ParentLocal.AbsoluteSize else Vector2.zero
		const Across, Down = Margin * Area.X, Margin * Area.Y
		Left = math.max(Left, ReserveLocal.Left - Across)
		Right = math.max(Right, ReserveLocal.Right - Across)
		Top = math.max(Top, ReserveLocal.Top - Down)
		Bottom = math.max(Bottom, ReserveLocal.Bottom - Down)
	end
	const ScaleLocal = if NativeLocal then 1 else LayerHost.Scale:Peek()
	FrameLocal.Position = UDim2.new(Margin, Left, Margin, Top)
	const Side = (1 - 2 * Margin) / ScaleLocal
	FrameLocal.Size = UDim2.new(Side, -(Left + Right) / ScaleLocal, Side, -(Top + Bottom) / ScaleLocal)
	local UiScale = Entry.Scale
	if ScaleLocal ~= 1 then
		if UiScale == nil or UiScale.Parent ~= FrameLocal then
			UiScale = Instance.new("UIScale")
			Entry.Scale = UiScale
		end
		const Own = UiScale :: UIScale
		Own.Scale = ScaleLocal
		Own.Parent = FrameLocal
	elseif UiScale ~= nil then
		UiScale:Destroy()
		Entry.Scale = nil
	end
end

local Placing: Interfacer.Node<nil>? = nil
const function PlaceAll()
	PlacingAll = true
	const Snapshot = table.clone(Canvases)
	const Live: { Canvas } = {}
	for _, Entry in Snapshot do
		if not Entry.Dead and Entry.Frame.Parent ~= nil then
			const Previous = Entry.Gui
			const Root = if Previous then Previous.Parent else nil
			if Previous and Root and Entry.Frame.Parent == Previous then
				const Current = Interfacer.WithOwner(nil, function(): ScreenGui
					return Collector(Root, Entry.Layer, Entry.BaseNum)
				end)
				if Current ~= Previous then
					Entry.Frame.Parent = Current
					Entry.Gui = Current
					if #Previous:GetChildren() == 0 then
						PruneCollector(Root, Previous)
					end
				end
			end
			Place(Entry)
			table.insert(Live, Entry)
		else
			if Entry.DisplayWatch ~= nil then
				Entry.DisplayWatch:Destroy()
				Entry.DisplayWatch = nil
			end
		end
	end
	PlacingAll = false
	Canvases = Live
	Geometry.Sync()
end

const function Follow()
	if Placing ~= nil or game == nil then
		return
	end
	Placing = Interfacer.WithOwner(nil, function(): Interfacer.Node<nil>
		return Interfacer.Effect(Interfacer.On({
			Interfacer.Responsive.Platform :: any,
			LayerHost.Insets,
			LayerHost.Reserve,
			LayerHost.Margin,
			LayerHost.Scale,
			LayerHost.Root,
			Interfacer.Responsive.Viewport,
			LayerHost.Topbar,
		}, function()
			PlaceAll()
		end))
	end)
end

const function WatchHostDestroy(FrameLocal: Frame, Entry: Canvas, Root: Instance, BaseNum: number, Key: string)
	const DestroySig = (FrameLocal :: any).Destroying
	if DestroySig == nil then
		return
	end
	const function OnDestroy()
		Entry.Dead = true
		if Entry.DisplayWatch ~= nil then
			Entry.DisplayWatch:Destroy()
			Entry.DisplayWatch = nil
		end
		IsHost[FrameLocal] = nil
		Pinned[FrameLocal] = nil
		ActivePortalHosts[FrameLocal] = nil
		RemoveHostEntry(Root, BaseNum, Key, FrameLocal)
		PrunePluginWatch(Root)
		if not PlacingAll then
			const Index = table.find(Canvases, Entry)
			if Index ~= nil then
				table.remove(Canvases, Index)
			end
		end
	end
	const OnceFn: any = DestroySig.Once
	if type(OnceFn) == "function" then
		(OnceFn :: (any, () -> ()) -> any)(DestroySig, OnDestroy)
	else
		DestroySig:Connect(OnDestroy)
	end
end

const function CanvasLocal(
	Layer: LayerName,
	Properties: { [any]: any },
	Custom: boolean?,
	Gui: ScreenGui?,
	Insets: Enum.ScreenInsets?,
	BaseNum: number,
	Root: Instance,
	Key: string,
	DisplayOverrideLocal: Interfacer.Reactive<Testing.DisplayOverride?>?
): Frame
	const FrameLocal = Interfacer.New "Frame" {
		{ BackgroundTransparency = 1, BorderSizePixel = 0 },
		Properties,
	} :: Frame
	IsHost[FrameLocal] = true
	const DisplaySource = if Custom then (DisplayOverrideLocal or Testing.CurrentDisplaySource()) else nil
	const Entry: Canvas = {
		Frame = FrameLocal,
		Layer = Layer,
		Custom = Custom == true,
		Gui = Gui,
		Insets = Insets,
		BaseNum = BaseNum,
		Display = DisplaySource,
		DisplayWatch = nil,
	}
	if Custom and DisplaySource ~= nil and Interfacer.IsReactive(DisplaySource) then
		local Initialized = false
		Entry.DisplayWatch = Interfacer.WithOwner(nil, function(): Interfacer.Node<nil>
			return Interfacer.Effect(function()
				Interfacer.Read(DisplaySource :: any)
				if not Initialized then
					Initialized = true
					return
				end
				Place(Entry)
				Geometry.Sync()
			end)
		end)
	end
	WatchHostDestroy(FrameLocal, Entry, Root, BaseNum, Key)
	table.insert(Canvases, Entry)
	Place(Entry)
	Follow()
	return FrameLocal
end

--[[
Read-only node computing full-bleed `position`, `size`, and `inset` compensation for backdrop frames inside an inset
console host.
]]
LayerHost.Fill = Interfacer.WithOwner(nil, function(): Interfacer.Node<Fill>
	return Interfacer.Computed(function(): Fill
		const Margin = if Interfacer.Responsive.Platform:Get() == "console" then LayerHost.Margin:Get() else 0
		if Margin <= 0 then
			return { Position = UDim2.new(), Size = UDim2.fromScale(1, 1), Inset = 0 }
		end
		const Side = 1 - 2 * Margin
		return {
			Position = UDim2.fromScale(-Margin / Side, -Margin / Side),
			Size = UDim2.fromScale(1 / Side, 1 / Side),
			Inset = Margin,
		}
	end)
end) :: Interfacer.Node<Fill>

const function WarnGlobal(Root: Instance)
	if game == nil then
		return
	end
	const Found = if Root:IsA("LayerCollector") then Root else Root:FindFirstAncestorWhichIsA("LayerCollector")
	if Found == nil or Warned[Found] then
		return
	end
	if (Found :: any).ZIndexBehavior == Enum.ZIndexBehavior.Global then
		Warned[Found] = true
		Warn(
			`[InterfacerPrimitives] LayerHost.root is inside {Found:GetFullName()}, whose ZIndexBehavior is Global: page content `
				.. "will paint over dialogs, drawers and scrims. Set its ZIndexBehavior to Sibling."
		)
	end
end

const function CreateHost(Root: Instance, Layer: LayerName, BaseNum: number, Insets: Enum.ScreenInsets?): Instance
	const LayerOrder = LAYERS[Layer]
	if LayerOrder == nil then
		error(`unknown layer "{Layer}"`, 4)
	end
	const IsCustom = not Root:IsA("BasePlayerGui")
	const DisplaySource = if IsCustom then Testing.CurrentDisplaySource() else nil
	if IsCustom then
		WarnGlobal(Root)
		WatchCustomRoot(Root)
	end
	return Interfacer.WithOwner(nil, function(): Instance
		const Order = BaseNum + LayerOrder
		const Key = if Insets then `{Layer}.{Insets.Name}` else Layer
		if not IsCustom then
			const Gui = Collector(Root, Layer, BaseNum)
			return CanvasLocal(
				Layer,
				{ Name = `InterfacerPrimitives.{Layer}`, ZIndex = Order, Parent = Gui },
				false,
				Gui,
				Insets,
				BaseNum,
				Root,
				Key,
				nil
			)
		end
		return CanvasLocal(Layer, {
			Name = if Insets then `InterfacerPrimitives.{Layer}.{Insets.Name}` else `InterfacerPrimitives.{Layer}`,
			ZIndex = Order,
			Parent = Root,
		}, true, nil, Insets, BaseNum, Root, Key, DisplaySource)
	end)
end

const function CreateBackdrop(Root: Instance, Layer: LayerName, BaseNum: number): Instance
	const LayerOrder = LAYERS[Layer]
	if LayerOrder == nil then
		error(`unknown layer "{Layer}"`, 4)
	end
	if not Root:IsA("BasePlayerGui") then
		WatchCustomRoot(Root)
	end
	return Interfacer.WithOwner(nil, function(): Instance
		const Below = BaseNum + LayerOrder - 1
		const Custom = not Root:IsA("BasePlayerGui")
		const Gui = if Custom then nil else Collector(Root, Layer, BaseNum)
		const FrameLocal = Interfacer.New "Frame" {
			Name = `InterfacerPrimitives.{Layer}.Backdrop`,
			ZIndex = Below,
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Parent = Gui or Root,
		} :: Frame
		IsHost[FrameLocal] = true
		const Entry: Canvas = {
			Frame = FrameLocal,
			Layer = Layer,
			Custom = Custom,
			Backdrop = true,
			Gui = Gui,
			BaseNum = BaseNum,
		}
		WatchHostDestroy(FrameLocal, Entry, Root, BaseNum, `{Layer}.backdrop`)
		table.insert(Canvases, Entry)
		Follow()
		return FrameLocal
	end)
end

const function SlotWithRoot(
	Root: Instance,
	ExplicitBase: Interfacer.Reactive<number>?
): (Instance, number, { [string]: Instance })
	const _, BaseNum = ReadBase(ResolveBase(ExplicitBase))
	local ByBase = HostsLocal[Root]
	if not ByBase then
		ByBase = {}
		HostsLocal[Root] = ByBase
	end
	local ByLayer = ByBase[BaseNum]
	if not ByLayer then
		ByLayer = {}
		ByBase[BaseNum] = ByLayer
	end
	return Root, BaseNum, ByLayer
end

const function Slot(ExplicitBase: Interfacer.Reactive<number>?): (Instance, number, { [string]: Instance })
	return SlotWithRoot(LayerHost.CurrentRoot() or PlayerGuiLocal(), ExplicitBase)
end

const function AcquireHostForRoot(
	Root: Instance,
	Layer: LayerName,
	OptionsLocal: Options?,
	Pin: boolean
): (Instance, Instance, number, string)
	const Opts: Options = OptionsLocal or {}
	const ResolvedRoot, BaseNum, ByLayer = SlotWithRoot(Root, Opts.Base)
	const Insets = Opts.Insets
	const Key = if Insets then `{Layer}.{Insets.Name}` else Layer
	local Host = ByLayer[Key]
	if not Host or Host.Parent == nil then
		Host = CreateHost(ResolvedRoot, Layer, BaseNum, Insets)
		ByLayer[Key] = Host
	end
	if Pin then
		Pinned[Host] = true
	end
	return Host, ResolvedRoot, BaseNum, Key
end

const function AcquireHost(Layer: LayerName, OptionsLocal: Options?, Pin: boolean): (Instance, Instance, number, string)
	return AcquireHostForRoot(LayerHost.CurrentRoot() or PlayerGuiLocal(), Layer, OptionsLocal, Pin)
end

const function AcquireHostNonYielding(Layer: LayerName, OptionsLocal: Options?): (Instance?, Instance?, number, string)
	const Root = LayerHost.CurrentRoot() or ReadPlayerGuiReactive()
	if Root == nil then
		return nil, nil, 0, ""
	end
	return AcquireHostForRoot(Root, Layer, OptionsLocal, false)
end

const function HostEmpty(Host: Instance): boolean
	local ScaleObj: Instance? = nil
	for _, Entry in Canvases do
		if Entry.Frame == Host then
			ScaleObj = Entry.Scale
			break
		end
	end
	for _, ChildLocal in Host:GetChildren() do
		if ChildLocal ~= ScaleObj then
			return false
		end
	end
	return true
end

const function PruneHost(Host: Instance, Root: Instance, BaseNum: number, Key: string)
	if Host.Parent == nil or Pinned[Host] or ActivePortalHosts[Host] ~= nil or not HostEmpty(Host) then
		return
	end
	RemoveHostEntry(Root, BaseNum, Key, Host)
	IsHost[Host] = nil
	for IndexLocal, Entry in Canvases do
		if Entry.Frame == Host then
			if Entry.DisplayWatch ~= nil then
				Entry.DisplayWatch:Destroy()
				Entry.DisplayWatch = nil
			end
			table.remove(Canvases, IndexLocal)
			break
		end
	end
	const ParentLocal = Host.Parent
	const ParentGui: ScreenGui? = if ParentLocal ~= nil and OwnGui[ParentLocal]
		then (ParentLocal :: any) :: ScreenGui
		else nil
	Host:Destroy()
	if ParentGui ~= nil and ParentGui.Parent ~= nil and #ParentGui:GetChildren() == 0 then
		PruneCollector(Root, ParentGui)
	end
	PrunePluginWatch(Root)
end

const function SchedulePrune(Host: Instance, Root: Instance, BaseNum: number, Key: string)
	Interfacer.Clock.Defer(function()
		PruneHost(Host, Root, BaseNum, Key)
	end)
end

--[[
Acquires and pins a full-bleed backdrop frame placed one `ZIndex` below `layer` (`base + LAYERS[layer] - 1`).
]]
function LayerHost.Backdrop(Layer: LayerName, BaseLocal: Interfacer.Reactive<number>?): Instance
	const Root, BaseNum, ByLayer = Slot(BaseLocal)
	const Key = `{Layer}.backdrop`
	local Host = ByLayer[Key]
	if not Host or Host.Parent == nil then
		Host = CreateBackdrop(Root, Layer, BaseNum)
		ByLayer[Key] = Host
	end
	Pinned[Host] = true
	return Host
end

--[[
Acquires and pins a host canvas for `layer`. Reads `options.Base` when creating the host; use `LayerHost.Portal` when
`base` changes reactively.
]]
function LayerHost.Get(Layer: LayerName, OptionsLocal: Options?): Instance
	const Host = AcquireHost(Layer, OptionsLocal, true)
	return Host
end

--[[
Mounts `children` into the host canvas for `layer` via `Interfacer.Portal`, following reactive `LayerHost.Root`,
`options.Base`, and scoped display overrides and pruning empty unpinned hosts when removed.
]]
function LayerHost.Portal(
	Layer: LayerName,
	ChildrenLocal: Interfacer.Child | Interfacer.Children,
	OptionsLocal: Options?
): Interfacer.Portal
	const Opts: Options = OptionsLocal or {}
	const ScopedBase = ResolveBase(Opts.Base)
	const ScopedRoot = RootContext:Get()
	const ScopedDisplay = Testing.CurrentDisplaySource()
	const Insets = Opts.Insets
	local LastBase = 0

	return Interfacer.Portal(function(): Instance?
		local Succeeded, BaseNum = ReadBase(ScopedBase)
		if Succeeded then
			LastBase = BaseNum
		else
			BaseNum = LastBase
		end
		const GetOpts: Options = { Base = BaseNum, Insets = Insets }
		const function Pick(): (Instance?, Instance?, number, string)
			if ScopedDisplay ~= nil then
				return Testing.ProvideDisplay(ScopedDisplay, AcquireHostNonYielding, Layer, GetOpts)
			end
			return AcquireHostNonYielding(Layer, GetOpts)
		end
		local Host: Instance?, Root: Instance?, ResolvedBase: number, Key: string
		if ScopedRoot ~= nil then
			Host, Root, ResolvedBase, Key = RootContext:Provide(ScopedRoot, Pick)
		else
			Host, Root, ResolvedBase, Key = Pick()
		end
		if Host == nil then
			return nil
		end
		if Root == nil then
			return nil
		end
		const LiveHost: Instance, LiveRoot: Instance = Host, Root
		if Interfacer.GetOwner() ~= nil then
			ActivePortalHosts[LiveHost] = (ActivePortalHosts[LiveHost] or 0) + 1
			Interfacer.Cleanup(function()
				const Remaining = (ActivePortalHosts[LiveHost] or 1) - 1
				if Remaining <= 0 then
					ActivePortalHosts[LiveHost] = nil
					SchedulePrune(LiveHost, LiveRoot, ResolvedBase, Key)
				else
					ActivePortalHosts[LiveHost] = Remaining
				end
			end)
		end
		return LiveHost
	end, ChildrenLocal)
end

--[[
Walks up from `object` to find its enclosing layer host frame, returning `nil` if `object` is not inside one.
]]
function LayerHost.HostOf(Object: Instance): Instance?
	local Current: Instance? = Object
	while Current ~= nil do
		if IsHost[Current] then
			return Current
		end
		Current = Current.Parent
	end
	return nil
end

const function Reset()
	if Placing ~= nil then
		Placing:Destroy()
		Placing = nil
	end
	if TopbarNode ~= nil then
		TopbarNode:Destroy()
		TopbarNode = nil
	end
	ClearPlayerGuiWatch()
	if PlayerGuiSignal ~= nil then
		PlayerGuiSignal:Destroy()
		PlayerGuiSignal = nil
	end
	for _, Entry in Canvases do
		if Entry.DisplayWatch ~= nil then
			Entry.DisplayWatch:Destroy()
			Entry.DisplayWatch = nil
		end
	end
	table.clear(Canvases)
	const Stops: { () -> () } = {}
	for _, Stop in PluginWatches do
		table.insert(Stops, Stop)
	end
	for _, Stop in Stops do
		Stop()
	end
	Handles.Clear(PluginWatches)
	const HostList: { Instance } = {}
	for _, ByBase in HostsLocal do
		for _, ByLayer in ByBase do
			for _, Host in ByLayer do
				table.insert(HostList, Host)
			end
		end
	end
	for _, Host in HostList do
		Host:Destroy()
	end
	const Guis: { Instance } = {}
	for Gui in OwnGui do
		table.insert(Guis, Gui)
	end
	for _, Gui in Guis do
		Gui:Destroy()
	end
	table.clear(ActivePortalHosts)
	Handles.Clear(OwnGui)
	Handles.Clear(Collectors)
	Handles.Clear(HostsLocal)
	Handles.Clear(IsHost)
	Handles.Clear(Pinned)
	Handles.Clear(Warned)
	LayerHost.Root:Set(nil)
	LayerHost.Insets:Set((if Enum ~= nil then Enum.ScreenInsets.CoreUISafeInsets else nil) :: any)
	LayerHost.Reserve:Set(NO_RESERVE)
	ScaleOverride:Set(nil)
	Geometry.BindScale(LayerHost.Scale)
end
Testing.Register("LayerHost", {
	Reset = Reset,
	SetScale = function(S: number?)
		ScaleOverride:Set(S)
	end,
})

return table.freeze(LayerHost)
