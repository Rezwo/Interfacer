--!strict
--!optimize 2
--[[
Low-level pointer gesture follower (`follow`, `isPrimary`, `SLOP`): tracks a mouse or touch press across screen, releases
drags on window blur, and suspends ancestor `ScrollingFrame`s under temporary refcounted leases that restore on end,
object destroy, or owning scope teardown.
]]

const Interfacer = require("../Core")
const Handles = require("./Handles")
const Input = require("./Input")
const PluginHost = require("./PluginHost")
const Testing = require("./Testing")
const Ticker = require("./Ticker")

const Enum = Interfacer.Compat.Enum
const Vector2 = Interfacer.Compat.Vector2
const Vector3 = Interfacer.Compat.Vector3

--[[
Preferred drag axis for touch disambiguation against ancestor `ScrollingFrame`s (`"x"` or `"y"`).
]]
export type Axis = "x" | "y"

--[[
Configuration passed to `Pointer.follow` for touch scrolling disambiguation and `PluginGui` scoping.
]]
export type FollowOptions = {
	--[[
	Control a touch drags; after moving `Pointer.SLOP` along `axis`, holds ancestor `ScrollingFrame`s disabled until the
	gesture ends. Also scopes `PluginGui` tracking and destruction cancellation.
	]]
	Target: GuiObject?,
	--[[
	Axis along which touch motion claims the gesture over ancestor scrolling frames (`"x"` or `"y"`).
	]]
	Axis: Interfacer.Reactive<Axis?>?,
}

const function Noop() end

const ScrollLeases = Handles.New<<ScrollingFrame, { Count: number, Enabled: boolean }>>()
const ActiveMoves: { [(InputObject) -> ()]: true } = {}

const Pointer = {}

--[[
Pixel movement threshold before a touch gesture resolves as a drag along `axis` or yields to scrolling across it (`10`).
]]
Pointer.SLOP = 10

--[[
Returns `true` when `input` can start a primary pointer gesture (`MouseButton1` or `Touch`).
]]
function Pointer.IsPrimary(InputLocal: InputObject): boolean
	if Enum == nil or InputLocal == nil then
		return false
	end
	const Kind = InputLocal.UserInputType
	return Kind == Enum.UserInputType.MouseButton1 or Kind == Enum.UserInputType.Touch
end

--[[
Follows `input` until it ends or cancels, invoking `onMove(position, changed)` per move and `onEnd(cancelled)` once.
Automatically cleans up on owning scope disposal, `MenuIsOpen`, `PluginGui` focus loss, or target destruction.
]]
function Pointer.Follow(
	InputLocal: InputObject,
	OnMove: (position: Vector2, changed: InputObject) -> (),
	OnEnd: ((cancelled: boolean) -> ())?,
	Options: FollowOptions?
): () -> ()
	if game == nil then
		return Noop
	end
	local Stopped = false
	const State = (InputLocal :: any).UserInputState
	if Enum ~= nil and (State == Enum.UserInputState.End or State == Enum.UserInputState.Cancel) then
		if OnEnd then
			const Cancelled = State == Enum.UserInputState.Cancel
			const Slot = Interfacer.WithOwner(nil, Interfacer.Clock.Slot)
			const function StopEarly()
				Stopped = true
				Slot.Cancel()
			end
			Slot.Defer(function()
				if not Stopped then
					Stopped = true
					OnEnd(Cancelled)
				end
			end)
			if Interfacer.GetOwner() ~= nil then
				Interfacer.Cleanup(StopEarly)
			end
			return StopEarly
		end
		return Noop
	end
	const UserInputService = game:GetService("UserInputService")
	const GuiService = game:GetService("GuiService")
	const Mouse = InputLocal.UserInputType == Enum.UserInputType.MouseButton1
		or InputLocal.UserInputType == Enum.UserInputType.MouseButton2
	const OptionTarget = if Options then Options.Target else nil
	local Target = if OptionTarget and InputLocal.UserInputType == Enum.UserInputType.Touch then OptionTarget else nil
	const PluginGuiLocal: PluginGui? = if OptionTarget ~= nil then PluginHost.Of(OptionTarget) else nil
	const AxisLocal: Interfacer.Reactive<Axis?>? = if Options then Options.Axis else nil
	const Start = Vector2.new(InputLocal.Position.X, InputLocal.Position.Y)
	const Held: { ScrollingFrame } = {}
	local Moved: RBXScriptConnection? = nil
	local MoveHandler: ((InputObject) -> ())? = nil
	local StopRender: (() -> ())? = nil
	local UnwatchPlugin: (() -> ())? = nil
	local FocusReleased: (() -> ())? = nil
	local TargetDestroying: RBXScriptConnection? = nil
	local Ended: RBXScriptConnection? = nil
	local MenuChanged: RBXScriptConnection? = nil

	const function Stop()
		if Stopped then
			return
		end
		Stopped = true
		if MoveHandler ~= nil then
			ActiveMoves[MoveHandler] = nil
			MoveHandler = nil
		end
		if Moved ~= nil then
			Moved:Disconnect()
			Moved = nil
		end
		const StopTicker = StopRender
		if StopTicker ~= nil then
			StopRender = nil
			(StopTicker :: () -> ())()
		end
		const StopFocus = FocusReleased
		if StopFocus ~= nil then
			FocusReleased = nil
			(StopFocus :: () -> ())()
		end
		const StopUnwatch = UnwatchPlugin
		if StopUnwatch ~= nil then
			UnwatchPlugin = nil
			(StopUnwatch :: () -> ())()
		end
		if TargetDestroying ~= nil then
			TargetDestroying:Disconnect()
			TargetDestroying = nil
		end
		if Ended ~= nil then
			Ended:Disconnect()
			Ended = nil
		end
		if MenuChanged ~= nil then
			MenuChanged:Disconnect()
			MenuChanged = nil
		end
		for _, Frame in Held do
			const Lease = ScrollLeases[Frame]
			if Lease ~= nil then
				Lease.Count -= 1
				if Lease.Count == 0 then
					ScrollLeases[Frame] = nil
					pcall(function()
						Frame.ScrollingEnabled = Lease.Enabled
					end)
				end
			end
		end
		table.clear(Held)
	end

	const function Claim(PositionLocal: Vector2): boolean?
		const ResolvedAxis = Interfacer.Read(AxisLocal)
		const Dx, Dy = math.abs(PositionLocal.X - Start.X), math.abs(PositionLocal.Y - Start.Y)
		const Along = if ResolvedAxis == "x" then Dx elseif ResolvedAxis == "y" then Dy else math.max(Dx, Dy)
		const Across = if ResolvedAxis == "x" then Dy elseif ResolvedAxis == "y" then Dx else 0
		if Across >= Pointer.SLOP and Across > Along then
			return false
		elseif Along < Pointer.SLOP then
			return nil
		end
		local Current = (Target :: GuiObject).Parent
		while Current ~= nil do
			if Current:IsA("ScrollingFrame") then
				local Lease = ScrollLeases[Current]
				if Lease ~= nil or Current.ScrollingEnabled then
					if Lease == nil then
						Lease = { Count = 0, Enabled = Current.ScrollingEnabled }
						ScrollLeases[Current] = Lease
					end
					Lease.Count += 1
					Current.ScrollingEnabled = false
					table.insert(Held, Current)
				end
			end
			Current = Current.Parent
		end
		Target = nil
		return true
	end

	const function CancelLocal()
		if Stopped then
			return
		end
		Stop()
		if OnEnd then
			OnEnd(true)
		end
	end

	if PluginGuiLocal ~= nil and Mouse then
		local LastPos = Start
		const Synthetic: any = {
			UserInputType = Enum.UserInputType.MouseMovement,
			Position = Vector3.new(Start.X, Start.Y, 0),
		}
		StopRender = Interfacer.WithOwner(nil, function()
			return Ticker.Render(nil, function()
				if Stopped then
					return
				end
				const Pos = PluginGuiLocal:GetRelativeMousePosition()
				if Pos.X ~= LastPos.X or Pos.Y ~= LastPos.Y then
					LastPos = Pos
					Synthetic.Position = Vector3.new(Pos.X, Pos.Y, 0)
					OnMove(Pos, Synthetic)
				end
			end)
		end)
	else
		const function OnInputChanged(Changed: InputObject)
			if Stopped then
				return
			end
			if Changed == InputLocal or (Mouse and Changed.UserInputType == Enum.UserInputType.MouseMovement) then
				const PositionLocal = Vector2.new(Changed.Position.X, Changed.Position.Y)
				if Target ~= nil then
					const Claimed = Claim(PositionLocal)
					if Claimed == false then
						CancelLocal()
						return
					elseif Claimed == nil then
						return
					end
				end
				OnMove(PositionLocal, Changed)
			end
		end
		MoveHandler = OnInputChanged
		ActiveMoves[OnInputChanged] = true
		Moved = UserInputService.InputChanged:Connect(OnInputChanged)
	end

	if PluginGuiLocal ~= nil then
		UnwatchPlugin = Interfacer.WithOwner(nil, function()
			return Input.WatchPluginGui(PluginGuiLocal)
		end)
	end
	FocusReleased = Interfacer.WithOwner(nil, function()
		return Input.OnWindowFocusReleased(function(Source: PluginGui?)
			if Source == PluginGuiLocal then
				CancelLocal()
			end
		end)
	end)
	if OptionTarget ~= nil then
		const DestroySig = (OptionTarget :: any).Destroying
		if DestroySig ~= nil then
			const OnceFn: any = DestroySig.Once
			TargetDestroying = if type(OnceFn) == "function"
				then (OnceFn :: (any, () -> ()) -> RBXScriptConnection)(DestroySig, CancelLocal)
				else DestroySig:Connect(CancelLocal) :: RBXScriptConnection
		end
	end
	if
		typeof(InputLocal) == "Instance"
		or (type(InputLocal) == "table" and type((InputLocal :: any).GetPropertyChangedSignal) == "function")
	then
		Ended = InputLocal:GetPropertyChangedSignal("UserInputState"):Connect(function()
			if Stopped then
				return
			end
			const NextState = InputLocal.UserInputState
			if NextState == Enum.UserInputState.End or NextState == Enum.UserInputState.Cancel then
				Stop()
				if OnEnd then
					OnEnd(NextState == Enum.UserInputState.Cancel)
				end
			end
		end)
	end
	if PluginGuiLocal == nil then
		MenuChanged = GuiService:GetPropertyChangedSignal("MenuIsOpen"):Connect(function()
			if GuiService.MenuIsOpen then
				CancelLocal()
			end
		end)
	end
	if Interfacer.GetOwner() ~= nil then
		Interfacer.Cleanup(Stop)
	end
	return Stop
end

const function Reset()
	table.clear(ActiveMoves)
	for Frame, Lease in ScrollLeases do
		(Frame :: any).ScrollingEnabled = Lease.Enabled
	end
	Handles.Clear(ScrollLeases)
end

Testing.Register("Pointer", {
	Reset = Reset,
	DispatchMove = function(Changed: InputObject)
		for Handler in table.clone(ActiveMoves) do
			Handler(Changed)
		end
	end,
})

return table.freeze(Pointer)
