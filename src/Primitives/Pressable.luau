--!strict
--!optimize 2
--[[
Press behavior for a `GuiButton`: activation by mouse, touch, gamepad A, and Enter/Space on a selected button, ambient
feedback via `Pressable.Provide`, disabled state gating, and optional long-press and hold-to-repeat support. Exposes
`hover`, `press`, gamepad `selected`, and `disabled` nodes.

```luau
local pressable = Pressable.New(button, { disabled = props.Disabled, onPress = save })
```
]]

const Interfacer = require("../Core")
const Geometry = require("./Geometry")
const Handles = require("./Handles")
const Input = require("./Input")
const Interact = require("./Interact")
const LayerHost = require("./LayerHost")
const PluginHost = require("./PluginHost")
const Testing = require("./Testing")

const Enum = Interfacer.Compat.Enum
const UDim2 = Interfacer.Compat.UDim2
const Vector2 = Interfacer.Compat.Vector2

--[[
Feedback event emitted to `Config.OnFeedback` or `Options.OnFeedback` when a button is hovered or pressed.
]]
export type FeedbackEvent = {
	Kind: "press" | "hover",
	Sound: boolean,
	Haptics: boolean,
	Token: string?,
}

--[[
Ambient configuration provided through `Pressable.Provide` to descendant `Pressable` and `Adjust` controls.
]]
export type Config = {
	HitTarget: Interfacer.Reactive<number>?,
	OnFeedback: ((event: FeedbackEvent) -> ())?,
}

--[[
Configuration passed to `Pressable.New`.
]]
export type Options = {
	Disabled: Interfacer.Reactive<boolean>?,
	OnPress: ((button: GuiButton) -> ())?,
	--[[
	Called on touch long press; ignored when `holdRepeat` is set.
	]]
	OnLongPress: ((button: GuiButton) -> ())?,
	--[[
	Repeats `onPress` while held; takes precedence over `onLongPress` when both are provided.
	]]
	HoldRepeat: { Delay: number?, Interval: number? }?,
	Sound: boolean?,
	SoundToken: Interfacer.Reactive<string>?,
	Haptics: boolean?,
	HoverSound: boolean?,
	OnFeedback: ((event: FeedbackEvent) -> ())?,
	HitTarget: Interfacer.Reactive<number>?,
	Within: boolean?,
	As: Instance?,
	HitArea: (GuiButton | Interfacer.Node<TextButton?> | Interfacer.Node<GuiButton?> | false)?,
	--[[
	When `true`, mirrors `not disabled` onto `button.Interactable` (default `false` so disabled hover tooltips stay
	intact unless opted in).
	]]
	SyncInteractable: boolean?,
}

--[[
Configuration passed to `Pressable.Secondary`.
]]
export type SecondaryOptions = {
	--[[
	Callback invoked with the screen position of the right-click, touch long-press, or target center on gamepad
	`ButtonX`.
	]]
	OnSecondary: (position: Vector2) -> (),
	--[[
	Whether touch long-press fires the secondary action (`true` by default).
	]]
	LongPress: boolean?,
	--[[
	Reactive disabled gate suppressing secondary triggers while `true`.
	]]
	Disabled: Interfacer.Reactive<boolean>?,
}

--[[
Sizing preset passed to `Pressable.Target` and `Pressable.HitArea`: `"auto"`, `"compact"` (capped at 32px), or `false`
to disable expansion.
]]
export type HitTargetMode = "auto" | "compact" | boolean

--[[
Interactive button handle returned by `Pressable.New` and `Pressable.Of`.
]]
export type Pressable = {
	--[[
	Read-only boolean node that is `true` while a pointer hovers the button or its hit area.
	]]
	read Hover: Interfacer.Node<boolean>,
	--[[
	Read-only boolean node that is `true` while the button or its hit area is held down.
	]]
	read Press: Interfacer.Node<boolean>,
	--[[
	Read-only boolean node tracking whether the button is currently `GuiService.SelectedObject`.
	]]
	read Selected: Interfacer.Node<boolean>,
	--[[
	Read-only boolean node reflecting `Options.Disabled`.
	]]
	read Disabled: Interfacer.Node<boolean>,
	--[[
	Programmatically triggers activation and press feedback when not disabled.
	]]
	read Activate: () -> (),
	--[[
	Marks the active press as already handled so its release will not trigger `Activated`.
	]]
	read Consume: () -> (),
	--[[
	Subscribes `handler` to run on activation and returns an unsubscribe function.
	]]
	read Activated: (handler: () -> ()) -> () -> (),
	--[[
	Subscribes `handler` to `SecondaryActivated` across the button and any mounted `hitArea`, returning an unsubscribe
	function.
	]]
	read SecondaryActivated: (handler: (InputObject) -> ()) -> () -> (),
	--[[
	Tears down all reactive nodes, event connections, and handle registry entries.
	]]
	read Destroy: (self: unknown) -> (),
}

const DEFAULT_TOUCH_TARGET = 48
const WITHIN: { Within: boolean? } = { Within = true }
const REPEAT_DELAY = 0.4
const REPEAT_INTERVAL = 0.05
const IS_ROBLOX = game ~= nil
const SINK_ACTIVATE: any = if Enum ~= nil and Enum.InputSink ~= nil then Enum.InputSink.Activate else nil

const function WriteInputSink(Gui: any, Sink: any)
	Gui.InputSink = Sink
end

const function WriteInteractable(Gui: any, Value: boolean)
	Gui.Interactable = Value
end

const function SetInputSinkActivate(Gui: GuiButton)
	if IS_ROBLOX and SINK_ACTIVATE ~= nil then
		pcall(WriteInputSink, Gui, SINK_ACTIVATE)
	end
end

const function IsPressBeginInput(InputLocal: any): boolean
	if InputLocal == nil or Enum == nil then
		return false
	end
	const Kind = InputLocal.UserInputType
	if Kind == Enum.UserInputType.MouseButton1 or Kind == Enum.UserInputType.Touch then
		return true
	end
	const Key = InputLocal.KeyCode
	return Key == Enum.KeyCode.ButtonA or Key == Enum.KeyCode.Return or Key == Enum.KeyCode.KeypadEnter
end

const Registry: { [Instance]: Pressable } = {}
const Releases: { [Pressable]: () -> () } = setmetatable({}, { __mode = "k" }) :: any
const StateWriters: { [Pressable]: { Hover: any, Press: any, Selected: any } } = setmetatable({}, { __mode = "k" }) :: any
const LiveDestroys: { [() -> ()]: true } = {}
const NOOP = function() end
const EMPTY_OPTS: Options = (table.freeze({}) :: any) :: Options

const function MakeFalseSignal(): Interfacer.Node<boolean>
	return Interfacer.Signal(false)
end

const function MakeTrueSignal(): Interfacer.Node<boolean>
	return Interfacer.Signal(true)
end

const ConfigContext: Interfacer.Context<Config?> = Interfacer.Context(nil :: Config?)

const Pressable = {}

const function HasDestroying(InstanceLocal: any): boolean
	return InstanceLocal ~= nil and InstanceLocal.Destroying ~= nil
end

const function DefaultHitTarget(): number
	return if Interfacer.Responsive.Input:Get() == "touch" then DEFAULT_TOUCH_TARGET else 0
end

const function DesiredHitTarget(
	Mode: Interfacer.Reactive<HitTargetMode>?,
	Configured: Interfacer.Reactive<number>?
): number
	const Kind = Interfacer.Read(Mode)
	if Kind == false then
		return 0
	end
	const Raw = if Configured ~= nil then Interfacer.Read(Configured) else DefaultHitTarget()
	const Resolved = Raw or 0
	return if Kind == "compact" then math.min(Resolved, 32) else Resolved
end

--[[
Provides ambient `hitTarget` and `onFeedback` configuration to all `Pressable` and `Adjust` controls constructed inside
`fn()`, merging with any enclosing `Pressable.Provide` config.
]]
function Pressable.Provide<R>(ConfigLocal: Config, Fn: () -> R): R
	const Parent = ConfigContext:Get()
	if Parent == nil then
		return ConfigContext:Provide(ConfigLocal, Fn)
	end
	const Merged: Config = {
		HitTarget = if ConfigLocal.HitTarget ~= nil then ConfigLocal.HitTarget else Parent.HitTarget,
		OnFeedback = if ConfigLocal.OnFeedback ~= nil then ConfigLocal.OnFeedback else Parent.OnFeedback,
	}
	return ConfigContext:Provide(Merged, Fn)
end

--[[
Returns `true` when an ambient `onFeedback` handler is active via `Pressable.Provide`.
]]
function Pressable.Configured(): boolean
	const Cfg = ConfigContext:Get()
	return Cfg ~= nil and Cfg.OnFeedback ~= nil
end

--[[
Dispatches `event` to the enclosing `Pressable.Provide` `onFeedback` handler if one is active.
]]
function Pressable.EmitFeedback(Event: FeedbackEvent)
	const Cfg = ConfigContext:Get()
	if Cfg ~= nil and Cfg.OnFeedback ~= nil then
		Cfg.OnFeedback(Event)
	end
end

--[[
Returns a caller-owned node computing the minimum hit-target side length for `object` in its own unscaled offset pixels,
tracking `UIScale` and ancestry changes.
]]
function Pressable.Target(
	Object: GuiObject,
	Mode: Interfacer.Reactive<HitTargetMode>?,
	HitTarget: Interfacer.Reactive<number>?
): Interfacer.Node<number>
	const Cfg = ConfigContext:Get()
	const Configured = if HitTarget ~= nil then HitTarget elseif Cfg ~= nil then Cfg.HitTarget else nil
	const Absolute = Geometry.Track(Object, "AbsoluteSize")
	const Ancestry = Interfacer.Signal(0)
	local AncestryConn: RBXScriptConnection? = nil
	if game ~= nil and (Object :: any).AncestryChanged ~= nil then
		AncestryConn = Object.AncestryChanged:Connect(function()
			Ancestry:Update(function(Count: number): number
				return Count + 1
			end)
		end)
	end
	const Target = Interfacer.Computed(function(): number
		const Desired = DesiredHitTarget(Mode, Configured)
		if Desired <= 0 then
			return 0
		end
		Absolute:Get()
		LayerHost.Scale:Get()
		Ancestry:Get()
		const Scale = Geometry.ScaleOf(Object)
		return math.ceil(Desired / math.max(Scale, 1e-6))
	end)
	Target:OnDestroy(function()
		if AncestryConn ~= nil then
			AncestryConn:Disconnect()
			AncestryConn = nil
		end
		Absolute:Destroy()
		Ancestry:Destroy()
	end)
	return Target
end

const function PressableLocal(Button: GuiButton, OptionsLocal: Options?, Held: Interfacer.Node<boolean>?): Pressable
	if HasDestroying(Button) then
		const Existing = Registry[Button]
		if Existing ~= nil then
			Existing:Destroy()
		end
	end
	const Opts: Options = OptionsLocal or EMPTY_OPTS
	const AmbientLocal = ConfigContext:Get()
	const Handler: ((FeedbackEvent) -> ())? = Opts.OnFeedback
		or (if AmbientLocal ~= nil then AmbientLocal.OnFeedback else nil)
	const RawHitArea = Opts.HitArea
	const HitAreaNode: Interfacer.Node<GuiButton?>? = if RawHitArea and Interfacer.IsNode(RawHitArea)
		then RawHitArea :: any
		else nil
	const StaticHitArea: GuiButton? = if RawHitArea and HitAreaNode == nil
		then (RawHitArea :: any) :: GuiButton
		else nil
	const HasHitArea = HitAreaNode ~= nil or StaticHitArea ~= nil
	const OnLongPress = Opts.OnLongPress
	const HoldRepeat = Opts.HoldRepeat
	const RawDisabled = Opts.Disabled
	const HasReactiveDisabled = Interfacer.IsReactive(RawDisabled)
	const FeedbackSound = Opts.Sound ~= false
	const FeedbackHaptics = Opts.Haptics ~= false
	const HasFeedback = Handler ~= nil and (FeedbackSound or FeedbackHaptics)

	SetInputSinkActivate(Button)

	local Consumed = false
	local ActivePress = false
	local BeganCount = 0
	local HandledBegan = 0
	local Destroyed = false
	local Built: Pressable? = nil

	local DisabledNode: Interfacer.Node<boolean>? = nil
	local OwnHoverNode: Interfacer.Node<boolean>? = nil
	local BundledPressNode: Interfacer.Node<boolean>? = nil
	local SelectedNode: Interfacer.Node<boolean>? = nil
	local BeganConn: RBXScriptConnection? = nil
	local ActivatedConn: RBXScriptConnection? = nil
	local ExtraScope: Interfacer.Scope? = nil
	local HoldSlot: any = nil
	local ActivationListeners: { [{ Run: () -> () }]: boolean }? = nil
	--- @ignore
	type SecondaryEntry = { Fn: (InputObject) -> (), AreaConn: RBXScriptConnection? }
	local SecondaryEntries: { [SecondaryEntry]: true }? = nil
	local SecondaryStops: { () -> () }? = nil
	local CurrentArea: GuiButton? = nil
	local AreaScope: Interfacer.Scope? = nil
	local HitAreaWatch: Interfacer.Node<nil>? = nil
	local VisibleConn: RBXScriptConnection? = nil
	local UnmountHitAreaFn: (() -> ())? = nil
	local Resetting: Interfacer.Node<nil>? = nil
	local HoldEffect: Interfacer.Node<nil>? = nil
	local HoverSoundEffect: Interfacer.Node<nil>? = nil
	local SyncInteractableEffect: Interfacer.Node<nil>? = nil
	local StopDestroy: (() -> ())? = nil
	local StopAliasDestroy: (() -> ())? = nil
	const Alias = Opts.As

	const function DestroyLocal(_self: any?)
		if Destroyed then
			return
		end
		Destroyed = true
		LiveDestroys[DestroyLocal] = nil
		const StopD = StopDestroy
		if StopD ~= nil then
			StopDestroy = nil
			(StopD :: () -> ())()
		end
		const StopAD = StopAliasDestroy
		if StopAD ~= nil then
			StopAliasDestroy = nil
			(StopAD :: () -> ())()
		end
		if BeganConn ~= nil then
			BeganConn:Disconnect()
			BeganConn = nil
		end
		if ActivatedConn ~= nil then
			ActivatedConn:Disconnect()
			ActivatedConn = nil
		end
		const HaWatch = HitAreaWatch
		if HaWatch ~= nil then
			HitAreaWatch = nil
			(HaWatch :: any):Destroy()
		end
		const VisConn = VisibleConn
		if VisConn ~= nil then
			VisibleConn = nil
			VisConn:Disconnect()
		end
		const UnmountFn = UnmountHitAreaFn
		if UnmountFn ~= nil then
			(UnmountFn :: () -> ())()
		end
		CurrentArea = nil
		const Slot = HoldSlot
		if Slot ~= nil then
			(Slot.Cancel :: () -> ())()
		end
		const HEff = HoldEffect
		if HEff ~= nil then
			HoldEffect = nil
			(HEff :: any):Destroy()
		end
		const HsEff = HoverSoundEffect
		if HsEff ~= nil then
			HoverSoundEffect = nil
			(HsEff :: any):Destroy()
		end
		const SiEff = SyncInteractableEffect
		if SiEff ~= nil then
			SyncInteractableEffect = nil
			(SiEff :: any):Destroy()
		end
		const Rst = Resetting
		if Rst ~= nil then
			Resetting = nil
			(Rst :: any):Destroy()
		end
		const SStops = SecondaryStops
		if SStops ~= nil then
			SecondaryStops = nil
			for Index = #SStops, 1, -1 do
				SStops[Index]()
			end
		end
		if SecondaryEntries ~= nil then
			table.clear(SecondaryEntries)
		end
		if ActivationListeners ~= nil then
			table.clear(ActivationListeners)
		end
		const EScope = ExtraScope
		if EScope ~= nil then
			ExtraScope = nil
			(EScope :: any):Destroy()
		end
		if OwnHoverNode ~= nil then
			OwnHoverNode:Destroy()
			OwnHoverNode = nil
		end
		if BundledPressNode ~= nil then
			BundledPressNode:Destroy()
			BundledPressNode = nil
		end
		if SelectedNode ~= nil then
			SelectedNode:Destroy()
			SelectedNode = nil
		end
		if DisabledNode ~= nil then
			DisabledNode:Destroy()
			DisabledNode = nil
		end
		if Built ~= nil then
			if Registry[Button] == Built then
				Registry[Button] = nil
			end
			if Alias ~= nil and Registry[Alias :: Instance] == Built then
				Registry[Alias :: Instance] = nil
			end
		end
	end

	const Succeeded, Failure = pcall(function()
		local Disabled: Interfacer.Node<boolean>
		if HasReactiveDisabled then
			Disabled = Interfacer.WithOwner(nil, function(): Interfacer.Node<boolean>
				return Interfacer.Computed(function(): boolean
					return Interfacer.Read(RawDisabled) == true
				end)
			end)
		else
			Disabled = Interfacer.WithOwner(nil, if RawDisabled == true then MakeTrueSignal else MakeFalseSignal)
		end
		DisabledNode = Disabled

		if Opts.SyncInteractable == true then
			if HasReactiveDisabled then
				SyncInteractableEffect = Interfacer.WithOwner(nil, function(): Interfacer.Node<nil>
					return Interfacer.Effect(function()
						pcall(WriteInteractable, Button, not Disabled:Get())
					end)
				end)
			else
				pcall(WriteInteractable, Button, not Disabled:Peek())
			end
		end

		const function OnInputBegan(InputLocal: InputObject)
			if Destroyed or Disabled:Peek() or ActivePress or not IsPressBeginInput(InputLocal) then
				return
			end
			Consumed = false
			BeganCount += 1
		end

		const OwnHover, BundledPress, Selected = Interfacer.WithOwner(
			nil,
			function(): (Interfacer.Node<boolean>, Interfacer.Node<boolean>?, Interfacer.Node<boolean>)
				const H = Interact.Hover(Button, if Opts.Within == true then WITHIN else nil)
				OwnHoverNode = H
				const P: Interfacer.Node<boolean>? = if Held == nil then Interact.Press(Button) else nil
				BundledPressNode = P
				const S = Interact.Selected(Button)
				SelectedNode = S
				return H, P, S
			end
		)
		if (Button :: any).InputBegan ~= nil then
			BeganConn = Button.InputBegan:Connect(OnInputBegan)
		end
		const OwnPress: Interfacer.Node<boolean> = Held or (BundledPress :: Interfacer.Node<boolean>)
		local Hover: Interfacer.Node<boolean> = OwnHover
		local PressLocal: Interfacer.Node<boolean> = OwnPress

		local AreaRev: Interfacer.State<number>? = nil
		local AreaHoverNode: Interfacer.Node<boolean>? = nil
		local AreaPressNode: Interfacer.Node<boolean>? = nil
		if HasHitArea then
			const BuiltScope, Nodes = Interfacer.WithOwner(
				nil,
				function(): (Interfacer.Scope, {
					Rev: Interfacer.State<number>,
					Hover: Interfacer.Node<boolean>,
					Press: Interfacer.Node<boolean>,
				})
					return Interfacer.Scope(function()
						const Rev = Interfacer.Signal(0)
						const H = Interfacer.Computed(function(): boolean
							Rev:Get()
							const AHover = AreaHoverNode
							return OwnHover:Get() or (if AHover ~= nil then AHover:Get() else false)
						end)
						const P = Interfacer.Computed(function(): boolean
							Rev:Get()
							const APress = AreaPressNode
							return OwnPress:Get() or (if APress ~= nil then APress:Get() else false)
						end)
						return { Rev = Rev, Hover = H, Press = P }
					end)
				end
			)
			ExtraScope = BuiltScope
			AreaRev = Nodes.Rev
			Hover = Nodes.Hover
			PressLocal = Nodes.Press
		end

		const Fire = Interfacer.BindContext(function()
			const Token = if Opts.SoundToken ~= nil then Interfacer.Read(Opts.SoundToken) else nil
			if Opts.OnPress then
				Opts.OnPress(Button)
			end
			if ActivationListeners ~= nil and next(ActivationListeners) ~= nil then
				for Listener in table.clone(ActivationListeners) do
					if ActivationListeners[Listener] then
						Listener.Run()
					end
				end
			end
			if HasFeedback then
				(Handler :: (FeedbackEvent) -> ())({
					Kind = "press",
					Sound = FeedbackSound,
					Haptics = FeedbackHaptics,
					Token = Token,
				})
			end
		end)

		const function OnActivated()
			if Disabled:Peek() then
				return
			end
			if Consumed then
				Consumed = false
				return
			end
			Fire()
		end
		ActivatedConn = Button.Activated:Connect(OnActivated)

		if HasHitArea then
			const function UnmountHitArea()
				if AreaScope == nil then
					return
				end
				AreaHoverNode = nil
				AreaPressNode = nil
				const Rev: Interfacer.State<number>? = AreaRev
				if Rev ~= nil and not Destroyed then
					(Rev :: any):Set(((Rev :: any):Peek() or 0) + 1)
				end
				if SecondaryEntries ~= nil then
					for Entry in SecondaryEntries do
						if Entry.AreaConn ~= nil then
							Entry.AreaConn:Disconnect()
							Entry.AreaConn = nil
						end
					end
				end
				const S = AreaScope
				AreaScope = nil
				S:Destroy()
			end
			UnmountHitAreaFn = UnmountHitArea

			const function MountHitArea(TargetArea: GuiButton)
				if AreaScope ~= nil or Destroyed then
					return
				end
				SetInputSinkActivate(TargetArea)
				const BuiltScope, Nodes = Interfacer.WithOwner(
					nil,
					function(): (Interfacer.Scope, { Hover: Interfacer.Node<boolean>, Press: Interfacer.Node<boolean> })
						return Interfacer.Scope(
							function(): { Hover: Interfacer.Node<boolean>, Press: Interfacer.Node<boolean> }
								const AHover = Interact.Hover(TargetArea)
								const APress = Interact.Press(TargetArea)
								if (TargetArea :: any).InputBegan ~= nil then
									Interfacer.Cleanup(TargetArea.InputBegan:Connect(OnInputBegan))
								end
								Interfacer.Cleanup(TargetArea.Activated:Connect(OnActivated))
								return { Hover = AHover, Press = APress }
							end
						)
					end
				)
				AreaScope = BuiltScope
				AreaHoverNode = Nodes.Hover
				AreaPressNode = Nodes.Press
				if SecondaryEntries ~= nil then
					for Entry in SecondaryEntries do
						if Entry.AreaConn == nil then
							Entry.AreaConn = TargetArea.SecondaryActivated:Connect(Entry.Fn)
						end
					end
				end
				const Rev: Interfacer.State<number>? = AreaRev
				if Rev ~= nil and not Destroyed then
					(Rev :: any):Set(((Rev :: any):Peek() or 0) + 1)
				end
			end

			const function SyncHitArea()
				const TargetArea = CurrentArea
				if TargetArea ~= nil and TargetArea.Visible ~= false then
					MountHitArea(TargetArea)
				else
					UnmountHitArea()
				end
			end

			const function BindHitArea(NextArea: GuiButton?)
				if NextArea == CurrentArea then
					return
				end
				const OldConn = VisibleConn
				if OldConn ~= nil then
					VisibleConn = nil
					OldConn:Disconnect()
				end
				UnmountHitArea()
				CurrentArea = NextArea
				if NextArea ~= nil and not Destroyed then
					SyncHitArea()
					const SigFn: any = (NextArea :: any).GetPropertyChangedSignal
					if type(SigFn) == "function" then
						VisibleConn = (SigFn :: (any, string) -> RBXScriptSignal)(NextArea, "Visible"):Connect(
							SyncHitArea
						)
					end
				end
			end

			const AreaNode = HitAreaNode
			if AreaNode ~= nil then
				HitAreaWatch = Interfacer.WithOwner(nil, function(): Interfacer.Node<nil>
					return Interfacer.Effect(function()
						BindHitArea(AreaNode:Get())
					end)
				end)
			elseif StaticHitArea ~= nil then
				BindHitArea(StaticHitArea)
			end
		end

		const function SecondaryActivatedLocal(Fn: (InputObject) -> ()): () -> ()
			if Destroyed then
				return NOOP
			end
			const Native = Button.SecondaryActivated:Connect(Fn)
			local Entry: SecondaryEntry? = nil
			if HasHitArea then
				const TargetArea = CurrentArea
				const Created: SecondaryEntry = {
					Fn = Fn,
					AreaConn = if AreaScope ~= nil and TargetArea ~= nil
						then TargetArea.SecondaryActivated:Connect(Fn)
						else nil,
				}
				Entry = Created
				if SecondaryEntries == nil then
					SecondaryEntries = {}
				end
				(SecondaryEntries :: { [SecondaryEntry]: true })[Created] = true
			end
			local Disconnected = false
			local Stop: () -> ()
			Stop = function()
				if Disconnected then
					return
				end
				Disconnected = true
				Native:Disconnect()
				if SecondaryStops ~= nil then
					const Idx = table.find(SecondaryStops, Stop)
					if Idx ~= nil then
						table.remove(SecondaryStops, Idx)
					end
				end
				if Entry ~= nil then
					if Entry.AreaConn ~= nil then
						Entry.AreaConn:Disconnect()
						Entry.AreaConn = nil
					end
					if SecondaryEntries ~= nil then
						SecondaryEntries[Entry] = nil
					end
				end
			end
			if SecondaryStops == nil then
				SecondaryStops = { Stop }
			else
				table.insert(SecondaryStops, Stop)
			end
			return Stop
		end

		const function Consume()
			if Destroyed or not PressLocal:Peek() then
				return
			end
			if Resetting == nil and not (OnLongPress or HoldRepeat) then
				HandledBegan = BeganCount
				Resetting = Interfacer.Untrack(function(): Interfacer.Node<nil>
					return Interfacer.WithOwner(nil, function(): Interfacer.Node<nil>
						local WasPressed = PressLocal:Peek()
						return Interfacer.Effect(function()
							const Now = PressLocal:Get()
							if not Now then
								ActivePress = false
								HandledBegan = BeganCount
								WasPressed = false
								return
							end
							if Disabled:Peek() then
								WasPressed = Now
								return
							end
							ActivePress = true
							if not WasPressed then
								if BeganCount ~= HandledBegan then
									HandledBegan = BeganCount
								else
									Consumed = false
								end
							end
							WasPressed = Now
						end)
					end)
				end)
			end
			ActivePress = true
			Consumed = true
		end

		if OnLongPress or HoldRepeat then
			if HoldRepeat then
				HoldSlot = Interfacer.WithOwner(nil, Interfacer.Clock.Slot)
			end
			HoldEffect = Interfacer.WithOwner(nil, function(): Interfacer.Node<nil>
				return Interfacer.Effect(function()
					const HeldNow = PressLocal:Get()
					if HoldSlot ~= nil then
						HoldSlot.Cancel()
					end
					if not HeldNow then
						ActivePress = false
						HandledBegan = BeganCount
						return
					end
					if Disabled:Peek() then
						return
					end
					ActivePress = true
					if BeganCount ~= HandledBegan then
						HandledBegan = BeganCount
					else
						Consumed = false
					end
					if HoldRepeat then
						const Delay = HoldRepeat.Delay or REPEAT_DELAY
						const Interval = HoldRepeat.Interval or REPEAT_INTERVAL
						Consumed = true
						Interfacer.Untrack(function()
							Interfacer.WithOwner(nil, Fire)
						end)
						const function Step()
							if Destroyed or not PressLocal:Peek() or Disabled:Peek() then
								return
							end
							Fire()
							if not Destroyed and PressLocal:Peek() and not Disabled:Peek() then
								HoldSlot.Delay(Interval, Step)
							end
						end
						HoldSlot.Delay(Delay, Step)
					end
				end)
			end)
		end

		if OnLongPress ~= nil and not HoldRepeat then
			const LongPress = OnLongPress
			SecondaryActivatedLocal(Interfacer.BindContext(function(InputLocal: InputObject)
				if InputLocal.UserInputType == Enum.UserInputType.Touch and not Disabled:Peek() then
					Consumed = true
					if PressLocal:Peek() then
						ActivePress = true
					end
					LongPress(Button)
					if HasFeedback then
						(Handler :: (FeedbackEvent) -> ())({
							Kind = "press",
							Sound = FeedbackSound,
							Haptics = FeedbackHaptics,
							Token = if Opts.SoundToken ~= nil then Interfacer.Read(Opts.SoundToken) else nil,
						})
					end
				end
			end))
		end

		if Opts.HoverSound == true and HasFeedback then
			HoverSoundEffect = Interfacer.WithOwner(nil, function(): Interfacer.Node<nil>
				return Interfacer.Effect(function()
					if Hover:Get() and not Disabled:Peek() then
						Interfacer.Untrack(function()
							(Handler :: (FeedbackEvent) -> ())({
								Kind = "hover",
								Sound = FeedbackSound,
								Haptics = FeedbackHaptics,
								Token = nil,
							})
						end)
					end
				end)
			end)
		end

		const Fields: Pressable = {
			Hover = Hover,
			Press = PressLocal,
			Selected = Selected,
			Disabled = Disabled,
			Activate = function()
				if not Disabled:Peek() then
					Fire()
				end
			end,
			Activated = function(Fn: () -> ()): () -> ()
				const Listener = { Run = Fn }
				if not Destroyed then
					if ActivationListeners == nil then
						ActivationListeners = { [Listener] = true }
					else
						ActivationListeners[Listener] = true
					end
				end
				return function()
					if ActivationListeners ~= nil then
						ActivationListeners[Listener] = nil
					end
				end
			end,
			SecondaryActivated = SecondaryActivatedLocal,
			Consume = Consume,
			Destroy = DestroyLocal,
		}
		const Created = table.freeze(Fields)
		Built = Created
		Releases[Created] = OnActivated
		StateWriters[Created] = { Hover = OwnHover, Press = OwnPress, Selected = Selected }
		if HasDestroying(Button) then
			const Prior = Registry[Button]
			if Prior ~= nil and Prior ~= Created then
				Prior:Destroy()
			end
			Registry[Button] = Created
			StopDestroy = Handles.OnDestroying(Button, DestroyLocal)
		end
		if HasDestroying(Alias) then
			const AliasInst = Alias :: Instance
			Registry[AliasInst] = Created
			StopAliasDestroy = Handles.OnDestroying(AliasInst, function()
				if Registry[AliasInst] == Created then
					Registry[AliasInst] = nil
				end
			end)
		end
	end)
	if not Succeeded then
		DestroyLocal()
		error(Failure, 0)
	end
	if Testing.IsTracking() then
		LiveDestroys[DestroyLocal] = true
	end
	if Interfacer.GetOwner() ~= nil then
		Interfacer.Cleanup(DestroyLocal)
	end
	return Built :: Pressable
end

--[[
Looks up the live `Pressable` handle registered for `instance` (or its `Options.As` alias), returning `nil` if none is
attached.
]]
function Pressable.Of(InstanceLocal: Instance): Pressable?
	return if HasDestroying(InstanceLocal) then Registry[InstanceLocal] else nil
end

--[[
Dimension provider accepted by `Pressable.HitArea`: either a single square side getter `() -> number` or separate
`width` and `height` getters.
]]
export type HitAreaTarget = (() -> number) | { Width: () -> number, Height: () -> number }

--[[
Lazily builds a centered invisible `TextButton` hit-target expander as a `Interfacer.Node<TextButton?>` sized to at least
the resolved minimum touch target bounds in offset pixels. Mounts zero `TextButton` instances or `Geometry.Track`
watchers while the resolved `hitTarget` is `<= 0`.
]]
function Pressable.HitArea(
	Target: HitAreaTarget,
	Disabled: Interfacer.Reactive<boolean>?,
	Mode: Interfacer.Reactive<HitTargetMode>?,
	HitTargetOverride: Interfacer.Reactive<number>?
): Interfacer.Node<TextButton?>
	const Cfg = ConfigContext:Get()
	const Configured = if HitTargetOverride ~= nil then HitTargetOverride elseif Cfg ~= nil then Cfg.HitTarget else nil
	if
		Mode == false or (Configured ~= nil and not Interfacer.IsReactive(Configured) and (Configured :: number) <= 0)
	then
		return Interfacer.Signal(nil :: TextButton?) :: Interfacer.Node<TextButton?>
	end
	local WidthOf: () -> number
	local HeightOf: () -> number
	if type(Target) == "function" then
		WidthOf = Target
		HeightOf = Target
	else
		WidthOf = Target.Width
		HeightOf = Target.Height
	end
	return Interfacer.Show(function(): boolean
		return DesiredHitTarget(Mode, Configured) > 0
	end, function(): TextButton
		const Area = Interfacer.New("TextButton")({
			Name = "HitArea",
			Text = "",
			AutoButtonColor = false,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Selectable = false,
		}) :: TextButton
		const HitTarget = Pressable.Target(Area, Mode, Configured)
		--- @ignore
		type HitMetrics = { w: number, H: number, TargetW: number, TargetH: number }
		const Metrics = Interfacer.Computed(function(): HitMetrics
			const Minimum = HitTarget:Get()
			const W = WidthOf()
			const H = HeightOf()
			return { w = W, H = H, TargetW = math.max(Minimum, W), TargetH = math.max(Minimum, H) }
		end, function(ALocal: HitMetrics, B: HitMetrics): boolean
			return ALocal.w == B.w and ALocal.H == B.H and ALocal.TargetW == B.TargetW and ALocal.TargetH == B.TargetH
		end)
		return Interfacer.Edit(Area)({
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = function(): UDim2
				const M = Metrics:Get()
				return UDim2.fromOffset(M.TargetW, M.TargetH)
			end,
			Visible = function(): boolean
				const M = Metrics:Get()
				return M.TargetW > M.w or M.TargetH > M.H
			end,
			Interactable = if Interfacer.IsReactive(Disabled)
				then function(): boolean
					return Interfacer.Read(Disabled) ~= true
				end
				else Interfacer.Read(Disabled) ~= true,
			Interfacer.Clean(HitTarget, Metrics),
		}) :: TextButton
	end)
end

--- @ignore
type SecondaryTargetEntry = {
	Handler: () -> (),
	Detach: () -> (),
	StopDestroying: () -> (),
}

const SecondaryTargetEntries: { [GuiObject]: SecondaryTargetEntry } = {}
local SecondaryTargetCount = 0
local SecondaryInputStop: (() -> ())? = nil

const function ListenSecondary()
	if SecondaryInputStop ~= nil then
		return
	end
	SecondaryInputStop = Interfacer.WithOwner(nil, function(): () -> ()
		return Input.OnInputBegan(function(InputLocal: InputObject, _processed: boolean, Source: PluginGui?)
			if InputLocal.KeyCode ~= Enum.KeyCode.ButtonX then
				return
			end
			if IS_ROBLOX and Source == nil and game:GetService("GuiService").MenuIsOpen then
				return
			end
			const Selected = if IS_ROBLOX then game:GetService("GuiService").SelectedObject else nil
			if Selected == nil or PluginHost.Of(Selected) ~= Source then
				return
			end
			const Entry = SecondaryTargetEntries[Selected]
			if Entry ~= nil then
				Entry.Handler()
			end
		end)
	end)
end

const function UnlistenSecondary()
	if SecondaryInputStop ~= nil then
		const Stop = SecondaryInputStop
		SecondaryInputStop = nil
		Stop()
	end
end

--[[
Attaches secondary-action listeners (right-click, touch long-press, and gamepad `ButtonX` when selected) to `target`
(both `GuiButton` and non-`GuiButton` `GuiObject` targets) and invokes `options.OnSecondary(position)` when triggered.
On `Pressable` targets (including non-`GuiButton` aliases), touch long-press consumes the active press. Returns an
idempotent detach function registered with `Destroying` and the active Interfacer scope.
]]
function Pressable.Secondary(Target: GuiObject, OptionsLocal: SecondaryOptions): () -> ()
	const Existing = SecondaryTargetEntries[Target]
	if Existing ~= nil then
		Existing.Detach()
	end
	const Run = Interfacer.BindContext(OptionsLocal.OnSecondary)
	const function Fire(PositionLocal: Vector2)
		if Interfacer.Read(OptionsLocal.Disabled) ~= true then
			Run(PositionLocal)
		end
	end
	const function Middle()
		const PositionLocal = Target.AbsolutePosition
		const SizeLocal = Target.AbsoluteSize
		Fire(Vector2.new(PositionLocal.X + SizeLocal.X / 2, PositionLocal.Y + SizeLocal.Y / 2))
	end
	const function ConsumeActive()
		const Held = if HasDestroying(Target) then Registry[Target] else nil
		if Held ~= nil then
			Held.Consume()
		end
	end

	const Connections: { RBXScriptConnection } = {}
	local Detached = false
	local NativeStop: (() -> ())? = nil
	local StopPlugin: () -> () = NOOP

	if IS_ROBLOX then
		const function ActivatedLocal(InputLocal: InputObject)
			const TouchLocal = InputLocal.UserInputType == Enum.UserInputType.Touch
			if
				Detached
				or Interfacer.Read(OptionsLocal.Disabled) == true
				or (TouchLocal and OptionsLocal.LongPress == false)
			then
				return
			end
			if InputLocal.KeyCode == Enum.KeyCode.ButtonX then
				return
			end
			if TouchLocal then
				ConsumeActive()
			end
			Fire(Vector2.new(InputLocal.Position.X, InputLocal.Position.Y))
		end

		const Attached = if HasDestroying(Target) then Registry[Target] else nil
		if Attached ~= nil then
			NativeStop = Attached.SecondaryActivated(ActivatedLocal)
		elseif Target:IsA("GuiButton") then
			table.insert(Connections, Target.SecondaryActivated:Connect(ActivatedLocal))
		else
			table.insert(
				Connections,
				Target.InputBegan:Connect(function(InputLocal: InputObject)
					if Detached or Interfacer.Read(OptionsLocal.Disabled) == true then
						return
					end
					if InputLocal.UserInputType == Enum.UserInputType.MouseButton2 then
						const Pos = InputLocal.Position
						if not Interact.Covered(Pos.X, Pos.Y, Target, InputLocal) then
							Fire(Vector2.new(Pos.X, Pos.Y))
						end
					end
				end)
			)
			if OptionsLocal.LongPress ~= false then
				table.insert(
					Connections,
					Target.TouchLongPress:Connect(function(Positions: { Vector2 }, StateLocal: Enum.UserInputState)
						if
							Detached
							or Interfacer.Read(OptionsLocal.Disabled) == true
							or StateLocal ~= Enum.UserInputState.Begin
						then
							return
						end
						const Pos = Positions[1]
						if Pos ~= nil and not Interact.Covered(Pos.X, Pos.Y, Target) then
							ConsumeActive()
							Fire(Pos)
						end
					end)
				)
			end
		end

		StopPlugin = PluginHost.WatchAncestry(Target)
	end

	local Entry: SecondaryTargetEntry
	const function Detach()
		if Detached then
			return
		end
		Detached = true
		LiveDestroys[Detach] = nil
		const StopNative = NativeStop
		if StopNative ~= nil then
			NativeStop = nil
			(StopNative :: () -> ())()
		end
		StopPlugin()
		for _, Each in Connections do
			Each:Disconnect()
		end
		table.clear(Connections)
		if SecondaryTargetEntries[Target] == Entry then
			SecondaryTargetEntries[Target] = nil
			Entry.StopDestroying()
			SecondaryTargetCount -= 1
			if SecondaryTargetCount == 0 then
				UnlistenSecondary()
			end
		end
	end
	Entry = {
		Handler = Middle,
		Detach = Detach,
		StopDestroying = Handles.OnDestroying(Target, Detach),
	}
	SecondaryTargetEntries[Target] = Entry
	SecondaryTargetCount += 1
	ListenSecondary()
	if Testing.IsTracking() then
		LiveDestroys[Detach] = true
	end
	if Interfacer.GetOwner() ~= nil then
		Interfacer.Cleanup(Detach)
	end
	return Detach
end

--[[
Attaches press, hover, selection, disabled gating, optional long-press or hold-repeat behavior, and ambient feedback to
`button`, returning a `Pressable` handle (cleaned up on owning scope disposal or button destruction).
]]
function Pressable.New(Button: GuiButton, OptionsLocal: Options?): Pressable
	return PressableLocal(Button, OptionsLocal, nil)
end

const function Reset()
	if next(LiveDestroys) ~= nil then
		for DestroyLocal in table.clone(LiveDestroys) do
			DestroyLocal()
		end
		table.clear(LiveDestroys)
	end
	if next(SecondaryTargetEntries) ~= nil then
		for _, Entry in table.clone(SecondaryTargetEntries) do
			Entry.Detach()
		end
		table.clear(SecondaryTargetEntries)
	end
	SecondaryTargetCount = 0
	UnlistenSecondary()
	table.clear(Registry)
	table.clear(Releases)
	table.clear(StateWriters)
end

Testing.Register("Pressable", {
	Reset = Reset,
	Tracked = function(): number
		local Count = 0
		for _ in LiveDestroys do
			Count += 1
		end
		return Count
	end,
	With = function(Button: GuiButton, OptionsLocal: Options?, Held: Interfacer.Node<boolean>): Pressable
		return PressableLocal(Button, OptionsLocal, Held)
	end,
	Release = function(Handle: Pressable)
		Releases[Handle]()
	end,
	SetHover = function(Handle: Pressable, Value: boolean)
		const W = StateWriters[Handle]
		if W ~= nil and W.Hover ~= nil and (W.Hover :: any).Set ~= nil then
			(W.Hover :: any):Set(Value)
		end
	end,
	SetPress = function(Handle: Pressable, Value: boolean)
		const W = StateWriters[Handle]
		if W ~= nil and W.Press ~= nil and (W.Press :: any).Set ~= nil then
			(W.Press :: any):Set(Value)
		end
	end,
	SetSelected = function(Handle: Pressable, Value: boolean)
		const W = StateWriters[Handle]
		if W ~= nil and W.Selected ~= nil and (W.Selected :: any).Set ~= nil then
			(W.Selected :: any):Set(Value)
		end
	end,
	SecondaryCount = function(): number
		return SecondaryTargetCount
	end,
	SecondaryPress = function(Target: GuiObject): boolean
		const Entry = SecondaryTargetEntries[Target]
		if Entry == nil then
			return false
		end
		Entry.Handler()
		return true
	end,
})

return table.freeze(Pressable)
