--!strict
--!optimize 2
--[[
Shared reactive nodes for viewport size, UI scale, breakpoints, input device, platform, and accessibility settings
under `Interfacer.Responsive`. For safe areas (topbar, notches, rounded corners), set `ScreenGui.ScreenInsets`
(`CoreUISafeInsets` or `DeviceSafeInsets`) and `ScreenGui.SafeAreaCompatibility` on the engine instance instead.

```luau
Interfacer.New "UIScale" { Scale = Interfacer.Responsive.Scale }
```
]]

const Compat = require("./Compat")
const Graph = require("./Graph")

const GetService, Warn = Compat.GetService, Compat.Warn
const Computed, Read, Signal = Graph.Computed, Graph.Read, Graph.Signal
const SignalMT: any, IsObserved, Isolate = Graph._internal.SignalMT, Graph._internal.IsObserved, Graph._internal.Isolate

--[[
Axis policy used by `Interfacer.Responsive.Scale` and `scaleOf`: `"min"`, `"width"`, `"height"`, or `"max"`.
]]
export type ScaleMode = "min" | "width" | "height" | "max"

--[[
Viewport width bracket returned by `Interfacer.Responsive.Breakpoint`: `"phone"`, `"tablet"`, or `"desktop"`.
]]
export type Breakpoint = "phone" | "tablet" | "desktop"

--[[
Detected device platform reported by `Interfacer.Responsive.Platform`: `"console"`, `"mobile"`, `"pc"`, or `"vr"`.
]]
export type Platform = "console" | "mobile" | "pc" | "vr"

--[[
Viewport display size category reported by `Interfacer.Responsive.DisplaySize`: `"Small"`, `"Medium"`, or `"Large"`.
]]
export type DisplaySize = "Small" | "Medium" | "Large"

--[[
Most recent input modality reported by `Interfacer.Responsive.Input`: `"keyboard"`, `"touch"`, or `"gamepad"`.
]]
export type Input = "keyboard" | "touch" | "gamepad"

--[[
Player preferred text size reported by `Interfacer.Responsive.TextSize`: `"Medium"`, `"Large"`, `"Larger"`, or `"Largest"`.
]]
export type TextSize = "Medium" | "Large" | "Larger" | "Largest"

--[[
Pixel width thresholds for `"phone"` and `"tablet"` breakpoints in `Interfacer.Responsive.Config`.
]]
export type Breakpoints = { Phone: number, Tablet: number }

--[[
Global responsive defaults shared by `Interfacer.Responsive` derived nodes (`reference`, `mode`, `min`, `max`, `breakpoints`).
]]
export type Config = { Reference: Vector2, Mode: ScaleMode, Min: number?, Max: number?, Breakpoints: Breakpoints }

--[[
Per-call override configuration accepted by `Interfacer.Responsive.ScaleOf` and `Interfacer.Responsive.BreakpointOf`.
]]
export type PartialConfig = {
	Reference: Vector2?,
	Mode: ScaleMode?,
	Min: number?,
	Max: number?,
	Breakpoints: { Phone: number?, Tablet: number? }?,
	Viewport: Graph.Reactive<Vector2>?,
}

const DEFAULT_SIZE: Vector2 = if Compat.Vector2
	then Compat.Vector2.new(1920, 1080)
	else table.freeze({ X = 1920, Y = 1080 }) :: any
const DEFAULT_BP, EMPTY: PartialConfig = table.freeze({ Phone = 600, Tablet = 1024 }), {}
const WarnedModes: { [string]: boolean }, ConfigVersion = {}, Signal(0)

const function IsFinite(Value: unknown): boolean
	return type(Value) == "number" and Value == Value and math.abs(Value) ~= math.huge
end
const function IsVec2(Value: any): boolean
	return (type(Value) == "table" or Compat.TypeOf(Value) == "Vector2") and IsFinite(Value.X) and IsFinite(Value.Y)
end
const function BumpConfig()
	ConfigVersion:Set(ConfigVersion:Peek() + 1)
end
const function ReadProp(Object: any, Property: string): (boolean, any)
	return pcall(function()
		return Object[Property]
	end)
end
const function NameOf(Item: EnumItem): string
	return Item.Name
end

const RawBp: Breakpoints = { Phone = DEFAULT_BP.Phone, Tablet = DEFAULT_BP.Tablet }
const BpProxy: Breakpoints = setmetatable({}, {
	__index = RawBp,
	__newindex = function(_: any, Key: any, Val: any)
		local Value = Val
		if Key == "Phone" or Key == "Tablet" then
			Value = if Val == nil then (DEFAULT_BP :: any)[Key] else Val
			if not IsFinite(Value) then
				error(`Responsive.config.breakpoints.{Key} must be a finite number`, 2)
			end
		end
		if (RawBp :: any)[Key] ~= Value then
			(RawBp :: any)[Key] = Value
			BumpConfig()
		end
	end,
	__iter = function()
		return next, RawBp, nil
	end,
}) :: any

const RawCfg: { [string]: any } = { Reference = DEFAULT_SIZE, Mode = "min", Breakpoints = BpProxy }
--[[
Default responsive configuration shared by derived nodes. Mutating fields triggers reactive updates.
]]
const ConfigLocal: Config = setmetatable({}, {
	__index = RawCfg,
	__newindex = function(_: any, Key: string, ValueLocal: any)
		if Key == "Breakpoints" then
			if ValueLocal == BpProxy then
				return
			elseif ValueLocal ~= nil and type(ValueLocal) ~= "table" then
				error("Responsive.config.breakpoints must be a table or nil", 2)
			end
			const P = if ValueLocal ~= nil and ValueLocal.Phone ~= nil then ValueLocal.Phone else DEFAULT_BP.Phone
			const TLocal = if ValueLocal ~= nil and ValueLocal.Tablet ~= nil
				then ValueLocal.Tablet
				else DEFAULT_BP.Tablet
			if not IsFinite(P) or not IsFinite(TLocal) then
				error("Responsive.config.breakpoints thresholds must be finite numbers", 2)
			elseif RawBp.Phone ~= P or RawBp.Tablet ~= TLocal or RawCfg.Breakpoints ~= BpProxy then
				RawBp.Phone, RawBp.Tablet, RawCfg.Breakpoints = P, TLocal, BpProxy
				BumpConfig()
			end
			return
		elseif (Key == "Min" or Key == "Max") and ValueLocal ~= nil and not IsFinite(ValueLocal) then
			error(`Responsive.config.{Key} must be a finite number or nil`, 2)
		elseif Key == "Reference" then
			if ValueLocal == nil then
				ValueLocal = DEFAULT_SIZE
			elseif not IsVec2(ValueLocal) then
				error("Responsive.config.reference must be a finite Vector2 or nil", 2)
			end
		end
		if RawCfg[Key] ~= ValueLocal then
			RawCfg[Key] = ValueLocal
			BumpConfig()
		end
	end,
	__iter = function()
		return next, RawCfg, nil
	end,
}) :: any

--[[
Active camera `ViewportSize` as a reactive node, updated live on the client.
]]
const ViewportLocal: Graph.State<Vector2> = Signal(DEFAULT_SIZE)

const function ScaleFor(W: number, H: number, P: PartialConfig): number
	const Ref, M = P.Reference or RawCfg.Reference, P.Mode or RawCfg.Mode
	const Rx, Ry = math.max(Ref.X, 1), math.max(Ref.Y, 1)
	local F = if M == "width"
		then W / Rx
		elseif M == "height" then H / Ry
		elseif M == "max" then math.max(W / Rx, H / Ry)
		else math.min(W / Rx, H / Ry)
	if M ~= "min" and M ~= "width" and M ~= "height" and M ~= "max" and not WarnedModes[tostring(M)] then
		WarnedModes[tostring(M)] = true
		Warn(`[Interfacer] unknown scale mode "{M}"; falling back to "min"`)
	end
	const Lo, Hi = if P.Min ~= nil then P.Min else RawCfg.Min, if P.Max ~= nil then P.Max else RawCfg.Max
	if Lo ~= nil and F < Lo then
		F = Lo
	end
	return if Hi ~= nil and F > Hi then Hi else F
end
const function BreakpointFor(W: number, P: PartialConfig): Breakpoint
	const Ov = P.Breakpoints
	const Ph = if Ov and Ov.Phone ~= nil then Ov.Phone else RawBp.Phone or DEFAULT_BP.Phone
	const Tb = if Ov and Ov.Tablet ~= nil then Ov.Tablet else RawBp.Tablet or DEFAULT_BP.Tablet
	return if W < Ph then "phone" elseif W < Tb then "tablet" else "desktop"
end
const function DerivedOf<T>(
	Partial: PartialConfig?,
	Caller: string,
	Callback: (Vector2, PartialConfig) -> T
): Graph.Node<T>
	if Partial ~= nil then
		const Bp: any = if type(Partial) == "table" then Partial.Breakpoints else nil
		if type(Partial) ~= "table" then
			error(`Responsive.{Caller} expects a config table or nil, got {Compat.TypeOf(Partial)}`, 3)
		elseif Partial.Reference ~= nil and not IsVec2(Partial.Reference) then
			error(`Responsive.{Caller}: reference must be a finite Vector2 or nil`, 3)
		elseif Partial.Min ~= nil and not IsFinite(Partial.Min) then
			error(`Responsive.{Caller}: min must be a finite number or nil`, 3)
		elseif Partial.Max ~= nil and not IsFinite(Partial.Max) then
			error(`Responsive.{Caller}: max must be a finite number or nil`, 3)
		elseif Bp ~= nil and type(Bp) ~= "table" then
			error(`Responsive.{Caller}: breakpoints must be a table or nil`, 3)
		elseif Bp ~= nil and Bp.Phone ~= nil and not IsFinite(Bp.Phone) then
			error(`Responsive.{Caller}: breakpoints.phone must be a finite number`, 3)
		elseif Bp ~= nil and Bp.Tablet ~= nil and not IsFinite(Bp.Tablet) then
			error(`Responsive.{Caller}: breakpoints.tablet must be a finite number`, 3)
		end
	end
	const Configuration = Partial or EMPTY
	const Source = Configuration.Viewport or ViewportLocal
	return Computed(function(): T
		ConfigVersion:Get()
		return Callback(
			(if Source == ViewportLocal then ViewportLocal:Get() else Read(Source)) or ViewportLocal:Get(),
			Configuration
		)
	end)
end

--[[
Creates a derived `scale` node with per-surface config overrides merged over `Interfacer.Responsive.Config`.
]]
const function ScaleOf(Partial: PartialConfig?): Graph.Node<number>
	return DerivedOf(Partial, "scaleOf", function(Vp, Configuration)
		return ScaleFor(Vp.X, Vp.Y, Configuration)
	end)
end

--[[
Creates a derived `breakpoint` node with per-surface threshold overrides merged over `Interfacer.Responsive.Config`.
]]
const function BreakpointOf(Partial: PartialConfig?): Graph.Node<Breakpoint>
	return DerivedOf(Partial, "breakpointOf", function(Vp, Configuration)
		return BreakpointFor(Vp.X, Configuration)
	end)
end

--[[
UI scale factor derived from `viewport` (`1.0` at `config.Reference`).
]]
const ScaleLocal: Graph.Node<number> = ScaleOf()

--[[
Size class (`"phone"`, `"tablet"`, or `"desktop"`) derived from `viewport` width.
]]
const BreakpointLocal: Graph.Node<Breakpoint> = BreakpointOf()

const RunService = GetService("RunService")
const IsClientLocal = RunService ~= nil and RunService:IsClient()
const GuiService, UserInputService, VRService =
	IsClientLocal and GetService("GuiService"),
	IsClientLocal and GetService("UserInputService"),
	IsClientLocal and GetService("VRService")

const function ReadDisplaySize(): DisplaySize
	if IsClientLocal and GuiService then
		const Succeeded, Value = ReadProp(GuiService, "ViewportDisplaySize")
		if Succeeded and Value ~= nil and type(Value.Name) == "string" then
			return Value.Name :: DisplaySize
		end
	end
	return "Medium"
end
const function DetectPlatform(CachedDS: DisplaySize?): Platform
	if VRService and VRService.VREnabled then
		return "vr"
	elseif GuiService and type((GuiService :: any).IsTenFootInterface) == "function" then
		const Succeeded, TenFoot = pcall((GuiService :: any).IsTenFootInterface, GuiService)
		if Succeeded and TenFoot then
			return "console"
		end
	end
	if not UserInputService then
		return "pc"
	end
	const U = UserInputService
	const Kbm = U.KeyboardEnabled and U.MouseEnabled
	if
		(not Kbm and (CachedDS or ReadDisplaySize()) == "Large")
		or (U.GamepadEnabled and not U.TouchEnabled and not U.KeyboardEnabled and not U.MouseEnabled)
	then
		return "console"
	end
	return if Kbm or (U.KeyboardEnabled and not U.TouchEnabled) then "pc" else "mobile"
end

const INPUT_BY_NAME: { [string]: Input } = { Touch = "touch", Gamepad = "gamepad", MicroGamepad = "gamepad" }
for _, K in
	{ "KeyboardAndMouse", "Keyboard", "MouseMovement", "MouseButton1", "MouseButton2", "MouseButton3", "MouseWheel" }
do
	INPUT_BY_NAME[K] = "keyboard"
end
for Slot = 1, 8 do
	INPUT_BY_NAME[`Gamepad{Slot}`] = "gamepad"
end
const INPUT_BY_PLATFORM: { [Platform]: Input } =
	{ pc = "keyboard", mobile = "touch", console = "gamepad", vr = "gamepad" }

const function InputFor(NameLocal: string): Input?
	return INPUT_BY_NAME[NameLocal]
end
const function InputOf(Item: EnumItem): Input?
	return INPUT_BY_NAME[Item.Name]
end
--[[
Active device class (`"vr"`, `"console"`, `"pc"`, or `"mobile"`), updated live on the client (`"pc"` off-client).
]]
const PlatformLocal: Graph.State<Platform> = Signal((if IsClientLocal then DetectPlatform() else "pc") :: Platform)

--[[
Physical screen size class (`"Small"`, `"Medium"`, or `"Large"`) mirroring `GuiService.ViewportDisplaySize`.
]]
const DisplaySizeLocal: Graph.State<DisplaySize> = Signal(ReadDisplaySize())

--[[
Active player input method (`"keyboard"`, `"touch"`, or `"gamepad"`), updated live on the client.
]]
const InputLocal: Graph.State<Input> = Signal((INPUT_BY_PLATFORM[PlatformLocal:Peek()] or "keyboard") :: Input)

--[[
Player preferred text size class (`"Medium"`, `"Large"`, `"Larger"`, or `"Largest"`), synced from
`GuiService.PreferredTextSize`.
]]
const TextSizeLocal: Graph.State<TextSize> = Signal("Medium" :: TextSize)

--[[
Tracks whether the player enabled reduced motion (`GuiService.ReducedMotionEnabled`).
]]
const ReducedMotion: Graph.State<boolean> = Signal(false)

--[[
Tracks `GuiService.PreferredTransparency` from `0` (opaque backgrounds) to `1` (default).
]]
const PreferredTransparencyLocal: Graph.State<number> = Signal(1)

if IsClientLocal then
	const Workspace, Refreshers: { [any]: () -> () }, LastEngine: { [any]: any } = GetService("Workspace"), {}, {}
	for _, NodeLocal in
		{
			PlatformLocal,
			DisplaySizeLocal,
			InputLocal,
			ViewportLocal,
			TextSizeLocal,
			ReducedMotion,
			PreferredTransparencyLocal,
		} :: { any }
	do
		LastEngine[NodeLocal] = NodeLocal:Peek()
	end
	const NodeMT: { [string]: any } = table.clone(SignalMT)
	@native
	const function RefreshUnobserved(self: any)
		if not IsObserved(self) and Refreshers[self] ~= nil then
			Isolate(Refreshers[self])
		end
	end
	NodeMT.Get = @native function(self: any): any
		RefreshUnobserved(self)
		return SignalMT.Get(self)
	end
	NodeMT.Peek = @native function(self: any): any
		RefreshUnobserved(self)
		return SignalMT.Peek(self)
	end
	NodeMT.__call = @native function(self: any, Value: any?, F: boolean?): any
		if Value == nil and not F then
			RefreshUnobserved(self)
			return SignalMT.Get(self)
		end
		return SignalMT.Set(self, Value, F)
	end
	NodeMT.__refresh, NodeMT.__index = RefreshUnobserved, NodeMT
	Graph._internal.Register(NodeMT, Graph._internal.Node.Destroy)
	table.freeze(NodeMT)
	const function SetEngine(NodeLocal: Graph.State<any>, ValueLocal: any, OnlyIfChanged: boolean?)
		if ValueLocal ~= nil and (not OnlyIfChanged or LastEngine[NodeLocal] ~= ValueLocal) then
			LastEngine[NodeLocal] = ValueLocal
			NodeLocal:Set(ValueLocal)
		end
	end
	const function SeedProp(
		Object: any,
		Property: string,
		NodeLocal: Graph.State<any>,
		Map: ((any) -> any)?,
		OnlyIfChanged: boolean?
	): boolean
		if not Object then
			return false
		end
		const Succeeded, Value = ReadProp(Object, Property)
		if not Succeeded or Value == nil then
			return false
		end
		SetEngine(NodeLocal, if Map then Map(Value) else Value, OnlyIfChanged)
		return true
	end
	const function ConnectProp(Object: any, Property: string, Callback: () -> ()): RBXScriptConnection?
		if not Object then
			return nil
		end
		const Succeeded, SignalValue = pcall(Object.GetPropertyChangedSignal, Object, Property)
		return if Succeeded and SignalValue ~= nil then SignalValue:Connect(Callback) else nil
	end
	const function WatchProp(
		Object: any,
		Property: string,
		NodeLocal: Graph.State<any>,
		Map: ((any) -> any)?
	): RBXScriptConnection?
		const Connection = ConnectProp(Object, Property, function()
			SeedProp(Object, Property, NodeLocal, Map, false)
		end)
		if Connection ~= nil then
			SeedProp(Object, Property, NodeLocal, Map, true)
		end
		return Connection
	end
	const function AttachLazy(NodeLocal: Graph.State<any>, Refresh: () -> (), OnFirst: () -> (), OnLast: () -> ())
		Refreshers[NodeLocal] = Refresh
		setmetatable(NodeLocal :: any, NodeMT)
		const Target: any = NodeLocal
		local Refs = 0
		Target:OnObserved(function()
			Refs += 1
			if Refs == 1 then
				OnFirst()
			end
		end)
		Target:OnUnobserved(function()
			Refs -= 1
			if Refs == 0 then
				OnLast()
			end
		end)
	end
	const function DropConn(C: RBXScriptConnection?): nil
		if C ~= nil then
			C:Disconnect()
		end
		return nil
	end
	const function AttachSingle(
		NodeLocal: Graph.State<any>,
		Refresh: () -> (),
		ConnectLocal: () -> RBXScriptConnection?
	)
		local Connection: RBXScriptConnection? = nil
		AttachLazy(NodeLocal, Refresh, function()
			Connection = ConnectLocal()
		end, function()
			Connection = DropConn(Connection)
		end)
	end
	const function SyncLastInput(OnlyIfChanged: boolean?)
		if UserInputService then
			const Succeeded, Lt = pcall(UserInputService.GetLastInputType, UserInputService)
			if Succeeded and Lt ~= nil then
				SetEngine(InputLocal, INPUT_BY_NAME[Lt.Name], OnlyIfChanged)
			end
		end
	end
	const function RefreshInput(OnlyIfChanged: boolean?)
		if not SeedProp(UserInputService, "PreferredInput", InputLocal, InputOf, OnlyIfChanged) then
			SyncLastInput(OnlyIfChanged)
		end
	end
	const function SeedCurrentCamera(OnlyIfChanged: boolean?)
		if Workspace then
			const Succeeded, Cam = ReadProp(Workspace, "CurrentCamera")
			if Succeeded and Cam ~= nil then
				SeedProp(Cam, "ViewportSize", ViewportLocal, nil, OnlyIfChanged)
			end
		end
	end
	SeedCurrentCamera(false)
	RefreshInput(false)
	for _, Spec in
		{
			{ TextSizeLocal, GuiService, "PreferredTextSize", NameOf },
			{ ReducedMotion, GuiService, "ReducedMotionEnabled", nil },
			{ PreferredTransparencyLocal, GuiService, "PreferredTransparency", nil },
		} :: { { any } }
	do
		const NodeLocal, Object, Property, Map = Spec[1], Spec[2], Spec[3], Spec[4]
		SeedProp(Object, Property, NodeLocal, Map)
		AttachSingle(NodeLocal, function()
			SeedProp(Object, Property, NodeLocal, Map, true)
		end, function()
			return WatchProp(Object, Property, NodeLocal, Map)
		end)
	end
	AttachSingle(InputLocal, function()
		RefreshInput(true)
	end, function()
		const Connection = WatchProp(UserInputService, "PreferredInput", InputLocal, InputOf)
		if Connection ~= nil or not UserInputService then
			return Connection
		end
		SyncLastInput(true)
		return UserInputService.LastInputTypeChanged:Connect(function(TLocal: Enum.UserInputType)
			SetEngine(InputLocal, INPUT_BY_NAME[TLocal.Name], false)
		end)
	end)
	local CamConn: RBXScriptConnection?, SizeConn: RBXScriptConnection? = nil, nil
	const function BindCamera(Cam: any, OnlyIfChanged: boolean?)
		SizeConn = DropConn(SizeConn)
		if Cam ~= nil then
			SeedProp(Cam, "ViewportSize", ViewportLocal, nil, OnlyIfChanged)
			SizeConn = ConnectProp(Cam, "ViewportSize", function()
				SeedProp(Cam, "ViewportSize", ViewportLocal, nil, false)
			end)
		end
	end
	AttachLazy(ViewportLocal, function()
		SeedCurrentCamera(true)
	end, function()
		if Workspace then
			BindCamera(Workspace.CurrentCamera, true)
			CamConn = ConnectProp(Workspace, "CurrentCamera", function()
				BindCamera(Workspace.CurrentCamera, false)
			end)
		end
	end, function()
		CamConn, SizeConn = DropConn(CamConn), DropConn(SizeConn)
	end)
	local DisplayRefs, PlatActive, DisplayConn: RBXScriptConnection? = 0, false, nil
	const PlatConns: { RBXScriptConnection } = {}
	const function SyncDisplay(OnlyIfChanged: boolean?)
		const Ds = ReadDisplaySize()
		SetEngine(DisplaySizeLocal, Ds, OnlyIfChanged)
		if PlatActive then
			SetEngine(PlatformLocal, DetectPlatform(Ds), OnlyIfChanged)
		end
	end
	const function AcquireDisplay()
		DisplayRefs += 1
		if DisplayRefs == 1 then
			SyncDisplay(true)
			DisplayConn = ConnectProp(GuiService, "ViewportDisplaySize", function()
				SyncDisplay(false)
			end)
		end
	end
	const function ReleaseDisplay()
		DisplayRefs -= 1
		if DisplayRefs == 0 then
			DisplayConn = DropConn(DisplayConn)
		end
	end
	AttachLazy(DisplaySizeLocal, function()
		SetEngine(DisplaySizeLocal, ReadDisplaySize(), true)
	end, AcquireDisplay, ReleaseDisplay)
	AttachLazy(PlatformLocal, function()
		SetEngine(PlatformLocal, DetectPlatform(), true)
	end, function()
		PlatActive = true
		AcquireDisplay()
		SetEngine(PlatformLocal, DetectPlatform(), true)
		const function OnPlat()
			SetEngine(PlatformLocal, DetectPlatform(), false)
		end
		for _, Property in { "GamepadEnabled", "TouchEnabled", "KeyboardEnabled", "MouseEnabled" } do
			const C = ConnectProp(UserInputService, Property, OnPlat)
			if C then
				table.insert(PlatConns, C)
			end
		end
		const Vc = ConnectProp(VRService, "VREnabled", OnPlat)
		if Vc then
			table.insert(PlatConns, Vc)
		end
	end, function()
		PlatActive = false
		for _, C in PlatConns do
			C:Disconnect()
		end
		table.clear(PlatConns)
		ReleaseDisplay()
	end)
end

--[[
Reactive nodes for viewport size, UI scale, breakpoints, device platform, active input mode, and accessibility settings
(`Interfacer.Responsive`).
]]
const Responsive = table.freeze({
	Configuration = ConfigLocal,
	Platform = PlatformLocal :: Graph.Node<Platform>,
	Viewport = ViewportLocal,
	Scale = ScaleLocal,
	Breakpoint = BreakpointLocal,
	DisplaySize = DisplaySizeLocal :: Graph.Node<DisplaySize>,
	Input = InputLocal :: Graph.Node<Input>,
	TextSize = TextSizeLocal :: Graph.Node<TextSize>,
	ReducedMotion = ReducedMotion :: Graph.Node<boolean>,
	PreferredTransparency = PreferredTransparencyLocal :: Graph.Node<number>,
	ScaleOf = ScaleOf,
	BreakpointOf = BreakpointOf,
})

return table.freeze({
	Responsive = Responsive,
	--- @ignore
	_internal = table.freeze({ InputFor = InputFor }),
})
