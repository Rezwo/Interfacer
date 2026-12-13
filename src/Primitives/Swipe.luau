--!strict
--!optimize 2
--[[
Directional swipe recognizer for `GuiObject` targets combining Roblox's `TouchSwipe` event with `Pointer` drag tracking
and optional live drag/release callbacks.

```luau
local swipe = Swipe.New(panel, {
	Axis = "x",
	OnSwipe = function(direction) turnPage(direction) end,
})
```
]]

const Interfacer = require("../Core")
const Handles = require("./Handles")
const Input = require("./Input")
const Interact = require("./Interact")
const InteractHit = require("./InteractHit")
const PluginHost = require("./PluginHost")
const Pointer = require("./Pointer")
const Testing = require("./Testing")
const Visible = require("./Visible")

const Enum = Interfacer.Compat.Enum
const Vector2 = Interfacer.Compat.Vector2

--[[
Recognized cardinal swipe direction passed to `options.OnSwipe`.
]]
export type Direction = "left" | "right" | "up" | "down"

--[[
Axis constraint for swipe and pointer tracking (`"x"`, `"y"`, or `"both"`).
]]
export type Axis = "x" | "y" | "both"

--[[
Configuration for `Swipe.New`.
]]
export type Options = {
	-- Callback invoked when a swipe completes along an allowed axis.
	OnSwipe: (direction: Direction) -> (),
	-- Live pointer drag offset (`newPos - startPos`) emitted while tracking before a swipe commits.
	OnDrag: ((delta: Vector2) -> ())?,
	-- Called on pointer release with `(velocity, delta)`; return `true` to suppress threshold-based `onSwipe`.
	OnRelease: ((velocity: Vector2, delta: Vector2) -> boolean?)?,
	-- Axis constraint (`"x"` by default).
	Axis: Axis?,
	-- Reactive disabled gate suppressing drag and swipe callbacks while `true`.
	Disabled: Interfacer.Reactive<boolean>?,
	-- Minimum pointer travel in pixels required to commit a swipe (`30` by default).
	MinDistance: number?,
	-- Maximum gesture duration in seconds allowed to trigger a threshold swipe (`0.6` by default).
	MaxDuration: number?,
	-- Minimum cooldown in seconds between `onSwipe` triggers (`0.25` by default).
	Debounce: number?,
	-- Allow left mouse button drags in addition to touch input.
	AllowMouse: boolean?,
	-- Predicate returning `false` to ignore an input before tracking starts.
	Filter: ((input: InputObject, target: GuiObject) -> boolean)?,
}

--[[
Handle returned by `Swipe.New` and looked up via `Swipe.Of`.
]]
export type Swipe = {
	--[[
	Options table originally passed to `Swipe.New`.
	]]
	read Options: Options,
	--[[
	Disconnects input tracking and removes the handle from `Swipe.Of`.
	]]
	read Destroy: (self: unknown) -> (),
}

--- @ignore
type Seams = {
	Swipe: (direction: Direction) -> (),
	Drag: (delta: Vector2) -> (),
	Release: (velocity: Vector2, delta: Vector2) -> (),
}
const SeamsLocal: { [Swipe]: Seams } = setmetatable({}, { __mode = "k" }) :: any

const MIN_DISTANCE = 30
const MAX_DURATION = 0.6
const DEBOUNCE_INTERVAL = 0.25
const MIN_MOVE_DT = 1 / 240

const IS_ROBLOX = game ~= nil

const Registry = Handles.New() :: Handles.Handles<GuiObject, Swipe>
const ActiveDestroys: { [() -> ()]: true } = {}

const PluginGuiOf = PluginHost.Of

--- @ignore
type StartEntry = {
	Object: GuiObject,
	Callback: (InputObject) -> (),
}
const Starts: { [GuiObject]: (InputObject) -> () } = {}
local StartsSnapshot: { StartEntry }? = nil
local InputStop: (() -> ())? = nil

const function Register(Target: GuiObject, Begin: (InputObject) -> ())
	Starts[Target] = Begin
	StartsSnapshot = nil
	if InputStop ~= nil then
		return
	end
	InputStop = Interfacer.WithOwner(nil, function(): () -> ()
		return Input.OnInputBegan(function(InputLocal: InputObject, _processed: boolean, Source: PluginGui?)
			if not Pointer.IsPrimary(InputLocal) then
				return
			end
			local List = StartsSnapshot
			if List == nil then
				const Built: { StartEntry } = {}
				for Object, CallbackLocal in Starts do
					table.insert(Built, { Object = Object, Callback = CallbackLocal })
				end
				List = Built
				StartsSnapshot = Built
			end
			const Pos = InputLocal.Position
			const Point = Vector2.new(Pos.X, Pos.Y)
			for _, Entry in List :: { StartEntry } do
				const Object = Entry.Object
				if
					Starts[Object] == Entry.Callback
					and PluginGuiOf(Object) == Source
					and Interact.IsViewport2D(Object)
					and Visible.InClip(Object, Point)
					and InteractHit.IsInteractable(Object)
				then
					Entry.Callback(InputLocal)
				end
			end
		end)
	end)
end

const function Unregister(Target: GuiObject)
	if Starts[Target] ~= nil then
		Starts[Target] = nil
		StartsSnapshot = nil
	end
	if next(Starts) == nil then
		StartsSnapshot = nil
		InteractHit.ClearMemo()
		if InputStop ~= nil then
			const Stop = InputStop
			InputStop = nil
			Stop()
		end
	end
end

const Swipe = {}

--[[
Returns the active `Swipe` handle attached to `target`, or `nil` if none is attached.
]]
function Swipe.Of(Target: GuiObject): Swipe?
	return if Target ~= nil and (Target :: any).Destroying ~= nil then Registry[Target] else nil
end

const function DirFromEnum(Item: any): Direction?
	if Item == Enum.SwipeDirection.Left then
		return "left"
	elseif Item == Enum.SwipeDirection.Right then
		return "right"
	elseif Item == Enum.SwipeDirection.Up then
		return "up"
	elseif Item == Enum.SwipeDirection.Down then
		return "down"
	end
	return nil
end

const function MatchesAxis(Dir: Direction, AxisLocal: Axis): boolean
	if AxisLocal == "x" then
		return Dir == "left" or Dir == "right"
	elseif AxisLocal == "y" then
		return Dir == "up" or Dir == "down"
	end
	return true
end

const function DescendantClaims(Target: GuiObject, InputLocal: InputObject, AxisLocal: Axis): boolean
	const Root = InteractHit.HitRoot(Target)
	if Root == nil then
		return false
	end
	const Pos = InputLocal.Position
	const List = InteractHit.Hits(Root, Pos.X, Pos.Y, InputLocal)
	if List == nil then
		return false
	end
	for _, Gui in List do
		if Gui == Target then
			return false
		end
		if not Gui:IsA("GuiObject") or not Gui:IsDescendantOf(Target) then
			continue
		end
		if not InteractHit.IsInteractable(Gui) then
			continue
		end
		if not Gui:IsA("ScrollingFrame") and (Gui.Active == true or InteractHit.HasActiveInputSink(Gui)) then
			return true
		end
		const Recognizer = Registry[Gui]
		if Recognizer ~= nil and Interfacer.Read(Recognizer.Options.Disabled) ~= true then
			const Other: Axis = Recognizer.Options.Axis or "x"
			if AxisLocal == "both" or Other == "both" or AxisLocal == Other then
				return true
			end
		end
		if Gui:IsA("ScrollingFrame") and Gui.ScrollingEnabled then
			const Dir = Gui.ScrollingDirection
			if
				(AxisLocal == "x" and (Dir == Enum.ScrollingDirection.X or Dir == Enum.ScrollingDirection.XY))
				or (AxisLocal == "y" and (Dir == Enum.ScrollingDirection.Y or Dir == Enum.ScrollingDirection.XY))
				or AxisLocal == "both"
			then
				return true
			end
		end
	end
	return false
end

--[[
Attaches a directional swipe recognizer to `target`, replacing any prior `Swipe` on the same target. Cleans up on
`target.Destroying` or active Interfacer scope teardown.
]]
function Swipe.New(Target: GuiObject, OptionsLocal: Options): Swipe
	const CanStore = Target ~= nil and (Target :: any).Destroying ~= nil
	const Existing = if CanStore then Registry[Target] else nil
	if Existing ~= nil then
		Existing:Destroy()
	end

	const AxisLocal: Axis = OptionsLocal.Axis or "x"
	const MinDistance = OptionsLocal.MinDistance or MIN_DISTANCE
	const MaxDuration = OptionsLocal.MaxDuration or MAX_DURATION
	const DebounceInterval = OptionsLocal.Debounce or DEBOUNCE_INTERVAL
	const AllowMouse = OptionsLocal.AllowMouse == true
	const OnSwipe = Interfacer.BindContext(OptionsLocal.OnSwipe)
	const OnDrag = if OptionsLocal.OnDrag then Interfacer.BindContext(OptionsLocal.OnDrag) else nil
	const OnRelease = if OptionsLocal.OnRelease then Interfacer.BindContext(OptionsLocal.OnRelease) else nil
	const Filter = if OptionsLocal.Filter then Interfacer.BindContext(OptionsLocal.Filter) else nil

	local Destroyed = false
	local LastTrigger = -math.huge
	const Connections: { RBXScriptConnection } = {}
	local StopPlugin: () -> () = function() end

	--- @ignore
	type InputTracker = {
		StartPos: Vector2,
		LastPos: Vector2,
		StartTime: number,
		Swiped: boolean,
		Conns: { RBXScriptConnection },
		Stop: (() -> ())?,
	}
	const TrackingInputs: { [InputObject]: InputTracker } = {}

	const function Trigger(Dir: Direction)
		if Destroyed or Interfacer.Read(OptionsLocal.Disabled) == true then
			return
		end
		if not MatchesAxis(Dir, AxisLocal) then
			return
		end
		const Now = Interfacer.Clock.Now()
		if Now - LastTrigger < DebounceInterval then
			return
		end
		LastTrigger = Now
		OnSwipe(Dir)
	end

	local HandleLocal: Swipe

	local StopDestroying: (() -> ())? = nil
	const function DestroyLocal(_self: any?)
		if Destroyed then
			return
		end
		Destroyed = true
		ActiveDestroys[DestroyLocal] = nil
		Unregister(Target)
		StopPlugin()
		if StopDestroying ~= nil then
			const Stop: () -> () = StopDestroying
			StopDestroying = nil
			Stop()
		end
		for _, Tracker in TrackingInputs do
			if Tracker.Stop then
				Tracker.Stop()
			end
		end
		for _, Connection in Connections do
			Connection:Disconnect()
		end
		table.clear(Connections)
		table.clear(TrackingInputs)
		if CanStore and Registry[Target] == HandleLocal then
			Registry[Target] = nil
		end
	end
	if Testing.IsTracking() then
		ActiveDestroys[DestroyLocal] = true
	end

	if CanStore then
		StopDestroying = Handles.OnDestroying(Target, DestroyLocal)
	end

	if Target and (typeof(Target) == "Instance" or typeof(Target) == "table") and (Target :: any).TouchSwipe ~= nil then
		const Succeeded, Connection = pcall(function()
			return (Target :: any).TouchSwipe:Connect(function(SwipeDirectionLocal: any, Touches: number)
				if Touches > 1 or next(TrackingInputs) == nil then
					return
				end
				const Dir = DirFromEnum(SwipeDirectionLocal)
				if Dir ~= nil then
					local ShouldTrigger = false
					for _, Tracker in TrackingInputs do
						if not Tracker.Swiped then
							Tracker.Swiped = true
							ShouldTrigger = true
						end
					end
					if ShouldTrigger then
						Trigger(Dir)
					end
				end
			end)
		end)
		if Succeeded and Connection then
			table.insert(Connections, Connection)
		end
	end

	const function TrackInput(InputLocal: InputObject)
		if Destroyed or Interfacer.Read(OptionsLocal.Disabled) == true then
			return
		end
		if next(TrackingInputs) ~= nil then
			return
		end
		const Kind = InputLocal.UserInputType
		const IsTouch = Kind == Enum.UserInputType.Touch
		const IsMouse = AllowMouse and (Kind == Enum.UserInputType.MouseButton1)
		if not IsTouch and not IsMouse then
			return
		end
		const StartPos = Vector2.new(InputLocal.Position.X, InputLocal.Position.Y)
		if IS_ROBLOX and typeof(Target) == "Instance" then
			if
				not Interact.IsViewport2D(Target)
				or not Visible.InClip(Target, StartPos)
				or not InteractHit.IsInteractable(Target)
				or Interact.Covered(StartPos.X, StartPos.Y, Target, InputLocal)
				or DescendantClaims(Target, InputLocal, AxisLocal)
			then
				return
			end
		end
		if Filter and not Filter(InputLocal, Target) then
			return
		end

		const StartTime = Interfacer.Clock.Now()
		local LastMovePos = StartPos
		local LastMoveTime = StartTime
		local Velocity = Vector2.zero
		const Tracker: InputTracker = {
			StartPos = StartPos,
			LastPos = StartPos,
			StartTime = StartTime,
			Swiped = false,
			Conns = {},
		}
		TrackingInputs[InputLocal] = Tracker

		const function Finish(Cancelled: boolean)
			if TrackingInputs[InputLocal] ~= Tracker then
				return
			end
			TrackingInputs[InputLocal] = nil
			if Tracker.Stop then
				Tracker.Stop()
				Tracker.Stop = nil
			end
			for _, Connection in Tracker.Conns do
				Connection:Disconnect()
				const Index = table.find(Connections, Connection)
				if Index then
					table.remove(Connections, Index)
				end
			end
			table.clear(Tracker.Conns)
			if Destroyed or Interfacer.Read(OptionsLocal.Disabled) == true then
				return
			end
			const CurrentPos = Vector2.new(InputLocal.Position.X, InputLocal.Position.Y)
			const EndPos = if Tracker.LastPos ~= Tracker.StartPos then Tracker.LastPos else CurrentPos
			const Delta = EndPos - StartPos

			if Cancelled then
				if OnRelease then
					OnRelease(Vector2.zero, Vector2.zero)
				end
				return
			end

			const TimeSinceLastMove = Interfacer.Clock.Now() - LastMoveTime
			const ReleaseVelocity = if TimeSinceLastMove > 0.08 then Vector2.zero else Velocity
			if OnRelease then
				const Handled = OnRelease(ReleaseVelocity, Delta)
				if Handled == true then
					Tracker.Swiped = true
					return
				end
			end

			const DeltaTime = Interfacer.Clock.Now() - StartTime
			if Tracker.Swiped or DeltaTime > MaxDuration then
				return
			end
			const Dx = EndPos.X - StartPos.X
			const Dy = EndPos.Y - StartPos.Y
			const AbsX = math.abs(Dx)
			const AbsY = math.abs(Dy)

			local Detected: Direction? = nil
			if AxisLocal == "x" then
				if AbsX >= MinDistance and AbsX >= AbsY * 1.25 then
					Detected = if Dx < 0 then "left" :: Direction else "right" :: Direction
				end
			elseif AxisLocal == "y" then
				if AbsY >= MinDistance and AbsY >= AbsX * 1.25 then
					Detected = if Dy < 0 then "up" :: Direction else "down" :: Direction
				end
			else
				if AbsX >= MinDistance and AbsX >= AbsY * 1.25 then
					Detected = if Dx < 0 then "left" :: Direction else "right" :: Direction
				elseif AbsY >= MinDistance and AbsY >= AbsX * 1.25 then
					Detected = if Dy < 0 then "up" :: Direction else "down" :: Direction
				end
			end

			const DirectionLocal = Detected
			if DirectionLocal ~= nil then
				Tracker.Swiped = true
				Trigger(DirectionLocal)
			end
		end

		const function OnMove(Changed: InputObject)
			if Changed == InputLocal or (IsMouse and Changed.UserInputType == Enum.UserInputType.MouseMovement) then
				const Now = Interfacer.Clock.Now()
				const DeltaTime = math.max(Now - LastMoveTime, MIN_MOVE_DT)
				const NewPos = Vector2.new(Changed.Position.X, Changed.Position.Y)
				Velocity = (NewPos - LastMovePos) / DeltaTime
				LastMovePos = NewPos
				LastMoveTime = Now
				Tracker.LastPos = NewPos
				if OnDrag and not Tracker.Swiped and Interfacer.Read(OptionsLocal.Disabled) ~= true then
					OnDrag(NewPos - StartPos)
				end
			end
		end

		if IS_ROBLOX and typeof(Target) == "Instance" then
			Tracker.Stop = Pointer.Follow(InputLocal, function(_pos: Vector2, Changed: InputObject)
				OnMove(Changed)
			end, Finish, { Target = Target, Axis = if AxisLocal == "both" then nil else AxisLocal })
		else
			const Moved = (Target :: any).InputChanged:Connect(OnMove)
			const Ended = InputLocal:GetPropertyChangedSignal("UserInputState"):Connect(function()
				const State = InputLocal.UserInputState
				if State == Enum.UserInputState.End or State == Enum.UserInputState.Cancel then
					Finish(State == Enum.UserInputState.Cancel)
				end
			end)
			table.insert(Tracker.Conns, Moved)
			table.insert(Tracker.Conns, Ended)
			table.insert(Connections, Moved)
			table.insert(Connections, Ended)
		end
	end

	const TargetAny = Target :: any
	if Target and (typeof(Target) == "Instance" or typeof(Target) == "table") and TargetAny.InputBegan ~= nil then
		const Succeeded, Connection = pcall(function()
			return TargetAny.InputBegan:Connect(TrackInput)
		end)
		if Succeeded and Connection then
			table.insert(Connections, Connection)
		end
	end

	if IS_ROBLOX and typeof(Target) == "Instance" then
		StopPlugin = PluginHost.WatchAncestry(Target)
		Register(Target, TrackInput)
	end

	HandleLocal = table.freeze({
		Options = OptionsLocal,
		Destroy = DestroyLocal,
	})
	SeamsLocal[HandleLocal] = {
		Swipe = Trigger,
		Drag = function(Delta: Vector2)
			if OnDrag and Interfacer.Read(OptionsLocal.Disabled) ~= true then
				OnDrag(Delta)
			end
		end,
		Release = function(Velocity: Vector2, Delta: Vector2)
			if OnRelease and Interfacer.Read(OptionsLocal.Disabled) ~= true then
				OnRelease(Velocity, Delta)
			end
		end,
	}

	if CanStore then
		Registry[Target] = HandleLocal
	end
	if Interfacer.GetOwner() then
		Interfacer.Cleanup(DestroyLocal)
	end

	return HandleLocal
end

const function Reset()
	for DestroyLocal in table.clone(ActiveDestroys) do
		DestroyLocal()
	end
	table.clear(ActiveDestroys)
	table.clear(Starts)
	StartsSnapshot = nil
	if InputStop ~= nil then
		const Stop = InputStop
		InputStop = nil
		Stop()
	end
	InteractHit.ClearMemo()
	Handles.Clear(Registry)
end

Testing.Register("Swipe", {
	Reset = Reset,
	Tracked = function(): number
		local Count = 0
		for _ in ActiveDestroys do
			Count += 1
		end
		return Count
	end,
	DescendantClaims = DescendantClaims,
	Swipe = function(HandleLocal: Swipe, DirectionLocal: Direction)
		SeamsLocal[HandleLocal].Swipe(DirectionLocal)
	end,
	Drag = function(HandleLocal: Swipe, Delta: Vector2)
		SeamsLocal[HandleLocal].Drag(Delta)
	end,
	Release = function(HandleLocal: Swipe, Velocity: Vector2, Delta: Vector2)
		SeamsLocal[HandleLocal].Release(Velocity, Delta)
	end,
})

return table.freeze(Swipe)
