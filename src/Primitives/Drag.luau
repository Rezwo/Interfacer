--!strict
--!optimize 2
--[[
Pointer drag tracking for floating elements inside a bounded layer, clamping position on screen and detecting edge
snapping. Delegates low-level pointer following to `Pointer`.

```luau
local drag = Drag.New({ Size = panelSize, Area = hostSize, Position = Interfacer.Model(position), Snap = 24 })
```
]]

const Controllable = require("./Controllable")
const Interfacer = require("../Core")
const Geometry = require("./Geometry")
const Interact = require("./Interact")
const Pointer = require("./Pointer")
const Testing = require("./Testing")

const Vector2 = Interfacer.Compat.Vector2

--[[
Screen edge a dragged element can park against (`"left"`, `"right"`, `"top"`, or `"bottom"`).
]]
export type Edge = "left" | "right" | "top" | "bottom"
--[[
Axis constraint type re-exported from `Pointer.Axis`.
]]
export type Axis = Pointer.Axis
--[[
Options type re-exported from `Pointer.FollowOptions`.
]]
export type FollowOptions = Pointer.FollowOptions

--[[
Configuration options accepted by `Drag.New`.
]]
export type Options = {
	Size: () -> Vector2,
	Area: () -> Vector2,
	Origin: (() -> Vector2)?,
	Position: Interfacer.Reactive<Vector2>?,
	DefaultPosition: Vector2?,
	OnPositionChange: ((position: Vector2) -> ())?,
	Snap: (number | false)?,
	Margin: Interfacer.Reactive<number>?,
	Flush: boolean?,
	Disabled: Interfacer.Reactive<boolean>?,
	OnDragStart: (() -> ())?,
	OnDragEnd: ((position: Vector2, edge: Edge?) -> ())?,
}

--[[
Drag controller handle returned by `Drag.New`.
]]
export type Drag = {
	--[[
	Reactive boolean node that is `true` while a pointer drag is in progress.
	]]
	read Dragging: Interfacer.Node<boolean>,
	--[[
	Reactive node holding the clamped element position in layer coordinates.
	]]
	read Position: Interfacer.Node<Vector2>,
	--[[
	Moves the element to `position`, clamping to `area` and updating parked `edge` state.
	]]
	read SetPosition: (position: Vector2) -> (),
	--[[
	Reactive node holding the edge the element is currently parked against, or `nil`.
	]]
	read Edge: Interfacer.Node<Edge?>,
	--[[
	Reactive node holding the candidate snap edge beneath the pointer during an active drag, or `nil`.
	]]
	read SnapCandidate: Interfacer.Node<Edge?>,
	--[[
	Binds pointer drag start listeners onto `target` and returns a `detach` callback.
	]]
	read Attach: (target: GuiObject) -> () -> (),
	--[[
	Disconnects all attached drag handles and destroys the drag controller's reactive nodes.
	]]
	read Destroy: (self: unknown) -> (),
}

const SNAP = 24

const Gestures: { [Drag]: (from: Vector2, to: Vector2, release: boolean?) -> () } = setmetatable({}, { __mode = "k" }) :: any
const ActiveDestroys: { [() -> ()]: true } = {}

const Drag = {}

const function Clamp(PositionLocal: Vector2, Size: Vector2, Area: Vector2, Margin: number): Vector2
	const MaxX = math.max(Margin, Area.X - Size.X - Margin)
	const MaxY = math.max(Margin, Area.Y - Size.Y - Margin)
	return Vector2.new(
		math.round(math.clamp(PositionLocal.X, Margin, MaxX)),
		math.round(math.clamp(PositionLocal.Y, Margin, MaxY))
	)
end

const EDGES: { Edge } = { "left", "right", "top", "bottom" }

const function EdgeOf(PositionLocal: Vector2, Size: Vector2, Area: Vector2, Distance: number): Edge?
	local Best: Edge? = nil
	local Nearest = Distance
	for Index, EdgeLocal in EDGES do
		const Gap = if Index == 1
			then PositionLocal.X
			elseif Index == 2 then Area.X - PositionLocal.X - Size.X
			elseif Index == 3 then PositionLocal.Y
			else Area.Y - PositionLocal.Y - Size.Y
		if Gap <= Distance and (Best == nil or Gap < Nearest) then
			Best, Nearest = EdgeLocal, Gap
		end
	end
	return Best
end

--[[
Creates a bounded `Drag` controller from `options`, attaching automatic cleanup when created inside a scope.
]]
function Drag.New(OptionsLocal: Options): Drag
	const Snapping = if OptionsLocal.Snap == false then nil else (OptionsLocal.Snap or SNAP)
	const OnPositionChange = if OptionsLocal.OnPositionChange
		then Interfacer.BindContext(OptionsLocal.OnPositionChange)
		else nil
	const OnDragStart = if OptionsLocal.OnDragStart then Interfacer.BindContext(OptionsLocal.OnDragStart) else nil
	const OnDragEnd = if OptionsLocal.OnDragEnd then Interfacer.BindContext(OptionsLocal.OnDragEnd) else nil
	const Control = Controllable.Value<<Vector2>>({
		Value = OptionsLocal.Position,
		DefaultValue = OptionsLocal.DefaultPosition,
		OnValueChange = OnPositionChange,
	}, Vector2.new(0, 0))
	const PositionLocal = Control.Value
	const Dragging = Interfacer.Signal(false)
	const EdgeLocal = Interfacer.Signal(nil :: Edge?)
	const SnapCandidate = Interfacer.Signal(nil :: Edge?)
	local Destroyed = false

	const function Current(): Vector2
		return PositionLocal:Peek()
	end

	const function Settle(
		Value: Vector2,
		Size: Vector2,
		Area: Vector2,
		Held: boolean,
		Candidate: Edge?,
		Commit: boolean?
	): (Vector2, Edge?)
		const CurrentMargin = Interfacer.Read(OptionsLocal.Margin) or 0
		local Clamped = Clamp(Value, Size, Area, if OptionsLocal.Flush and Held then 0 else CurrentMargin)
		const Parked = if Commit then Candidate else if Snapping then EdgeOf(Clamped, Size, Area, Snapping) else nil
		if OptionsLocal.Flush and Parked ~= nil and not Held then
			if Parked == "left" then
				Clamped = Vector2.new(0, Clamped.Y)
			elseif Parked == "right" then
				Clamped = Vector2.new(math.max(0, math.round(Area.X - Size.X)), Clamped.Y)
			elseif Parked == "top" then
				Clamped = Vector2.new(Clamped.X, 0)
			else
				Clamped = Vector2.new(Clamped.X, math.max(0, math.round(Area.Y - Size.Y)))
			end
		end
		return Clamped, Parked
	end

	const function Place(Value: Vector2, Size: Vector2, Candidate: Edge?, Commit: boolean?)
		if Destroyed then
			return
		end
		const Settled, Parked = Settle(Value, Size, OptionsLocal.Area(), Dragging:Peek(), Candidate, Commit)
		Control.Set(Settled)
		if Snapping and not Dragging:Peek() then
			EdgeLocal:Set(Parked)
		end
	end

	const function SetPosition(Value: Vector2)
		if Destroyed or Interfacer.Read(OptionsLocal.Disabled) == true then
			return
		end
		Place(Value, OptionsLocal.Size())
	end

	local StartPointer = Vector2.new(0, 0)
	local StartPosition = Vector2.new(0, 0)
	local StartSize = Vector2.new(0, 0)
	local PointerScale = 1

	const function CandidateAt(PointerLocal: Vector2)
		const Origin = if OptionsLocal.Origin then OptionsLocal.Origin() else Vector2.zero
		const LocalPointer =
			Vector2.new((PointerLocal.X - Origin.X) / PointerScale, (PointerLocal.Y - Origin.Y) / PointerScale)
		SnapCandidate:Set(if Snapping then EdgeOf(LocalPointer, Vector2.zero, OptionsLocal.Area(), Snapping) else nil)
	end

	const function Begin(PointerLocal: Vector2, Scale: number?): boolean
		if Destroyed or Interfacer.Read(OptionsLocal.Disabled) == true then
			return false
		end
		StartPointer = PointerLocal
		StartPosition = Current()
		StartSize = OptionsLocal.Size()
		PointerScale = if Scale and Scale > 0 then Scale else 1
		Dragging:Set(true)
		CandidateAt(PointerLocal)
		if OnDragStart then
			OnDragStart()
		end
		if Destroyed then
			return false
		end
		return true
	end

	const function MoveTo(PointerLocal: Vector2)
		if Destroyed or not Dragging:Peek() then
			return
		end
		CandidateAt(PointerLocal)
		Place(
			Vector2.new(
				StartPosition.X + (PointerLocal.X - StartPointer.X) / PointerScale,
				StartPosition.Y + (PointerLocal.Y - StartPointer.Y) / PointerScale
			),
			StartSize
		)
	end

	const function Finish()
		if Destroyed or not Dragging:Peek() then
			return
		end
		const Candidate = SnapCandidate:Peek()
		EdgeLocal:Set(Candidate)
		Dragging:Set(false)
		Place(PositionLocal:Peek(), OptionsLocal.Size(), Candidate, true)
		SnapCandidate:Set(nil)
		if not Destroyed and OnDragEnd then
			OnDragEnd(PositionLocal:Peek(), EdgeLocal:Peek())
		end
	end

	const Connections: { RBXScriptConnection } = {}
	local StopFollow: (() -> ())? = nil

	const Detaches: { [() -> ()]: true } = {}

	const function Attach(Target: GuiObject): () -> ()
		local Detached = false
		local Began: RBXScriptConnection? = nil
		local TargetDestroying: any = nil
		local ActiveTargetFollow: (() -> ())? = nil
		const function Detach()
			if Detached then
				return
			end
			Detached = true
			Detaches[Detach] = nil
			if ActiveTargetFollow ~= nil then
				const Stop = ActiveTargetFollow
				ActiveTargetFollow = nil
				if StopFollow == Stop then
					StopFollow = nil
				end
				Stop()
				if not Destroyed and Dragging:Peek() then
					Finish()
				end
			end
			if Began ~= nil then
				Began:Disconnect()
				const Index = table.find(Connections, Began)
				if Index then
					table.remove(Connections, Index)
				end
				Began = nil
			end
			if TargetDestroying ~= nil then
				TargetDestroying:Disconnect()
				TargetDestroying = nil
			end
		end
		if Destroyed then
			return Detach
		end
		Began = Target.InputBegan:Connect(function(Input: InputObject)
			if
				not Detached
				and not Destroyed
				and StopFollow == nil
				and Pointer.IsPrimary(Input)
				and not Interact.Covered(Input.Position.X, Input.Position.Y, Target, Input)
				and Begin(Vector2.new(Input.Position.X, Input.Position.Y), Geometry.ScaleOf(Target))
			then
				local Stop: (() -> ())? = nil
				Stop = Pointer.Follow(Input, MoveTo, function()
					if StopFollow == Stop then
						StopFollow = nil
					end
					if ActiveTargetFollow == Stop then
						ActiveTargetFollow = nil
					end
					Finish()
				end, { Target = Target })
				StopFollow = Stop
				ActiveTargetFollow = Stop
			end
		end)
		table.insert(Connections, Began :: RBXScriptConnection)
		const DestroySig = (Target :: any).Destroying
		if DestroySig ~= nil then
			const OnceFn = DestroySig.Once
			TargetDestroying = if type(OnceFn) == "function"
				then (OnceFn :: (any, () -> ()) -> any)(DestroySig, Detach)
				else DestroySig:Connect(Detach)
		end
		Detaches[Detach] = true
		if Interfacer.GetOwner() ~= nil then
			Interfacer.Cleanup(Detach)
		end
		return Detach
	end

	local ResizeWatch: Interfacer.Node<nil>? = nil
	const function DestroyLocal(_self: any?)
		if Destroyed then
			return
		end
		Destroyed = true
		ActiveDestroys[DestroyLocal] = nil
		for Detach in table.clone(Detaches) do
			Detach()
		end
		table.clear(Detaches)
		for _, Connection in Connections do
			Connection:Disconnect()
		end
		table.clear(Connections)
		const Stop = StopFollow
		if Stop then
			StopFollow = nil
			Stop()
		end
		if ResizeWatch then
			ResizeWatch:Destroy()
			ResizeWatch = nil
		end
		Dragging:Set(false)
		SnapCandidate:Set(nil)
		Dragging:Destroy()
		EdgeLocal:Destroy()
		SnapCandidate:Destroy()
		if not Control.Controlled then
			PositionLocal:Destroy()
		end
	end
	if Testing.IsTracking() then
		ActiveDestroys[DestroyLocal] = true
	end
	if Interfacer.GetOwner() then
		Interfacer.Cleanup(DestroyLocal)
	end

	const function Gesture(From: Vector2, To: Vector2, Release: boolean?)
		if not Begin(From) then
			return
		end
		MoveTo(To)
		if Release ~= false then
			Finish()
		end
	end

	ResizeWatch = Interfacer.Effect(function()
		const Area = OptionsLocal.Area()
		if Dragging:Peek() or Area.X <= 0 or Area.Y <= 0 then
			return
		end
		const Size = OptionsLocal.Size()
		const ParkedEdge = EdgeLocal:Get()
		Interfacer.Read(OptionsLocal.Margin)
		Interfacer.Untrack(function()
			local At = Current()
			const Held = EdgeLocal:Peek()
			if OptionsLocal.Flush and Held == "right" then
				At = Vector2.new(Area.X, At.Y)
			elseif OptionsLocal.Flush and Held == "bottom" then
				At = Vector2.new(At.X, Area.Y)
			end
			const Settled, Parked = Settle(At, Size, Area, false, ParkedEdge, ParkedEdge ~= nil)
			if Settled ~= Current() then
				Control.Set(Settled)
			end
			if Snapping then
				EdgeLocal:Set(Parked)
			end
		end)
	end)

	const Handle: Drag = table.freeze({
		Dragging = Dragging :: Interfacer.Node<boolean>,
		Position = PositionLocal,
		SetPosition = SetPosition,
		Edge = EdgeLocal :: Interfacer.Node<Edge?>,
		SnapCandidate = SnapCandidate :: Interfacer.Node<Edge?>,
		Attach = Attach,
		Destroy = DestroyLocal,
	})
	Gestures[Handle] = Gesture
	return Handle
end

const function Reset()
	for DestroyLocal in table.clone(ActiveDestroys) do
		DestroyLocal()
	end
	table.clear(ActiveDestroys)
end

Testing.Register("Drag", {
	Reset = Reset,
	Tracked = function(): number
		local Count = 0
		for _ in ActiveDestroys do
			Count += 1
		end
		return Count
	end,
	Gesture = function(DragLocal: Drag, From: Vector2, To: Vector2, Release: boolean?)
		Gestures[DragLocal](From, To, Release)
	end,
})

return table.freeze(Drag)
