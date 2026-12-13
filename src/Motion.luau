--!strict
--!optimize 2
--[[
Spring and tween animations (`spring`, `tween`) stepped once per frame.

```luau
const width = Interfacer.Spring(function()
    return if open() then 300 else 0
end)
```
]]

const Clock, ColorModule, Compat, Flags, Graph, Responsive =
	require("./Clock").Clock,
	require("./Color"),
	require("./Compat"),
	require("./Flags"),
	require("./Graph"),
	require("./Responsive").Responsive
const Enum, TweenInfo, Typeof, Warn = Compat.Enum, Compat.TweenInfo, Compat.TypeOf, Compat.Warn
const RgbToOklab, Oklab_toRGB, IsHDRColor3 =
	ColorModule._internal.RgbToOklab, ColorModule._internal.Oklab_toRGB, ColorModule._internal.IsHDRColor3
const ClockLocal, Effect, IsTracking, Raw, Read, Untrack, Gi =
	Clock.Now, Graph.Effect, Graph.IsTracking, Graph.Raw, Graph.Read, Graph.Untrack, Graph._internal
const Isolate, IsDynamic, GraphRegister, SignalMT: any = Gi.Isolate, Gi.IsDynamic, Gi.Register, Gi.SignalMT
const GetSignal, SetNode = SignalMT.Get, SignalMT.Set

--- @ignore
type Reactive<T> = Graph.Reactive<T>
--- @ignore
type Unwrap<T> = Graph.Unwrap<T>
--- @ignore
type Hooks = {
	read OnObserved: (self: unknown, fn: () -> ()) -> (),
	read OnUnobserved: (self: unknown, fn: () -> ()) -> (),
}
--- @ignore
type NodeLike<T> = {
	read Peek: (self: unknown) -> T,
	read Get: (self: unknown) -> T,
	read Destroy: (self: unknown) -> (),
}
--- @ignore
export type MotionOperators<T> = {
	read __call: ((self: unknown, value: (T | NodeLike<T>)?) -> T)
		& ((self: unknown, value: T | NodeLike<T>, force: boolean) -> T),
	read __concat: Graph.OpCat,
	read __tostring: (self: unknown) -> string,
	read __unm: Graph.OpUnm,
	read __add: Graph.OpAdd,
	read __sub: Graph.OpAdd,
	read __mul: Graph.OpMul,
	read __div: Graph.OpDiv,
	read __idiv: Graph.OpDiv,
	read __mod: Graph.OpMod,
	read __pow: Graph.OpMod,
	read __lt: Graph.OpCmp,
	read __le: Graph.OpCmp,
	read __index: Hooks,
}
--[[
Reactive spring animation node created by `Interfacer.Spring`.
]]
export type Spring<T> = setmetatable<
	{
		--[[
	Reads the spring's current animated value without subscribing the caller.
	]]
		read Peek: (self: unknown) -> T,
		--[[
	Reads the spring's current animated value (`spring()` does the same) and subscribes the running reaction.
	]]
		read Get: (self: unknown) -> T,
		--[[
	Retargets the spring toward `value` from its current position (`spring(value)` does the same).
	]]
		read Set: (self: unknown, value: T | NodeLike<T>, force: boolean?) -> T,
		--[[
	Retargets the spring relative to its current target by calling `fn(target)` untracked.
	]]
		read Update: <N>(self: N, fn: ((current: T) -> T | NodeLike<T>)?) -> N,
		--[[
	Stops the spring and destroys the underlying reactive node.
	]]
		read Destroy: (self: unknown) -> (),
		--[[
	Registers `fn` to run with the spring's last value when destroyed.
	]]
		read OnDestroy: (self: unknown, fn: (oldValue: T) -> ()) -> (),
		--[[
	Adds `delta` to the spring's current velocity without changing its target.
	]]
		read Impulse: (self: unknown, delta: T | NodeLike<T>) -> (),
		--[[
	Replaces the spring's velocity outright without changing its target.
	]]
		read SetVelocity: (self: unknown, velocity: T | NodeLike<T>) -> (),
		--[[
	Sets the spring's current animated value immediately without altering its target or velocity.
	]]
		read SetCurrent: (self: unknown, value: T | NodeLike<T>) -> (),
		--[[
	Jumps both the target and current value to `value` (or the current target when omitted) and zeroes velocity.
	]]
		read Snap: <N>(self: N, value: (T | NodeLike<T>)?) -> N,
		--- @ignore
		read __fluxProp: T,
	},
	MotionOperators<T>
>

--[[
Reactive tween animation node created by `Interfacer.Tween`.
]]
export type Tween<T> = setmetatable<
	{
		--[[
	Reads the tween's current animated value without subscribing the caller.
	]]
		read Peek: (self: unknown) -> T,
		--[[
	Reads the tween's current animated value (`tween()` does the same) and subscribes the running reaction.
	]]
		read Get: (self: unknown) -> T,
		--[[
	Retargets the tween toward `value` from its current position (`tween(value)` does the same).
	]]
		read Set: (self: unknown, value: T | NodeLike<T>, force: boolean?) -> T,
		--[[
	Retargets the tween relative to its current target by calling `fn(target)` untracked.
	]]
		read Update: <N>(self: N, fn: ((current: T) -> T | NodeLike<T>)?) -> N,
		--[[
	Stops the tween and destroys the underlying reactive node.
	]]
		read Destroy: (self: unknown) -> (),
		--[[
	Registers `fn` to run with the tween's last value when destroyed.
	]]
		read OnDestroy: (self: unknown, fn: (oldValue: T) -> ()) -> (),
		--[[
	Jumps both the target and current value to `value` (or the current target when omitted) and stops the tween.
	]]
		read Snap: <N>(self: N, value: (T | NodeLike<T>)?) -> N,
		--- @ignore
		read __fluxProp: T,
	},
	MotionOperators<T>
>

--[[
Table configuration accepted by `Interfacer.Tween` in place of a Roblox `TweenInfo` (also works outside Roblox).
Non-finite (`math.huge` or `NaN`) and negative `DelayTime` values are sanitized to `0`.
]]
export type TweenConfig = {
	Time: number?,
	EasingStyle: (Enum.EasingStyle | string)?,
	EasingDirection: (Enum.EasingDirection | string)?,
	RepeatCount: number?,
	Reverses: boolean?,
	DelayTime: number?,
	ReducedMotion: boolean?,
}
--- @ignore
export type Curve = (alpha: number) -> number
--- @ignore
export type Motion = { [string]: any }
--- @ignore
export type EngineSpring = Motion
--- @ignore
export type EngineTween = Motion
--- @ignore
type PendingSpec = { [string]: any }

const Round, Math_max, Math_abs, Math_clamp, Sin, Cos, Sqrt, Exp, Pi =
	math.round, math.max, math.abs, math.clamp, math.sin, math.cos, math.sqrt, math.exp, math.pi
const UDim_new: any, UDim2_new: any, Vector2_new: any, Vector3_new: any =
	if Compat.UDim then Compat.UDim.new else nil,
	if Compat.UDim2 then Compat.UDim2.new else nil,
	if Compat.Vector2 then Compat.Vector2.new else nil,
	if Compat.Vector3 then Compat.Vector3.new else nil
const KIND_OTHER, KIND_NUMBER, KIND_UDIM2, KIND_COLOR3, KIND_VECTOR, KIND_VECTOR2, KIND_VECTOR3, KIND_UDIM, KIND_CFRAME =
	0, 1, 2, 3, 4, 5, 6, 7, 8
const TYPE_KIND: { [string]: number } =
	{ Number = 1, UDim2 = 2, Color3 = 3, Vector = 4, Vector2 = 5, Vector3 = 6, UDim = 7, CFrame = 8 }
const SeqScratch: { any } = {}
const function AlignQuat(Ref: { number }, Arr: { number })
	if Ref[4] * Arr[4] + Ref[5] * Arr[5] + Ref[6] * Arr[6] + Ref[7] * Arr[7] < 0 then
		Arr[4], Arr[5], Arr[6], Arr[7] = -Arr[4], -Arr[5], -Arr[6], -Arr[7]
	end
end
const function PackCFrameVelocity(TLocal: { number }, V: CFrame, Cur: { number })
	table.clear(TLocal)
	const Axis, Angle = V:ToAxisAngle()
	TLocal[1], TLocal[2], TLocal[3] = V.X, V.Y, V.Z
	if Angle < 1e-6 then
		TLocal[4], TLocal[5], TLocal[6], TLocal[7] = 0, 0, 0, 0
		return
	end
	const Ox, Oy, Oz, Qx, Qy, Qz, Qw = Axis.X * Angle, Axis.Y * Angle, Axis.Z * Angle, Cur[4], Cur[5], Cur[6], Cur[7]
	TLocal[4], TLocal[5], TLocal[6], TLocal[7] =
		0.5 * (Ox * Qw + Oy * Qz - Oz * Qy),
		0.5 * (-Ox * Qz + Oy * Qw + Oz * Qx),
		0.5 * (Ox * Qy - Oy * Qx + Oz * Qw),
		0.5 * (-Ox * Qx - Oy * Qy - Oz * Qz)
end
const function UnpackSeq(TLocal: { number }, Stride: number, IsColor: boolean): any
	const Count = #TLocal // Stride
	table.clear(SeqScratch)
	local Previous = 0
	for Index = 1, Count do
		const BLocal = (Index - 1) * Stride
		Previous = if Index == 1 then 0 elseif Index == Count then 1 else Math_clamp(TLocal[BLocal + 1], Previous, 1)
		SeqScratch[Index] = if IsColor
			then (Compat.ColorSequenceKeypoint :: any).new(
				Previous,
				Oklab_toRGB(TLocal[BLocal + 2], TLocal[BLocal + 3], TLocal[BLocal + 4], true)
			)
			else (Compat.NumberSequenceKeypoint :: any).new(
				Previous,
				TLocal[BLocal + 2],
				Math_max(TLocal[BLocal + 3], 0)
			)
	end
	const Result = if IsColor
		then (Compat.ColorSequence :: any).new(SeqScratch)
		else (Compat.NumberSequence :: any).new(SeqScratch)
	table.clear(SeqScratch)
	return Result
end
const function Pack(TLocal: { number }, V: any, Ts: string): { number }
	table.clear(TLocal)
	if Ts == "number" then
		TLocal[1] = V
	elseif Ts == "UDim2" then
		TLocal[1], TLocal[2], TLocal[3], TLocal[4] = V.X.Scale, V.X.Offset, V.Y.Scale, V.Y.Offset
	elseif Ts == "Color3" then
		TLocal[1], TLocal[2], TLocal[3] = RgbToOklab(V)
	elseif Ts == "Vector2" then
		TLocal[1], TLocal[2] = V.X, V.Y
	elseif Ts == "Vector3" then
		TLocal[1], TLocal[2], TLocal[3] = V.X, V.Y, V.Z
	elseif Ts == "vector" then
		TLocal[1], TLocal[2], TLocal[3] = V.x, V.y, V.z
	elseif Ts == "UDim" then
		TLocal[1], TLocal[2] = V.Scale, V.Offset
	elseif Ts == "CFrame" then
		const Axis, Angle = V:ToAxisAngle()
		const S = if Angle < 1e-6 then 0 else Sin(Angle * 0.5)
		TLocal[1], TLocal[2], TLocal[3], TLocal[4], TLocal[5], TLocal[6], TLocal[7] =
			V.X, V.Y, V.Z, Axis.X * S, Axis.Y * S, Axis.Z * S, if Angle < 1e-6 then 1 else Cos(Angle * 0.5)
	elseif Ts == "Rect" then
		TLocal[1], TLocal[2], TLocal[3], TLocal[4] = V.Min.X, V.Min.Y, V.Max.X, V.Max.Y
	elseif Ts == "NumberRange" then
		TLocal[1], TLocal[2] = V.Min, V.Max
	elseif Ts == "ColorSequence" then
		for Index, Key in V.Keypoints do
			const BLocal = (Index - 1) * 4
			TLocal[BLocal + 1], TLocal[BLocal + 2], TLocal[BLocal + 3], TLocal[BLocal + 4] =
				Key.Time, RgbToOklab(Key.Value)
		end
	elseif Ts == "ColorSequenceKeypoint" then
		TLocal[1], TLocal[2], TLocal[3], TLocal[4] = V.Time, RgbToOklab(V.Value)
	elseif Ts == "NumberSequence" then
		for Index, Key in V.Keypoints do
			const BLocal = (Index - 1) * 3
			TLocal[BLocal + 1], TLocal[BLocal + 2], TLocal[BLocal + 3] = Key.Time, Key.Value, Key.Envelope
		end
	elseif Ts == "NumberSequenceKeypoint" then
		TLocal[1], TLocal[2], TLocal[3] = V.Time, V.Value, V.Envelope
	end
	return TLocal
end
const function UnpackTyped(Ts: string, TLocal: { number }, M: Motion?): any
	if Ts == "number" then
		return TLocal[1]
	elseif Ts == "UDim2" then
		return UDim2_new(TLocal[1], Round(TLocal[2]), TLocal[3], Round(TLocal[4]))
	elseif Ts == "Color3" then
		return Oklab_toRGB(TLocal[1], TLocal[2], TLocal[3], not (M ~= nil and M.Hdr == true))
	elseif Ts == "Vector2" then
		return Vector2_new(TLocal[1], TLocal[2])
	elseif Ts == "Vector3" then
		return Vector3_new(TLocal[1], TLocal[2], TLocal[3])
	elseif Ts == "vector" then
		return vector.create(TLocal[1], TLocal[2], TLocal[3])
	elseif Ts == "UDim" then
		return UDim_new(TLocal[1], Round(TLocal[2]))
	elseif Ts == "CFrame" then
		const Qx, Qy, Qz, Qw = TLocal[4], TLocal[5], TLocal[6], TLocal[7]
		const Length, CfNew: any = Sqrt(Qx * Qx + Qy * Qy + Qz * Qz + Qw * Qw), (Compat.CFrame :: any).new
		return if Length < 1e-6
			then CfNew(TLocal[1], TLocal[2], TLocal[3])
			else CfNew(TLocal[1], TLocal[2], TLocal[3], Qx / Length, Qy / Length, Qz / Length, Qw / Length)
	elseif Ts == "Rect" then
		return (Compat.Rect :: any).new(TLocal[1], TLocal[2], TLocal[3], TLocal[4])
	elseif Ts == "NumberRange" then
		return (Compat.NumberRange :: any).new(TLocal[1], Math_max(TLocal[1], TLocal[2]))
	elseif Ts == "ColorSequence" then
		return UnpackSeq(TLocal, 4, true)
	elseif Ts == "ColorSequenceKeypoint" then
		return (Compat.ColorSequenceKeypoint :: any).new(
			Math_clamp(TLocal[1], 0, 1),
			Oklab_toRGB(TLocal[2], TLocal[3], TLocal[4], true)
		)
	elseif Ts == "NumberSequence" then
		return UnpackSeq(TLocal, 3, false)
	end
	return (Compat.NumberSequenceKeypoint :: any).new(Math_clamp(TLocal[1], 0, 1), TLocal[2], Math_max(TLocal[3], 0))
end

const Unpackers: { [string]: ({ number }, Motion?) -> any } = {}
const function GetUnpacker(Ts: string): ({ number }, Motion?) -> any
	local Callback = Unpackers[Ts]
	if Callback == nil then
		Callback = function(TLocal: { number }, M: Motion?): any
			return UnpackTyped(Ts, TLocal, M)
		end
		Unpackers[Ts] = Callback
	end
	return Callback
end
const UnpackNumber = GetUnpacker("number")
const BACK = 1.70158
const function BounceOut(TLocal: number): number
	const D = if TLocal < 1 / 2.75
		then 0
		elseif TLocal < 2 / 2.75 then 1.5 / 2.75
		elseif TLocal < 2.5 / 2.75 then 2.25 / 2.75
		else 2.625 / 2.75
	const O = if TLocal < 1 / 2.75
		then 0
		elseif TLocal < 2 / 2.75 then 0.75
		elseif TLocal < 2.5 / 2.75 then 0.9375
		else 0.984375
	const U = TLocal - D
	return 7.5625 * U * U + O
end
@native
const function EvalEaseIn(Id: number, TLocal: number): number
	if Id == 1 then
		return TLocal
	elseif Id == 4 then
		return TLocal * TLocal * TLocal
	elseif Id == 3 then
		return TLocal * TLocal
	elseif Id == 2 then
		return 1 - Cos(TLocal * Pi * 0.5)
	elseif Id == 5 then
		const T2 = TLocal * TLocal
		return T2 * T2
	elseif Id == 6 then
		const T2 = TLocal * TLocal
		return T2 * T2 * TLocal
	elseif Id == 7 then
		return if TLocal == 0 then 0 else 2 ^ (10 * TLocal - 10)
	elseif Id == 8 then
		return 1 - Sqrt(1 - TLocal * TLocal)
	elseif Id == 9 then
		return TLocal * TLocal * ((BACK + 1) * TLocal - BACK)
	elseif Id == 10 then
		return 1 - BounceOut(1 - TLocal)
	end
	return if TLocal == 0 or TLocal == 1 then TLocal else 2 ^ (-10 * (1 - TLocal)) * Cos(6.5 * Pi * (1 - TLocal))
end
const Styles: { [any]: { [any]: Curve } } = {}
const EasingDirectionLocal: any, EasingStyleLocal: any =
	if Enum then Enum.EasingDirection else nil, if Enum then Enum.EasingStyle else nil
for Id, NameLocal in
	{ "Linear", "Sine", "Quad", "Cubic", "Quart", "Quint", "Exponential", "Circular", "Back", "Bounce", "Elastic" }
do
	const EaseIn: Curve = function(TLocal)
		return EvalEaseIn(Id, TLocal)
	end
	const EaseOut: Curve = if Id == 1
		then EaseIn
		elseif Id == 10 then BounceOut
		else function(TLocal)
			return 1 - EvalEaseIn(Id, 1 - TLocal)
		end
	const EaseInOut: Curve = if Id == 1
		then EaseIn
		else function(TLocal)
			return if TLocal < 0.5 then EvalEaseIn(Id, 2 * TLocal) * 0.5 else (1 + EaseOut(2 * TLocal - 1)) * 0.5
		end
	const ByDir: { [any]: Curve } = { In = EaseIn, Out = EaseOut, InOut = EaseInOut }
	if EasingDirectionLocal then
		ByDir[EasingDirectionLocal.In], ByDir[EasingDirectionLocal.Out], ByDir[EasingDirectionLocal.InOut], Styles[EasingStyleLocal[NameLocal]] =
			EaseIn, EaseOut, EaseInOut, ByDir
	end
	Styles[NameLocal] = ByDir
end
const function GetName(XLocal: any): any
	return XLocal.Name
end
const function ItemKey(Item: any): any
	const TLocal = type(Item)
	if TLocal == "userdata" or TLocal == "table" then
		const Succeeded, Count = pcall(GetName, Item)
		return if Succeeded then Count else nil
	end
	return if TLocal == "string" then Item else nil
end
const function ResolveCurve(Style: any, Direction: any): Curve
	const ByDir = Styles[Style] or Styles[ItemKey(Style)]
	if ByDir == nil then
		error(`Unknown EasingStyle {tostring(Style)}`, 3)
	end
	const CurveLocal = ByDir[Direction] or ByDir[ItemKey(Direction)]
	if CurveLocal == nil then
		error(`Unknown EasingDirection {tostring(Direction)}`, 3)
	end
	return CurveLocal
end
--- @ignore
const Easing = table.freeze({
	Curve = ResolveCurve,
	Get = function(Alpha: number, Style: any, Direction: any): number
		return ResolveCurve(Style, Direction)(Math_clamp(Alpha, 0, 1))
	end,
})

const TYPE_TWEEN, TYPE_SPRING, EPSILON, TIME_EPSILON = 1, 2, 1e-4, 1e-9
const ActiveSprings: { EngineSpring }, SpNode: { any }, SpVal: { { number } }, SpTar: { { number } }, SpVel: { { number } } =
	{}, {}, {}, {}, {}
const SpFreq: { number }, SpDamp: { number }, SpKind: { number }, SpCnt: { number } = {}, {}, {}, {}
const ActiveSpringIdx: { [EngineSpring]: number }, ActiveTweens: { EngineTween }, TwNode: { any }, ActiveTweenIdx: { [EngineTween]: number } =
	{}, {}, {}, {}
const SnapBuf, TempArray = { 0, 0, 0, 0, 0, 0, 0 }, { 0, 0, 0, 0, 0, 0, 0 }
local ActiveSpringN, LastClock: number?, WakeHook: (() -> ())?, RmWatcher: Graph.Node<any>? = 0, nil, nil, nil
local SnapAllReducedMotion: () -> ()

const function CopyArr(Destination: { number }, Source: { number }, Count: number)
	table.clear(Destination)
	table.move(Source, 1, Count, 1, Destination)
end
const function IsReducedMotion(Override: boolean?): boolean
	return if Override ~= nil then Override else (Flags.ReducedMotion and Responsive.ReducedMotion:Peek() == true)
end
const function ReleaseRmWatcherIfIdle()
	if RmWatcher ~= nil and ActiveSpringN == 0 and #ActiveTweens == 0 then
		const W = RmWatcher
		RmWatcher = nil
		W:Destroy()
	end
end
const function SanitizeNum(V: any, MinVal: number, Fb: number): number
	return if type(V) == "number" and V == V and Math_abs(V) ~= math.huge then Math_max(V, MinVal) else Fb
end
const function OnActivate(First: boolean)
	if not First then
		return
	end
	RmWatcher = RmWatcher
		or Isolate(Effect, function()
			if Responsive.ReducedMotion() and Flags.ReducedMotion then
				SnapAllReducedMotion()
			end
		end)
	if WakeHook ~= nil then
		WakeHook()
	end
end
const function ActivateSpring(S: EngineSpring, NodeLocal: any?)
	const Existing = ActiveSpringIdx[S]
	if Existing ~= nil then
		SpFreq[Existing], SpDamp[Existing], SpCnt[Existing] = S.Frequency, S.Damping, S.Count
		if NodeLocal ~= nil then
			SpNode[Existing] = NodeLocal
		end
		return
	end
	ActiveSpringN += 1
	const Index = ActiveSpringN
	ActiveSprings[Index], ActiveSpringIdx[S], SpNode[Index], SpVal[Index], SpTar[Index], SpVel[Index], SpFreq[Index], SpDamp[Index], SpKind[Index], SpCnt[Index] =
		S,
		Index,
		if NodeLocal ~= nil then NodeLocal else S.Node,
		S.Value,
		S.Target,
		S.Vel,
		S.Frequency,
		S.Damping,
		S.Kind,
		S.Count
	OnActivate(ActiveSpringN == 1 and #ActiveTweens == 0)
end
const function DeactivateSpring(S: EngineSpring)
	const Idx = ActiveSpringIdx[S]
	if Idx == nil then
		return
	end
	const Count = ActiveSpringN
	ActiveSpringN = Count - 1
	if Idx < Count then
		const Last = ActiveSprings[Count]
		ActiveSprings[Idx], ActiveSpringIdx[Last] = Last, Idx
		SpNode[Idx], SpVal[Idx], SpTar[Idx], SpVel[Idx], SpFreq[Idx], SpDamp[Idx], SpKind[Idx], SpCnt[Idx] =
			SpNode[Count],
			SpVal[Count],
			SpTar[Count],
			SpVel[Count],
			SpFreq[Count],
			SpDamp[Count],
			SpKind[Count],
			SpCnt[Count]
	end
	ActiveSprings[Count], SpNode[Count], SpVal[Count], SpTar[Count], SpVel[Count], ActiveSpringIdx[S] =
		nil :: any, nil, nil :: any, nil :: any, nil :: any, nil
	ReleaseRmWatcherIfIdle()
end
const function ActivateTween(Tw: EngineTween, NodeLocal: any?)
	const Existing = ActiveTweenIdx[Tw]
	if Existing ~= nil then
		if NodeLocal ~= nil then
			TwNode[Existing] = NodeLocal
		end
		return
	end
	const Idx = #ActiveTweens + 1
	ActiveTweens[Idx], TwNode[Idx], ActiveTweenIdx[Tw] = Tw, if NodeLocal ~= nil then NodeLocal else Tw.Node, Idx
	OnActivate(Idx == 1 and ActiveSpringN == 0)
end
const function DeactivateTween(Tw: EngineTween)
	const Idx = ActiveTweenIdx[Tw]
	if Idx == nil then
		return
	end
	const Count = #ActiveTweens
	if Idx < Count then
		const Last = ActiveTweens[Count]
		ActiveTweens[Idx], TwNode[Idx], ActiveTweenIdx[Last] = Last, TwNode[Count], Idx
	end
	ActiveTweens[Count], TwNode[Count], ActiveTweenIdx[Tw] = nil :: any, nil, nil
	ReleaseRmWatcherIfIdle()
end

const DEFAULT_TWEEN_INFO: any = if TweenInfo ~= nil and Enum ~= nil
	then TweenInfo.new(0.3, Enum.EasingStyle.Cubic, Enum.EasingDirection.InOut)
	else table.freeze({
		Time = 0.3,
		EasingStyle = "Cubic",
		EasingDirection = "InOut",
		RepeatCount = 0,
		Reverses = false,
		DelayTime = 0,
	})
const TI_KEYS = { "Time", "EasingStyle", "EasingDirection", "RepeatCount", "Reverses", "DelayTime", "reducedMotion" }
const function SameTweenInfo(ALocal: any, BLocal: any): boolean
	if ALocal == BLocal then
		return true
	end
	for _, Key in TI_KEYS do
		if ALocal[Key] ~= BLocal[Key] then
			return false
		end
	end
	return true
end
const function SetMotionVelocity(Sp: EngineSpring, Arr: { number }, Add: boolean, NodeLocal: any?)
	if #Arr ~= Sp.Count then
		return
	end
	const Vel = Sp.Vel
	for Index = 1, Sp.Count do
		Vel[Index] = if Add then Vel[Index] + Arr[Index] else Arr[Index]
	end
	ActivateSpring(Sp, NodeLocal)
end
--- @ignore
const Engine: any = {
	Now = 0,
	DEFAULT_TWEEN_INFO = DEFAULT_TWEEN_INFO,
	IsActive = function(M: Motion): boolean
		return ActiveSpringIdx[M] ~= nil or ActiveTweenIdx[M] ~= nil
	end,
	HasActive = function(): boolean
		return ActiveSpringN > 0 or #ActiveTweens > 0
	end,
	SetWake = function(Callback: (() -> ())?)
		WakeHook = Callback
	end,
	Destroy = function(M: Motion)
		DeactivateSpring(M)
		DeactivateTween(M)
		table.clear(M)
	end,
}
const function NewBase(KindType: number, CountLocal: number, Ts: string, NodeLocal: any): Motion
	return {
		Type = KindType,
		Kind = TYPE_KIND[Ts] or KIND_OTHER,
		Count = CountLocal,
		Node = NodeLocal,
		TypeString = Ts,
		Unpack = GetUnpacker(Ts),
		Target = table.create(CountLocal, 0),
		Value = table.create(CountLocal, 0),
	}
end
const function NormalizeTweenInfo(Info: any): any
	if Info == nil then
		return DEFAULT_TWEEN_INFO
	end
	const Rc = Info.RepeatCount
	return {
		Time = SanitizeNum(Info.Time, 0, DEFAULT_TWEEN_INFO.Time),
		EasingStyle = Info.EasingStyle or DEFAULT_TWEEN_INFO.EasingStyle,
		EasingDirection = Info.EasingDirection or DEFAULT_TWEEN_INFO.EasingDirection,
		RepeatCount = if type(Rc) ~= "number" or Rc ~= Rc then 0 elseif Rc < 0 then -1 else math.floor(Rc),
		Reverses = Info.Reverses == true,
		DelayTime = SanitizeNum(Info.DelayTime, 0, 0),
		ReducedMotion = if type(Info) == "table" then Info.ReducedMotion else nil,
	}
end
function Engine.SetupSpring(S: EngineSpring, Freq: number?, Damp: number?, Activate: boolean?, NodeLocal: any?)
	S.Frequency, S.Damping = SanitizeNum(Freq, EPSILON, 1), SanitizeNum(Damp, EPSILON, 1)
	const Idx = ActiveSpringIdx[S]
	if Idx ~= nil then
		SpFreq[Idx], SpDamp[Idx] = S.Frequency, S.Damping
	elseif Activate ~= false then
		ActivateSpring(S, NodeLocal)
	end
end
function Engine.SetupTween(
	Tw: EngineTween,
	TweenInfoLocal: (TweenInfo | TweenConfig)?,
	Activate: boolean?,
	NodeLocal: any?
)
	const Info = NormalizeTweenInfo(TweenInfoLocal)
	const Dly = Math_max(Info.DelayTime, 0)
	Tw.Info, Tw.Ease, Tw.Elapsed, Tw.StartTime, Tw.RepeatsLeft, Tw.Reversing, Tw.ReducedMotion =
		Info,
		ResolveCurve(Info.EasingStyle, Info.EasingDirection),
		-Dly,
		Dly,
		Info.RepeatCount,
		false,
		Info.ReducedMotion
	if Activate ~= false then
		table.move(Tw.Value, 1, #Tw.Value, 1, Tw.Start)
		ActivateTween(Tw, NodeLocal)
	end
end
function Engine.NewSpring(
	CountLocal: number,
	Ts: string,
	NodeLocal: any,
	Freq: number?,
	Damp: number?,
	Rm: boolean?
): EngineSpring
	const S = NewBase(TYPE_SPRING, CountLocal, Ts, NodeLocal)
	S.Vel, S.ReducedMotion = table.create(CountLocal, 0), Rm
	Engine.SetupSpring(S, Freq, Damp, false)
	return S
end
function Engine.NewTween(
	CountLocal: number,
	Ts: string,
	NodeLocal: any,
	TweenInfoLocal: (TweenInfo | TweenConfig)?
): EngineTween
	const Tw = NewBase(TYPE_TWEEN, CountLocal, Ts, NodeLocal)
	Tw.Start = table.create(CountLocal, 0)
	Engine.SetupTween(Tw, TweenInfoLocal, false)
	return Tw
end
function Engine.Snap(M: Motion, Arr: { number })
	const Count = #Arr
	CopyArr(M.Target, Arr, Count)
	CopyArr(M.Value, Arr, Count)
	M.Q1, M.Q2, M.Q3, M.Q4, M.Count = nil, nil, nil, nil, Count
	if M.Type == TYPE_TWEEN then
		CopyArr(M.Start, Arr, Count)
		M.Reversing, M.RepeatsLeft, M.StartHdr, M.Elapsed = false, 0, M.Hdr, 0
		DeactivateTween(M)
	else
		table.clear(M.Vel)
		for Index = 1, Count do
			M.Vel[Index] = 0
		end
		DeactivateSpring(M)
	end
end

const function SnapMotionToTarget(M: Motion, Arr: { number }?, Force: boolean?, Direct: boolean?, NodeLocal: any?)
	local Source = Arr
	if not Direct and M.Type == TYPE_TWEEN and M.Info.Reverses == true then
		CopyArr(SnapBuf, M.Start, M.Count)
		if M.Kind == KIND_COLOR3 then
			M.TargetHdr, M.Hdr = M.StartHdr == true, M.StartHdr == true
		end
		Source = SnapBuf
	else
		if Source == nil then
			CopyArr(SnapBuf, M.Target, M.Count)
			Source = SnapBuf
		end
		if M.Kind == KIND_COLOR3 and M.TargetHdr ~= nil then
			M.Hdr = M.TargetHdr
		end
	end
	Engine.Snap(M, Source :: { number })
	SetNode(if NodeLocal ~= nil then NodeLocal else M.Node, M.Unpack(M.Value, M), Force)
end
function Engine.SetTarget(M: Motion, Arr: { number }, Force: boolean?, NodeLocal: any?)
	const Count = #Arr
	if Count ~= M.Count or IsReducedMotion(M.ReducedMotion) then
		SnapMotionToTarget(M, Arr, Force, Count ~= M.Count, NodeLocal)
		return
	elseif M.Kind == KIND_CFRAME then
		AlignQuat(M.Value, Arr)
	end
	const Target = M.Target
	local Changed = false
	for Index = 1, Count do
		if Target[Index] ~= Arr[Index] then
			Changed, Target[Index] = true, Arr[Index]
		end
	end
	if not Changed and not Force then
		return
	elseif M.Type == TYPE_TWEEN then
		const WasActive = ActiveTweenIdx[M] ~= nil
		table.move(M.Value, 1, Count, 1, M.Start)
		if M.Kind == KIND_COLOR3 and (WasActive or M.StartHdr == nil) then
			M.StartHdr = M.Hdr == true and IsHDRColor3(M.Unpack(M.Start, M))
		end
		const Dly = if WasActive then 0 else Math_max(M.Info.DelayTime, 0)
		M.Elapsed, M.StartTime, M.RepeatsLeft, M.Reversing = -Dly, Dly, M.Info.RepeatCount, false
		ActivateTween(M, NodeLocal)
	else
		ActivateSpring(M, NodeLocal)
	end
end
const function CompleteTween(Tw: EngineTween, ReversesLocal: boolean)
	DeactivateTween(Tw)
	const Source = if ReversesLocal then Tw.Start else Tw.Target
	table.move(Source, 1, #Source, 1, Tw.Value)
	if ReversesLocal then
		table.move(Source, 1, #Source, 1, Tw.Target)
	end
	if Tw.Kind == KIND_COLOR3 then
		const H = if ReversesLocal then Tw.StartHdr == true else Tw.TargetHdr == true
		Tw.StartHdr, Tw.TargetHdr, Tw.Hdr = H, H, H
	end
end
@native
const function LerpTween(Tw: EngineTween, TLocal: number): boolean
	const ValueLocal, Target, StartArr = Tw.Value, Tw.Target, Tw.Start
	for Index = 1, Tw.Count do
		ValueLocal[Index] = StartArr[Index] + (Target[Index] - StartArr[Index]) * TLocal
	end
	return true
end
@native
const function StepTween(Tw: EngineTween, DeltaTime: number): boolean
	local Elapsed = Tw.Elapsed + DeltaTime
	Tw.Elapsed = Elapsed
	if Elapsed ~= Elapsed or Elapsed < -TIME_EPSILON then
		return false
	end
	const TInfo = Tw.Info
	const Duration, Delay, ReversesLocal = TInfo.Time, Math_max(TInfo.DelayTime, 0), TInfo.Reverses == true
	const EndSrc = if ReversesLocal then Tw.Start else Tw.Target
	if not (Elapsed < math.huge) then
		if Tw.RepeatsLeft >= 0 then
			CompleteTween(Tw, ReversesLocal)
		else
			Tw.Elapsed = 0
			table.move(EndSrc, 1, #EndSrc, 1, Tw.Value)
		end
		return true
	elseif Duration <= 0 and Delay <= 0 then
		if Tw.RepeatsLeft >= 0 then
			CompleteTween(Tw, ReversesLocal)
			return true
		end
		Tw.Elapsed = 0
		const Alpha = if ReversesLocal and Tw.Reversing then 0 else 1
		Tw.Reversing = if ReversesLocal then not Tw.Reversing else Tw.Reversing
		return LerpTween(Tw, Alpha)
	end
	local Alpha: number
	if Duration > 0 and Elapsed < Duration - TIME_EPSILON then
		Tw.Reversing, Alpha = false, Elapsed / Duration
	else
		const CycleActive = if Duration > 0 then Duration * (if ReversesLocal then 2 else 1) else 0
		const CycleStride = CycleActive + Delay
		if Tw.RepeatsLeft >= 0 and Elapsed >= Tw.RepeatsLeft * CycleStride + CycleActive - TIME_EPSILON then
			CompleteTween(Tw, ReversesLocal)
			return true
		end
		local Full = if Elapsed >= CycleStride - TIME_EPSILON
			then math.floor((Elapsed + TIME_EPSILON) / CycleStride)
			else 0
		if Full > 0 then
			if Tw.RepeatsLeft >= 0 then
				Full = math.min(Full, Tw.RepeatsLeft)
				Tw.RepeatsLeft -= Full
			end
			Elapsed -= Full * CycleStride
			Tw.Elapsed, Tw.StartTime = Elapsed, Tw.StartTime + Full * CycleStride
		end
		if Duration <= 0 then
			table.move(EndSrc, 1, #EndSrc, 1, Tw.Value)
			return true
		elseif Elapsed < Duration - TIME_EPSILON then
			Tw.Reversing, Alpha = false, Math_max(Elapsed / Duration, 0)
		elseif ReversesLocal and Elapsed < CycleActive - TIME_EPSILON then
			Tw.Reversing, Alpha = true, Math_max((Elapsed - Duration) / Duration, 0)
		else
			Tw.RepeatsLeft = if Tw.RepeatsLeft >= 0 then Tw.RepeatsLeft - 1 else Tw.RepeatsLeft
			Tw.Reversing, Tw.Elapsed, Tw.StartTime = false, Elapsed - CycleStride, Tw.StartTime + CycleStride
			table.move(EndSrc, 1, #EndSrc, 1, Tw.Value)
			return true
		end
	end
	return LerpTween(Tw, Tw.Ease(Math_clamp(if Tw.Reversing then 1 - Alpha else Alpha, 0, 1)))
end
const function SnapList(Source: { any }, Nodes: { any }, Count: number, IdxMap: { [any]: number })
	if Count > 0 then
		const List = table.move(Source, 1, Count, 1, table.create(Count))
		const NodeList = table.move(Nodes, 1, Count, 1, table.create(Count))
		for Index = 1, Count do
			if IdxMap[List[Index]] ~= nil and List[Index].ReducedMotion ~= false then
				SnapMotionToTarget(List[Index], nil, nil, nil, NodeList[Index])
			end
		end
	end
end
function SnapAllReducedMotion()
	SnapList(ActiveSprings, SpNode, ActiveSpringN, ActiveSpringIdx)
	SnapList(ActiveTweens, TwNode, #ActiveTweens, ActiveTweenIdx)
end

@native
const function EmitMotionValue(M: Motion, Kind: number, V: { number }, NodeLocal: any)
	if Kind == KIND_NUMBER and M.Unpack == UnpackNumber then
		SetNode(NodeLocal, V[1])
	elseif Kind == KIND_UDIM2 then
		const ALocal, BLocal, C, D = V[1], Round(V[2]), V[3], Round(V[4])
		if M.Q1 ~= ALocal or M.Q2 ~= BLocal or M.Q3 ~= C or M.Q4 ~= D then
			const Diff = M.Q1 ~= nil
			M.Q1, M.Q2, M.Q3, M.Q4 = ALocal, BLocal, C, D
			SetNode(NodeLocal, UDim2_new(ALocal, BLocal, C, D), Diff)
		end
	elseif Kind == KIND_COLOR3 then
		const Col = Oklab_toRGB(V[1], V[2], V[3], M.Hdr ~= true)
		const RLocal, GLocal, BLocal = Col.R, Col.G, Col.B
		if M.Q1 ~= RLocal or M.Q2 ~= GLocal or M.Q3 ~= BLocal then
			const Diff = M.Q1 ~= nil
			M.Q1, M.Q2, M.Q3 = RLocal, GLocal, BLocal
			SetNode(NodeLocal, Col, Diff)
		end
	elseif Kind == KIND_VECTOR then
		SetNode(NodeLocal, vector.create(V[1], V[2], V[3]))
	elseif Kind == KIND_VECTOR2 or Kind == KIND_UDIM then
		const ALocal, BLocal = V[1], if Kind == KIND_UDIM then Round(V[2]) else V[2]
		if M.Q1 ~= ALocal or M.Q2 ~= BLocal then
			const Diff = M.Q1 ~= nil
			M.Q1, M.Q2 = ALocal, BLocal
			SetNode(
				NodeLocal,
				if Kind == KIND_UDIM then UDim_new(ALocal, BLocal) else Vector2_new(ALocal, BLocal),
				Diff
			)
		end
	elseif Kind == KIND_VECTOR3 then
		const ALocal, BLocal, C = V[1], V[2], V[3]
		if M.Q1 ~= ALocal or M.Q2 ~= BLocal or M.Q3 ~= C then
			const Diff = M.Q1 ~= nil
			M.Q1, M.Q2, M.Q3 = ALocal, BLocal, C
			SetNode(NodeLocal, Vector3_new(ALocal, BLocal, C), Diff)
		end
	else
		SetNode(NodeLocal, M.Unpack(V, M))
	end
end
@native
const function SpringMatrix(F: number, D: number, DeltaTime: number): (number, number, number, number)
	const W = math.tau * F
	if D <= 1 then
		const DrDt = W * D * DeltaTime
		if not (DrDt < 745) then
			return 0, 0, 0, 0
		elseif D == 1 then
			const E = Exp(-DrDt)
			return (1 + DrDt) * E, DeltaTime * E, -W * DrDt * E, (1 - DrDt) * E
		end
		const Wd, E = W * Sqrt(1 - D * D), Exp(-DrDt)
		const Phase = Wd * DeltaTime
		if not (Phase < 1e15) then
			return 0, 0, 0, 0
		end
		const ECos, ESinInvWd = E * Cos(Phase), E * Sin(Phase) / Wd
		return ECos + (W * D) * ESinInvWd, ESinInvWd, -(W * W) * ESinInvWd, ECos - (W * D) * ESinInvWd
	end
	const DPlusS = D + (if D > 1e8 then D else Sqrt(D * D - 1))
	if not (DPlusS < math.huge) then
		return 1, 0, 0, 0
	end
	const R1, R2 = -W / DPlusS, -W * DPlusS
	const R1Dt = R1 * DeltaTime
	if not (R1Dt > -745) then
		return 0, 0, 0, 0
	end
	const E1, R2Dt, InvDP = Exp(R1Dt), R2 * DeltaTime, 1 / DPlusS
	const E2, Ratio = if R2Dt > -745 then Exp(R2Dt) else 0, InvDP * InvDP
	const InvDen = 1 / (1 - Ratio)
	return (E1 - Ratio * E2) * InvDen,
		if R2 > -1e300 then (E2 - E1) / (R2 * (1 - Ratio)) else 0,
		R1 * (E1 - E2) * InvDen,
		(E2 - Ratio * E1) * InvDen
end
@native
const function StepActiveSprings(DeltaTime: number)
	const Count = ActiveSpringN
	if Count == 0 then
		return
	end
	const GlobalRM, FiniteDt = Flags.ReducedMotion and Responsive.ReducedMotion:Peek() == true, DeltaTime < math.huge
	local CachedF, CachedD, M00, M01, M10, M11 = -1, -1, 0, 0, 0, 0
	for Index = Count, 1, -1 do
		const MotionLocal = ActiveSprings[Index]
		const Rm = MotionLocal.ReducedMotion
		if if Rm ~= nil then Rm else GlobalRM then
			SnapMotionToTarget(MotionLocal, nil, nil, nil, SpNode[Index])
			continue
		end
		const CountLocal, Kind, NodeLocal, Target, ValueLocal, MVel =
			SpCnt[Index], SpKind[Index], SpNode[Index], SpTar[Index], SpVal[Index], SpVel[Index]
		local IsSleeping = true
		if FiniteDt then
			const F, D = SpFreq[Index], SpDamp[Index]
			if F ~= CachedF or D ~= CachedD then
				CachedF, CachedD = F, D
				M00, M01, M10, M11 = SpringMatrix(F, D, DeltaTime)
			end
			for C = 1, CountLocal do
				const Tar, Vel = Target[C], MVel[C]
				if not (Math_abs(Tar) < math.huge) then
					ValueLocal[C], MVel[C] = Tar, 0
				elseif Math_abs(ValueLocal[C] - Tar) > EPSILON or Math_abs(Vel) > EPSILON then
					const Disp = ValueLocal[C] - Tar
					IsSleeping, ValueLocal[C], MVel[C] = false, Tar + M00 * Disp + M01 * Vel, M10 * Disp + M11 * Vel
				end
			end
		end
		if IsSleeping then
			table.move(Target, 1, CountLocal, 1, ValueLocal)
			for C = 1, CountLocal do
				MVel[C] = 0
			end
			if Kind == KIND_COLOR3 then
				MotionLocal.Hdr = MotionLocal.TargetHdr == true
			end
			DeactivateSpring(MotionLocal)
		end
		EmitMotionValue(MotionLocal, Kind, ValueLocal, NodeLocal)
	end
end
@native
function Engine.Step(DeltaTime: number?)
	const TimeLocal, PrevClock = ClockLocal(), LastClock
	const RawDt = if DeltaTime ~= nil
		then DeltaTime
		elseif PrevClock ~= nil and TimeLocal >= PrevClock then (TimeLocal - PrevClock)
		else 0
	const StepDt = if type(RawDt) == "number" and RawDt == RawDt and RawDt > 0 then RawDt else 0
	LastClock = TimeLocal
	const NextNow = Engine.Now + StepDt
	if StepDt < math.huge and NextNow < math.huge then
		Engine.Now = NextNow
	end
	StepActiveSprings(StepDt)
	const Count = #ActiveTweens
	if Count > 0 then
		const GlobalRM = Flags.ReducedMotion and Responsive.ReducedMotion:Peek() == true
		for Index = Count, 1, -1 do
			const M, NodeLocal = ActiveTweens[Index], TwNode[Index]
			const Rm = M.ReducedMotion
			if if Rm ~= nil then Rm else GlobalRM then
				SnapMotionToTarget(M, nil, nil, nil, NodeLocal)
			elseif StepTween(M, StepDt) then
				EmitMotionValue(M, M.Kind, M.Value, NodeLocal)
			end
		end
	end
end

const NodeToMotion: { [Graph.Node<any>]: Motion }, PendingMotion: { [Graph.Node<any>]: PendingSpec } =
	setmetatable({}, { __mode = "k" }), setmetatable({}, { __mode = "k" })
local InitMotion: (any, any, string, PendingSpec, boolean, boolean?) -> Motion

const function PackSpring(self: Graph.Node<any>, Method: string, ValueLocal: any): (EngineSpring?, any)
	const Sp = NodeToMotion[self]
	if Sp == nil or Sp.Type ~= TYPE_SPRING then
		const P = PendingMotion[self]
		Warn(
			if Sp ~= nil or (P ~= nil and P.Kind ~= TYPE_SPRING)
				then `[Interfacer] :{Method}() is only valid on a spring; ignoring`
				elseif P == nil then `[Interfacer] :{Method}() called on a destroyed motion node; ignoring`
				else `[Interfacer] :{Method}() called on a nil-initialized spring before an animatable value arrived; ignoring`
		)
		return nil, nil
	end
	const Val = Raw(ValueLocal)
	const Ts = Typeof(Val)
	if Ts ~= Sp.TypeString then
		error(
			`{if Method == "impulse"
				then `Cannot impulse a {Sp.TypeString} spring with`
				elseif Method == "setVelocity" then `Cannot set velocity of a {Sp.TypeString} spring to`
				else `Cannot set a {Sp.TypeString} spring's current value to`} a {Ts} value`,
			3
		)
	elseif Ts == "CFrame" and Method ~= "setCurrent" then
		PackCFrameVelocity(TempArray, Val, Sp.Value)
	else
		Pack(TempArray, Val, Ts)
	end
	return Sp, Val
end
const function SyncColorHdr(M: Motion, Goal: any, IncludeCurrent: boolean)
	const GLocal = IsHDRColor3(Goal)
	M.TargetHdr, M.Hdr = GLocal, GLocal or (IncludeCurrent and M.Hdr == true and IsHDRColor3(M.Unpack(M.Value, M)))
end
const function ApplyGoal(NodeLocal: any, M: Motion, Goal: any, Force: boolean?)
	M.LastGoal = Goal
	if M.Kind == KIND_COLOR3 then
		SyncColorHdr(M, Goal, true)
	end
	Engine.SetTarget(M, Pack(TempArray, Goal, M.TypeString), Force, NodeLocal)
end
const function VelOp(self: any, Method: string, V: any, Add: boolean)
	const Sp = PackSpring(self, Method, V)
	if Sp ~= nil and not IsReducedMotion(Sp.ReducedMotion) then
		SetMotionVelocity(Sp, TempArray, Add, self)
	end
end
const function AttachEffect(StateNode: Graph.Node<any>, Callback: () -> ())
	const EffectNode = Effect(Callback)
	StateNode:OnDestroy(function()
		EffectNode:Destroy()
	end)
end
const function HandlePendingGoal(self: any, Goal: any, Force: boolean?, ClearCurrent: boolean): boolean
	const Pending = PendingMotion[self]
	if Pending == nil then
		return false
	end
	Pending.Current = if ClearCurrent then nil else Pending.Current
	if Goal ~= nil then
		const Ts = Typeof(Goal)
		if #Pack(TempArray, Goal, Ts) == 0 then
			error(`Cannot animate a {Ts} value`, 3)
		end
		PendingMotion[self] = nil
		InitMotion(self, Goal, Ts, Pending, true, Force)
	else
		SetNode(self, Goal, Force)
	end
	return true
end
--[[
Metatable attached to `Spring<T>` and `Tween<T>` motion nodes. Exposes retargeting and velocity methods (`set`,
`update`, `impulse`, `setVelocity`, `setCurrent`, `snap`).



@class Spring
]]
const MotionStateMetatable: { [string]: any } = {
	__call = function(self: any, ValueLocal: any?, Force: boolean?): any?
		return if ValueLocal ~= nil or Force then self:Set(ValueLocal, Force) else GetSignal(self)
	end,
}
for KeyLocal, Method in SignalMT do
	if MotionStateMetatable[KeyLocal] == nil then
		MotionStateMetatable[KeyLocal] = Method
	end
end
MotionStateMetatable.__index = MotionStateMetatable

--[[
Retargets the animation toward `value` from its current position (`motion(value)` does the same). If `value` is a node,
it is read once.
]]
function MotionStateMetatable.Set(self: any, ValueLocal: any, Force: boolean?): any
	const M, Goal = NodeToMotion[self], Raw(ValueLocal)
	if M == nil then
		if not HandlePendingGoal(self, Goal, Force, false) then
			Warn("[Interfacer] :set() called on a destroyed motion node; ignoring")
		end
		return Goal
	elseif Typeof(Goal) ~= M.TypeString then
		error(`Cannot retarget a {M.TypeString} motion with a {Typeof(Goal)} value`, 2)
	end
	ApplyGoal(self, M, Goal, Force)
	return Goal
end

--[[
Retargets the animation relative to its current target (not its mid-flight value) by calling `fn(target)` untracked.
]]
function MotionStateMetatable.Update<N>(self: N, Callback: ((current: any) -> any)?): N
	if Callback == nil then
		SignalMT.Update(self)
		return self
	elseif type(Callback) ~= "function" then
		error(`node:update expected a function or nil, got {Typeof(Callback)}`, 2)
	end
	const M = NodeToMotion[self]
	if M == nil and PendingMotion[self] == nil then
		Warn("[Interfacer] :update() called on a destroyed motion node; ignoring")
		return self
	end
	const Cur = if M ~= nil then M.Unpack(M.Target, M) else (self :: any):Peek()
	MotionStateMetatable.Set(
		self,
		if IsTracking()
			then Untrack(function()
				return Callback(Cur)
			end)
			else Callback(Cur)
	)
	return self
end

--[[
Adds `delta` to a spring's current velocity without changing its goal. Spring nodes only.
]]
function MotionStateMetatable.Impulse<T>(self: Graph.Node<T>, Delta: T)
	VelOp(self, "impulse", Delta, true)
end

--[[
Replaces a spring's current velocity with `velocity` without changing its goal. Spring nodes only.
]]
function MotionStateMetatable.SetVelocity<T>(self: Graph.Node<T>, Velocity: T)
	VelOp(self, "setVelocity", Velocity, false)
end

--[[
Sets a spring's current animated value immediately without changing its target or velocity. Spring nodes only.
]]
function MotionStateMetatable.SetCurrent<T>(self: Graph.Node<T>, ValueLocal: T)
	const P = if NodeToMotion[self] == nil then PendingMotion[self] else nil
	if P ~= nil then
		if P.Kind ~= TYPE_SPRING then
			Warn("[Interfacer] :setCurrent() is only valid on a spring; ignoring")
			return
		end
		const Val = Raw(ValueLocal)
		if Val ~= nil and #Pack(TempArray, Val, Typeof(Val)) == 0 then
			error(`Cannot animate a {Typeof(Val)} value`, 2)
		end
		P.Current = Val
		SetNode(self, Val)
		return
	end
	const Sp, Val = PackSpring(self, "setCurrent", ValueLocal)
	if Sp == nil or IsReducedMotion(Sp.ReducedMotion) then
		return
	elseif #TempArray ~= Sp.Count then
		Engine.Snap(Sp, TempArray)
		SetNode(self, Sp.Unpack(Sp.Value, Sp))
		return
	elseif Sp.Kind == KIND_COLOR3 and IsHDRColor3(Val) then
		Sp.Hdr = true
	elseif Sp.Kind == KIND_CFRAME then
		AlignQuat(Sp.Target, TempArray)
	end
	Sp.Q1, Sp.Q2, Sp.Q3, Sp.Q4 = nil, nil, nil, nil
	table.move(TempArray, 1, Sp.Count, 1, Sp.Value)
	SetNode(self, Sp.Unpack(Sp.Value, Sp))
	ActivateSpring(Sp, self)
end
--[[
Jumps both the target and current value to `value` (or the current target when omitted), stops active motion, and
resets velocity or repeat state.
]]
function MotionStateMetatable.Snap<T>(self: any, ValueLocal: T?): any
	const M = NodeToMotion[self]
	if M == nil then
		if PendingMotion[self] == nil then
			Warn("[Interfacer] :snap() called on a destroyed motion node; ignoring")
		elseif ValueLocal ~= nil then
			HandlePendingGoal(self, Raw(ValueLocal), false, true)
		end
		return self
	end
	local SnappedGoal: any = nil
	if ValueLocal == nil then
		CopyArr(TempArray, M.Target, M.Count)
		if M.Kind == KIND_COLOR3 then
			const H = if M.TargetHdr ~= nil then M.TargetHdr else IsHDRColor3(M.Unpack(M.Target, M))
			M.TargetHdr, M.Hdr = H, H
		end
	else
		const Goal = Raw(ValueLocal)
		const Ts = Typeof(Goal)
		if Ts ~= M.TypeString then
			error(
				`Cannot snap a {M.TypeString} {if M.Type == TYPE_TWEEN then "tween" else "spring"} to a {Ts} value`,
				2
			)
		elseif M.Kind == KIND_COLOR3 then
			SyncColorHdr(M, Goal, false)
		end
		SnappedGoal = Goal
		Pack(TempArray, Goal, Ts)
	end
	Engine.Snap(M, TempArray)
	const Unpacked = M.Unpack(M.Value, M)
	M.LastGoal = if SnappedGoal ~= nil then SnappedGoal else Unpacked
	SetNode(self, Unpacked)
	return self
end

const function AttachConfigEffects(StateNode: Graph.Node<any>, M: Motion, Spec: PendingSpec, InitA: any, InitB: any)
	if M.Type == TYPE_SPRING and (IsDynamic(Spec.Frequency) or IsDynamic(Spec.Damping)) then
		local LastF, LastD = InitA, InitB
		AttachEffect(StateNode, function()
			const F, D = Read(Spec.Frequency), Read(Spec.Damping)
			if F ~= LastF or D ~= LastD then
				LastF, LastD = F, D
				Engine.SetupSpring(M, F, D, ActiveSpringIdx[M] ~= nil, StateNode)
			end
		end)
	elseif M.Type == TYPE_TWEEN and IsDynamic(Spec.TweenInfo) then
		local LastRaw = InitA
		AttachEffect(StateNode, function()
			const RawInfo = Read(Spec.TweenInfo)
			if RawInfo == LastRaw then
				return
			end
			LastRaw = RawInfo
			const Norm = NormalizeTweenInfo(RawInfo)
			if not SameTweenInfo(M.Info, Norm) then
				const WasActive = ActiveTweenIdx[M] ~= nil
				Engine.SetupTween(M, Norm, WasActive, StateNode)
				if WasActive and IsReducedMotion(M.ReducedMotion) then
					SnapMotionToTarget(M, nil, nil, nil, StateNode)
				elseif WasActive then
					M.Elapsed, M.StartTime = 0, 0
				end
			end
		end)
	end
end
function InitMotion(StateNode: any, Goal: any, Ts: string, Spec: PendingSpec, Publish: boolean, Force: boolean?): Motion
	const IsSpring = Spec.Kind == TYPE_SPRING
	const InitA, InitB =
		Raw(if IsSpring then Spec.Frequency else Spec.TweenInfo), if IsSpring then Raw(Spec.Damping) else nil
	const GoalArr = Pack(TempArray, Goal, Ts)
	const M = if IsSpring
		then Engine.NewSpring(#GoalArr, Ts, nil, InitA, InitB, Spec.ReducedMotion)
		else Engine.NewTween(#GoalArr, Ts, nil, InitA)
	M.LastGoal, NodeToMotion[StateNode] = Goal, M
	if Ts == "Color3" then
		SyncColorHdr(M, Goal, false)
		M.StartHdr = if not IsSpring then M.Hdr else M.StartHdr
	end
	StateNode:OnDestroy(function()
		NodeToMotion[StateNode] = nil
		Engine.Destroy(M)
	end)
	const Cur = if IsSpring then Spec.Current else nil
	if Cur ~= nil and Typeof(Cur) == Ts and not IsReducedMotion(M.ReducedMotion) then
		Engine.Snap(M, Pack(TempArray, Cur, Ts))
		M.Hdr = Ts == "Color3" and IsHDRColor3(Cur)
		SetNode(StateNode, Cur, Force)
		ApplyGoal(StateNode, M, Goal, Force)
	else
		Engine.Snap(M, TempArray)
		if Publish then
			SetNode(StateNode, Goal, Force)
		end
	end
	if IsSpring and Spec.InitialVelocity ~= nil and not IsReducedMotion(M.ReducedMotion) then
		const Iv: any = Raw(Spec.InitialVelocity)
		if Typeof(Iv) == Ts then
			if Ts == "CFrame" then
				PackCFrameVelocity(TempArray, Iv, M.Value)
			else
				Pack(TempArray, Iv, Ts)
			end
			SetMotionVelocity(M, TempArray, false, StateNode)
		end
	end
	if Publish then
		Isolate(AttachConfigEffects, StateNode, M, Spec, InitA, InitB)
	else
		AttachConfigEffects(StateNode, M, Spec, InitA, InitB)
	end
	return M
end
const function CreateMotion(Target: any, Spec: PendingSpec): any
	const InitialVal = Raw(Target)
	const Ts = Typeof(InitialVal)
	const StateNode: any = setmetatable(Graph.Signal(InitialVal), MotionStateMetatable)
	if #Pack(TempArray, InitialVal, Ts) == 0 then
		if Ts ~= "nil" then
			error(`Cannot animate a {Ts} value`, 3)
		end
		Warn("[Interfacer] Animating a nil value; following the goal until an animatable value arrives")
		PendingMotion[StateNode] = Spec
		StateNode:OnDestroy(function()
			PendingMotion[StateNode] = nil
		end)
	else
		InitMotion(StateNode, InitialVal, Ts, Spec, false, nil)
	end
	if Graph.GetOwner() then
		Graph.Cleanup(StateNode)
	end
	if IsDynamic(Target) then
		local SeenFirst = false
		AttachEffect(StateNode, function()
			const Goal: any, M = Read(Target), NodeToMotion[StateNode]
			if M == nil then
				const Skip = not SeenFirst and Goal == nil
				SeenFirst = true
				if not Skip then
					HandlePendingGoal(StateNode, Goal, false, false)
				end
				return
			elseif not SeenFirst then
				SeenFirst = true
				if Goal == M.LastGoal then
					return
				end
			elseif Spec.Kind == TYPE_TWEEN and Goal == M.LastGoal then
				return
			end
			if Typeof(Goal) == M.TypeString then
				ApplyGoal(StateNode, M, Goal)
			end
		end)
	end
	return StateNode
end

const MotionModule = {
	--- @ignore
	Easing = Easing,
	--- @ignore
	Engine = Engine,
	--- @ignore
	NodeToMotion = NodeToMotion,
	--[[
	Advances active [`Interfacer.Spring`](https://flux.kohl.gg/guide/motion/spring) and
	[`Interfacer.Tween`](https://flux.kohl.gg/guide/motion/tween) nodes (`Interfacer.Motion`).
	]]
	Motion = table.freeze({
		--[[
		Advances every active [spring](https://flux.kohl.gg/guide/motion/spring) and
		[tween](https://flux.kohl.gg/guide/motion/tween) by `dt` seconds (or the elapsed time since the previous step).
		Springs step with a numerically stable analytical matrix across extreme damping ratios and time steps, and each
		tween tracks its own relative elapsed time rather than a shared global clock epoch. Wired to `RunService`
		automatically in Roblox, so call this directly only in tests (`Interfacer.Motion.Step(1 / 60)`).
		]]
		Step = Engine.Step,
	}),
	--- @ignore
	_internal = table.freeze({ HasActive = Engine.HasActive, SetWake = Engine.SetWake }),
}

--[[
Creates a [node](https://flux.kohl.gg/guide/concepts/signals) that animates toward `target` using a numerically stable
analytical harmonic oscillator across extreme damping ratios and time steps (`frequency` in Hz and `damping` ratio both
default to `1` and may be reactive). Retargets preserve current velocity, and non-finite goal components are guarded
against producing `NaN`. Pass `reducedMotion = false` to opt out of `Flags.ReducedMotion` and
`Responsive.ReducedMotion`, or `true` to snap retargets immediately.

```luau
const size = Interfacer.Spring(function()
    return if open() then 300 else 0
end, 4)
```
]]
function MotionModule.Spring<A>(
	Target: A,
	Frequency: Reactive<number>?,
	Damping: Reactive<number>?,
	InitialVelocity: Reactive<Unwrap<A>>?,
	ReducedMotion: boolean?
): Spring<Unwrap<A>>
	return CreateMotion(Target, {
		Kind = TYPE_SPRING,
		Frequency = Frequency,
		Damping = Damping,
		InitialVelocity = InitialVelocity,
		ReducedMotion = ReducedMotion,
	})
end

--[[
Creates a [node](https://flux.kohl.gg/guide/concepts/signals) that eases toward `target` over a
[`TweenInfo`](https://create.roblox.com/docs/reference/engine/datatypes/TweenInfo) or `TweenConfig` curve. Each tween
tracks its own relative elapsed time instead of a shared global clock epoch. `DelayTime` (with non-finite or negative
values sanitized to `0`) applies when starting from rest or between repeats; retargeting an active tween restarts
immediately without waiting for `DelayTime`.
]]
function MotionModule.Tween<A>(Target: A, TweenInfoLocal: Reactive<TweenInfo | TweenConfig>?): Tween<Unwrap<A>>
	return CreateMotion(Target, { Kind = TYPE_TWEEN, TweenInfo = TweenInfoLocal })
end
GraphRegister(MotionStateMetatable, Graph._internal.Node.Destroy)
table.freeze(MotionStateMetatable)
return table.freeze(MotionModule)
