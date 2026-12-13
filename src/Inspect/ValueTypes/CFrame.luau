--!strict
--!optimize 2
--[[
Orthonormal `CFrame` construction, axis replacement, and finiteness helpers (`ValueTypes.CFrame`).
]]

const Interfacer = require("../../Core")

const CFrame = Interfacer.Compat.CFrame
const Vector3 = Interfacer.Compat.Vector3

const EPSILON = 1e-6
const COLLINEAR = 0.9999
const X_AXIS = vector.create(1, 0, 0)
const Y_AXIS = vector.create(0, 1, 0)
const Z_AXIS = vector.create(0, 0, 1)

@native
const function VecOf(Value: Vector3): vector
	return vector.create(Value.X, Value.Y, Value.Z)
end

@native
const function ToVector3(Value: vector): Vector3
	return Vector3.new(Value.x, Value.y, Value.z)
end

@native
const function IsFiniteVec(Value: vector): boolean
	return math.isfinite(Value.x) and math.isfinite(Value.y) and math.isfinite(Value.z)
end

@native
const function UnitOf(Value: vector): vector?
	if not IsFiniteVec(Value) then
		return nil
	end
	const Magnitude = vector.magnitude(Value)
	if not math.isfinite(Magnitude) or Magnitude < EPSILON then
		return nil
	end
	return Value / Magnitude
end

@native
const function PickHint(Primary: vector, Preferred: vector?, FallbackA: vector, FallbackB: vector): vector
	const PrefUnit = if Preferred ~= nil then UnitOf(Preferred) else nil
	if PrefUnit ~= nil and math.abs(vector.dot(Primary, PrefUnit)) <= COLLINEAR then
		return PrefUnit
	elseif math.abs(vector.dot(Primary, FallbackA)) <= COLLINEAR then
		return FallbackA
	end
	return FallbackB
end

const CFrameHelpers = {}

--[[
Returns whether all twelve matrix components of `frame` are finite (neither `NaN` nor `±inf`).
]]
@native
function CFrameHelpers.IsFinite(Frame: CFrame): boolean
	const C1, C2, C3, C4, C5, C6, C7, C8, C9, C10, C11, C12 = Frame:GetComponents()
	return math.isfinite(C1)
		and math.isfinite(C2)
		and math.isfinite(C3)
		and math.isfinite(C4)
		and math.isfinite(C5)
		and math.isfinite(C6)
		and math.isfinite(C7)
		and math.isfinite(C8)
		and math.isfinite(C9)
		and math.isfinite(C10)
		and math.isfinite(C11)
		and math.isfinite(C12)
end

@native
const function FromOrtho(PositionLocal: vector, Right: vector, Up: vector, Back: vector): CFrame?
	const Frame = CFrame.fromMatrix(ToVector3(PositionLocal), ToVector3(Right), ToVector3(Up), ToVector3(Back))
	return if CFrameHelpers.IsFinite(Frame) then Frame else nil
end

--[[
Builds an orthonormal `CFrame` at `at` looking along `direction`. Checks `preferredUp` before falling back to `+Y`
or `+Z` when `direction` is collinear (`|dot| > 0.9999`), and returns `nil` for `NaN`, infinities, or near-zero vectors (`< 1e-6`).
]]
@native
function CFrameHelpers.lookAt(At: Vector3, Direction: Vector3, PreferredUp: Vector3?): CFrame?
	const AtVec = VecOf(At)
	if not IsFiniteVec(AtVec) then
		return nil
	end
	const Unit = UnitOf(VecOf(Direction))
	if Unit == nil then
		return nil
	end
	const PrefVec = if PreferredUp ~= nil then VecOf(PreferredUp) else nil
	const Hint = PickHint(Unit, PrefVec, Y_AXIS, Z_AXIS)
	const Right = UnitOf(vector.cross(Unit, Hint))
	if Right == nil then
		return nil
	end
	const TrueUp = UnitOf(vector.cross(Right, Unit))
	if TrueUp == nil then
		return nil
	end
	return FromOrtho(AtVec, Right, TrueUp, -Unit)
end

--[[
Returns a `CFrame` with `position` and `current`'s rotation (falling back to `CFrame.identity` if `current` is non-finite).
Returns `nil` when `position` or the resulting frame is non-finite.
]]
@native
function CFrameHelpers.WithPosition(Current: CFrame, PositionLocal: Vector3): CFrame?
	if not IsFiniteVec(VecOf(PositionLocal)) then
		return nil
	end
	const Rotation = if CFrameHelpers.IsFinite(Current) then Current - Current.Position else CFrame.identity
	const Frame = CFrame.new(PositionLocal) * Rotation
	return if CFrameHelpers.IsFinite(Frame) then Frame else nil
end

--[[
Returns a `CFrame` keeping `current`'s finite position (defaulting to `Vector3.zero`) with YXZ Euler orientation in `degrees`.
Returns `nil` when `degrees` or the resulting frame is non-finite.
]]
@native
function CFrameHelpers.WithOrientation(Current: CFrame, Degrees: Vector3): CFrame?
	if not IsFiniteVec(VecOf(Degrees)) then
		return nil
	end
	const Origin = if IsFiniteVec(VecOf(Current.Position)) then Current.Position else Vector3.zero
	const Frame = CFrame.new(Origin)
		* CFrame.fromOrientation(math.rad(Degrees.X), math.rad(Degrees.Y), math.rad(Degrees.Z))
	return if CFrameHelpers.IsFinite(Frame) then Frame else nil
end

--[[
Reorients `current` to look along `look` while preserving its finite position (`Vector3.zero` otherwise) and hinting with `current.UpVector`.
Returns `nil` when `look` is non-finite or near-zero.
]]
@native
function CFrameHelpers.WithLook(Current: CFrame, Look: Vector3): CFrame?
	const Origin = if IsFiniteVec(VecOf(Current.Position)) then Current.Position else Vector3.zero
	return CFrameHelpers.lookAt(Origin, Look, Current.UpVector)
end

@native
const function WithAxis(Current: CFrame, Axis: Vector3, IsUp: boolean): CFrame?
	const Unit = UnitOf(VecOf(Axis))
	if Unit == nil then
		return nil
	end
	const Hint = VecOf(if IsUp then Current.RightVector else Current.UpVector)
	const Fallback = if IsUp then X_AXIS else Y_AXIS
	const Other = PickHint(Unit, Hint, Fallback, Z_AXIS)
	const Back = UnitOf(if IsUp then vector.cross(Other, Unit) else vector.cross(Unit, Other))
	if Back == nil then
		return nil
	end
	const Ortho = UnitOf(if IsUp then vector.cross(Unit, Back) else vector.cross(Back, Unit))
	if Ortho == nil then
		return nil
	end
	const Pos = VecOf(Current.Position)
	const Origin = if IsFiniteVec(Pos) then Pos else vector.zero
	return if IsUp then FromOrtho(Origin, Ortho, Unit, Back) else FromOrtho(Origin, Unit, Ortho, Back)
end

--[[
Builds an orthonormal `CFrame` keeping `current`'s finite position (`vector.zero` otherwise) with its `+X` axis aligned to `right`,
using `current.UpVector` (`+Y` / `+Z` fallback) to resolve the remaining axes. Returns `nil` when `right` is non-finite or near-zero.
]]
@native
function CFrameHelpers.WithRight(Current: CFrame, Right: Vector3): CFrame?
	return WithAxis(Current, Right, false)
end

--[[
Builds an orthonormal `CFrame` keeping `current`'s finite position (`vector.zero` otherwise) with its `+Y` axis aligned to `up`,
using `current.RightVector` (`+X` / `+Z` fallback) to resolve the remaining axes. Returns `nil` when `up` is non-finite or near-zero.
]]
@native
function CFrameHelpers.WithUp(Current: CFrame, Up: Vector3): CFrame?
	return WithAxis(Current, Up, true)
end

--[[
Constructs an orthonormal `CFrame` at `position` from `right` and an orthogonalized `up` hint via cross products.
Returns `nil` when any vector is non-finite or near-zero (`< 1e-6`), or when `right` and `up` are collinear (`|dot| > 0.9999`).
]]
@native
function CFrameHelpers.Orthonormalize(PositionLocal: Vector3, Right: Vector3, Up: Vector3): CFrame?
	const PosVec = VecOf(PositionLocal)
	if not IsFiniteVec(PosVec) then
		return nil
	end
	const RUnit = UnitOf(VecOf(Right))
	const UUnit = UnitOf(VecOf(Up))
	if RUnit == nil or UUnit == nil or math.abs(vector.dot(RUnit, UUnit)) > COLLINEAR then
		return nil
	end
	const Back = UnitOf(vector.cross(RUnit, UUnit))
	if Back == nil then
		return nil
	end
	const TrueUp = UnitOf(vector.cross(Back, RUnit))
	if TrueUp == nil then
		return nil
	end
	return FromOrtho(PosVec, RUnit, TrueUp, Back)
end

return table.freeze(CFrameHelpers)
