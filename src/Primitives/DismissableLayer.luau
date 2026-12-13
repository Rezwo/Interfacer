--!strict
--!optimize 2
--[[
Dismisses a floating element on a press outside it, on Escape, or on gamepad B. Layers stack per surface
(`PluginGui` vs main screen): only the topmost layer in that stack responds, so a menu inside a dialog closes before
the dialog does.

```luau
local layer = DismissableLayer.New(menu, {
	OnDismiss = close,
	Inside = { anchorButton }, -- presses here don't dismiss (the button toggles the menu itself)
})
DismissableLayer.New(drawer, { OnDismiss = close, PassThrough = false, Focus = true })
```
]]

const Interfacer = require("../Core")
const Focus = require("./Focus")
const Input = require("./Input")
const Interact = require("./Interact")
const LayerHost = require("./LayerHost")
const PluginHost = require("./PluginHost")
const Testing = require("./Testing")
const Visible = require("./Visible")

const Enum = Interfacer.Compat.Enum
const UDim2 = Interfacer.Compat.UDim2
const Vector2 = Interfacer.Compat.Vector2

--[[
Trigger reason passed to `options.OnDismiss` (`"outside"` or `"escape"`).
]]
export type Reason = "outside" | "escape"

--[[
Extended `Focus.ScopeOptions` accepted by `DismissableLayer.New` when managing gamepad selection.
]]
export type Focus = Focus.ScopeOptions & {
	-- Selection enters only while `ready` is `true`, and re-enters if selection drifted out during a gap.
	Ready: Interfacer.Reactive<boolean>?,
}

--[[
Configuration options accepted by `DismissableLayer.New`.
]]
export type Options = {
	OnDismiss: (reason: Reason) -> (),
	OutsidePress: boolean?,
	Escape: (boolean | "gamepad")?,
	Inside: { GuiObject }?,
	PassThrough: boolean?,
	Focus: (boolean | Focus)?,
}

--[[
Layer handle returned by `DismissableLayer.New`.
]]
export type Layer = {
	--[[
	Reactive boolean node that is `true` while this layer is topmost in its surface stack.
	]]
	read Active: Interfacer.Node<boolean>,
	--[[
	Triggers `options.OnDismiss("escape")` if the layer has not been destroyed.
	]]
	read Dismiss: () -> (),
	--[[
	Removes the layer from its stack and disconnects its input, focus, and catcher listeners.
	]]
	read Destroy: (self: unknown) -> (),
}

const IS_ROBLOX = game ~= nil
const ACTION = "InterfacerPrimitives.dismiss." .. string.sub(tostring({}), 8)
const MAIN_STACK: any = table.freeze({})
const SINK_ALL: any = if Enum ~= nil and Enum.InputSink ~= nil then Enum.InputSink.All else nil

const function WriteInputSink(Gui: any, SinkLocal: any)
	Gui.InputSink = SinkLocal
end

const function WriteZIndex(Gui: any, ValueLocal: number)
	Gui.ZIndex = ValueLocal
end

const PRESS_TYPES: { [any]: boolean } = if Enum ~= nil and Enum.UserInputType ~= nil
	then {
		[Enum.UserInputType.MouseButton1] = true,
		[Enum.UserInputType.MouseButton2] = true,
		[Enum.UserInputType.MouseButton3] = true,
		[Enum.UserInputType.Touch] = true,
	}
	else {}

const DismissableLayer = {}

--- @ignore
type Entry = {
	Element: GuiObject,
	Options: Options,
	OnDismiss: (reason: Reason) -> (),
	Active: Interfacer.State<boolean>,
	StackKey: any,
	Destroy: () -> (),
}

const Stacks: { [any]: { Entry } } = {}
local TotalEntries = 0
local InputStop: (() -> ())? = nil
local FocusLostStop: (() -> ())? = nil
local CasBound = false
local LastDismissInput: InputObject? = nil

const PluginGuiOf = PluginHost.Of

const function StackKeyOf(Element: GuiObject): any
	return PluginGuiOf(Element) or MAIN_STACK
end

const function Top(List: { Entry }?): Entry?
	return if List ~= nil then List[#List] else nil
end

const function RefreshActive(List: { Entry }?)
	if List == nil then
		return
	end
	const Topmost = List[#List]
	for _, EntryLocal in List do
		EntryLocal.Active:Set(EntryLocal == Topmost)
	end
end

const EMPTY_INSIDE: { GuiObject } = table.freeze({} :: { GuiObject })

const function IsInside(EntryLocal: Entry, XLocal: number, YLocal: number): boolean
	const Point = Vector2.new(XLocal, YLocal)
	if Visible.InClip(EntryLocal.Element, Point) then
		return true
	end
	for _, Object in EntryLocal.Options.Inside or EMPTY_INSIDE do
		if Interact.IsViewport2D(Object) and Visible.InClip(Object, Point) then
			return true
		end
	end
	return false
end

const function HandleContextAction(
	_name: string?,
	StateLocal: Enum.UserInputState,
	InputLocal: InputObject?
): Enum.ContextActionResult
	if StateLocal ~= Enum.UserInputState.Begin then
		return Enum.ContextActionResult.Pass
	end
	const EntryLocal = Top(Stacks[MAIN_STACK])
	const EscapeLocal = if EntryLocal then EntryLocal.Options.Escape else nil
	if
		not EntryLocal
		or EscapeLocal == false
		or not Visible.Now(EntryLocal.Element)
		or (EscapeLocal == "gamepad" and InputLocal ~= nil and InputLocal.KeyCode ~= Enum.KeyCode.ButtonB)
	then
		return Enum.ContextActionResult.Pass
	end
	if InputLocal ~= nil and InputLocal == LastDismissInput then
		return Enum.ContextActionResult.Sink
	end
	LastDismissInput = InputLocal
	EntryLocal.OnDismiss("escape")
	return Enum.ContextActionResult.Sink
end

const function SyncGlobalListeners()
	if TotalEntries > 0 then
		if InputStop == nil then
			InputStop = Interfacer.WithOwner(nil, function(): () -> ()
				return Input.OnInputBegan(function(InputLocal: InputObject, _processed: boolean, Source: PluginGui?)
					const Key = Source or MAIN_STACK
					const EntryLocal = Top(Stacks[Key])
					if EntryLocal == nil then
						return
					end
					if PRESS_TYPES[InputLocal.UserInputType] then
						if
							EntryLocal.Options.OutsidePress == false
							or not Visible.Now(EntryLocal.Element)
							or not Interact.IsViewport2D(EntryLocal.Element)
						then
							return
						end
						const PositionLocal = InputLocal.Position
						if not IsInside(EntryLocal, PositionLocal.X, PositionLocal.Y) then
							EntryLocal.OnDismiss("outside")
						end
					else
						const EscapeLocal = EntryLocal.Options.Escape
						if
							EscapeLocal ~= false
							and Visible.Now(EntryLocal.Element)
							and InputLocal ~= LastDismissInput
						then
							const KeyCodeLocal = InputLocal.KeyCode
							const Kind = InputLocal.UserInputType
							const IsEsc = Kind == Enum.UserInputType.Keyboard and KeyCodeLocal == Enum.KeyCode.Escape
							const IsGamepad = Kind ~= nil
								and type(Kind.Name) == "string"
								and string.sub(Kind.Name, 1, 7) == "Gamepad"
							const IsButtonB = IsGamepad and KeyCodeLocal == Enum.KeyCode.ButtonB
							if (IsEsc and EscapeLocal ~= "gamepad") or IsButtonB then
								LastDismissInput = InputLocal
								EntryLocal.OnDismiss("escape")
							end
						end
					end
				end)
			end)
		end
		if FocusLostStop == nil then
			FocusLostStop = Interfacer.WithOwner(nil, function(): () -> ()
				return Input.OnWindowFocusReleased(function(Source: PluginGui?)
					if Source == nil then
						return
					end
					const EntryLocal = Top(Stacks[Source])
					if EntryLocal ~= nil and EntryLocal.Options.OutsidePress ~= false then
						EntryLocal.OnDismiss("outside")
					end
				end)
			end)
		end
	else
		LastDismissInput = nil
		if InputStop ~= nil then
			const Stop = InputStop
			InputStop = nil
			Stop()
		end
		if FocusLostStop ~= nil then
			const Stop = FocusLostStop
			FocusLostStop = nil
			Stop()
		end
	end

	const MainList = Stacks[MAIN_STACK]
	const NeedsCas = MainList ~= nil and #MainList > 0 and IS_ROBLOX and game:GetService("RunService"):IsClient()
	if NeedsCas and not CasBound then
		CasBound = true
		game:GetService("ContextActionService"):BindActionAtPriority(
			ACTION,
			HandleContextAction,
			false,
			Enum.ContextActionPriority.High.Value,
			Enum.KeyCode.Escape,
			Enum.KeyCode.ButtonB
		)
	elseif not NeedsCas and CasBound then
		CasBound = false
		if IS_ROBLOX then
			game:GetService("ContextActionService"):UnbindAction(ACTION)
		end
	end
end

const function PushEntry(Key: any, EntryLocal: Entry)
	local List = Stacks[Key]
	if List == nil then
		List = {}
		Stacks[Key] = List
	end
	EntryLocal.StackKey = Key
	table.insert(List, EntryLocal)
	TotalEntries += 1
	RefreshActive(List)
	SyncGlobalListeners()
end

const function RemoveEntry(EntryLocal: Entry)
	const Key = EntryLocal.StackKey
	const List = Stacks[Key]
	if List == nil then
		return
	end
	const Index = table.find(List, EntryLocal)
	if Index == nil then
		return
	end
	table.remove(List, Index)
	TotalEntries -= 1
	if #List == 0 then
		Stacks[Key] = nil
	else
		RefreshActive(List)
	end
	SyncGlobalListeners()
end

const function MoveEntry(EntryLocal: Entry, NextKey: any)
	const PrevKey = EntryLocal.StackKey
	if PrevKey == NextKey then
		return
	end
	const PrevList = Stacks[PrevKey]
	if PrevList ~= nil then
		const Index = table.find(PrevList, EntryLocal)
		if Index ~= nil then
			table.remove(PrevList, Index)
			if #PrevList == 0 then
				Stacks[PrevKey] = nil
			else
				RefreshActive(PrevList)
			end
		end
	end
	local NextList = Stacks[NextKey]
	if NextList == nil then
		NextList = {}
		Stacks[NextKey] = NextList
	end
	EntryLocal.StackKey = NextKey
	table.insert(NextList, EntryLocal)
	RefreshActive(NextList)
	SyncGlobalListeners()
end

const function FindCatchTarget(Element: GuiObject): (GuiObject?, Instance?)
	if not IS_ROBLOX or typeof(Element) ~= "Instance" then
		return nil, nil
	end
	const Host = LayerHost.HostOf(Element)
	local Branch: Instance = Element
	while Branch.Parent ~= nil and Branch.Parent ~= Host and not Branch.Parent:IsA("LayerCollector") do
		Branch = Branch.Parent
	end
	const LayerLocal = Branch.Parent
	if LayerLocal == nil or not Branch:IsA("GuiObject") then
		return nil, nil
	end
	return Branch, LayerLocal
end

const function MaxSiblingZIndex(LayerLocal: Instance, Branch: GuiObject): number
	local MaxZ = 0
	for _, Child in LayerLocal:GetChildren() do
		if Child == Branch then
			continue
		end
		if Child:IsA("GuiObject") then
			if Child.ZIndex > MaxZ then
				MaxZ = Child.ZIndex
			end
		elseif Child:IsA("Folder") and Child.Name == "InterfacerPrimitives.DismissCatcherHost" then
			for _, Nested in Child:GetChildren() do
				if Nested:IsA("GuiObject") and Nested.ZIndex > MaxZ then
					MaxZ = Nested.ZIndex
				end
			end
		end
	end
	return MaxZ
end

const function Catch(Branch: GuiObject, LayerLocal: Instance): (Frame, Interfacer.Scope)
	const HasLayout = LayerLocal:FindFirstChildWhichIsA("UILayout") ~= nil
	const OrigZ = Branch.ZIndex
	const MinCatcherZ = math.max(2, MaxSiblingZIndex(LayerLocal, Branch) + 1)
	local BumpedZ: number? = nil
	if OrigZ <= MinCatcherZ then
		const CandidateZ = MinCatcherZ + 1
		const OkBump = pcall(WriteZIndex, Branch, CandidateZ)
		if OkBump then
			BumpedZ = CandidateZ
		end
	end
	const ScopeLocal, FrameLocal = Interfacer.WithOwner(nil, function()
		return Interfacer.Scope(function(): Frame
			if BumpedZ ~= nil then
				const TargetZ = BumpedZ
				Interfacer.Cleanup(function()
					if Branch.Parent ~= nil and Branch.ZIndex == TargetZ then
						pcall(WriteZIndex, Branch, OrigZ)
					end
				end)
			end
			const HostParent: Instance = if HasLayout
				then Interfacer.New("Folder")({
					Name = "InterfacerPrimitives.DismissCatcherHost",
					Parent = LayerLocal,
				})
				else LayerLocal
			const ZIndexLocal = Interfacer.Property(Branch, "ZIndex")
			const CatcherFrame = Interfacer.New("Frame")({
				Name = "DismissCatcher",
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				Active = true,
				Selectable = false,
				ZIndex = function(): number
					return ZIndexLocal:Get() - 1
				end,
			}) :: Frame
			if SINK_ALL ~= nil then
				pcall(WriteInputSink, CatcherFrame, SINK_ALL)
			end
			CatcherFrame.Parent = HostParent
			return CatcherFrame
		end)
	end)
	return FrameLocal, ScopeLocal
end

-- The focus scope `focus` asks for, moving selection in once the element shows (and is `ready`); returns what ends it.
const function Hold(Element: GuiObject, FocusLocal: boolean | Focus): () -> ()
	const Given: Focus = if type(FocusLocal) == "table" then FocusLocal else {}
	const ScopeLocal = Focus.Scope(Element, {
		Initial = Given.Initial,
		AutoFocus = false,
		Restore = Given.Restore,
		Trap = Given.Trap,
		Contains = Given.Contains,
	})
	if Given.AutoFocus == false then
		return function()
			ScopeLocal:Destroy()
		end
	end
	const Ready = Given.Ready
	const ForceAuto = Given.AutoFocus == true
	const OkWatch, Watch = pcall(Interfacer.WithOwner, nil, function(): Interfacer.Scope
		return Interfacer.Scope(function()
			const Shown = Visible.New(Element)
			local Moved = false
			local OpenLocal = false
			Interfacer.Effect(function()
				const InputAllowed = ForceAuto or Interfacer.Responsive.Input:Get() == "gamepad"
				const ReadyNow = Ready == nil or Interfacer.Read(Ready) == true
				const Now = InputAllowed and Shown:Get() and ReadyNow
				const Rose = Now and not OpenLocal
				OpenLocal = Now
				if not Rose or (Moved and Ready == nil) then
					return
				end
				if Moved and IS_ROBLOX then
					const Selected = game:GetService("GuiService").SelectedObject
					if
						Selected ~= nil
						and (
							Selected == Element
							or Selected:IsDescendantOf(Element)
							or (Given.Contains ~= nil and Given.Contains(Selected))
						)
					then
						return
					end
				end
				Moved = true
				Interfacer.Untrack(ScopeLocal.Focus)
			end)
		end)
	end)
	if not OkWatch then
		ScopeLocal:Destroy()
		error(Watch, 0)
	end
	return function()
		Watch:Destroy()
		ScopeLocal:Destroy()
	end
end

--[[
Registers `element` onto its surface dismiss stack, managing outside-press, Escape/ButtonB dismissal, optional
pointer-blocking catchers, and optional `Focus.Scope`.
]]
function DismissableLayer.New(Element: GuiObject, OptionsLocal: Options): Layer
	const OnDismiss = Interfacer.BindContext(OptionsLocal.OnDismiss)
	local Destroyed = false
	local Catcher: Frame? = nil
	local CatcherScope: Interfacer.Scope? = nil
	local CatcherBranch: GuiObject? = nil
	local CatcherLayer: Instance? = nil
	local CatcherHasLayout = false
	local BoundPluginGui: PluginGui? = nil
	local PluginWatch: (() -> ())? = nil
	local AncestryConn: RBXScriptConnection? = nil
	local DestroyingConn: any = nil

	const function ClearCatcher()
		if CatcherScope ~= nil then
			CatcherScope:Destroy()
			CatcherScope = nil
		end
		Catcher = nil
		CatcherBranch = nil
		CatcherLayer = nil
		CatcherHasLayout = false
	end

	const EntryLocal: Entry = {
		Element = Element,
		Options = OptionsLocal,
		OnDismiss = OnDismiss,
		Active = Interfacer.Signal(false),
		StackKey = StackKeyOf(Element),
		Destroy = function() end,
	}

	const function SyncAncestry()
		if Destroyed then
			return
		end
		const PluginGuiLocal = PluginGuiOf(Element)
		if PluginGuiLocal ~= BoundPluginGui then
			if PluginWatch ~= nil then
				PluginWatch()
				PluginWatch = nil
			end
			BoundPluginGui = PluginGuiLocal
			if PluginGuiLocal ~= nil then
				PluginWatch = Interfacer.WithOwner(nil, function(): () -> ()
					return Input.WatchPluginGui(PluginGuiLocal)
				end)
			end
			MoveEntry(EntryLocal, PluginGuiLocal or MAIN_STACK)
		end
		if OptionsLocal.PassThrough ~= false or not IS_ROBLOX or typeof(Element) ~= "Instance" then
			ClearCatcher()
			return
		end
		const Branch, LayerLocal = FindCatchTarget(Element)
		if Branch == nil or LayerLocal == nil then
			ClearCatcher()
			return
		end
		const HasLayout = LayerLocal:FindFirstChildWhichIsA("UILayout") ~= nil
		if
			Catcher ~= nil
			and Catcher.Parent ~= nil
			and CatcherBranch == Branch
			and CatcherLayer == LayerLocal
			and CatcherHasLayout == HasLayout
		then
			return
		end
		ClearCatcher()
		const MadeFrame, MadeScope = Catch(Branch, LayerLocal)
		Catcher = MadeFrame
		CatcherScope = MadeScope
		CatcherBranch = Branch
		CatcherLayer = LayerLocal
		CatcherHasLayout = HasLayout
	end

	local FocusRelease: (() -> ())? = nil
	const function DestroyLocal(_self: any?)
		if Destroyed then
			return
		end
		Destroyed = true
		const DConn = DestroyingConn
		if DConn ~= nil then
			DestroyingConn = nil
			DConn:Disconnect()
		end
		const AConn = AncestryConn
		if AConn ~= nil then
			AncestryConn = nil
			AConn:Disconnect()
		end
		if PluginWatch ~= nil then
			PluginWatch()
			PluginWatch = nil
		end
		BoundPluginGui = nil
		ClearCatcher()
		if FocusRelease ~= nil then
			FocusRelease()
			FocusRelease = nil
		end
		RemoveEntry(EntryLocal)
		EntryLocal.Active:Destroy()
	end
	EntryLocal.Destroy = DestroyLocal

	PushEntry(EntryLocal.StackKey, EntryLocal)
	const OkInit, ErrInit = pcall(function()
		SyncAncestry()
		const AncestrySig = (Element :: any).AncestryChanged
		if AncestrySig ~= nil then
			AncestryConn = AncestrySig:Connect(SyncAncestry) :: RBXScriptConnection
		end
		if OptionsLocal.Focus then
			FocusRelease = Hold(Element, OptionsLocal.Focus)
		end
	end)
	if not OkInit then
		DestroyLocal()
		error(ErrInit, 0)
	end

	const DestroySig = (Element :: any).Destroying
	if DestroySig ~= nil then
		const OnceFn = DestroySig.Once
		DestroyingConn = if type(OnceFn) == "function"
			then (OnceFn :: (any, () -> ()) -> any)(DestroySig, DestroyLocal)
			else DestroySig:Connect(DestroyLocal)
	end
	if Interfacer.GetOwner() ~= nil then
		Interfacer.Cleanup(DestroyLocal)
	end

	return table.freeze({
		Active = EntryLocal.Active,
		Dismiss = function()
			if not Destroyed then
				OnDismiss("escape")
			end
		end,
		Destroy = DestroyLocal,
	})
end

--[[
Returns the number of active layers on the stack for `pluginGui` (or the main screen when `nil`).
]]
function DismissableLayer.Depth(PluginGuiLocal: PluginGui?): number
	const List = Stacks[PluginGuiLocal or MAIN_STACK]
	return if List ~= nil then #List else 0
end

--[[
Dismisses the topmost layer on the stack for `pluginGui` (or the main screen when `nil`) and returns `true` if one
was present.
]]
function DismissableLayer.DismissTop(PluginGuiLocal: PluginGui?): boolean
	const List = Stacks[PluginGuiLocal or MAIN_STACK]
	const Topmost = Top(List)
	if Topmost ~= nil then
		Topmost.OnDismiss("escape")
		return true
	end
	return false
end

const function Reset()
	const Live: { Entry } = {}
	for _, List in Stacks do
		for _, EntryLocal in List do
			table.insert(Live, EntryLocal)
		end
	end
	for _, EntryLocal in Live do
		EntryLocal.Destroy()
	end
	table.clear(Stacks)
	TotalEntries = 0
	LastDismissInput = nil
	SyncGlobalListeners()
end

Testing.Register("DismissableLayer", {
	Reset = Reset,
	TriggerAction = HandleContextAction,
	Catch = Catch,
})

return table.freeze(DismissableLayer)
