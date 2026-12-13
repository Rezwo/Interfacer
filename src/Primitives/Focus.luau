--!strict
--!optimize 2
--[[
Unified focus management: gamepad selection scopes with save/restore (`Focus.Scope`), region focus tracking
(`Focus.Within`), roving focus navigation with typeahead and TextBox support (`Focus.Roving`), and a shared blank
selection image (`Focus.BlankSelectionImage`) for custom focus rings.

```luau
local scope = Focus.Scope(dialog, { initial = confirmButton, restore = triggerButton })
local gate = Focus.Within(tree, { except = { propertiesPane } })
local roving = Focus.Roving(list, { items = rows, enabled = open, onActivate = pick })
```
]]

const Interfacer = require("../Core")
const Handles = require("./Handles")
const Input = require("./Input")
const Interact = require("./Interact")
const PluginHost = require("./PluginHost")
const Testing = require("./Testing")
const Visible = require("./Visible")

const Enum = Interfacer.Compat.Enum
const UDim2 = Interfacer.Compat.UDim2
const Vector2 = Interfacer.Compat.Vector2

--[[
Configuration options accepted by `Focus.Scope`.
]]
export type ScopeOptions = {
	--[[
	Preferred initial `GuiObject` to select when entering the scope; falls back to the first selectable descendant.
	]]
	Initial: GuiObject?,
	--[[
	When `true`, moves selection into the scope immediately regardless of active input device; when `nil`, auto-focuses
	only when gamepad input is active; when `false`, waits for an explicit `focus()` call.
	]]
	AutoFocus: boolean?,
	--[[
	Controls gamepad `GuiService.SelectedObject` restoration on exit: `true`/`nil` restores the saved prior selection,
	`false` disables restoration, or pass an explicit fallback `GuiObject` / `() -> GuiObject?` getter.
	]]
	Restore: (boolean | GuiObject | (() -> GuiObject?))?,
	--[[
	When `true` (default), sets all directional `SelectionBehavior*` properties on the container to `Stop`.
	]]
	Trap: boolean?,
	--[[
	Optional predicate treating additional external `GuiObject`s (e.g., portaled popovers) as inside this scope.
	]]
	Contains: ((object: GuiObject) -> boolean)?,
}

--[[
Focus scope handle returned by `Focus.Scope`.
]]
export type ScopeHandle = {
	--[[
	Saves the current external `GuiService.SelectedObject` (if any) and moves selection to `options.Initial` or the
	first selectable descendant inside the container, waiting for mount/visibility if needed.
	]]
	read Focus: () -> (),
	--[[
	Restores the saved (or explicitly configured) `GuiService.SelectedObject` if selection is inside the scope or
	cleared while on gamepad.
	]]
	read Restore: () -> (),
	--[[
	Restores the container's `SelectionGroup` and directional behaviors, and restores the prior `SelectedObject`.
	]]
	read Destroy: (self: unknown) -> (),
}

--[[
Configuration options accepted by `Focus.Within`.
]]
export type WithinOptions = {
	--[[
	Subtrees excluded from the focused region; presses or selections inside these elements clear region focus.
	]]
	Except: { GuiObject }?,
}

--[[
Region focus handle returned by `Focus.Within`.
]]
export type WithinHandle = {
	--[[
	Reactive boolean node tracking whether keyboard focus currently belongs to this region.
	]]
	read Focused: Interfacer.Node<boolean>,
	--[[
	Returns `true` when not destroyed, `focused:Peek()` is `true`, and the root is currently visible.
	]]
	read Active: () -> boolean,
	--[[
	Explicitly sets `focused` to `on` while the handle has not been destroyed.
	]]
	read Set: (on: boolean) -> (),
	--[[
	Unregisters global input listeners and destroys the `focused` node.
	]]
	read Destroy: (self: unknown) -> (),
}

--[[
Navigation axes handled by arrow and D-pad keys in `Focus.Roving`: `"vertical"` (default), `"horizontal"`, or `"both"`.
]]
export type RovingOrientation = "vertical" | "horizontal" | "both"

--[[
Configuration options accepted by `Focus.Roving`.
]]
export type RovingOptions = {
	-- Returns the ordered list of navigable item elements.
	Items: () -> { GuiObject },
	-- Reactive gate disabling navigation and activation when `false` (`true` by default).
	Enabled: Interfacer.Reactive<boolean>?,
	-- Navigation axes for arrow and D-pad input (`"vertical"` by default).
	Orientation: RovingOrientation?,
	-- Wrap past the first and last items when moving with arrow keys.
	Loop: boolean?,
	-- Callback invoked by `activate()` or `Enter`/`Space` when an item is active.
	OnActivate: ((item: GuiObject) -> ())?,
	-- Maps an item to searchable text for alphanumeric prefix typeahead (1-second buffer reset).
	Typeahead: ((item: GuiObject) -> string)?,
	-- Allow arrow and `Home`/`End` navigation while a `TextBox` has focus.
	WithTextBox: boolean?,
	-- Grid column count; enables 2D vertical row stepping across columns.
	Columns: Interfacer.Reactive<number>?,
	-- Mirror `GuiService.SelectedObject` / container selection changes into `active` and push `active` back to `SelectedObject`.
	FollowSelection: boolean?,
	-- Focus gate: `true` creates a `Focus.within` watcher on `container`, or pass an existing `WithinHandle`.
	Within: (boolean | WithinHandle)?,
	-- Intercept key/gamepad input before default navigation; return `true` to consume the event.
	OnKey: ((input: InputObject) -> boolean?)?,
}

--[[
Handle returned by `Focus.Roving` for inspecting and imperatively driving roving focus.
]]
export type RovingHandle = {
	--[[
	Currently active item `GuiObject`, or `nil` when none is selected.
	]]
	read Active: Interfacer.Node<GuiObject?>,
	--[[
	Clears any active typeahead buffer and sets the active item to `item`.
	]]
	read SetActive: (item: GuiObject?) -> (),
	--[[
	Moves active focus by `delta` items along the current item list (wrapping if `loop` is enabled, clamping otherwise).
	]]
	read Move: (delta: number) -> (),
	--[[
	Moves active focus to the first item in `items()`.
	]]
	read First: () -> (),
	--[[
	Moves active focus to the last item in `items()`.
	]]
	read Last: () -> (),
	--[[
	Invokes `options.OnActivate` for the current active item if it is still in `items()`, returning `true` when activated.
	]]
	read Activate: () -> boolean,
	--[[
	Appends `character` to the typeahead buffer (resetting after 1 second) and selects the next matching item.
	]]
	read Type: (character: string) -> (),
	--[[
	Whether keyboard navigation is currently active for this roving group.
	]]
	read Focused: Interfacer.Node<boolean>,
	--[[
	Disconnects input/selection watchers and destroys owned reactive nodes.
	]]
	read Destroy: (self: unknown) -> (),
}

const IS_ROBLOX = game ~= nil
const TYPEAHEAD_RESET = 1
const BEHAVIORS = { "SelectionBehaviorUp", "SelectionBehaviorDown", "SelectionBehaviorLeft", "SelectionBehaviorRight" }
const PRESSES: { [any]: boolean } = if Enum ~= nil and Enum.UserInputType ~= nil
	then {
		[Enum.UserInputType.MouseButton1] = true,
		[Enum.UserInputType.MouseButton2] = true,
		[Enum.UserInputType.MouseButton3] = true,
		[Enum.UserInputType.Touch] = true,
	}
	else {}

const PluginGuiOf = PluginHost.Of
const GetSelectionChangedSignal = PluginHost.SelectionChangedSignal
const CanSelect = PluginHost.CanSelect
const CanSelectHost = PluginHost.CanSelectHost
const IsDescendantOrSelf = PluginHost.IsDescendantOrSelf

const ActiveDestroys: { [() -> ()]: true } = {}
local BlankFrame: Frame? = nil

const function Noop(_self: any?) end

const function CurrentSelected(): GuiObject?
	return if IS_ROBLOX then game:GetService("GuiService").SelectedObject else nil
end

const function WriteSelected(GuiServiceLocal: GuiService, Target: GuiObject?)
	GuiServiceLocal.SelectedObject = Target
end

const function SetSelectedObject(GuiServiceLocal: GuiService, Target: GuiObject?)
	pcall(WriteSelected, GuiServiceLocal, Target)
end

const function Selectable(Object: GuiObject, Root: Instance?): boolean
	if Root ~= nil and not IsDescendantOrSelf(Object, Root) then
		return false
	end
	return CanSelect(Object)
end

const function FirstSelectable(Container: GuiObject): GuiObject?
	if not (Visible.Now(Container) and CanSelectHost(Container)) then
		return nil
	end
	local Best: GuiObject? = nil
	local BestOrder = math.huge
	local Hidden: GuiObject? = nil
	local HiddenOrder = math.huge
	for _, Descendant in Container:GetDescendants() do
		if Descendant:IsA("GuiObject") and Selectable(Descendant, Container) then
			const Order = Descendant.LayoutOrder
			if Visible.OnScreen(Descendant, Container) then
				if Order < BestOrder then
					Best, BestOrder = Descendant, Order
				end
			elseif Order < HiddenOrder then
				Hidden, HiddenOrder = Descendant, Order
			end
		end
	end
	return Best or Hidden
end

const function BlankSelectionImage(): Frame
	const Existing = BlankFrame
	if Existing ~= nil then
		const Succeeded = pcall(function()
			Existing.Parent = Existing.Parent
		end)
		if Succeeded then
			return Existing
		end
		BlankFrame = nil
	end
	const Created = Interfacer.WithOwner(nil, function(): Frame
		return Interfacer.New("Frame")({
			Name = "InterfacerPrimitives.NoSelectionImage",
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Size = UDim2.fromScale(1, 1),
		}) :: Frame
	end)
	if IS_ROBLOX then
		Created.Destroying:Once(function()
			if BlankFrame == Created then
				BlankFrame = nil
			end
		end)
	end
	BlankFrame = Created
	return Created
end

-- Focus.scope -----------------------------------------------------------------

const function FocusScope(Container: GuiObject, Options: ScopeOptions?): ScopeHandle
	if not IS_ROBLOX then
		return table.freeze({ Focus = Noop, Restore = Noop, Destroy = Noop })
	end
	const Opts: ScopeOptions = Options or {}
	const ContainsFn: ((object: GuiObject) -> boolean)? = if Opts.Contains ~= nil
		then Interfacer.BindContext(Opts.Contains)
		else nil
	const RestoreGetter: (() -> GuiObject?)? = if type(Opts.Restore) == "function"
		then Interfacer.BindContext(Opts.Restore :: () -> GuiObject?)
		else nil
	const RestoreTarget: GuiObject? = if Opts.Restore ~= nil
			and type(Opts.Restore) ~= "boolean"
			and type(Opts.Restore) ~= "function"
		then Opts.Restore :: GuiObject
		else nil
	const GuiService = game:GetService("GuiService")
	local SavedSelected: GuiObject? = GuiService.SelectedObject

	const WasGroup = Container.SelectionGroup
	Container.SelectionGroup = true
	const Directions = Container :: any
	const WasBehavior: { [string]: Enum.SelectionBehavior } = {}
	if Opts.Trap ~= false then
		for _, Property in BEHAVIORS do
			WasBehavior[Property] = Directions[Property]
			Directions[Property] = Enum.SelectionBehavior.Stop
		end
	end

	const Selects = game:GetService("RunService"):IsClient()
	local Destroyed = false
	local Restored = false
	local Mounting: RBXScriptConnection? = nil
	const LayoutConns: { RBXScriptConnection } = {}
	local VisNode: Interfacer.Node<boolean>? = nil
	local VisUnlisten: (() -> ())? = nil
	local PendingFocus = false

	const function ClearLayout()
		for _, Connection in LayoutConns do
			Connection:Disconnect()
		end
		table.clear(LayoutConns)
	end
	const function ReleaseMounting()
		ClearLayout()
		if Mounting then
			Mounting:Disconnect()
			Mounting = nil
		end
		if VisUnlisten then
			VisUnlisten()
			VisUnlisten = nil
		end
		if VisNode then
			VisNode:Destroy()
			VisNode = nil
		end
	end

	const function IsMounted(Object: Instance): boolean
		return Visible.Now(Object) and CanSelectHost(Object)
	end

	const function InScope(Object: GuiObject): boolean
		if IsDescendantOrSelf(Object, Container) then
			return true
		end
		return if ContainsFn ~= nil then ContainsFn(Object) == true else false
	end

	const function CaptureExternalSelection()
		const Current = GuiService.SelectedObject
		if Current ~= nil and not InScope(Current) then
			SavedSelected = Current
		end
	end

	const function ResolveRestoreTarget(): GuiObject?
		if Opts.Restore == false then
			return nil
		end
		local Explicit: GuiObject? = RestoreTarget
		if RestoreGetter ~= nil then
			Explicit = RestoreGetter()
		end
		if Explicit ~= nil and CanSelect(Explicit) then
			return Explicit
		end
		if SavedSelected ~= nil and not InScope(SavedSelected) and CanSelect(SavedSelected) then
			return SavedSelected
		end
		return nil
	end

	const function RestoreSelection()
		if Opts.Restore == false or not Selects or Restored then
			return
		end
		Restored = true
		const Selected = GuiService.SelectedObject
		const InputKind = Interfacer.Responsive.Input:Peek()
		if Selected ~= nil then
			if InScope(Selected) then
				const Target = if InputKind == "touch" then nil else ResolveRestoreTarget()
				SetSelectedObject(GuiService, Target)
			end
		elseif InputKind == "gamepad" then
			const Target = ResolveRestoreTarget()
			SetSelectedObject(GuiService, Target)
		end
	end

	local EnsureMounting: () -> ()
	local WatchLayout: () -> ()
	const function FocusLocal()
		if Destroyed or not Selects then
			return
		end
		Restored = false
		CaptureExternalSelection()
		if not IsMounted(Container) then
			PendingFocus = true
			EnsureMounting()
			return
		end
		const Initial = Opts.Initial
		const Target = if Initial ~= nil
				and InScope(Initial)
				and CanSelect(Initial)
			then Initial
			else FirstSelectable(Container)
		if Target == nil then
			-- Defer until sliding/expanding overlays or newly added controls enter selectable bounds.
			PendingFocus = true
			EnsureMounting()
			WatchLayout()
			return
		end
		PendingFocus = false
		ReleaseMounting()
		SetSelectedObject(GuiService, Target)
	end
	const function RetryFocus()
		if not PendingFocus or Destroyed then
			return
		end
		const Selected = GuiService.SelectedObject
		if Selected ~= nil and InScope(Selected) then
			PendingFocus = false
			ReleaseMounting()
			return
		end
		FocusLocal()
	end
	WatchLayout = function()
		if #LayoutConns > 0 or Destroyed or not Selects then
			return
		end
		table.insert(LayoutConns, Container:GetPropertyChangedSignal("AbsolutePosition"):Connect(RetryFocus))
		table.insert(LayoutConns, Container:GetPropertyChangedSignal("AbsoluteSize"):Connect(RetryFocus))
		table.insert(LayoutConns, Container.DescendantAdded:Connect(RetryFocus))
		local Current: Instance? = Container.Parent
		while Current ~= nil and not Current:IsA("LayerCollector") do
			if Current:IsA("GuiObject") and (Current.ClipsDescendants or Current:IsA("CanvasGroup")) then
				table.insert(LayoutConns, Current:GetPropertyChangedSignal("AbsolutePosition"):Connect(RetryFocus))
				table.insert(LayoutConns, Current:GetPropertyChangedSignal("AbsoluteSize"):Connect(RetryFocus))
			end
			Current = Current.Parent
		end
	end
	EnsureMounting = function()
		if Mounting ~= nil or Destroyed or not Selects or (IsMounted(Container) and not PendingFocus) then
			return
		end
		const function CheckMount()
			if PendingFocus then
				ClearLayout()
				FocusLocal()
			elseif IsMounted(Container) then
				ReleaseMounting()
			end
		end
		Mounting = Container.AncestryChanged:Connect(CheckMount)
		Interfacer.WithOwner(nil, function()
			const NodeLocal = Visible.New(Container)
			VisNode = NodeLocal
			VisUnlisten = Interfacer.Listen(NodeLocal, function(Shown: boolean)
				if Shown then
					CheckMount()
				end
			end)
		end)
	end
	EnsureMounting()

	if Opts.AutoFocus == true or (Opts.AutoFocus == nil and Interfacer.Responsive.Input:Peek() == "gamepad") then
		FocusLocal()
	end

	local StopDestroying: (() -> ())? = nil
	const function DestroyLocal(_self: any?)
		if Destroyed then
			return
		end
		Destroyed = true
		ActiveDestroys[DestroyLocal] = nil
		PendingFocus = false
		ReleaseMounting()
		if StopDestroying then
			const StopLocal = StopDestroying
			StopDestroying = nil
			StopLocal()
		end
		pcall(function()
			Container.SelectionGroup = WasGroup
			for Property, Behavior in WasBehavior do
				Directions[Property] = Behavior
			end
		end)
		RestoreSelection()
	end

	if Testing.IsTracking() then
		ActiveDestroys[DestroyLocal] = true
	end
	StopDestroying = Handles.OnDestroying(Container, DestroyLocal)
	if Interfacer.GetOwner() then
		Interfacer.Cleanup(DestroyLocal)
	end

	return table.freeze({ Focus = FocusLocal, Restore = RestoreSelection, Destroy = DestroyLocal })
end

-- Focus.within ----------------------------------------------------------------

--- @ignore
type WithinMember = {
	Press: (x: number, y: number, input: InputObject?, source: PluginGui?) -> (),
	Selection: ((selected: GuiObject?) -> ())?,
	TextBox: (box: TextBox) -> (),
	Blur: (source: PluginGui?) -> (),
	Chat: () -> (),
}

const WithinMembers: { [WithinMember]: true } = {}
local MemberSnapshot: { WithinMember }? = nil
local WithinCount = 0
local SelectionFallbackCount = 0
const WithinStops: { () -> () } = {}
local SelectedStop: (() -> ())? = nil

const function BroadcastWithin(Each: (member: WithinMember) -> ())
	local List = MemberSnapshot
	if List == nil then
		const Built: { WithinMember } = {}
		for Member in WithinMembers do
			table.insert(Built, Member)
		end
		List = Built
		MemberSnapshot = Built
	end
	for _, Member in List :: { WithinMember } do
		if WithinMembers[Member] then
			Each(Member)
		end
	end
end

const function ListenSelectionFallback()
	if SelectedStop ~= nil then
		return
	end
	SelectedStop = Interfacer.WithOwner(nil, function(): () -> ()
		return Input.OnSelectedChanged(function(Selected: GuiObject?)
			BroadcastWithin(function(Member: WithinMember)
				const OnSel = Member.Selection
				if OnSel ~= nil then
					OnSel(Selected)
				end
			end)
		end)
	end)
end

const function UnlistenSelectionFallback()
	if SelectedStop ~= nil then
		const StopLocal = SelectedStop
		SelectedStop = nil
		StopLocal()
	end
end

const function ListenWithin()
	Interfacer.WithOwner(nil, function()
		table.insert(
			WithinStops,
			Input.OnInputBegan(function(InputLocal: InputObject, _processed: boolean, Source: PluginGui?)
				if PRESSES[InputLocal.UserInputType] then
					const PositionLocal = InputLocal.Position
					BroadcastWithin(function(Member: WithinMember)
						Member.Press(PositionLocal.X, PositionLocal.Y, InputLocal, Source)
					end)
				end
			end)
		)
		table.insert(
			WithinStops,
			Input.OnWindowFocusReleased(function(Source: PluginGui?)
				BroadcastWithin(function(Member: WithinMember)
					Member.Blur(Source)
				end)
			end)
		)
		local BoxInitialized = false
		const BoxWatch = Interfacer.Effect(function()
			const Box = Input.FocusedTextBox:Get()
			if not BoxInitialized then
				BoxInitialized = true
				return
			end
			if Box ~= nil then
				BroadcastWithin(function(Member: WithinMember)
					Member.TextBox(Box)
				end)
			end
		end)
		table.insert(WithinStops, function()
			BoxWatch:Destroy()
		end)
		table.insert(
			WithinStops,
			Input.OnChatFocusChanged(function(Focused: boolean)
				if Focused then
					BroadcastWithin(function(Member: WithinMember)
						Member.Chat()
					end)
				end
			end)
		)
	end)
end

const function UnlistenWithin()
	for _, StopLocal in WithinStops do
		StopLocal()
	end
	table.clear(WithinStops)
end

const function JoinWithin(Member: WithinMember)
	WithinMembers[Member] = true
	MemberSnapshot = nil
	WithinCount += 1
	if WithinCount == 1 then
		ListenWithin()
	end
	if Member.Selection ~= nil then
		SelectionFallbackCount += 1
		if SelectionFallbackCount == 1 then
			ListenSelectionFallback()
		end
	end
end

const function LeaveWithin(Member: WithinMember)
	if not WithinMembers[Member] then
		return
	end
	WithinMembers[Member] = nil
	MemberSnapshot = nil
	WithinCount -= 1
	if Member.Selection ~= nil then
		SelectionFallbackCount -= 1
		if SelectionFallbackCount == 0 then
			UnlistenSelectionFallback()
		end
	end
	if WithinCount == 0 then
		UnlistenWithin()
	end
end

const function FocusWithin(Root: GuiObject, Options: WithinOptions?): WithinHandle
	const Except = if Options then Options.Except else nil
	const Focused = Interfacer.Signal(false)
	local FocusOrigin: ("press" | "selection" | "manual")? = nil
	local Destroyed = false

	const function SetFocused(On: boolean, Origin: "press" | "selection" | "manual")
		FocusOrigin = if On then Origin else nil
		Focused:Set(On)
	end

	const function Excepted(Object: Instance): boolean
		if Except == nil then
			return false
		end
		for _, Part in Except do
			if IsDescendantOrSelf(Object, Part) then
				return true
			end
		end
		return false
	end

	const function Within(Object: Instance): boolean
		return IsDescendantOrSelf(Object, Root) and not Excepted(Object)
	end

	const function Inside(XLocal: number, YLocal: number, InputLocal: InputObject?, Source: PluginGui?): boolean
		const Point = Vector2.new(XLocal, YLocal)
		if not Interact.IsViewport2D(Root) or PluginGuiOf(Root) ~= Source or not Visible.InClip(Root, Point) then
			return false
		end
		if
			type((Root :: any).FindFirstAncestorWhichIsA) == "function"
			and Interact.Covered(XLocal, YLocal, Root, InputLocal)
		then
			return false
		end
		if Except ~= nil then
			for _, Part in Except do
				if Part.Parent ~= nil and Visible.InClip(Part, Point) then
					return false
				end
			end
		end
		return true
	end

	const SelectionSig = GetSelectionChangedSignal(Root)
	local SelectionConn: RBXScriptConnection? = nil

	const Member: WithinMember = {
		Press = function(XLocal: number, YLocal: number, InputLocal: InputObject?, Source: PluginGui?)
			SetFocused(Inside(XLocal, YLocal, InputLocal, Source), "press")
		end,
		Selection = if SelectionSig == nil
			then function(Selected: GuiObject?)
				if Selected == nil then
					if FocusOrigin == "selection" then
						SetFocused(false, "selection")
					end
				else
					SetFocused(Within(Selected), "selection")
				end
			end
			else nil,
		TextBox = function(Box: TextBox)
			SetFocused(Within(Box), "manual")
		end,
		Blur = function(Source: PluginGui?)
			if PluginGuiOf(Root) == Source then
				SetFocused(false, "manual")
			end
		end,
		Chat = function()
			SetFocused(false, "manual")
		end,
	}
	JoinWithin(Member)

	if SelectionSig ~= nil then
		SelectionConn = SelectionSig:Connect(
			function(AmISelected: boolean, _previousSelection: GuiObject?, NewSelection: GuiObject?)
				if Destroyed then
					return
				end
				if NewSelection == nil then
					if not AmISelected and FocusOrigin == "selection" then
						SetFocused(false, "selection")
					end
					return
				end
				if not AmISelected and not IsDescendantOrSelf(NewSelection, Root) then
					SetFocused(false, "selection")
					return
				end
				SetFocused(not Excepted(NewSelection), "selection")
			end
		) :: RBXScriptConnection
	end

	local AncestryConn: RBXScriptConnection? = nil
	local StopDestroying: (() -> ())? = nil
	const SyncPlugin, StopPlugin = PluginHost.Watch(Root)

	const AncestrySig = (Root :: any).AncestryChanged
	if AncestrySig ~= nil then
		AncestryConn = AncestrySig:Connect(function()
			if IS_ROBLOX and typeof(Root) == "Instance" and not Root:IsDescendantOf(game) then
				SetFocused(false, "manual")
			end
			SyncPlugin()
		end) :: RBXScriptConnection
	end
	if IS_ROBLOX and typeof(Root) == "Instance" then
		const Selected = CurrentSelected()
		if Selected ~= nil and Within(Selected) then
			SetFocused(true, "selection")
		end
	end

	const function DestroyLocal(_self: any?)
		if Destroyed then
			return
		end
		Destroyed = true
		ActiveDestroys[DestroyLocal] = nil
		LeaveWithin(Member)
		const SConn = SelectionConn
		if SConn ~= nil then
			SelectionConn = nil
			SConn:Disconnect()
		end
		const AConn = AncestryConn
		if AConn ~= nil then
			AncestryConn = nil
			AConn:Disconnect()
		end
		if StopDestroying ~= nil then
			const StopLocal: () -> () = StopDestroying
			StopDestroying = nil
			StopLocal()
		end
		StopPlugin()
		Focused:Destroy()
	end
	if Testing.IsTracking() then
		ActiveDestroys[DestroyLocal] = true
	end
	StopDestroying = Handles.OnDestroying(Root, DestroyLocal)
	if Interfacer.GetOwner() ~= nil then
		Interfacer.Cleanup(DestroyLocal)
	end

	return table.freeze({
		Focused = Focused :: Interfacer.Node<boolean>,
		Active = function(): boolean
			return not Destroyed and Focused:Peek() and Visible.Now(Root)
		end,
		Set = function(On: boolean)
			if not Destroyed then
				SetFocused(On, "manual")
			end
		end,
		Destroy = DestroyLocal,
	})
end

-- Focus.roving ----------------------------------------------------------------

const function IsInsideContainer(Object: GuiObject?, Container: GuiObject?): boolean
	if Object == nil then
		return false
	end
	if Container == nil then
		return true
	end
	if IsDescendantOrSelf(Object, Container) then
		return true
	end
	const IsDesc: any = (Object :: any).IsDescendantOf
	return type(IsDesc) ~= "function"
end

const function RovingFocus(Container: GuiObject?, Options: RovingOptions): RovingHandle
	const Active = Interfacer.Signal(nil :: GuiObject?)
	const Enabled = Interfacer.Computed(function(): boolean
		return Interfacer.Read(Options.Enabled) ~= false
	end)
	const Orientation = Options.Orientation or "vertical"
	const GetItems = Interfacer.BindContext(Options.Items)
	const OnActivate = if Options.OnActivate then Interfacer.BindContext(Options.OnActivate) else nil
	const TypeaheadFn = if Options.Typeahead then Interfacer.BindContext(Options.Typeahead) else nil
	const OnKeyHook = if Options.OnKey then Interfacer.BindContext(Options.OnKey) else nil

	local Destroyed = false
	local Buffer = ""
	local TypedAt = -math.huge

	const function SetSelected(Item: GuiObject?)
		if Destroyed or not Enabled:Peek() then
			return
		end
		Active:Set(Item)
	end

	const function SetActive(Item: GuiObject?)
		if Destroyed or not Enabled:Peek() then
			return
		end
		Buffer = ""
		SetSelected(Item)
	end

	const function Move(Delta: number)
		if Destroyed or not Enabled:Peek() then
			return
		end
		const Items = GetItems()
		const Count = #Items
		if Count == 0 then
			SetSelected(nil)
			return
		end
		const Held = Active:Peek()
		const Current = if Held then table.find(Items, Held) else nil
		local Index: number
		if Current == nil then
			Index = if Delta >= 0 then 1 else Count
		elseif Options.Loop then
			Index = (Current + Delta - 1) % Count + 1
		else
			Index = math.clamp(Current + Delta, 1, Count)
		end
		SetSelected(Items[Index])
	end

	const function MoveRow(Direction: number)
		if Destroyed or not Enabled:Peek() then
			return
		end
		const Columns = math.max(1, math.floor(Interfacer.Read(Options.Columns) or 1))
		const Items = GetItems()
		const Held = Active:Peek()
		const Current = if Held then table.find(Items, Held) else nil
		if Current == nil then
			Move(Direction)
			return
		end
		const Index = Current + Direction * Columns
		if Index >= 1 and Index <= #Items then
			SetSelected(Items[Index])
		end
	end

	const function First()
		if Destroyed or not Enabled:Peek() then
			return
		end
		const Items = GetItems()
		SetSelected(Items[1])
	end

	const function Last()
		if Destroyed or not Enabled:Peek() then
			return
		end
		const Items = GetItems()
		SetSelected(Items[#Items])
	end

	const function Activate(): boolean
		if Destroyed or not Enabled:Peek() then
			return false
		end
		const Item = Active:Peek()
		if Item == nil or not table.find(GetItems(), Item) then
			return false
		end
		if OnActivate then
			OnActivate(Item)
		end
		return true
	end

	const function TypeCharacter(Character: string)
		if Destroyed or not Enabled:Peek() then
			return
		end
		if TypeaheadFn == nil then
			return
		end
		const Now = Interfacer.Clock.Now()
		if Now - TypedAt > TYPEAHEAD_RESET then
			Buffer = ""
		end
		TypedAt = Now
		const Letter = string.lower(Character)
		const Cycling = #Buffer > 0 and Buffer == string.rep(Letter, #Buffer)
		Buffer ..= Letter
		const Query = if Cycling then Letter else Buffer

		const Items = GetItems()
		const Count = #Items
		if Count == 0 then
			return
		end
		const Held = Active:Peek()
		const Current = (if Held then table.find(Items, Held) else nil) or 0
		const From = if Cycling or Current == 0 then Current + 1 else Current
		for Step = 0, Count - 1 do
			const Index = (From - 1 + Step) % Count + 1
			const Text = string.lower(TypeaheadFn(Items[Index]))
			if string.sub(Text, 1, #Query) == Query then
				SetSelected(Items[Index])
				return
			end
		end
	end

	const Cleanups: { () -> () } = {}
	const Follow = Options.FollowSelection == true
	const Focused = Interfacer.Signal(not Follow)
	local Gate: WithinHandle? = nil
	local OwnGate: WithinHandle? = nil
	const WithinOpt = Options.Within
	if type(WithinOpt) == "table" then
		Gate = WithinOpt
	elseif WithinOpt == true and Container ~= nil and IS_ROBLOX then
		OwnGate = FocusWithin(Container)
		Gate = OwnGate
	end
	const GridLocal = Options.Columns ~= nil
	const Vertical = Orientation ~= "horizontal" or GridLocal
	const Horizontal = Orientation ~= "vertical" or GridLocal

	const function OnKey(InputLocal: InputObject, Processed: boolean, Source: PluginGui?)
		if Destroyed then
			return
		end
		if IS_ROBLOX and Source == nil and game:GetService("GuiService").MenuIsOpen then
			return
		end
		if Container ~= nil then
			if IS_ROBLOX and typeof(Container) == "Instance" and not Container:IsDescendantOf(game) then
				return
			end
			if PluginGuiOf(Container) ~= Source then
				return
			end
		end
		if (Gate ~= nil and not Gate.Active()) or not Enabled:Peek() then
			return
		end
		const Kind = InputLocal.UserInputType
		const IsGamepad = Kind ~= nil and string.sub(Kind.Name, 1, 7) == "Gamepad"
		if Kind ~= Enum.UserInputType.Keyboard and not IsGamepad then
			return
		end
		const FocusedBox = Input.FocusedTextBoxNow()
		const InTextBox = FocusedBox ~= nil
		if not InTextBox and Input.IsTyping() then
			return
		end
		if InTextBox and Options.WithTextBox ~= true then
			return
		end
		-- Roblox passes `processed = true` for all key events while a `TextBox` is focused, and for gamepad D-pad
		-- whenever `GuiService.SelectedObject ~= nil` (unless `MenuIsOpen`).
		local AllowGamepadProcessed = false
		if Processed and IsGamepad and not Follow then
			if IS_ROBLOX then
				const GuiServiceLocal = game:GetService("GuiService")
				AllowGamepadProcessed = not GuiServiceLocal.MenuIsOpen and GuiServiceLocal.SelectedObject ~= nil
			else
				AllowGamepadProcessed = true
			end
		end
		if Processed and not (InTextBox and Options.WithTextBox == true) and not AllowGamepadProcessed then
			return
		end
		if OnKeyHook and OnKeyHook(InputLocal) == true then
			return
		end
		const Key = InputLocal.KeyCode
		if IsGamepad then
			if Follow then
				return
			end
			if Vertical and (Key == Enum.KeyCode.DPadUp or Key == Enum.KeyCode.DPadDown) then
				const Direction = if Key == Enum.KeyCode.DPadUp then -1 else 1
				if GridLocal then
					MoveRow(Direction)
				else
					Move(Direction)
				end
			elseif Horizontal and Key == Enum.KeyCode.DPadLeft then
				Move(-1)
			elseif Horizontal and Key == Enum.KeyCode.DPadRight then
				Move(1)
			end
			return
		end
		local Delta: number? = nil
		if Vertical and (Key == Enum.KeyCode.Up or Key == Enum.KeyCode.Down) then
			const Direction = if Key == Enum.KeyCode.Up then -1 else 1
			if GridLocal then
				MoveRow(Direction)
			else
				Move(Direction)
			end
			return
		elseif Horizontal and Key == Enum.KeyCode.Left then
			Delta = -1
		elseif Horizontal and Key == Enum.KeyCode.Right then
			Delta = 1
		end
		if Delta then
			Move(Delta)
		elseif Key == Enum.KeyCode.Home or Key == Enum.KeyCode.End then
			if Key == Enum.KeyCode.Home then
				First()
			else
				Last()
			end
		elseif InTextBox then
			return
		elseif Key == Enum.KeyCode.Space or Key == Enum.KeyCode.Return or Key == Enum.KeyCode.KeypadEnter then
			const Selected = CurrentSelected()
			if Selected == nil or not table.find(GetItems(), Selected) then
				Activate()
			end
		elseif TypeaheadFn and IS_ROBLOX then
			const Text = game:GetService("UserInputService"):GetStringForKeyCode(Key)
			if #Text == 1 and string.match(Text, "^%w$") then
				TypeCharacter(Text)
			end
		end
	end

	const SelectionSig = GetSelectionChangedSignal(Container)

	const function OnSelection(Selected: GuiObject?)
		if Destroyed then
			return
		end
		if Selected == nil or (Container ~= nil and not IsInsideContainer(Selected, Container)) then
			if Follow then
				Focused:Set(false)
			end
			return
		end
		const Ours = table.find(GetItems(), Selected) ~= nil
		if Follow then
			Focused:Set(Ours)
		end
		if Ours then
			SetActive(Selected)
		end
	end

	local RovingSelectedStop: (() -> ())? = nil
	local KeyStop: (() -> ())? = nil
	const function StopSelected()
		if RovingSelectedStop ~= nil then
			const StopLocal = RovingSelectedStop
			RovingSelectedStop = nil
			StopLocal()
		end
	end
	const function StopKeys()
		if KeyStop ~= nil then
			const StopLocal = KeyStop
			KeyStop = nil
			StopLocal()
		end
	end

	const Watch = Interfacer.Effect(function()
		if Enabled:Get() then
			if RovingSelectedStop == nil then
				RovingSelectedStop = Interfacer.WithOwner(nil, function(): () -> ()
					if SelectionSig ~= nil then
						const Connection: any = SelectionSig:Connect(
							function(AmISelected: boolean, PreviousSelection: GuiObject?, NewSelection: GuiObject?)
								if Destroyed then
									return
								end
								if NewSelection == nil then
									if
										Follow
										and (
											PreviousSelection == nil
											or IsInsideContainer(PreviousSelection, Container)
											or Focused:Peek()
										)
									then
										Focused:Set(false)
									end
									return
								end
								if not AmISelected and not IsInsideContainer(NewSelection, Container) then
									if
										Follow
										and (
											PreviousSelection == nil
											or IsInsideContainer(PreviousSelection, Container)
											or Focused:Peek()
										)
									then
										Focused:Set(false)
									end
									return
								end
								OnSelection(NewSelection)
							end
						)
						return function()
							Connection:Disconnect()
						end
					end
					return Input.OnSelectedChanged(OnSelection)
				end)
				if Follow and IS_ROBLOX then
					OnSelection(CurrentSelected())
				end
			end
		else
			StopSelected()
			if Follow then
				Focused:Set(false)
			end
		end
		if Enabled:Get() and Focused:Get() and (Gate == nil or Gate.Focused:Get()) then
			if KeyStop == nil then
				KeyStop = Interfacer.WithOwner(nil, function(): () -> ()
					return Input.OnInputBegan(OnKey)
				end)
			end
		else
			StopKeys()
		end
	end)
	table.insert(Cleanups, function()
		Watch:Destroy()
		StopKeys()
		StopSelected()
	end)

	if Container ~= nil then
		table.insert(Cleanups, PluginHost.WatchAncestry(Container))
	end

	if Follow and IS_ROBLOX and game:GetService("RunService"):IsClient() then
		const GuiService = game:GetService("GuiService")
		const Push = Interfacer.Effect(function()
			const Item = Active:Get()
			if Item ~= nil and Focused:Get() and CanSelect(Item) and GuiService.SelectedObject ~= Item then
				SetSelectedObject(GuiService, Item)
			end
		end)
		table.insert(Cleanups, function()
			Push:Destroy()
		end)
	end

	const KeysOn = Interfacer.Computed(function(): boolean
		return Enabled:Get() and (Gate == nil or Gate.Focused:Get())
	end)

	const function DestroyLocal(_self: any?)
		if Destroyed then
			return
		end
		Destroyed = true
		ActiveDestroys[DestroyLocal] = nil
		for _, Cleanup in Cleanups do
			Cleanup()
		end
		if OwnGate ~= nil then
			OwnGate:Destroy()
		end
		KeysOn:Destroy()
		Enabled:Destroy()
		Focused:Destroy()
		Active:Destroy()
	end
	if Testing.IsTracking() then
		ActiveDestroys[DestroyLocal] = true
	end
	if Container ~= nil then
		table.insert(Cleanups, Handles.OnDestroying(Container, DestroyLocal))
	end
	if Interfacer.GetOwner() ~= nil then
		Interfacer.Cleanup(DestroyLocal)
	end

	return table.freeze({
		Active = Active :: Interfacer.Node<GuiObject?>,
		SetActive = SetActive,
		Move = Move,
		First = First,
		Last = Last,
		Activate = Activate,
		Type = TypeCharacter,
		Focused = if Follow then Focused :: Interfacer.Node<boolean> elseif Gate ~= nil then KeysOn else Enabled,
		Destroy = DestroyLocal,
	})
end

-- Testing & Exports -----------------------------------------------------------

const function Pressed(XLocal: number, YLocal: number)
	BroadcastWithin(function(Member: WithinMember)
		Member.Press(XLocal, YLocal, nil, nil)
	end)
end

const function Reset()
	for DestroyLocal in table.clone(ActiveDestroys) do
		DestroyLocal()
	end
	table.clear(ActiveDestroys)
	table.clear(WithinMembers)
	MemberSnapshot = nil
	WithinCount = 0
	SelectionFallbackCount = 0
	UnlistenSelectionFallback()
	UnlistenWithin()
	if BlankFrame ~= nil then
		BlankFrame:Destroy()
		BlankFrame = nil
	end
end

Testing.Register("Focus", {
	Reset = Reset,
	Pressed = Pressed,
	Tracked = function(): number
		local N = 0
		for _ in ActiveDestroys do
			N += 1
		end
		return N
	end,
})

return table.freeze({
	--[[
	Creates a focus scope managing `SelectionGroup`, navigation trapping, and gamepad `GuiService.SelectedObject`
	save/restore for `container`.
	]]
	Scope = FocusScope,
	--[[
	Creates a region focus handle tracking keyboard and gamepad focus inside `root`.
	]]
	Within = FocusWithin,
	--[[
	Creates a roving focus controller bound to optional `container` and `options`. Cleans up automatically on
	`container.Destroying` or active Interfacer scope teardown.
	]]
	Roving = RovingFocus,
	--[[
	Returns a shared transparent `Frame` suitable for `GuiObject.SelectionImageObject` when drawing custom focus rings.
	]]
	BlankSelectionImage = BlankSelectionImage,
})
