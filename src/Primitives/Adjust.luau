--!strict
--!optimize 2
--[[
Pointer drag and keyboard/gamepad step input for value controls such as sliders, color boards, and dials.

```luau
Adjust.Drag({ Targets = { track, thumb }, Area = track, OnMove = function(position) set(valueAt(position)) end })
```
]]

const Interfacer = require("../Core")
const Input = require("./Input")
const Interact = require("./Interact")
const Pointer = require("./Pointer")
const Pressable = require("./Pressable")

const Enum = Interfacer.Compat.Enum
const Vector2 = Interfacer.Compat.Vector2

--[[
Configuration options accepted by `Adjust.Drag`.
]]
export type DragOptions = {
	Targets: { GuiObject },
	Area: GuiObject,
	Axis: Interfacer.Reactive<Pointer.Axis?>?,
	Disabled: Interfacer.Reactive<boolean>?,
	OnMove: (position: Vector2) -> (),
	OnEnd: (() -> ())?,
	OnStart: (() -> ())?,
	OnFeedback: ((event: Pressable.FeedbackEvent) -> ())?,
	Sound: boolean?,
	Haptics: boolean?,
}

--[[
Configuration options accepted by `Adjust.Keys`.
]]
export type KeyOptions = {
	Disabled: Interfacer.Reactive<boolean>?,
}

const IS_ROBLOX = game ~= nil
const TILT = 0.5
const REPEAT_DELAY = 0.35
const REPEAT_INTERVAL = 0.08

const Adjust = {}

--[[
Starts pointer drag tracking across `options.Targets` against `options.Area` and returns `(dragging, destroy)`.
]]
function Adjust.Drag(Options: DragOptions): (Interfacer.Node<boolean>, () -> ())
	const Dragging = Interfacer.Signal(false)
	local Destroyed = false
	local StopFollow: (() -> ())? = nil
	const Connections: { RBXScriptConnection } = {}

	const function DestroyLocal()
		if Destroyed then
			return
		end
		Destroyed = true
		for _, Connection in Connections do
			Connection:Disconnect()
		end
		table.clear(Connections)
		if StopFollow ~= nil then
			const Stop = StopFollow
			StopFollow = nil
			Stop()
		end
		Dragging:Set(false)
		Dragging:Destroy()
	end

	if Interfacer.GetOwner() ~= nil then
		Interfacer.Cleanup(DestroyLocal)
	end

	if Options.Area ~= nil and (Options.Area :: any).Destroying ~= nil then
		const DestroySig = (Options.Area :: any).Destroying
		const OnceFn = DestroySig.Once
		const Connection: any = if type(OnceFn) == "function"
			then (OnceFn :: (any, () -> ()) -> any)(DestroySig, DestroyLocal)
			else DestroySig:Connect(DestroyLocal)
		table.insert(Connections, Connection)
	end

	if not IS_ROBLOX then
		return Dragging, DestroyLocal
	end

	const OnMove = Interfacer.BindContext(Options.OnMove)
	const OnEnd = if Options.OnEnd then Interfacer.BindContext(Options.OnEnd) else nil

	const EmitStart = Interfacer.BindContext(function()
		if Options.OnStart then
			Options.OnStart()
		end
		const WantSound = Options.Sound ~= false
		const WantHaptics = Options.Haptics ~= false
		if WantSound or WantHaptics then
			const Event: Pressable.FeedbackEvent = {
				Kind = "press",
				Sound = WantSound,
				Haptics = WantHaptics,
				Token = "press",
			}
			if Options.OnFeedback then
				Options.OnFeedback(Event)
			else
				Pressable.EmitFeedback(Event)
			end
		end
	end)

	const function OnInputBegan(InputLocal: InputObject)
		if
			Destroyed
			or StopFollow ~= nil
			or not Pointer.IsPrimary(InputLocal)
			or Interfacer.Read(Options.Disabled) == true
		then
			return
		end
		const PositionLocal = Vector2.new(InputLocal.Position.X, InputLocal.Position.Y)
		if Interact.Covered(PositionLocal.X, PositionLocal.Y, Options.Area, InputLocal) then
			return
		end
		const function Start()
			Dragging:Set(true)
			EmitStart()
		end
		const TouchLocal = InputLocal.UserInputType == Enum.UserInputType.Touch
		if not TouchLocal then
			Start()
			if Destroyed then
				return
			end
			OnMove(PositionLocal)
			if Destroyed then
				return
			end
		end
		StopFollow = Pointer.Follow(InputLocal, function(At: Vector2)
			if Destroyed then
				return
			end
			if not Dragging:Peek() then
				Start()
				if Destroyed then
					return
				end
			end
			OnMove(At)
		end, function(Cancelled: boolean)
			StopFollow = nil
			if Destroyed then
				return
			end
			if not Dragging:Peek() then
				if Cancelled then
					return
				end
				Start()
				if Destroyed then
					return
				end
				OnMove(PositionLocal)
				if Destroyed then
					return
				end
			end
			Dragging:Set(false)
			if OnEnd then
				OnEnd()
			end
		end, { Target = Options.Area, Axis = Options.Axis })
	end

	for _, Target in Options.Targets do
		table.insert(Connections, Target.InputBegan:Connect(OnInputBegan))
	end

	return Dragging, DestroyLocal
end

const function KeyStep(Code: Enum.KeyCode): (number, number)
	if Code == Enum.KeyCode.Left or Code == Enum.KeyCode.DPadLeft then
		return -1, 0
	elseif Code == Enum.KeyCode.Right or Code == Enum.KeyCode.DPadRight then
		return 1, 0
	elseif Code == Enum.KeyCode.Up or Code == Enum.KeyCode.DPadUp then
		return 0, 1
	elseif Code == Enum.KeyCode.Down or Code == Enum.KeyCode.DPadDown then
		return 0, -1
	end
	return 0, 0
end

const function Tilt(At: number): number
	return if At > TILT then 1 elseif At < -TILT then -1 else 0
end

--[[
Steps `onStep(x, y)` on arrow/D-pad keys and left-thumbstick tilt while `selected` is `true`; returns a `destroy` callback.
]]
function Adjust.Keys(
	Selected: Interfacer.Reactive<boolean>,
	OnStep: (x: number, y: number) -> (),
	Options: KeyOptions?
): () -> ()
	local Destroyed = false
	const Disabled = if Options then Options.Disabled else nil
	const RunStep = Interfacer.BindContext(OnStep)
	const StepSlot = Interfacer.Clock.Slot()
	const Watch: Interfacer.Node<nil> = Interfacer.Effect(function()
		if Destroyed or Interfacer.Read(Selected) ~= true then
			return
		end
		local TiltX, TiltY = 0, 0
		Interfacer.Cleanup(StepSlot.Cancel)
		Interfacer.Cleanup(Input.OnInputBegan(function(InputLocal: InputObject, Processed: boolean)
			if Destroyed or Interfacer.Read(Disabled) == true or Input.IsTyping() then
				return
			end
			const XLocal, YLocal = KeyStep(InputLocal.KeyCode)
			if XLocal == 0 and YLocal == 0 then
				return
			end
			if IS_ROBLOX then
				const GuiServiceLocal = game:GetService("GuiService")
				if GuiServiceLocal.MenuIsOpen then
					return
				end
				-- Roblox marks D-pad and arrow keys `processed = true` whenever `GuiService.SelectedObject ~= nil`.
				if Processed and GuiServiceLocal.SelectedObject == nil then
					return
				end
			end
			RunStep(XLocal, YLocal)
		end))
		if IS_ROBLOX then
			Interfacer.Cleanup(
				game:GetService("UserInputService").InputChanged:Connect(function(InputLocal: InputObject)
					if InputLocal.KeyCode ~= Enum.KeyCode.Thumbstick1 then
						return
					end
					if Destroyed or Interfacer.Read(Disabled) == true then
						TiltX, TiltY = 0, 0
						StepSlot.Cancel()
						return
					end
					const XLocal, YLocal = Tilt(InputLocal.Position.X), Tilt(InputLocal.Position.Y)
					if XLocal == TiltX and YLocal == TiltY then
						return
					end
					TiltX, TiltY = XLocal, YLocal
					StepSlot.Cancel()
					if XLocal == 0 and YLocal == 0 then
						return
					end
					RunStep(XLocal, YLocal)
					const function TickRepeat()
						if Destroyed or TiltX ~= XLocal or TiltY ~= YLocal or Interfacer.Read(Disabled) == true then
							return
						end
						RunStep(XLocal, YLocal)
						StepSlot.Delay(REPEAT_INTERVAL, TickRepeat)
					end
					StepSlot.Delay(REPEAT_DELAY, TickRepeat)
				end)
			)
		end
	end)

	const function DestroyLocal()
		if Destroyed then
			return
		end
		Destroyed = true
		StepSlot.Cancel()
		Watch:Destroy()
	end
	if Interfacer.GetOwner() ~= nil then
		Interfacer.Cleanup(DestroyLocal)
	end
	return DestroyLocal
end

return table.freeze(Adjust)
