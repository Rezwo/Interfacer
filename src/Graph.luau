--!strict
--!optimize 2
--[[
Reactive graph core: signals hold values, computeds derive them lazily, effects react to them, and scopes own the
reactions and cleanups created inside them. The documented members are exported flat on `Interfacer`.

```luau
const count = Interfacer.Signal(0)
const doubled = Interfacer.Computed(function()
	return count() * 2
end)
Interfacer.Effect(function()
	print(doubled())
end) -- prints 0, then 10 on the flush after `count(5)`
count(5)
```
]]

const Clean = require("./Clean")
const Compat = require("./Compat")
const Context = require("./Context")
const Safe = require("./Safe")
const Clock = require("./Clock")

const CompatTypeof, Traceback, Warn = Compat.TypeOf, Compat.Traceback, Compat.Warn
const KindOf, Register, IsCleanable, CleanLocal =
	Clean._internal.KindOf, Clean._internal.Register, Clean._internal.IsCleanable, Clean._internal.Clean

--[[
Value that `Interfacer.Cleanup` or `Interfacer.Dispose` can tear down: a callback, thread, `Instance`, `RBXScriptConnection`,
table with `Destroy`/`destroy`/`Disconnect`/`disconnect`, or dense/sparse numeric array of cleanables. Plain
non-numeric record tables are left untouched.
]]
export type Cleanable = Clean.Cleanable
--[[
Dynamic-scoped context handle created by `Interfacer.Context`.
]]
export type Context<T> = Context.Context<T>

type node = any
type RunningFrame = { any } -- [1]=idx, [2]=newList, [3]=run, [4]=canCheck, [5]=written, [6]=prevEpoch

-- Slots 1..4: VALUE, HEIGHT, STAMP, OBSERVERS.
-- signal:   VALUE nil    CHANGED NOBS    SEEN                               | observers from SIG_OBS0+1
-- computed: VALUE HEIGHT STAMP OBSERVERS SEEN CHANGED FN NSRC NEXT CHILDREN | (source, back) from SRC1
-- effect:   E_FN  INF    STAMP E_NSRC    E_CHILDREN                         | (source, back) from E_SRC1
-- scope:    nil   SCOPE  INF   true      false false true false false CHILDREN
const VALUE, HEIGHT, STAMP, OBSERVERS, SEEN, CHANGED, FN, NSRC, NEXT, CHILDREN, SRC1 = 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11
const SIG_CHANGED, SIG_OBS0, SIG_OBS1, OBS1 = 3, 5, 6, 3
const E_FN, E_NSRC, E_CHILDREN, E_SRC1 = 1, 4, 5, 6
const INF, SCOPE, DEFERRED, STALE, ERRORED, LIVE_MAX_IDLE, LIVE_BASE = math.huge, -1, -1, -2, -3, -4, -1073741824
const RERUN_LIMIT, GUARD_PASSES, DIVERGED, DISPOSED_NSRC = 100, 32, 2, 2 ^ 30
const OWNER_TOKEN: any, SAME_VALUE: any, OUTER_ACTIVE: any, ACTIVATING: any, TOMB: any = {}, {}, {}, {}, {}
const CYCLE_ERR = "Interfacer detected a circular dependency between computeds"

local Epoch, FailedCount, HeapMin, LiveMax, HeapMax = 1, 0, INF, LIVE_MAX_IDLE, 0
const Failed: { [any]: any } = setmetatable({}, { __mode = "k" })
const Heap: { any } = table.create(4096, false)
local Queue: { any }, QueueHead, QueueTail, QueueCapacity, Flushing = {}, 1, 0, 0, false
local WakeHook: (() -> ())? = nil
local Passes, Counted, AnyReruns, ComputedRunActive = 0, 0, false, false
const Reruns: { [any]: number }, Cycles: { [any]: number }, ComputedRuns: { [any]: number } = {}, {}, {}

local TrackingNode: any, TrackingIndex, NewDependencies: any, TrackingRun, RunId = nil, 0, nil, -1, 0
local ActiveOwner: any, ActiveChildren: any, OwnerSet, EvaluatingNode: any = nil, nil, false, nil
local RunningEffect: any, NoEffect: any, SelfWritten: any = nil, nil, nil
const ActiveEffects: { [any]: RunningFrame }, OuterSlot: RunningFrame = {}, { 0, nil, -1, true, false, -1 }
local NestedRunning, EffectEpoch, OuterEpoch, PullSelfNode: any, LivePull = 0, -1, -1, nil, false
local PendingPrunes: { () -> () }? = nil
local LiveHooks, LiveDestroys, LiveSigEquals, LiveCompEquals = 0, 0, 0, 0
local HasHooks, HasDestroys, AnyCleanups, HasSigEquals, SlowCommit, OwnExtra, HasEffContext =
	false, false, false, false, false, false, false
local ForceCommitNode: any, ActiveContext: any = nil, nil

@native
const function HasPending(): boolean
	return HeapMin ~= INF or QueueHead <= QueueTail
end
@native
const function WakeIfPending()
	if WakeHook ~= nil and not Flushing and HasPending() then
		(WakeHook :: () -> ())()
	end
end
@native
const function SetCtx(FrameLocal: any)
	if ActiveContext ~= FrameLocal then
		ActiveContext = FrameLocal
		Context._internal.SetCurrent(FrameLocal)
	end
end
@native
const function IsNodeObserved(Count: any): boolean
	const H = Count[HEIGHT]
	if H == nil then
		const ObserverCount = Count[OBSERVERS]
		return ObserverCount ~= nil and ObserverCount > 0
	end
	return H ~= INF and H ~= SCOPE and Count[OBSERVERS] ~= nil and Count[OBSERVERS] ~= false
end
@native
const function IsObserved(NodeLocal: any): boolean
	return IsNodeObserved(rawget(NodeLocal, 1))
end
@native
const function CurrentOwner(): any
	return if OwnerSet then ActiveOwner else (TrackingNode or ActiveOwner)
end
@native
const function IsDisposed(O: any): boolean
	const H = O[HEIGHT]
	return if H == nil then O[OBSERVERS] == nil else not O[if H == INF then E_FN else FN]
end
@native
const function SameVal(ALocal: any, B: any): boolean
	return ALocal == B or (type(ALocal) == "number" and ALocal ~= ALocal and type(B) == "number" and B ~= B)
end
@native
const function IsLiveNode(Count: any): boolean
	return Count[OBSERVERS] ~= false and Count[OBSERVERS] ~= nil
end
const function DropHookCount()
	LiveHooks -= 1
	if LiveHooks == 0 then
		HasHooks = false
	end
end
const function DropDestroyCount()
	LiveDestroys -= 1
	if LiveDestroys == 0 then
		HasDestroys = false
	end
end
const function ClearRange(TLocal: any, From: number, To: number)
	for C = From, To do
		TLocal[C] = nil
	end
end
const function Noop() end

@native
const function MaybeFlushPrunes()
	if PendingPrunes ~= nil and TrackingNode == nil and NestedRunning == 0 and not Flushing then
		while PendingPrunes ~= nil do
			const List = PendingPrunes
			PendingPrunes = nil
			for Index = 1, #List do
				List[Index]()
			end
		end
	end
end
Context._internal.SetHooks(function(Count)
	const P = OwnExtra
	ActiveContext, ActiveChildren, OwnExtra = Count, nil, true
	return P
end, function(P)
	ActiveContext, ActiveChildren, OwnExtra = P, nil, OwnerSet or P ~= nil
end)
@native
const function Insert(NodeLocal: any)
	if not NodeLocal[NEXT] then
		const H = NodeLocal[HEIGHT]
		NodeLocal[NEXT], Heap[H] = Heap[H] or true, NodeLocal
		if H < HeapMin then
			HeapMin, LiveMax = H, H + LIVE_BASE
		end
		if H > HeapMax then
			HeapMax = H
		end
	end
end
@native
const function ReadThisRunFrom(RLocal: any, SourceIndex: number, NewList: any, Run: number, S: any): boolean
	if Run > 0 then
		const Seen = S[SEEN]
		if Seen == Run then
			return true
		elseif SourceIndex == DIVERGED and Seen < Run then
			return false
		end
	end
	for Index = if RLocal[HEIGHT] == INF then E_SRC1 else SRC1, (if SourceIndex == DIVERGED then NewList[1] else SourceIndex) - 2, 2 do
		if RLocal[Index] == S then
			return true
		end
	end
	if SourceIndex == DIVERGED then
		for Index = 3, NewList[2] do
			if NewList[Index] == S then
				return true
			end
		end
	end
	return false
end
const function CheckCompRun(NodeLocal: any, ...: any)
	ComputedRunActive, AnyReruns = true, true
	const Cn = (ComputedRuns[NodeLocal] or 0) + 1
	ComputedRuns[NodeLocal] = Cn
	if Cn > RERUN_LIMIT then
		TrackingNode, TrackingIndex, NewDependencies, EvaluatingNode = NodeLocal, NodeLocal[NSRC], nil, NodeLocal
		error("Interfacer detected a cyclic or unstable computed in stabilize()", 0)
	end
end
@native
const function MarkOne(O: any)
	if O[STAMP] ~= 0 then
		O[STAMP] = 0
		if O[HEIGHT] == INF then
			QueueTail += 1
			Queue[QueueTail] = O
		else
			Insert(O)
		end
	end
end
@native
const function ScanOuterEffects(NodeLocal: any, TargetEff: any?, Mark: boolean, ...: any): boolean
	if TargetEff ~= nil then
		const F = ActiveEffects[TargetEff]
		if F ~= nil and (not F[4] or ReadThisRunFrom(TargetEff, F[1], F[2], F[3], NodeLocal)) then
			F[5] = true
		end
		return false
	end
	for E, F in ActiveEffects do
		if (not Mark or not F[5]) and F[4] and ReadThisRunFrom(E, F[1], F[2], F[3], NodeLocal) then
			if not Mark then
				return true
			end
			F[5] = true
		end
	end
	return false
end
@native
const function MarkOrDefer(O: any, Source: any, ReLocal: any)
	if O == ReLocal then
		if TrackingNode ~= nil or ReadThisRunFrom(O, TrackingIndex, NewDependencies, TrackingRun, Source) then
			SelfWritten = O
		end
	elseif NestedRunning > 0 and ActiveEffects[O] ~= nil then
		ScanOuterEffects(Source, O, true)
	else
		MarkOne(O)
	end
end
@native
const function MarkObservers(SignalValue: any, Count: number)
	const RLocal, ReLocal = TrackingNode, RunningEffect
	for Index = SIG_OBS1, Count + SIG_OBS0 do
		const O = SignalValue[Index]
		if O ~= RLocal then
			if ReLocal == nil then
				MarkOne(O)
			else
				MarkOrDefer(O, SignalValue, ReLocal)
			end
		end
	end
end
@native
const function MarkSelf(NodeLocal: any)
	const RLocal = TrackingNode
	if RLocal and ReadThisRunFrom(RLocal, TrackingIndex, NewDependencies, TrackingRun, NodeLocal) then
		if RLocal[HEIGHT] == INF then
			SelfWritten = RLocal
		else
			MarkOne(RLocal)
		end
	elseif
		RLocal == nil
		and RunningEffect ~= NoEffect
		and SelfWritten ~= RunningEffect
		and (EvaluatingNode == nil or EvaluatingNode == RunningEffect)
		and ReadThisRunFrom(RunningEffect, TrackingIndex, NewDependencies, TrackingRun, NodeLocal)
	then
		SelfWritten = RunningEffect
	end
	if NestedRunning > 0 and Epoch ~= OuterEpoch then
		ScanOuterEffects(NodeLocal, nil, true)
	end
end
const function PushOuterEffect(
	EffectNode: any,
	SourceIndex: number,
	New: any,
	Run: number,
	CanChk: boolean,
	NextEp: number,
	SetRun: boolean,
	...: any
): RunningFrame?
	if SetRun and NestedRunning > 0 and ActiveEffects[EffectNode] ~= nil then
		return nil
	end
	const FrameLocal: RunningFrame = if NestedRunning == 0
		then OuterSlot
		else { SourceIndex, New, Run, CanChk, false, OuterEpoch }
	if NestedRunning == 0 then
		FrameLocal[1], FrameLocal[2], FrameLocal[3], FrameLocal[4], FrameLocal[5], FrameLocal[6], OuterEpoch =
			SourceIndex, New, Run, CanChk, false, OuterEpoch, NextEp
	else
		OuterEpoch = -1
	end
	ActiveEffects[EffectNode], NestedRunning, NoEffect = FrameLocal, NestedRunning + 1, OUTER_ACTIVE
	if SetRun then
		RunningEffect = OUTER_ACTIVE
	end
	return FrameLocal
end
const function PopOuterEffect(EffectNode: any, FrameLocal: RunningFrame, ...: any): boolean
	const WasWritten = FrameLocal[5]
	OuterEpoch, ActiveEffects[EffectNode], NestedRunning = FrameLocal[6], nil, NestedRunning - 1
	if FrameLocal == OuterSlot then
		OuterSlot[2], OuterSlot[4], OuterSlot[5] = nil, true, false
	end
	if NestedRunning == 0 then
		NoEffect = nil
	end
	return WasWritten
end

-- Heights & hooks -----------------------------------------------------------------------------------------------------

const function BumpH(Count: any, H: number)
	Count[HEIGHT] = H
	if Count[STAMP] <= LIVE_MAX_IDLE then
		Count[STAMP] = H + LIVE_BASE
	end
end
const function CallHook(Callback: () -> (), Kind: string)
	const Succeeded, Failure = (xpcall :: (...any) -> (boolean, any))(Callback, Traceback)
	if not Succeeded then
		Warn(`[Interfacer] {Kind} error:\n{Failure}`)
	end
end
local RaiseVisit: (root: any, rootH: number?, target: any?) -> boolean
do
	const PoolNode: { any }, PoolH: { number } = {}, {}
	local Busy = false
	@native
	function RaiseVisit(Root: any, RootH: number?, Target: any?): boolean
		const Repair = Target == nil
		if not Repair then
			if Root == Target then
				return false
			end
			BumpH(Root, RootH :: number)
			const Fo = Root[OBSERVERS]
			if not Fo or (Fo[HEIGHT] and Fo[HEIGHT] > (RootH :: number)) then
				return true
			end
		end
		const StackNodes, StackHeights, WasBusy = if Busy then {} else PoolNode, if Busy then {} else PoolH, Busy
		const Seen: any = if Repair then {} else nil
		Busy, StackNodes[1], StackHeights[1] = true, Root, RootH or Root[HEIGHT]
		local StackPointer = 1
		while StackPointer > 0 do
			const NodeLocal, H = StackNodes[StackPointer], StackHeights[StackPointer]
			StackNodes[StackPointer], StackPointer = nil, StackPointer - 1
			const ObserverCount = NodeLocal[OBSERVERS]
			if Repair then
				if Seen[NodeLocal] or not H or H == INF or not ObserverCount then
					continue
				end
				Seen[NodeLocal] = true
			else
				if NodeLocal == Target then
					ClearRange(StackNodes, 1, StackPointer)
					Busy = WasBusy
					return false
				elseif NodeLocal ~= Root then
					if NodeLocal[HEIGHT] >= H then
						continue
					end
					BumpH(NodeLocal, H)
				end
				if not ObserverCount then
					continue
				end
			end
			const IsList = not ObserverCount[HEIGHT]
			for Index = OBS1, if IsList then ObserverCount[1] else OBS1 do
				const O = if IsList then ObserverCount[Index] else ObserverCount
				const Oh = O[HEIGHT]
				if Repair then
					if Oh ~= INF then
						if Oh <= H then
							BumpH(O, H + 1)
							Seen[O] = nil
						end
						StackPointer += 1
						StackNodes[StackPointer], StackHeights[StackPointer] = O, O[HEIGHT]
					end
				elseif Oh <= H then
					StackPointer += 1
					StackNodes[StackPointer], StackHeights[StackPointer] = O, H + 1
				end
			end
		end
		Busy = WasBusy
		return true
	end
end

local HookDepth = 0
local RunHookNow: (fn: () -> (), kind: string) -> ()
local EndHooks: (...any) -> ()
local FireHook: (n: any, ...any) -> ()
do
	const HookQueue: { any } = {}
	local HookHead, HookTail = 1, 0
	const function WithHookCtx(Callback: (() -> ())?, Kind: string?)
		const PNode, PEval, PRun, POwner, PSet, PCtx, PExtra, PCh =
			TrackingNode, EvaluatingNode, RunningEffect, ActiveOwner, OwnerSet, ActiveContext, OwnExtra, ActiveChildren
		TrackingNode, EvaluatingNode, RunningEffect, ActiveOwner, OwnerSet, OwnExtra, ActiveChildren =
			nil, nil, NoEffect, nil, false, false, nil
		SetCtx(nil)
		if Callback then
			CallHook(Callback, Kind :: string)
		else
			while HookHead <= HookTail do
				const Count = HookQueue[HookHead]
				HookQueue[HookHead], HookHead = nil, HookHead + 1
				const H = Count.Hooks
				if H then
					H[4] = false
					if H[5] then
						Count.Hooks = nil
					end
					const Now = IsNodeObserved(Count)
					if Now ~= H[3] then
						H[3] = Now
						const F = H[if Now then 1 else 2]
						if F then
							CallHook(F, if Now then "onObserved" else "onUnobserved")
						end
					end
				end
			end
			HookHead, HookTail = 1, 0
		end
		SetCtx(PCtx)
		TrackingNode, EvaluatingNode, RunningEffect, ActiveOwner, OwnerSet, OwnExtra, ActiveChildren =
			PNode, PEval, PRun, POwner, PSet, PExtra, PCh
	end
	RunHookNow = WithHookCtx :: any
	function EndHooks(...: any)
		if HookDepth == 1 and HookTail >= HookHead then
			WithHookCtx(nil, nil)
		end
		HookDepth -= 1
	end
	function FireHook(Count: any, ...: any)
		const H = Count.Hooks
		if not H or (not H[1] and not H[2]) then
			return
		elseif not H[4] then
			H[4], HookTail = true, HookTail + 1
			HookQueue[HookTail] = Count
		end
		if HookDepth == 0 then
			HookDepth = 1
			EndHooks()
		end
	end
end

@native
const function FixBack(Moved: any, S: any, OldJ: number, Cursor: number)
	const IsEff = Moved[HEIGHT] == INF
	for Index = if IsEff then E_SRC1 else SRC1, Moved[if IsEff then E_NSRC else NSRC] - 2, 2 do
		if Moved[Index] == S and Moved[Index + 1] == OldJ then
			Moved[Index + 1] = Cursor
			return
		end
	end
end

local FreeNew: { any }? = {}
local GoLive: (any, any, number?) -> boolean
local GoDead: (any, number?) -> ()

-- Subscription & live/dead --------------------------------------------------------------------------------------------

@native
const function Subscribe(S: any, O: any): number
	local Sh = S[HEIGHT]
	if not Sh then
		const N0 = S[OBSERVERS]
		if N0 == nil then
			return 0
		end
		const Count = N0 + 1
		S[OBSERVERS], S[Count + SIG_OBS0] = Count, O
		if HasHooks and Count == 1 then
			FireHook(S)
		end
		return Count
	elseif S == O then
		return -1
	end
	const List = S[OBSERVERS]
	local Count
	if List == nil then
		return 0
	elseif not List then
		Count = OBS1
		if not GoLive(S, O) then
			return -1
		end
		Sh = S[HEIGHT]
	elseif List == ACTIVATING then
		return -1
	elseif List[HEIGHT] then
		S[OBSERVERS], Count = { 4, false, List, O, nil, nil, nil, nil }, 4
	else
		Count = List[1] + 1
		List[1], List[Count] = Count, O
	end
	if Sh >= O[HEIGHT] then
		const OObs = O[OBSERVERS]
		if OObs and OObs ~= ACTIVATING then
			if not RaiseVisit(O, Sh + 1, S) then
				if not List then
					S[OBSERVERS] = false
					GoDead(S)
				elseif List[HEIGHT] then
					S[OBSERVERS] = List
				else
					List[Count], List[1] = nil, Count - 1
				end
				if O[OBSERVERS] then
					RaiseVisit(O)
				end
				return -1
			end
		else
			O[HEIGHT] = Sh + 1
		end
	end
	return Count
end

@native
const function Unsubscribe(S: any, O: any, Cursor: number)
	if not S[HEIGHT] then
		const Count = S[OBSERVERS]
		if Count == nil then
			return
		end
		const Last = Count + SIG_OBS0
		if Cursor ~= Count then
			const Moved = S[Last]
			S[Cursor + SIG_OBS0] = Moved
			FixBack(Moved, S, Count, Cursor)
		end
		S[Last], S[OBSERVERS] = nil, Count - 1
		if HasHooks and Count == 1 then
			FireHook(S)
		end
		return
	end
	const List = S[OBSERVERS]
	if List == O then
		S[OBSERVERS] = false
		GoDead(S)
		return
	elseif not List or List[HEIGHT] then
		return
	end
	const Count = List[1]
	if Cursor ~= Count then
		const Moved = List[Count]
		List[Cursor] = Moved
		FixBack(Moved, S, Count, Cursor)
	end
	List[Count] = nil
	if Count == OBS1 then
		S[OBSERVERS] = false
		GoDead(S)
	else
		List[1] = Count - 1
	end
end

do
	const PoolNode: { any }, PoolI: { number }, PoolHooked: { boolean } = {}, {}, {}
	local PoolBusy = false
	const function PushHook(): boolean
		if HasHooks then
			HookDepth += 1
			return true
		end
		return false
	end
	@native
	const function FinishGoLive(NodeLocal: any, Last: number, Hooked: boolean)
		const St = NodeLocal[STAMP]
		if St == Epoch then
			NodeLocal[STAMP] = NodeLocal[HEIGHT] + LIVE_BASE
		elseif St ~= STALE and St ~= ERRORED then
			local Dirty = St == 0 or St == DEFERRED
			if not Dirty then
				for Index = SRC1, Last, 2 do
					const S = NodeLocal[Index]
					const C = if S[HEIGHT] then S[CHANGED] else S[SIG_CHANGED]
					if C == nil or C > St then
						Dirty = true
						break
					end
				end
			end
			if Dirty then
				NodeLocal[STAMP], Epoch = 0, Epoch + 1
				Insert(NodeLocal)
				WakeIfPending()
			end
		end
		if Hooked then
			FireHook(NodeLocal)
			EndHooks()
		end
	end
	const function AbortGoLive(
		RootObs: any,
		StackNodes: { any },
		StackIndices: { number },
		StHooked: { boolean },
		WasBusy: boolean,
		StackPointer: number,
		FailI: number,
		RepairRoot: boolean
	): boolean
		StackIndices[StackPointer] = FailI
		for Key = StackPointer, 1, -1 do
			const Count = StackNodes[Key]
			StackNodes[Key] = nil
			for Cursor = StackIndices[Key] - 2, SRC1, -2 do
				Unsubscribe(Count[Cursor], Count, Count[Cursor + 1])
				Count[Cursor + 1] = 0
			end
			Count[OBSERVERS] = false
			if StHooked[Key] then
				EndHooks()
			end
		end
		PoolBusy = WasBusy
		if RepairRoot and RootObs[HEIGHT] ~= INF and RootObs[OBSERVERS] then
			RaiseVisit(RootObs)
		end
		return false
	end
	const function RollbackGoLiveShallow(
		RootNode: any,
		RootObs: any,
		LastDone: number,
		Hooked: boolean,
		RepairRoot: boolean
	): boolean
		for Cursor = LastDone, SRC1, -2 do
			Unsubscribe(RootNode[Cursor], RootNode, RootNode[Cursor + 1])
			RootNode[Cursor + 1] = 0
		end
		RootNode[OBSERVERS] = false
		if Hooked then
			EndHooks()
		end
		if RepairRoot and RootObs[HEIGHT] ~= INF and RootObs[OBSERVERS] then
			RaiseVisit(RootObs)
		end
		return false
	end
	@native
	const function GoLiveIter(RootNode: any, RootObs: any): boolean
		const Rh, WasBusy = PushHook(), PoolBusy
		const StackNodes, StackIndices, StHooked =
			if WasBusy then {} else PoolNode, if WasBusy then {} else PoolI, if WasBusy then {} else PoolHooked
		RootNode[OBSERVERS], PoolBusy, StackNodes[1], StackIndices[1], StHooked[1] =
			if Rh then RootObs else ACTIVATING, true, RootNode, SRC1, Rh
		local StackPointer = 1
		while StackPointer > 0 do
			local NodeLocal, Index, Pushed = StackNodes[StackPointer], StackIndices[StackPointer], false
			const Last = NodeLocal[NSRC] - 2
			while Index <= Last do
				const S = NodeLocal[Index]
				if not S[HEIGHT] then
					const N0 = S[OBSERVERS]
					if N0 then
						const Count = N0 + 1
						S[OBSERVERS], S[Count + SIG_OBS0], NodeLocal[Index + 1] = Count, NodeLocal, Count
						if StHooked[StackPointer] and Count == 1 then
							FireHook(S)
						end
					else
						NodeLocal[Index + 1] = 0
					end
					Index += 2
				elseif S[OBSERVERS] == false then
					const Ch = PushHook()
					S[OBSERVERS], StackIndices[StackPointer], StackPointer =
						if Ch then NodeLocal else ACTIVATING, Index, StackPointer + 1
					StackNodes[StackPointer], StackIndices[StackPointer], StHooked[StackPointer], Pushed =
						S, SRC1, Ch, true
					break
				else
					const Result = Subscribe(S, NodeLocal)
					if Result < 0 then
						return AbortGoLive(
							RootObs,
							StackNodes,
							StackIndices,
							StHooked,
							WasBusy,
							StackPointer,
							Index,
							false
						)
					end
					NodeLocal[Index + 1], Index = Result, Index + 2
				end
			end
			if not Pushed then
				const Hooked = StHooked[StackPointer]
				NodeLocal[OBSERVERS] = if StackPointer > 1 then StackNodes[StackPointer - 1] else RootObs
				if not Hooked and NodeLocal[STAMP] == Epoch then
					NodeLocal[STAMP] = NodeLocal[HEIGHT] + LIVE_BASE
				else
					FinishGoLive(NodeLocal, Last, Hooked)
				end
				StackNodes[StackPointer], StackPointer = nil, StackPointer - 1
				if StackPointer > 0 then
					const P, Pi, Sh = StackNodes[StackPointer], StackIndices[StackPointer], NodeLocal[HEIGHT]
					P[Pi + 1], StackIndices[StackPointer] = OBS1, Pi + 2
					if Sh >= P[HEIGHT] then
						if P[OBSERVERS] == ACTIVATING then
							P[HEIGHT] = Sh + 1
						elseif not RaiseVisit(P, Sh + 1, NodeLocal) then
							return AbortGoLive(
								RootObs,
								StackNodes,
								StackIndices,
								StHooked,
								WasBusy,
								StackPointer,
								Pi + 2,
								true
							)
						end
					end
				end
			end
		end
		PoolBusy = WasBusy
		return true
	end
	@native
	function GoLive(RootNode: any, RootObs: any, Depth: number?): boolean
		const D = Depth or 0
		if D >= 64 then
			return GoLiveIter(RootNode, RootObs)
		end
		const Hooked = HasHooks
		if Hooked then
			HookDepth += 1
		end
		RootNode[OBSERVERS] = if Hooked then RootObs else ACTIVATING
		const Last = RootNode[NSRC] - 2
		for Index = SRC1, Last, 2 do
			const S = RootNode[Index]
			if not S[HEIGHT] then
				const N0 = S[OBSERVERS]
				if N0 then
					const Count = N0 + 1
					S[OBSERVERS], S[Count + SIG_OBS0], RootNode[Index + 1] = Count, RootNode, Count
					if Hooked and Count == 1 then
						FireHook(S)
					end
				else
					RootNode[Index + 1] = 0
				end
			elseif S[OBSERVERS] == false then
				if not GoLive(S, RootNode, D + 1) then
					return RollbackGoLiveShallow(RootNode, RootObs, Index - 2, Hooked, false)
				end
				RootNode[Index + 1] = OBS1
				const Sh = S[HEIGHT]
				if Sh >= RootNode[HEIGHT] then
					if RootNode[OBSERVERS] == ACTIVATING then
						RootNode[HEIGHT] = Sh + 1
					elseif not RaiseVisit(RootNode, Sh + 1, S) then
						return RollbackGoLiveShallow(RootNode, RootObs, Index, Hooked, true)
					end
				end
			else
				const Result = Subscribe(S, RootNode)
				if Result < 0 then
					return RollbackGoLiveShallow(RootNode, RootObs, Index - 2, Hooked, false)
				end
				RootNode[Index + 1] = Result
			end
		end
		RootNode[OBSERVERS] = RootObs
		if not Hooked and RootNode[STAMP] == Epoch then
			RootNode[STAMP] = RootNode[HEIGHT] + LIVE_BASE
		else
			FinishGoLive(RootNode, Last, Hooked)
		end
		return true
	end
	@native
	const function GoDeadIter(Root: any)
		const Rh, WasBusy = PushHook(), PoolBusy
		const StackNodes, StackIndices, StHooked =
			if WasBusy then {} else PoolNode, if WasBusy then {} else PoolI, if WasBusy then {} else PoolHooked
		PoolBusy, StackNodes[1], StackIndices[1], StHooked[1] = true, Root, Root[NSRC] - 2, Rh
		local StackPointer = 1
		while StackPointer > 0 do
			local NodeLocal, Index, Hooked, Pushed =
				StackNodes[StackPointer], StackIndices[StackPointer], StHooked[StackPointer], false
			while Index >= SRC1 do
				const S, Cursor = NodeLocal[Index], NodeLocal[Index + 1]
				const ObserverCount = S[OBSERVERS]
				if ObserverCount == Cursor and not Hooked then
					S[Cursor + SIG_OBS0], S[OBSERVERS], Index = nil, Cursor - 1, Index - 2
				elseif ObserverCount == NodeLocal then
					const Ch = PushHook()
					S[OBSERVERS], StackIndices[StackPointer], StackPointer = false, Index - 2, StackPointer + 1
					StackNodes[StackPointer], StackIndices[StackPointer], StHooked[StackPointer], Pushed =
						S, S[NSRC] - 2, Ch, true
					break
				else
					Unsubscribe(S, NodeLocal, Cursor)
					Index -= 2
				end
			end
			if not Pushed then
				const St = NodeLocal[STAMP]
				if St <= LiveMax or (St > 0 and HeapMin == INF) then
					NodeLocal[STAMP] = Epoch
				elseif St <= LIVE_MAX_IDLE then
					Epoch += 1
					NodeLocal[STAMP] = Epoch - 1
				elseif St == DEFERRED then
					NodeLocal[STAMP] = 0
				elseif St == ERRORED then
					NodeLocal[STAMP] = STALE
				end
				if Hooked then
					FireHook(NodeLocal)
					EndHooks()
				end
				StackNodes[StackPointer], StackPointer = nil, StackPointer - 1
			end
		end
		PoolBusy = WasBusy
	end
	@native
	function GoDead(Root: any, Depth: number?)
		const D = Depth or 0
		if D >= 64 then
			GoDeadIter(Root)
			return
		end
		const Hooked = HasHooks
		if Hooked then
			HookDepth += 1
		end
		for Index = Root[NSRC] - 2, SRC1, -2 do
			const S, Cursor = Root[Index], Root[Index + 1]
			const ObserverCount = S[OBSERVERS]
			if ObserverCount == Cursor and not Hooked then
				S[Cursor + SIG_OBS0], S[OBSERVERS] = nil, Cursor - 1
			elseif ObserverCount == Root then
				S[OBSERVERS] = false
				GoDead(S, D + 1)
			else
				Unsubscribe(S, Root, Cursor)
			end
		end
		const St = Root[STAMP]
		if St <= LiveMax or (St > 0 and HeapMin == INF) then
			Root[STAMP] = Epoch
		elseif St <= LIVE_MAX_IDLE then
			Epoch += 1
			Root[STAMP] = Epoch - 1
		elseif St == DEFERRED then
			Root[STAMP] = 0
		elseif St == ERRORED then
			Root[STAMP] = STALE
		end
		if Hooked then
			FireHook(Root)
			EndHooks()
		end
	end
end

-- Reconcile & disposal ------------------------------------------------------------------------------------------------

local ReconcileLocal: (node: any, nslot: number, last: number, idx: number, newList: any, live: boolean) -> ()
do
	const OldTail: { any } = {}
	local TailBusy = false
	@native
	const function DropDep(S: any, NodeLocal: any, Cursor: number)
		Unsubscribe(S, NodeLocal, Cursor)
		if S[CHILDREN] == false then
			S[CHILDREN] = nil
		end
	end
	@native
	function ReconcileLocal(
		NodeLocal: any,
		Nslot: number,
		Last: number,
		SourceIndex: number,
		NewList: any,
		LiveLocal: boolean
	)
		const Hooked = HasHooks and LiveLocal
		if Hooked then
			HookDepth += 1
		end
		local Cycle = false
		if not NewList then
			if SourceIndex > Last then
				if LiveLocal then
					for Index = Last, SourceIndex - 2, 2 do
						const Back = Subscribe(NodeLocal[Index], NodeLocal)
						if Back < 0 then
							ClearRange(NodeLocal, Index, SourceIndex - 1)
							SourceIndex, TrackingIndex, NewDependencies, Cycle = Index, Index, nil, true
							break
						end
						NodeLocal[Index + 1] = Back
					end
				end
			else
				for Index = Last - 2, SourceIndex, -2 do
					if LiveLocal then
						DropDep(NodeLocal[Index], NodeLocal, NodeLocal[Index + 1])
					end
					NodeLocal[Index], NodeLocal[Index + 1] = nil, nil
				end
			end
			NodeLocal[Nslot] = SourceIndex
		elseif not LiveLocal then
			local Key = SourceIndex
			for Index = 3, NewList[2] do
				NodeLocal[Key], NodeLocal[Key + 1], NewList[Index], Key = NewList[Index], 0, nil, Key + 2
			end
			FreeNew, NodeLocal[Nslot] = NewList, Key
			ClearRange(NodeLocal, Key, Last - 1)
		else
			const NNew, NOld = NewList[2], Last - SourceIndex
			if NOld == 2 and NNew == 3 then
				const OldS, OldBack, S = NodeLocal[SourceIndex], NodeLocal[SourceIndex + 1], NewList[3]
				NewList[3], FreeNew = nil, NewList
				const Back = Subscribe(S, NodeLocal)
				if Back < 0 then
					TrackingIndex, NewDependencies, Cycle = Last, nil, true
				else
					NodeLocal[SourceIndex], NodeLocal[SourceIndex + 1] = S, Back
					DropDep(OldS, NodeLocal, OldBack)
				end
			else
				const Tail: { any }, WasBusy = if TailBusy then {} else OldTail, TailBusy
				TailBusy = true
				table.move(NodeLocal, SourceIndex, Last - 1, 1, Tail)
				local Key, PrevJ = SourceIndex, 1
				for Index = 3, NNew do
					const S = NewList[Index]
					NewList[Index] = nil
					local Back, Hint = 0, PrevJ + 2
					if Hint <= NOld and Tail[Hint] == S then
						Back, Tail[Hint], PrevJ = Tail[Hint + 1], false, Hint
					else
						for Cursor = 1, NOld, 2 do
							if Tail[Cursor] == S then
								Back, Tail[Cursor], PrevJ = Tail[Cursor + 1], false, Cursor
								break
							end
						end
						if Back == 0 then
							const Result = Subscribe(S, NodeLocal)
							if Result < 0 then
								ClearRange(NewList, Index + 1, NNew)
								TrackingIndex, NewDependencies, Cycle = Key, nil, true
								break
							end
							Back, PrevJ = Result, if PrevJ == 1 then -1 else PrevJ
						end
					end
					NodeLocal[Key], NodeLocal[Key + 1], Key = S, Back, Key + 2
				end
				FreeNew, NodeLocal[Nslot] = NewList, Key
				ClearRange(NodeLocal, Key, Last - 1)
				for Cursor = NOld - 1, 1, -2 do
					const OldDep = Tail[Cursor]
					if OldDep then
						Tail[Cursor] = false
						DropDep(OldDep, NodeLocal, Tail[Cursor + 1])
					end
				end
				TailBusy = WasBusy
			end
		end
		if Hooked then
			EndHooks()
		end
		if Cycle then
			error(CYCLE_ERR, 0)
		end
	end
end

@native
const function RemoveSource(O: any, Source: any)
	const IsEff = O[HEIGHT] == INF
	for Index = if IsEff then E_SRC1 else SRC1, O[if IsEff then E_NSRC else NSRC] - 2, 2 do
		if O[Index] == Source then
			O[Index] = TOMB
			return
		end
	end
end

local RunProtected: (callbacks: { any }, oldValue: any, destroyed: boolean, kind: string) -> ()
do
	local CbIdx = 0
	const function RunCallbacks(Cbs: { any }, From: number, Old: any, Dest: boolean)
		for Index = From, #Cbs do
			CbIdx = Index
			const CallbackFunction = Cbs[Index]
			if type(CallbackFunction) == "function" then
				(CallbackFunction :: (any, boolean) -> ())(Old, Dest)
			else
				CleanLocal(CallbackFunction)
			end
		end
	end
	function RunProtected(Cbs: { any }, Old: any, Dest: boolean, Kind: string)
		const PNode, POwner, PSet, PIdx = TrackingNode, ActiveOwner, OwnerSet, CbIdx
		TrackingNode, ActiveChildren, ActiveOwner, OwnerSet = nil, nil, nil, false
		local From = 1
		while true do
			const Succeeded, Failure = (xpcall :: (...any) -> (boolean, any))(
				RunCallbacks,
				Traceback,
				Cbs,
				From,
				Old,
				Dest
			)
			if Succeeded then
				break
			end
			Warn(`[Interfacer] {Kind} error:\n{Failure}`)
			From = CbIdx + 1
		end
		TrackingNode, ActiveOwner, OwnerSet, CbIdx, ActiveChildren = PNode, POwner, PSet, PIdx, nil
	end
end

local DisposeOne: (any) -> ()
local DisposeChildList: (c: any, value: any, destroyed: boolean) -> ()
local DisposeChildren: (owner: any, slot: number, value: any, destroyed: boolean) -> ()
local Unfail: (node: any) -> boolean

do
	@native
	const function UnsubSources(NodeLocal: any, Base: number, Nsrc: number)
		for Index = Nsrc - 2, Base, -2 do
			Unsubscribe(NodeLocal[Index], NodeLocal, NodeLocal[Index + 1])
			NodeLocal[Index], NodeLocal[Index + 1] = nil, nil
		end
	end
	@native
	function DisposeChildList(C: any, ValueLocal: any, Destroyed: boolean)
		ActiveChildren = nil
		if not HasHooks and not HasDestroys and FailedCount == 0 then
			const HasCompEq = LiveCompEquals > 0
			local Key = C[1]
			while Key >= 2 do
				const NodeLocal = C[Key]
				if not NodeLocal[OBSERVERS] then
					if NodeLocal[FN] then
						if not NodeLocal[CHILDREN] then
							if HasCompEq and NodeLocal.Equals then
								LiveCompEquals -= 1
								SlowCommit = LiveCompEquals > 0
							end
							for Index = SRC1, NodeLocal[NSRC] - 1 do
								NodeLocal[Index] = nil
							end
							NodeLocal[FN], NodeLocal[NSRC], NodeLocal[STAMP], NodeLocal[VALUE], NodeLocal[OBSERVERS] =
								nil, DISPOSED_NSRC, LIVE_MAX_IDLE, nil, nil
						else
							DisposeOne(NodeLocal)
						end
					end
				elseif NodeLocal[HEIGHT] == INF and NodeLocal[E_FN] and not NodeLocal[E_CHILDREN] then
					const Nsrc = NodeLocal[E_NSRC]
					NodeLocal[E_FN], NodeLocal[STAMP], NodeLocal[E_NSRC] = nil, INF, DISPOSED_NSRC
					if Nsrc == E_SRC1 + 2 then
						const S, Cursor = NodeLocal[E_SRC1], NodeLocal[E_SRC1 + 1]
						const ObserverCount = S[OBSERVERS]
						if ObserverCount == NodeLocal and C[Key - 1] == S and not S[CHILDREN] and S[FN] then
							if HasCompEq and S.Equals then
								LiveCompEquals -= 1
								SlowCommit = LiveCompEquals > 0
							end
							const Snsrc = S[NSRC]
							for Index = Snsrc - 2, SRC1, -2 do
								const Sources, Sj = S[Index], S[Index + 1]
								if Sources[OBSERVERS] == Sj then
									Sources[Sj + SIG_OBS0], Sources[OBSERVERS] = nil, Sj - 1
								else
									Unsubscribe(Sources, S, Sj)
								end
								S[Index], S[Index + 1] = nil, nil
							end
							S[FN], S[NSRC], S[STAMP], S[VALUE], S[OBSERVERS], Key =
								nil, DISPOSED_NSRC, LIVE_MAX_IDLE, nil, nil, Key - 1
						elseif ObserverCount == Cursor then
							S[Cursor + SIG_OBS0], S[OBSERVERS] = nil, Cursor - 1
						else
							Unsubscribe(S, NodeLocal, Cursor)
						end
						NodeLocal[E_SRC1], NodeLocal[E_SRC1 + 1] = nil, nil
					elseif Nsrc > E_SRC1 then
						UnsubSources(NodeLocal, E_SRC1, Nsrc)
					end
				else
					DisposeOne(NodeLocal)
				end
				if HasHooks or HasDestroys or FailedCount > 0 then
					for Rem = Key - 1, 2, -1 do
						DisposeOne(C[Rem])
					end
					break
				end
				Key -= 1
			end
		else
			for Key = C[1], 2, -1 do
				DisposeOne(C[Key])
			end
		end
		if AnyCleanups and C.Fns then
			RunProtected(C.Fns, ValueLocal, Destroyed, "cleanup")
		end
	end
	@native
	function DisposeChildren(OwnerLocal: any, Slot: number, ValueLocal: any, Destroyed: boolean)
		const C = OwnerLocal[Slot]
		OwnerLocal[Slot] = false
		DisposeChildList(C, ValueLocal, Destroyed)
	end
	const function RunDestroys(Destroys: { any }?, ValueLocal: any)
		if Destroys then
			DropDestroyCount()
			RunProtected(Destroys, ValueLocal, true, "onDestroy")
		end
	end
	const function Finish(Count: any)
		if HasHooks and Count.Hooks then
			const Nh = Count.Hooks
			if Nh[4] then
				Nh[5] = true
			else
				Count.Hooks = nil
			end
			DropHookCount()
		end
	end
	@native
	function DisposeOne(NodeLocal: any)
		const H = NodeLocal[HEIGHT]
		local ValueLocal: any, Destroys: { any }?, Unobs: (() -> ())? = nil, nil, nil
		if H == nil then
			const Count = NodeLocal[OBSERVERS]
			if Count == nil then
				return
			end
			const HooksLocal, OwnedLocal = NodeLocal.Hooks, NodeLocal.Owned
			Destroys, ValueLocal = NodeLocal.Destroys, NodeLocal[VALUE]
			if HooksLocal then
				DropHookCount()
				if HooksLocal[3] then
					Unobs, HooksLocal[1], HooksLocal[2], HooksLocal[3] = HooksLocal[2], nil, nil, false
				end
			end
			if NodeLocal.Equals then
				LiveSigEquals -= 1
				HasSigEquals = LiveSigEquals > 0
			end
			for Index = SIG_OBS1, Count + SIG_OBS0 do
				RemoveSource(NodeLocal[Index], NodeLocal)
			end
			table.clear(NodeLocal)
			if OwnedLocal then
				DisposeChildList(OwnedLocal, ValueLocal, true)
			end
			if Unobs then
				RunHookNow(Unobs, "onUnobserved")
			end
			RunDestroys(Destroys, ValueLocal)
			return
		elseif H == SCOPE then
			if NodeLocal[FN] == false then
				return
			end
			NodeLocal[FN] = false
			if NodeLocal[CHILDREN] then
				DisposeChildren(NodeLocal, CHILDREN, nil, true)
			end
			if
				QueueCapacity > 4096
				and QueueHead > QueueTail
				and ActiveOwner == nil
				and TrackingNode == nil
				and not Flushing
			then
				Queue, QueueCapacity = {}, 0
			end
		else
			const IsEff = H == INF
			const FnSlot, ChSlot, NsrcSlot =
				if IsEff then E_FN else FN, if IsEff then E_CHILDREN else CHILDREN, if IsEff then E_NSRC else NSRC
			if NodeLocal[FnSlot] == nil then
				return
			end
			const Hooked = HasHooks
			if Hooked then
				HookDepth += 1
			end
			if not IsEff then
				ValueLocal = NodeLocal[VALUE]
				if LiveCompEquals > 0 and NodeLocal.Equals then
					LiveCompEquals -= 1
					SlowCommit = LiveCompEquals > 0 or FailedCount > 0
				end
				if FailedCount > 0 then
					Unfail(NodeLocal)
				end
			end
			const ObserverCount, Nsrc = if IsEff then true else NodeLocal[OBSERVERS], NodeLocal[NsrcSlot]
			NodeLocal[FnSlot], NodeLocal[STAMP], NodeLocal[NsrcSlot] =
				nil, if IsEff then INF else LIVE_MAX_IDLE, DISPOSED_NSRC
			if NodeLocal[ChSlot] then
				DisposeChildren(NodeLocal, ChSlot, ValueLocal, true)
			end
			if IsEff then
				UnsubSources(NodeLocal, E_SRC1, Nsrc)
			else
				if ObserverCount then
					const IsList = not ObserverCount[HEIGHT]
					for Index = OBS1, if IsList then ObserverCount[1] else OBS1 do
						RemoveSource(if IsList then ObserverCount[Index] else ObserverCount, NodeLocal)
					end
					NodeLocal[OBSERVERS] = false
					UnsubSources(NodeLocal, SRC1, Nsrc)
					if Hooked then
						FireHook(NodeLocal)
					end
				else
					ClearRange(NodeLocal, SRC1, Nsrc - 1)
				end
				NodeLocal[VALUE], NodeLocal[OBSERVERS] = nil, nil
			end
			if Hooked then
				EndHooks()
			end
		end
		Finish(NodeLocal)
		if HasDestroys and NodeLocal.Destroys then
			Destroys, NodeLocal.Destroys = NodeLocal.Destroys, nil
			RunDestroys(Destroys, ValueLocal)
		end
	end
end

@native
const function Reap(O: any, ...: any)
	const H = O[HEIGHT]
	if H == nil then
		const OwnedLocal = O.Owned
		if OwnedLocal then
			O.Owned = nil
			DisposeChildList(OwnedLocal, nil, true)
		end
		return
	end
	const Slot = if H == INF then E_CHILDREN else CHILDREN
	if O[Slot] then
		DisposeChildren(O, Slot, nil, true)
	end
end

-- Evaluation, settling & pulling --------------------------------------------------------------------------------------

@native
const function NotifyObservers(ObserverCount: any, NodeLocal: any)
	const RLocal, E, X, IsList = TrackingNode, EvaluatingNode, RunningEffect, not ObserverCount[HEIGHT]
	for Index = OBS1, if IsList then ObserverCount[1] else OBS1 do
		const O = if IsList then ObserverCount[Index] else ObserverCount
		if O ~= RLocal and O ~= E then
			if X == nil then
				MarkOne(O)
			else
				MarkOrDefer(O, NodeLocal, X)
			end
		end
	end
end
@native
const function PropagateChange(NodeLocal: any, ObserverCount: any, Deferred: boolean, IsSelfPull: boolean)
	if IsSelfPull then
		if NestedRunning > 0 and Epoch ~= OuterEpoch then
			ScanOuterEffects(NodeLocal, nil, true)
		end
	elseif TrackingNode or RunningEffect ~= NoEffect or (NestedRunning > 0 and Epoch ~= OuterEpoch) then
		MarkSelf(NodeLocal)
	end
	if ObserverCount and not Deferred then
		NotifyObservers(ObserverCount, NodeLocal)
		WakeIfPending()
	end
end
@native
const function MarkChanged(NodeLocal: any, IsSelfPull: boolean?)
	Epoch += 1
	NodeLocal[CHANGED] = Epoch
	PropagateChange(NodeLocal, NodeLocal[OBSERVERS], false, IsSelfPull == true)
end
function Unfail(NodeLocal: any): boolean
	const At = Failed[NodeLocal]
	if At == nil then
		return false
	end
	Failed[NodeLocal], FailedCount = nil, FailedCount - 1
	if FailedCount == 0 then
		SlowCommit = LiveCompEquals > 0
	end
	return At == NodeLocal[CHANGED]
end
@native
const function CommitValue(NodeLocal: any, New: any, ObserverCount: any, Deferred: boolean, IsSelfPull: boolean)
	NodeLocal[VALUE], NodeLocal[CHANGED] = New, Epoch
	if FailedCount > 0 then
		Unfail(NodeLocal)
	end
	PropagateChange(NodeLocal, ObserverCount, Deferred, IsSelfPull)
end
const function FinishErrored(NodeLocal: any, SourceIndex: number, NewList: any, Failure: any, IsSelfPull: boolean?)
	const TargetIdx, IsEff = if NewList then NewList[1] else SourceIndex, NodeLocal[HEIGHT] == INF
	if not NodeLocal[if IsEff then E_FN else FN] then
		Reap(NodeLocal)
		return
	end
	const Nslot = if IsEff then E_NSRC else NSRC
	const Last = NodeLocal[Nslot]
	if NewList or TargetIdx ~= Last then
		const SIdx, SNew = TrackingIndex, NewDependencies
		const OkRec, ErrRec =
			pcall(ReconcileLocal, NodeLocal, Nslot, Last, TargetIdx, NewList, IsEff or NodeLocal[OBSERVERS] ~= false)
		TrackingIndex, NewDependencies = SIdx, SNew
		if not OkRec then
			Warn(`[Interfacer] error reconciling failed node dependencies:\n{ErrRec}`)
		end
	end
	if IsEff then
		return
	end
	NodeLocal.Err, NodeLocal[STAMP] = Failure, if NodeLocal[OBSERVERS] then ERRORED else STALE
	if ForceCommitNode == NodeLocal then
		ForceCommitNode = nil
	end
	MarkChanged(NodeLocal, IsSelfPull)
	if not Failed[NodeLocal] then
		FailedCount, SlowCommit = FailedCount + 1, true
	end
	Failed[NodeLocal] = NodeLocal[CHANGED]
end
@native
const function ReconcileComputed(NodeLocal: any, SourceIndex: number, Last: number, NewList: any): boolean
	const SavedForced = SlowCommit and ForceCommitNode == NodeLocal
	if SavedForced then
		ForceCommitNode = nil
	end
	if not NodeLocal[FN] then
		NodeLocal[VALUE] = nil
		Reap(NodeLocal)
		return false
	end
	ReconcileLocal(
		NodeLocal,
		NSRC,
		Last,
		if NewList then NewList[1] else SourceIndex,
		NewList,
		NodeLocal[OBSERVERS] ~= false
	)
	if not NodeLocal[FN] then
		return false
	elseif SavedForced then
		ForceCommitNode = NodeLocal
	end
	return true
end
const function CommitComputedSlow(
	NodeLocal: any,
	New: any,
	Previous: any,
	ObserverCount: any,
	Def: boolean,
	SelfPull: boolean,
	...: any
)
	const Forced = ForceCommitNode == NodeLocal
	if Forced then
		ForceCommitNode = nil
	end
	if (not SameVal(New, Previous) or Forced) and (Previous == Previous or New ~= SAME_VALUE) then
		CommitValue(NodeLocal, New, ObserverCount, Def, SelfPull)
	elseif FailedCount > 0 and Unfail(NodeLocal) then
		MarkChanged(NodeLocal, SelfPull)
		NodeLocal[STAMP] = Epoch
	end
end
@native
const function RunComputed(NodeLocal: any)
	const PPullSelf = PullSelfNode
	const IsSelfPull = PPullSelf == NodeLocal
	PullSelfNode = nil
	local Deferred, RerunsCount = NodeLocal[STAMP] == DEFERRED, 0
	if Deferred and NodeLocal[CHILDREN] == nil then
		NodeLocal[CHILDREN] = false
	end
	while true do
		NodeLocal[STAMP] = Epoch
		if NodeLocal[CHILDREN] then
			DisposeChildren(NodeLocal, CHILDREN, NodeLocal[VALUE], false)
			if not NodeLocal[FN] then
				break
			end
		end
		const PNode, PIdx, PNew, PRun, PEval = TrackingNode, TrackingIndex, NewDependencies, TrackingRun, EvaluatingNode
		const HadExtra, PRunning = OwnExtra, RunningEffect
		local PCtx: any, POwner: any, PSet: boolean = nil, nil, false
		if HadExtra then
			PCtx, POwner, PSet = ActiveContext, ActiveOwner, OwnerSet
			OwnerSet, OwnExtra = false, false
			if PCtx ~= nil then
				SetCtx(nil)
			end
		end
		const EffFrame = if PRunning ~= NoEffect
				and SelfWritten ~= PRunning
				and (PEval == nil or PEval == PRunning)
			then PushOuterEffect(PRunning, PIdx, PNew, PRun, true, EffectEpoch, true)
			else nil
		EvaluatingNode, TrackingRun, TrackingNode, TrackingIndex, NewDependencies, ActiveChildren =
			NodeLocal, -1, NodeLocal, SRC1, nil, nil
		const New = NodeLocal[FN](NodeLocal[VALUE])
		const SourceIndex, NewList = TrackingIndex, NewDependencies
		TrackingNode, TrackingIndex, NewDependencies, TrackingRun, ActiveChildren, RunningEffect =
			PNode, PIdx, PNew, PRun, nil, PRunning
		if HadExtra then
			if PCtx ~= nil or ActiveContext ~= nil then
				SetCtx(PCtx)
			end
			ActiveOwner, OwnerSet, OwnExtra = POwner, PSet, PSet or PCtx ~= nil
		elseif OwnExtra then
			SetCtx(nil)
			OwnerSet, OwnExtra = false, false
		end
		if EffFrame ~= nil and PopOuterEffect(PRunning, EffFrame) then
			SelfWritten = PRunning
		end
		local ObserverCount, Last = NodeLocal[OBSERVERS], NodeLocal[NSRC]
		if SourceIndex ~= Last then
			if not ObserverCount and SourceIndex > Last then
				NodeLocal[NSRC] = SourceIndex
			else
				if not SlowCommit and NodeLocal[FN] then
					ReconcileLocal(
						NodeLocal,
						NSRC,
						Last,
						if NewList then NewList[1] else SourceIndex,
						NewList,
						ObserverCount ~= false
					)
					if not NodeLocal[FN] then
						EvaluatingNode = PEval
						break
					end
				elseif not ReconcileComputed(NodeLocal, SourceIndex, Last, NewList) then
					EvaluatingNode = PEval
					break
				end
				ObserverCount = NodeLocal[OBSERVERS]
			end
		end
		EvaluatingNode = PEval
		const SelfDirty, PrevVal = NodeLocal[STAMP] == 0, NodeLocal[VALUE]
		NodeLocal[STAMP] = if ObserverCount and NodeLocal[HEIGHT] <= HeapMin
			then NodeLocal[HEIGHT] + LIVE_BASE
			else Epoch
		if SlowCommit then
			CommitComputedSlow(NodeLocal, New, PrevVal, ObserverCount, Deferred, IsSelfPull)
		elseif
			New ~= PrevVal
			and (type(New) ~= "number" or New == New or type(PrevVal) ~= "number" or PrevVal == PrevVal)
		then
			NodeLocal[VALUE] = New
			NodeLocal[CHANGED] = Epoch
			if (ObserverCount and not Deferred) or TrackingNode or RunningEffect ~= NoEffect or NestedRunning > 0 then
				PropagateChange(NodeLocal, ObserverCount, Deferred, IsSelfPull)
			end
		end
		if not SelfDirty then
			break
		end
		Deferred, RerunsCount = false, RerunsCount + 1
		if RerunsCount > RERUN_LIMIT then
			TrackingNode, TrackingIndex, NewDependencies, EvaluatingNode = NodeLocal, NodeLocal[NSRC], nil, NodeLocal
			error("Interfacer detected a cyclic or unstable computed", 0)
		end
	end
	PullSelfNode = PPullSelf
end

-- stI: 0 = run now (dirty/DEFERRED), <0 = waiting on source at -i, >=SRC1 = scanning from i.
const PullPoolNode: { any }, PullPoolI: { number } = {}, {}
local PullPoolBusy = false
local PullGraph: (root: any) -> ()
do
	@native
	const function InitSlot(Count: any): number
		const St, LiveLocal = Count[STAMP], IsLiveNode(Count)
		return if (LiveLocal and St == DEFERRED) or (not LiveLocal and St <= 0) then 0 else SRC1
	end
	@native
	function PullGraph(Root: any)
		const PNode, WasBusy = TrackingNode, PullPoolBusy
		const StackNodes: { any } = if WasBusy then {} else PullPoolNode
		const StackIndices = if WasBusy then {} else PullPoolI
		TrackingNode, PullPoolBusy, StackNodes[1], StackIndices[1] = nil, true, Root, InitSlot(Root)
		local StackPointer = 1
		while StackPointer > 0 do
			const NodeLocal = StackNodes[StackPointer]
			local Index, Dirty, Pushed = StackIndices[StackPointer], false, false
			const IsLive = IsLiveNode(NodeLocal)
			if Index < 0 then
				Index = -Index
				const S = NodeLocal[Index]
				if not S then
					StackNodes[StackPointer], StackPointer = nil, StackPointer - 1
					continue
				end
				Index = if S[CHANGED] == nil or S[CHANGED] > NodeLocal[STAMP] then 0 else Index + 2
			end
			if NodeLocal[FN] and Index > 0 then
				const Stamp, Last = NodeLocal[STAMP], NodeLocal[NSRC] - 2
				while Index <= Last do
					const S = NodeLocal[Index]
					if not S then
						break
					end
					const St, Sh = S[STAMP], S[HEIGHT]
					const Stale = Sh ~= nil and St > LiveMax and St ~= Epoch
					if IsLive then
						Index += 2
						if Stale and Sh >= HeapMin and (St ~= ERRORED or Sh > HeapMin) then
							StackIndices[StackPointer], StackPointer = Index, StackPointer + 1
							StackNodes[StackPointer], StackIndices[StackPointer], Pushed =
								S, if St == DEFERRED then 0 else SRC1, true
							break
						end
					else
						if St == STALE or (Stale and (St ~= ERRORED or (S[OBSERVERS] and Sh > HeapMin))) then
							const SLive = IsLiveNode(S)
							if (SLive and (St == DEFERRED or St >= STALE or Sh > HeapMin)) or (not SLive and S[FN]) then
								StackIndices[StackPointer], StackPointer =
									if St == STALE then 0 else -Index, StackPointer + 1
								StackNodes[StackPointer], StackIndices[StackPointer], Pushed = S, InitSlot(S), true
								break
							elseif SLive and St ~= ERRORED then
								S[STAMP] = Sh + LIVE_BASE
							elseif St == STALE then
								Dirty = true
								break
							end
						end
						const C = if Sh then S[CHANGED] else St
						if C == nil or C > Stamp then
							Dirty = true
							break
						end
						Index += 2
					end
				end
			end
			if not Pushed then
				StackNodes[StackPointer], StackPointer = nil, StackPointer - 1
				if StackPointer == 0 then
					TrackingNode = PNode
				end
				if NodeLocal[FN] then
					const St = NodeLocal[STAMP]
					if Index == 0 or (IsLive and St <= 0 and St >= STALE) or (not IsLive and Dirty) then
						RunComputed(NodeLocal)
					elseif St ~= ERRORED then
						NodeLocal[STAMP] = if IsLive and NodeLocal[HEIGHT] <= HeapMin
							then NodeLocal[HEIGHT] + LIVE_BASE
							else Epoch
					end
				end
			end
		end
		PullPoolBusy, TrackingNode = WasBusy, PNode
	end
end

@native
const function Guarded(F: (any) -> (), NodeLocal: any, Check: number?, RPullSelf: any, RLivePull: boolean?)
	const PNode, PIdx, PNew, PRun, PEval, PRunning, POuterEp =
		TrackingNode, TrackingIndex, NewDependencies, TrackingRun, EvaluatingNode, RunningEffect, OuterEpoch
	const HadEffFrame = PRunning ~= NoEffect and NestedRunning > 0 and ActiveEffects[PRunning] ~= nil
	const CurPullSelf, CurLivePull, HadExtra, PCtx, POwner, PSet, WasPullBusy =
		PullSelfNode, LivePull, OwnExtra, ActiveContext, ActiveOwner, OwnerSet, PullPoolBusy
	local Succeeded, Failure = pcall(F, NodeLocal)
	if Succeeded then
		return
	end
	if not WasPullBusy and PullPoolBusy then
		PullPoolBusy = false
		table.clear(PullPoolNode)
	end
	const E, SourceIndex, New = EvaluatingNode, TrackingIndex, NewDependencies
	TrackingNode, TrackingIndex, NewDependencies, TrackingRun, EvaluatingNode, RunningEffect, ActiveChildren =
		PNode, PIdx, PNew, PRun, PEval, PRunning, nil
	const Pushed = if not HadEffFrame
			and PRunning ~= nil
			and PRunning ~= OUTER_ACTIVE
		then ActiveEffects[PRunning]
		else nil
	if Pushed ~= nil then
		const WasWritten = PopOuterEffect(PRunning, Pushed)
		OuterEpoch = POuterEp
		if WasWritten then
			SelfWritten = PRunning
		end
	end
	SetCtx(if HadExtra then PCtx else nil)
	ActiveOwner, OwnerSet, OwnExtra, PullSelfNode, LivePull =
		if HadExtra then POwner else ActiveOwner, if HadExtra then PSet else false, HadExtra, nil, false
	if E ~= PEval and E then
		FinishErrored(E, SourceIndex, New, Failure, CurPullSelf == E)
	end
	const St = E and E[STAMP]
	if Check and Check < 64 and E ~= NodeLocal and (St == STALE or St == ERRORED) and NodeLocal[FN] then
		const Held = St == STALE
		if Held then
			E[STAMP] = ERRORED
		end
		PullSelfNode, LivePull = CurPullSelf, CurLivePull
		Succeeded, Failure = pcall(Guarded, F, NodeLocal, Check + 1, RPullSelf, RLivePull)
		if Held and E[STAMP] == ERRORED then
			E[STAMP] = STALE
		end
		if Succeeded then
			return
		end
	end
	PullSelfNode, LivePull =
		if Check ~= nil then RPullSelf else CurPullSelf, if Check ~= nil then RLivePull == true else CurLivePull
	MaybeFlushPrunes()
	error(Failure, 0)
end

@native
const function Pull(NodeLocal: any, ForSelf: boolean?)
	const St, PLivePull, PPullSelf, LiveLocal = NodeLocal[STAMP], LivePull, PullSelfNode, NodeLocal[OBSERVERS]
	LivePull = ForSelf == true
		and (PLivePull or (TrackingNode ~= nil and (TrackingNode[HEIGHT] == INF or TrackingNode[OBSERVERS] ~= false)))
	PullSelfNode = if ForSelf then NodeLocal else nil
	local Callback: ((any) -> ())? = nil
	if St == ERRORED and NodeLocal[FN] then
		if LiveLocal and not Flushing and TrackingNode == nil and EvaluatingNode == nil then
			NodeLocal[STAMP], Callback = 0, PullGraph
		else
			if LiveLocal and NodeLocal[HEIGHT] > HeapMin then
				Guarded(PullGraph, NodeLocal, 1, PPullSelf, PLivePull)
			end
			if NodeLocal[STAMP] == ERRORED then
				PullSelfNode, LivePull = PPullSelf, PLivePull
				MaybeFlushPrunes()
				error(NodeLocal.Err, 0)
			end
		end
	elseif (St == 0 and not LiveLocal) or (LiveLocal and St == DEFERRED) then
		Callback = RunComputed
	elseif
		St == 0
		or (LiveLocal and (St >= STALE or NodeLocal[HEIGHT] > HeapMin))
		or (not LiveLocal and NodeLocal[FN])
	then
		Callback = PullGraph
	elseif LiveLocal then
		NodeLocal[STAMP] = NodeLocal[HEIGHT] + LIVE_BASE
	end
	if Callback then
		Guarded(Callback, NodeLocal, 1, PPullSelf, PLivePull)
	end
	PullSelfNode, LivePull = PPullSelf, PLivePull
	MaybeFlushPrunes()
end

-- Effects, stabilization & flush --------------------------------------------------------------------------------------

const function Runaway(E: any, Ran: string)
	const Callback = E[E_FN]
	if Callback ~= nil then
		const S, L = (debug.info :: (any, string) -> (string, number))(Callback, "sl")
		Warn(`[Interfacer] an effect ({S}:{L}) {Ran} in one flush and was disposed: does it write what it reads?`)
		DisposeOne(E)
	end
end
@native
const function Requeue(E: any, ...: any)
	const Count = (Reruns[E] or 1) + 1
	if Count > RERUN_LIMIT then
		Runaway(E, `ran {RERUN_LIMIT} times`)
	else
		Reruns[E], AnyReruns = Count, true
		MarkOne(E)
		WakeIfPending()
	end
end
@native
const function RestoreExec(
	Count: any,
	SourceIndex: number,
	New: any,
	Run: number,
	Ev: any,
	Ow: any,
	Set: boolean,
	Ch: any,
	Ps: any,
	Lp: boolean,
	ContextValue: any
)
	TrackingNode, TrackingIndex, NewDependencies, TrackingRun, EvaluatingNode, ActiveOwner, OwnerSet, ActiveChildren =
		Count, SourceIndex, New, Run, Ev, Ow, Set, Ch
	PullSelfNode, LivePull, OwnExtra = Ps, Lp, Set or ContextValue ~= nil
end
@native
const function ExecEffect(E: any, IsSync: boolean): (boolean, any)
	if not IsSync then
		for Index = E_SRC1, E[E_NSRC] - 2, 2 do
			const S = E[Index]
			if not S then
				break
			end
			const Sh, Sst = S[HEIGHT], S[STAMP]
			if
				Sh
				and Sst > LiveMax
				and Sst ~= Epoch
				and (Sst ~= ERRORED or Sh > HeapMin)
				and (S[OBSERVERS] or S[FN])
			then
				PullGraph(S)
				if not E[E_FN] then
					return true, nil
				end
			end
		end
		if E[STAMP] ~= 0 or not E[E_FN] then
			return true, nil
		end
	end
	const PNode, PIdx, PNew, PRun, PEval, PCtx =
		TrackingNode, TrackingIndex, NewDependencies, TrackingRun, EvaluatingNode, ActiveContext
	const PPullSelf, PLivePull, POwner, PSet, PCh = PullSelfNode, LivePull, ActiveOwner, OwnerSet, ActiveChildren
	const PRunning, PSelf, PEffEpoch = RunningEffect, SelfWritten, EffectEpoch
	OwnerSet = false
	if IsSync then
		ActiveOwner = nil
	else
		PullSelfNode, LivePull = nil, false
		if E[E_CHILDREN] then
			DisposeChildren(E, E_CHILDREN, nil, false)
			if not E[E_FN] then
				PullSelfNode, LivePull, OwnerSet, OwnExtra = PPullSelf, PLivePull, PSet, PSet or PCtx ~= nil
				return true, nil
			end
		end
	end
	const OuterFrame = if not IsSync and PRunning ~= NoEffect
		then PushOuterEffect(PRunning, PIdx, PNew, PRun, PEval == nil or PEval == PRunning, PEffEpoch, false)
		else nil
	E[STAMP], EvaluatingNode = INF, E
	if not IsSync then
		SetCtx(if HasEffContext then E.Ctx else nil)
		EffectEpoch = if HeapMin == INF and not SlowCommit then Epoch else -1
	end
	OwnExtra, RunningEffect, SelfWritten, TrackingNode, TrackingIndex, NewDependencies, TrackingRun, ActiveChildren =
		ActiveContext ~= nil, if IsSync then NoEffect else E, nil, E, E_SRC1, nil, -1, nil
	const Succeeded, Failure = pcall(E[E_FN])
	const SourceIndex, NewList, WasSelf = TrackingIndex, NewDependencies, SelfWritten == E
	SetCtx(PCtx)
	EffectEpoch, RunningEffect = PEffEpoch, PRunning
	if OuterFrame ~= nil and PopOuterEffect(PRunning, OuterFrame) then
		Requeue(PRunning)
	end
	if not Succeeded then
		SelfWritten = PSelf
		if not IsSync then
			PullSelfNode, LivePull = PPullSelf, PLivePull
			error(Failure, 0)
		end
		RestoreExec(PNode, PIdx, PNew, PRun, PEval, POwner, PSet, PCh, PPullSelf, PLivePull, PCtx)
		if NewList then
			ClearRange(NewList, 3, NewList[2])
			FreeNew = NewList
		end
		E[E_FN] = nil
		if E[E_CHILDREN] then
			DisposeChildren(E, E_CHILDREN, nil, true)
		end
		return false, Failure
	end
	if WasSelf or SelfWritten == nil or IsSync then
		SelfWritten = PSelf
	end
	if IsSync then
		RestoreExec(PNode, PIdx, PNew, PRun, PEval, POwner, PSet, PCh, PPullSelf, PLivePull, PCtx)
		if not E[E_FN] or (SourceIndex == E_SRC1 and NewList == nil and E[E_CHILDREN] == false) then
			E[E_FN] = nil
			return true, nil
		elseif SourceIndex == E_SRC1 and NewList == nil then
			return true, E
		end
	elseif WasSelf and E[E_FN] then
		Requeue(E)
	end
	const Last = E[E_NSRC]
	if E[E_FN] and (IsSync or SourceIndex ~= Last) then
		if not IsSync then
			TrackingIndex, NewDependencies = Last, nil
		end
		ReconcileLocal(E, E_NSRC, Last, if NewList then NewList[1] else SourceIndex, NewList, true)
	end
	if IsSync then
		if WasSelf and E[E_FN] then
			MarkOne(E)
			WakeIfPending()
		end
	else
		RestoreExec(PNode, PIdx, PNew, PRun, PEval, POwner, PSet, nil, PPullSelf, PLivePull, PCtx)
		if not E[E_FN] then
			Reap(E)
		end
	end
	MaybeFlushPrunes()
	return true, if IsSync then E else nil
end
@native
const function RunEffectNow(E: any)
	ExecEffect(E, false)
end
@native
const function SyncEffect(Callback: () -> ()): (boolean, any)
	const Count: any = { Callback, INF, INF, E_SRC1, false, nil, nil }
	if ActiveContext ~= nil then
		Count.Ctx, HasEffContext = ActiveContext, true
	end
	return ExecEffect(Count, true)
end

local Stabilize: () -> ()
do
	@native
	const function CheckDeferOrDispose(NodeLocal: any, Obs0: any, Children: any, ...: any): boolean
		if Children then
			DisposeChildren(NodeLocal, CHILDREN, NodeLocal[VALUE], false)
			return NodeLocal[FN] ~= nil
		end
		const IsList = not Obs0[HEIGHT]
		for Index = OBS1, if IsList then Obs0[1] else OBS1 do
			const O = if IsList then Obs0[Index] else Obs0
			const Ost = O[STAMP]
			if (Ost ~= 0 and Ost ~= DEFERRED) or O[HEIGHT] == INF then
				return true
			end
		end
		NodeLocal[STAMP] = DEFERRED
		return false
	end

	@native
	const function CheckObsDeferred(NodeLocal: any, Obs0: any, Children: any): boolean
		if Children then
			return CheckDeferOrDispose(NodeLocal, Obs0, Children)
		end
		const Oh0 = Obs0[HEIGHT]
		if Oh0 then
			const St1 = Obs0[STAMP]
			if (St1 == 0 or St1 == DEFERRED) and Oh0 ~= INF then
				NodeLocal[STAMP] = DEFERRED
				return false
			end
			return true
		end
		return CheckDeferOrDispose(NodeLocal, Obs0, nil)
	end
	@native
	const function StabilizeReconcile(NodeLocal: any, SourceIndex: number, Last: number): boolean
		const NewList = NewDependencies
		TrackingIndex, NewDependencies = Last, nil
		if not SlowCommit and NodeLocal[FN] then
			ReconcileLocal(
				NodeLocal,
				NSRC,
				Last,
				if NewList then NewList[1] else SourceIndex,
				NewList,
				NodeLocal[OBSERVERS] ~= false
			)
			if not NodeLocal[FN] then
				TrackingNode = nil
				return false
			end
		elseif not ReconcileComputed(NodeLocal, SourceIndex, Last, NewList) then
			TrackingNode = nil
			return false
		end
		if NodeLocal[STAMP] ~= 0 then
			NodeLocal[STAMP] = if NodeLocal[OBSERVERS] ~= false then NodeLocal[HEIGHT] + LIVE_BASE else Epoch
		end
		return true
	end
	@native
	const function FanoutObservers(ObserverCount: any)
		const Hp, Q = Heap, Queue
		local Qt, HMax = QueueTail, HeapMax
		for Index = OBS1, ObserverCount[1] do
			const O = ObserverCount[Index]
			if O[STAMP] ~= 0 then
				O[STAMP] = 0
				const OH = O[HEIGHT]
				if OH ~= INF then
					if not O[NEXT] then
						O[NEXT], Hp[OH] = Hp[OH] or true, O
						if OH > HMax then
							HMax = OH
						end
					end
				else
					Qt += 1
					Q[Qt] = O
				end
			end
		end
		QueueTail, HeapMax = Qt, HMax
	end

	-- plexer-ignore[monster_functions]: hot-path stabilization loop kept inlined for zero-overhead benchmark throughput
	@native
	function Stabilize()
		const Hp, Q, HasNested = Heap, Queue, NestedRunning > 0
		NewDependencies, ActiveChildren = nil, nil
		local H = HeapMin
		while H <= HeapMax do
			local NodeLocal = Hp[H]
			if not NodeLocal then
				const HMax = HeapMax
				repeat
					H += 1
				until H > HMax or Hp[H]
				HeapMin = H
				if H > HMax then
					break
				end
				NodeLocal = Hp[H]
			end
			local LMax = H + LIVE_BASE
			LiveMax = LMax
			repeat
				local Nx = NodeLocal[NEXT]
				if Nx == true then
					Hp[H], HeapMin = false, H + 1
				else
					Hp[H] = Nx
				end
				NodeLocal[NEXT] = false
				if NodeLocal[STAMP] == 0 then
					if NodeLocal[HEIGHT] ~= H then
						Insert(NodeLocal)
					else
						local Obs0 = NodeLocal[OBSERVERS]
						if
							Obs0
							and NodeLocal[CHILDREN] ~= false
							and not CheckObsDeferred(NodeLocal, Obs0, NodeLocal[CHILDREN])
						then
							Obs0 = nil
						end
						if Obs0 then
							while true do
								NodeLocal[STAMP] = LMax
								TrackingRun = -1
								TrackingNode, TrackingIndex = NodeLocal, SRC1
								const Old = NodeLocal[VALUE]
								const New = NodeLocal[FN](Old)
								const SourceIndex, Last = TrackingIndex, NodeLocal[NSRC]
								if SourceIndex ~= Last and not StabilizeReconcile(NodeLocal, SourceIndex, Last) then
									break
								end
								if
									New ~= Old
									and (type(New) ~= "number" or New == New or type(Old) ~= "number" or Old == Old)
								then
									if SlowCommit then
										if New == SAME_VALUE then
											CommitComputedSlow(NodeLocal, New, Old, NodeLocal[OBSERVERS], false, false)
											break
										elseif FailedCount > 0 then
											Unfail(NodeLocal)
										end
									end
									NodeLocal[VALUE] = New
									NodeLocal[CHANGED] = Epoch
									if HasNested and Epoch ~= OuterEpoch then
										ScanOuterEffects(NodeLocal, nil, true)
									end
									const ObserverCount = NodeLocal[OBSERVERS]
									if ObserverCount then
										const Oh = ObserverCount[HEIGHT]
										if Oh then
											if ObserverCount[STAMP] ~= 0 then
												if Oh == INF then
													if HasNested and ActiveEffects[ObserverCount] ~= nil then
														ScanOuterEffects(NodeLocal, ObserverCount, true)
													else
														ObserverCount[STAMP] = 0
														const Qt = QueueTail + 1
														QueueTail, Q[Qt] = Qt, ObserverCount
													end
												elseif Oh <= HeapMin and ObserverCount[CHILDREN] == false then
													H = Oh
													const Nhp = Hp[Oh]
													if Nhp then
														Nx = Nhp
													else
														Nx = true
														HeapMin = Oh + 1
													end
													LMax = Oh + LIVE_BASE
													LiveMax = LMax
													NodeLocal = ObserverCount
													continue
												else
													ObserverCount[STAMP] = 0
													if not ObserverCount[NEXT] then
														ObserverCount[NEXT] = Hp[Oh] or true
														Hp[Oh] = ObserverCount
														if Oh > HeapMax then
															HeapMax = Oh
														end
													end
												end
											end
										elseif HasNested then
											NotifyObservers(ObserverCount, NodeLocal)
										else
											FanoutObservers(ObserverCount)
										end
									end
								elseif SlowCommit then
									CommitComputedSlow(NodeLocal, New, Old, NodeLocal[OBSERVERS], false, false)
								end
								break
							end
						end
					end
				end
				const NextH = HeapMin
				if NextH == H then
					NodeLocal = Hp[H]
					if NodeLocal ~= Nx then
						CheckCompRun(NodeLocal)
					end
				else
					if NextH < H and Hp[NextH] then
						CheckCompRun(Hp[NextH])
					end
					H = NextH
					break
				end
			until false
		end
		TrackingNode, HeapMin, LiveMax, HeapMax = nil, INF, LIVE_MAX_IDLE, 0
	end
end

local Flush: () -> ()
do
	const function Guard(Tail: number, ...: any)
		for Index = math.max(QueueHead, Counted + 1), Tail do
			const E = Queue[Index]
			if E[STAMP] == 0 and E[E_FN] then
				const Count = (Cycles[E] or 0) + 1
				if Count > RERUN_LIMIT then
					Runaway(E, "kept re-running")
				else
					Cycles[E] = Count
				end
			end
		end
		Counted, AnyReruns = Tail, true
	end
	@native
	const function ReconcileEffectDeps(E: any, SourceIndex: number, Last: number)
		if SourceIndex == Last + 2 and not HasHooks and E[E_FN] then
			const S = E[Last]
			if not S[HEIGHT] then
				const N0 = S[OBSERVERS]
				if N0 ~= nil then
					const Count = N0 + 1
					S[OBSERVERS], S[Count + SIG_OBS0], E[Last + 1] = Count, E, Count
				else
					E[Last + 1] = 0
				end
				E[E_NSRC] = SourceIndex
				return
			elseif S[OBSERVERS] == false then
				if GoLive(S, E) then
					E[Last + 1], E[E_NSRC] = OBS1, SourceIndex
					return
				end
			else
				const Back = Subscribe(S, E)
				if Back >= 0 then
					E[Last + 1], E[E_NSRC] = Back, SourceIndex
					return
				end
			end
			TrackingNode, RunningEffect, EvaluatingNode, TrackingIndex, NewDependencies = nil, NoEffect, E, Last, nil
			ReconcileLocal(E, E_NSRC, Last, SourceIndex, nil, true)
			return
		end
		const NewList = NewDependencies
		TrackingNode, RunningEffect, EvaluatingNode, TrackingIndex, NewDependencies = nil, NoEffect, E, Last, nil
		if E[E_FN] then
			ReconcileLocal(E, E_NSRC, Last, if NewList then NewList[1] else SourceIndex, NewList, true)
		end
		EvaluatingNode = nil
		if not E[E_FN] then
			Reap(E)
		end
	end
	@native
	const function Drain()
		while true do
			if HeapMin ~= INF then
				Stabilize()
			end
			const Qh, Tail = QueueHead, QueueTail
			if Qh > Tail then
				break
			end
			Passes += 1
			if Passes > GUARD_PASSES then
				Guard(Tail)
			end
			NewDependencies, ActiveChildren, EffectEpoch = nil, nil, if not SlowCommit then Epoch else -1
			const Q = Queue
			for Index = Qh, Tail do
				const E = Q[Index]
				QueueHead = Index + 1
				if E[STAMP] ~= 0 or not E[E_FN] then
					continue
				end
				if E[E_CHILDREN] then
					RunningEffect = NoEffect
					DisposeChildren(E, E_CHILDREN, nil, false)
					if not E[E_FN] then
						if HeapMin ~= INF then
							break
						end
						continue
					end
				end
				const Callback: () -> () = E[E_FN]
				E[STAMP], TrackingRun, RunningEffect, TrackingNode, TrackingIndex = INF, -1, E, E, E_SRC1
				if HasEffContext and E.Ctx ~= ActiveContext then
					const BaseCtx = ActiveContext
					SetCtx(E.Ctx)
					OwnExtra = E.Ctx ~= nil
					Callback()
					SetCtx(BaseCtx)
					OwnExtra = BaseCtx ~= nil
				else
					Callback()
				end
				const SourceIndex, Last = TrackingIndex, E[E_NSRC]
				if SelfWritten == E then
					SelfWritten = nil
					if E[E_FN] then
						Requeue(E)
					end
				end
				if SourceIndex ~= Last then
					ReconcileEffectDeps(E, SourceIndex, Last)
				end
				if HeapMin ~= INF then
					break
				end
			end
			TrackingNode, RunningEffect = nil, NoEffect
			if QueueHead > QueueTail then
				if QueueTail > 16384 then
					Queue, QueueCapacity = {}, 0
				elseif QueueHead == 2 and QueueTail == 1 then
					Q[1] = nil
				else
					QueueCapacity = math.max(QueueCapacity, QueueTail)
					table.clear(Q)
				end
				QueueHead, QueueTail, Counted = 1, 0, 0
				if HeapMin == INF then
					break
				end
			end
		end
	end
	local RawError: any = nil
	const function DrainTraceback(Failure: any): any
		RawError = Failure
		return Traceback(Failure)
	end
	const function Recover(Failure: any)
		repeat
			if PullPoolBusy then
				PullPoolBusy = false
				table.clear(PullPoolNode)
			end
			const E, RawErr, SourceIndex = TrackingNode or EvaluatingNode, RawError, TrackingIndex
			TrackingNode, EvaluatingNode, RawError, ActiveChildren, OwnExtra, RunningEffect =
				nil, nil, nil, nil, false, NoEffect
			SetCtx(nil)
			if E then
				FinishErrored(E, SourceIndex, NewDependencies, RawErr)
				NewDependencies = nil
				const H = E[HEIGHT]
				if (H == INF and E[E_FN]) or (H and H ~= SCOPE and E[FN] and not E[OBSERVERS]) then
					Warn(`[Interfacer] suppressed effect error:\n{Failure}`)
				end
			end
			local Succeeded
			Succeeded, Failure = (xpcall :: (any, any) -> (boolean, any))(Drain, DrainTraceback)
		until Succeeded
		RawError = nil
	end
	const function ClearReruns()
		table.clear(Reruns)
		table.clear(Cycles)
		AnyReruns = false
		if ComputedRunActive then
			table.clear(ComputedRuns)
			ComputedRunActive = false
		end
	end
	const function FlushSlow()
		const BaseCtx, PNode, PIdx, PNew, PRun, PEval =
			ActiveContext, TrackingNode, TrackingIndex, NewDependencies, TrackingRun, EvaluatingNode
		const PPullSelf, PLivePull, PRunning, PSelf, PEffEpoch, PSet =
			PullSelfNode, LivePull, RunningEffect, SelfWritten, EffectEpoch, OwnerSet
		const OuterFrame = if PRunning ~= NoEffect
			then PushOuterEffect(PRunning, PIdx, PNew, PRun, PEval == nil or PEval == PRunning, PEffEpoch, false)
			else nil
		TrackingNode, EvaluatingNode, OwnerSet, ActiveChildren, PullSelfNode, LivePull, EffectEpoch, RunningEffect, SelfWritten, OwnExtra =
			nil, nil, false, nil, nil, false, -1, NoEffect, nil, false
		if BaseCtx ~= nil then
			SetCtx(nil)
		end
		const Succeeded, Failure = (xpcall :: (any, any) -> (boolean, any))(Drain, DrainTraceback)
		local OkFlush, FlushErr: any = true, nil
		if not Succeeded then
			OkFlush, FlushErr = pcall(Recover, Failure)
		end
		if AnyReruns then
			ClearReruns()
		end
		Passes = 0
		const OuterWritten = if OuterFrame ~= nil then PopOuterEffect(PRunning, OuterFrame) else false
		EffectEpoch, TrackingNode, TrackingIndex, NewDependencies, TrackingRun, EvaluatingNode, ActiveChildren, PullSelfNode, LivePull =
			PEffEpoch, PNode, PIdx, PNew, PRun, PEval, nil, PPullSelf, PLivePull
		SetCtx(BaseCtx)
		RunningEffect, SelfWritten, OwnerSet, OwnExtra =
			PRunning, if OuterWritten then PRunning else PSelf, PSet, PSet or BaseCtx ~= nil
		Flushing = false
		if PendingPrunes ~= nil then
			MaybeFlushPrunes()
		end
		if not OkFlush then
			error(FlushErr, 0)
		end
	end
	const function FlushRecoverFast(Failure: any, PIdx: number, PNew: any, PRun: number)
		const OkFlush, FlushErr = pcall(Recover, Failure)
		TrackingIndex, NewDependencies, TrackingRun, Passes = PIdx, PNew, PRun, 0
		if AnyReruns then
			ClearReruns()
		end
		Flushing = false
		if PendingPrunes ~= nil then
			MaybeFlushPrunes()
		end
		if not OkFlush then
			error(FlushErr, 0)
		end
	end
	@native
	function Flush()
		if Flushing or (HeapMin == INF and QueueHead > QueueTail) then
			return
		end
		Flushing = true
		if
			TrackingNode == nil
			and EvaluatingNode == nil
			and RunningEffect == nil
			and not OwnExtra
			and not LivePull
			and PullSelfNode == nil
		then
			const PIdx, PNew, PRun = TrackingIndex, NewDependencies, TrackingRun
			const Succeeded, Failure = (xpcall :: (any, any) -> (boolean, any))(Drain, DrainTraceback)
			if not Succeeded then
				FlushRecoverFast(Failure, PIdx, PNew, PRun)
				return
			end
			TrackingIndex, NewDependencies, TrackingRun, Passes = PIdx, PNew, PRun, 0
			if AnyReruns then
				ClearReruns()
			end
			Flushing = false
			if PendingPrunes ~= nil then
				MaybeFlushPrunes()
			end
			return
		end
		FlushSlow()
	end
end

-- Ownership & dependency tracking -------------------------------------------------------------------------------------

@native
const function ChildrenOf(O: any): any
	const H = O[HEIGHT]
	const Slot: any = if H == nil then "Owned" elseif H == INF then E_CHILDREN else CHILDREN
	const C = O[Slot] or { 1 }
	O[Slot] = C
	return C
end

local AttachChild: (node: any) -> ()
do
	@native
	const function AttachSlow(NodeLocal: any, ...: any)
		const O = if OwnExtra then CurrentOwner() else (TrackingNode or ActiveOwner)
		if O then
			const C = ChildrenOf(O)
			const Count = C[1] + 1
			C[1], C[Count] = Count, NodeLocal
			if not OwnExtra and TrackingNode == nil and not Flushing and O[HEIGHT] == SCOPE then
				ActiveChildren = C
			end
		end
		if OwnExtra and ActiveContext ~= nil then
			const ContextValue, H = ActiveContext, NodeLocal[HEIGHT]
			NodeLocal.Ctx = ContextValue
			if H == INF then
				HasEffContext = true
			elseif H and H ~= SCOPE then
				const Callback = NodeLocal[FN]
				NodeLocal[FN] = function(Previous: any)
					const P, Pe = ActiveContext, OwnExtra
					SetCtx(ContextValue)
					OwnExtra = true
					const V = Callback(Previous)
					SetCtx(P)
					OwnExtra = Pe
					return V
				end
			end
		end
	end
	@native
	function AttachChild(NodeLocal: any)
		const C = ActiveChildren
		if C then
			const Count = C[1] + 1
			C[1], C[Count] = Count, NodeLocal
		elseif OwnExtra or TrackingNode or ActiveOwner then
			AttachSlow(NodeLocal)
		end
	end
end

local Track: (node: any) -> boolean
do
	local StampedRun, StampedTo = 0, 0
	@native
	const function TrackSlow(NodeLocal: any, RLocal: any, Run: number, New: any, SourceIndex: number, ...: any): boolean
		if New then
			if StampedRun ~= Run then
				StampedRun = Run
				for Index = if RLocal[HEIGHT] == INF then E_SRC1 else SRC1, New[1] - 2, 2 do
					RLocal[Index][SEEN] = Run
				end
				for Index = 3, New[2] do
					New[Index][SEEN] = Run
				end
				if NodeLocal[SEEN] == Run then
					return false
				end
			end
			NodeLocal[SEEN] = Run
			const Count = New[2] + 1
			New[2], New[Count] = Count, NodeLocal
			return true
		end
		local St = StampedTo
		if StampedRun ~= Run then
			StampedRun, St = Run, if SourceIndex < SRC1 or RLocal[HEIGHT] == INF then E_SRC1 else SRC1
		end
		if St < SourceIndex then
			for Index = St, SourceIndex - 2, 2 do
				RLocal[Index][SEEN] = Run
			end
			if NodeLocal[SEEN] == Run then
				StampedTo = SourceIndex
				return false
			end
		end
		NodeLocal[SEEN], StampedTo, TrackingIndex = Run, SourceIndex, DIVERGED
		const F = FreeNew
		if F then
			FreeNew, F[1], F[2], F[3], NewDependencies = nil, SourceIndex, 3, NodeLocal, F
		else
			NewDependencies = { SourceIndex, 3, NodeLocal }
		end
		return true
	end
	@native
	function Track(NodeLocal: any): boolean
		const RLocal = TrackingNode
		if NodeLocal[OBSERVERS] == nil then
			return false
		elseif NodeLocal == RLocal then
			if NodeLocal[OBSERVERS] or LivePull then
				error(CYCLE_ERR, 0)
			end
			return false
		end
		const SourceIndex = TrackingIndex
		if
			SourceIndex ~= DIVERGED
			and RLocal[SourceIndex] == nil
			and (SourceIndex == E_SRC1 or SourceIndex == SRC1)
		then
			RLocal[SourceIndex], RLocal[SourceIndex + 1], TrackingIndex = NodeLocal, 0, SourceIndex + 2
			return true
		end
		local Run = TrackingRun
		if Run <= 0 then
			Run = RunId + 1
			RunId, TrackingRun = Run, Run
		end
		const New = NewDependencies
		if not New and RLocal[SourceIndex] == nil then
			local St = StampedTo
			if StampedRun ~= Run then
				StampedRun, St = Run, if SourceIndex < SRC1 or RLocal[HEIGHT] == INF then E_SRC1 else SRC1
			end
			if St < SourceIndex then
				for Index = St, SourceIndex - 2, 2 do
					RLocal[Index][SEEN] = Run
				end
				if NodeLocal[SEEN] == Run then
					StampedTo = SourceIndex
					RLocal[SourceIndex] = false
					RLocal[SourceIndex] = nil
					return false
				end
			end
			NodeLocal[SEEN], RLocal[SourceIndex], RLocal[SourceIndex + 1], TrackingIndex, StampedTo =
				Run, NodeLocal, 0, SourceIndex + 2, SourceIndex + 2
			return true
		end
		return TrackSlow(NodeLocal, RLocal, Run, New, SourceIndex)
	end
end

-- Reads, writes, lifecycle hooks & node wrappers ----------------------------------------------------------------------

@native
const function MemoSlow(Count: any, TrackMode: number, ...: any): any
	local ForSelf = TrackMode == 1
	if TrackMode == 2 then
		const RLocal, SourceIndex = TrackingNode, TrackingIndex
		if
			(SourceIndex == SRC1 or SourceIndex == E_SRC1)
			and Count[OBSERVERS] ~= nil
			and Count ~= RLocal
			and RLocal[SourceIndex] == nil
		then
			RLocal[SourceIndex], RLocal[SourceIndex + 1], TrackingIndex, ForSelf = Count, 0, SourceIndex + 2, true
		else
			ForSelf = Track(Count)
		end
	end
	if Count[STAMP] > LiveMax and Count[STAMP] ~= Epoch then
		Pull(Count, ForSelf)
	end
	return Count[VALUE]
end
@native
const function PullValue(NodeLocal: any, H: number): any
	if H == INF then
		if NodeLocal[E_FN] and (NodeLocal[STAMP] == 0 or HeapMin ~= INF) then
			Guarded(RunEffectNow, NodeLocal)
		end
		return nil
	elseif H ~= SCOPE and NodeLocal[STAMP] > LiveMax and NodeLocal[STAMP] ~= Epoch then
		Pull(NodeLocal)
	end
	return NodeLocal[VALUE]
end
@native
const function GetSignal(NodeLocal: any): any
	const RLocal = TrackingNode
	if RLocal then
		const Index = TrackingIndex
		if RLocal[Index] == NodeLocal then
			TrackingIndex = Index + 2
			return NodeLocal[VALUE]
		elseif NodeLocal[SEEN] ~= TrackingRun then
			Track(NodeLocal)
		end
	end
	return NodeLocal[VALUE]
end
@native
const function GetMemo(NodeLocal: any): any
	const RLocal = TrackingNode
	if RLocal then
		const Index = TrackingIndex
		if RLocal[Index] == NodeLocal then
			TrackingIndex = Index + 2
			const St = NodeLocal[STAMP]
			return if St <= LiveMax or St == Epoch then NodeLocal[VALUE] else (MemoSlow(NodeLocal, 1))
		elseif NodeLocal[SEEN] ~= TrackingRun then
			return (MemoSlow(NodeLocal, 2))
		end
	end
	const St = NodeLocal[STAMP]
	return if St <= LiveMax or St == Epoch then NodeLocal[VALUE] else (MemoSlow(NodeLocal, 0))
end

@native
const function PeekComputed(NodeLocal: any): any
	if NodeLocal[STAMP] > LiveMax and NodeLocal[STAMP] ~= Epoch then
		Pull(NodeLocal)
	end
	return NodeLocal[VALUE]
end
@native
const function GetData(NodeLocal: any): any
	const H = NodeLocal[HEIGHT]
	return if H == nil
		then GetSignal(NodeLocal)
		elseif H ~= INF and H ~= SCOPE then GetMemo(NodeLocal)
		else PullValue(NodeLocal, H)
end
@native
const function PeekData(NodeLocal: any): any
	return if NodeLocal[HEIGHT] then PullValue(NodeLocal, NodeLocal[HEIGHT]) else NodeLocal[VALUE]
end

@native
const function CheckEquals(Equals: (any, any) -> boolean, ALocal: any, B: any): boolean
	const PNode = TrackingNode
	if PNode == nil then
		return Equals(ALocal, B)
	end
	TrackingNode = nil
	const Succeeded, Same = pcall(Equals, ALocal, B)
	TrackingNode = PNode
	if not Succeeded then
		error(Same, 0)
	end
	return Same
end
@native
const function SetSignal(NodeLocal: any, ValueLocal: any, Force: boolean?): any
	if not Force then
		const Previous = NodeLocal[VALUE]
		if HasSigEquals and NodeLocal.Equals then
			if CheckEquals(NodeLocal.Equals, Previous, ValueLocal) then
				return ValueLocal
			end
		elseif
			Previous == ValueLocal
			or (
				type(ValueLocal) == "number"
				and ValueLocal ~= ValueLocal
				and type(Previous) == "number"
				and Previous ~= Previous
			)
		then
			return ValueLocal
		end
	end
	const Count = NodeLocal[OBSERVERS]
	if not Count then
		return ValueLocal
	end
	const Ep = Epoch + 1
	NodeLocal[VALUE], Epoch, NodeLocal[SIG_CHANGED] = ValueLocal, Ep, Ep
	if not TrackingNode and not RunningEffect then
		if Count > 0 then
			const Hp, Q = Heap, Queue
			if Count == 1 then
				const O = NodeLocal[SIG_OBS1]
				if O[STAMP] ~= 0 then
					const H = O[HEIGHT]
					O[STAMP] = 0
					if H == INF then
						const Qt = QueueTail + 1
						QueueTail, Q[Qt] = Qt, O
					elseif not O[NEXT] then
						O[NEXT], Hp[H] = Hp[H] or true, O
						if H < HeapMin then
							HeapMin, LiveMax = H, H + LIVE_BASE
						end
						if H > HeapMax then
							HeapMax = H
						end
					end
				end
			else
				local Qt, HMin, HMax = QueueTail, HeapMin, HeapMax
				for Index = SIG_OBS1, Count + SIG_OBS0 do
					const O = NodeLocal[Index]
					if O[STAMP] ~= 0 then
						O[STAMP] = 0
						const H = O[HEIGHT]
						if H == INF then
							Qt += 1
							Q[Qt] = O
						elseif not O[NEXT] then
							O[NEXT], Hp[H] = Hp[H] or true, O
							if H < HMin then
								HMin = H
							end
							if H > HMax then
								HMax = H
							end
						end
					end
				end
				QueueTail, HeapMax = Qt, HMax
				if HMin < HeapMin then
					HeapMin, LiveMax = HMin, HMin + LIVE_BASE
				end
			end
			if WakeHook ~= nil and not Flushing then
				(WakeHook :: () -> ())()
			end
		end
		return ValueLocal
	end
	if Count > 0 then
		MarkObservers(NodeLocal, Count)
		if WakeHook ~= nil and not Flushing then
			(WakeHook :: () -> ())()
		end
	end
	MarkSelf(NodeLocal)
	return ValueLocal
end
@native
const function SetData(Count: any, V: any, F: boolean?): any
	const H = Count[HEIGHT]
	if H == nil then
		return SetSignal(Count, V, F)
	elseif H ~= INF and H ~= SCOPE then
		error("cannot write to a read-only computed node", 3)
	end
	return V
end
@native
const function UpdateNode(Count: any)
	const H = Count[HEIGHT]
	if H == nil then
		SetSignal(Count, Count[VALUE], true)
	elseif H ~= INF and H ~= SCOPE then
		error("cannot update a read-only computed node", 3)
	end
	WakeIfPending()
end
const function OnDestroy(NodeLocal: node, Callback: (oldValue: any) -> ())
	if IsDisposed(NodeLocal) then
		RunProtected({ Callback }, nil, true, "onDestroy")
	elseif NodeLocal.Destroys then
		table.insert(NodeLocal.Destroys, Callback)
	else
		NodeLocal.Destroys, LiveDestroys, HasDestroys = { Callback }, LiveDestroys + 1, true
	end
end
const function OnHook(NodeLocal: node, Which: number, Callback: () -> ()): any?
	if IsDisposed(NodeLocal) then
		return nil
	end
	-- Slots 1 and 2 hold callbacks, while slot 3 tracks observation.
	const H: { [number]: boolean | (() -> ()) } = NodeLocal.Hooks or { [3] = IsNodeObserved(NodeLocal) }
	if NodeLocal.Hooks == nil then
		NodeLocal.Hooks, LiveHooks, HasHooks = H, LiveHooks + 1, true
	end
	const Previous = H[Which]
	H[Which] = if type(Previous) == "function"
		then function()
			Previous()
			Callback()
		end
		else Callback
	return H
end
const function WatchUnobserved(NodeObj: any, Callback: () -> ()): () -> ()
	const Inner = rawget(NodeObj, 1)
	if not Inner or IsDisposed(Inner) then
		return Noop
	end
	local Active = true
	const function Wrapped()
		if Active then
			Callback()
		end
	end
	const H = OnHook(Inner, 2, Wrapped)
	return function()
		if not Active then
			return
		end
		Active = false
		const Cur = Inner.Hooks
		if Cur == H and not Cur[5] then
			if Cur[2] == Wrapped then
				Cur[2] = nil
			end
			if Cur[1] == nil and Cur[2] == nil then
				Inner.Hooks = nil
				DropHookCount()
			end
		end
	end
end

local Untrack: <A..., R...>(fn: (A...) -> R..., A...) -> R...

const Node: any, SignalMT: any, ComputedMT: any = (function(): (any, any, any)
	local Node: any
	const function ReadMeta(ALocal: any, CheckType: boolean): any
		const Metatable: any = getmetatable(ALocal)
		if CheckType and (Metatable == nil or type(Metatable) ~= "table" or Metatable.__type ~= Node) then
			return ALocal
		end
		const Rf: ((any) -> ())? = if Metatable ~= nil and Metatable ~= Node then Metatable.__refresh else nil
		if Rf ~= nil then
			Rf(ALocal)
		end
		return GetData(rawget(ALocal, 1))
	end
	@native
	const function NodeUpdate(self: any, Callback: ((current: any) -> any)?): any
		if Callback ~= nil then
			if type(Callback) ~= "function" then
				error(`node:update expected a function or nil, got {CompatTypeof(Callback)}`, 2)
			end
			const Cur = self:Peek()
			self:Set(if TrackingNode ~= nil then Untrack(Callback, Cur) else Callback(Cur))
		else
			UpdateNode(rawget(self, 1))
		end
		return self
	end
	Node = {
		__call = function(self: any, ValueLocal: any?, Force: boolean?): any
			const Count = rawget(self, 1)
			return if ValueLocal == nil and not Force then GetData(Count) else SetData(Count, ValueLocal, Force)
		end,
		__tostring = function(ALocal: any): string
			return tostring(ReadMeta(ALocal, false))
		end,
		__unm = function(ALocal: any): number
			return -ReadMeta(ALocal, false)
		end,
		__lt = function(ALocal: any, B: any): boolean
			return ReadMeta(ALocal, false) < ReadMeta(B, false)
		end,
		__le = function(ALocal: any, B: any): boolean
			return ReadMeta(ALocal, false) <= ReadMeta(B, false)
		end,
		__concat = function(ALocal: any, B: any): string
			return ReadMeta(ALocal, true) .. ReadMeta(B, true)
		end,
		__add = function(ALocal: any, B: any): number
			return ReadMeta(ALocal, true) + ReadMeta(B, true)
		end,
		__sub = function(ALocal: any, B: any): number
			return ReadMeta(ALocal, true) - ReadMeta(B, true)
		end,
		__mul = function(ALocal: any, B: any): number
			return ReadMeta(ALocal, true) * ReadMeta(B, true)
		end,
		__div = function(ALocal: any, B: any): number
			return ReadMeta(ALocal, true) / ReadMeta(B, true)
		end,
		__idiv = function(ALocal: any, B: any): number
			return ReadMeta(ALocal, true) // ReadMeta(B, true)
		end,
		__mod = function(ALocal: any, B: any): number
			return ReadMeta(ALocal, true) % ReadMeta(B, true)
		end,
		__pow = function(ALocal: any, B: any): number
			return ReadMeta(ALocal, true) ^ ReadMeta(B, true)
		end,
		--[[
		Reads the node's current value without subscribing the caller.
		]]
		Peek = function(self: any): any
			return PeekData(rawget(self, 1))
		end,
		--[[
		Reads the node's current value (`node()` does the same) and subscribes the active
		[computed](https://flux.kohl.gg/guide/concepts/computeds) or [effect](https://flux.kohl.gg/guide/concepts/effects).
		]]
		Get = function(self: any): any
			return GetData(rawget(self, 1))
		end,
		--[[
		Writes `value` (`node(value)` does the same) and skips propagation when it equals the current value under
		SameValueZero (`NaN == NaN` does not re-propagate) or the node's `equals` comparator. Pass `force = true` to
		notify dependents anyway.
		]]
		Set = function(self: any, ValueLocal: any, Force: boolean?): any
			return SetData(rawget(self, 1), ValueLocal, Force)
		end,
		--[[
		Notifies the node's dependents without changing its value, or updates it untracked via `fn(current)` when `fn`
		is provided.
		]]
		Update = NodeUpdate,
		--[[
		Disconnects the node from its sources and observers, then runs its pending
		[`Interfacer.Cleanup`](https://flux.kohl.gg/guide/concepts/effects#cleanup-with-flux-cleanup) values and `onDestroy`
		callbacks. Later reads return `nil`.
		]]
		Destroy = function(self: any)
			DisposeOne(rawget(self, 1))
		end,
		--[[
		Registers `fn` to run with the node's last value when the node is destroyed. Unlike `Interfacer.Cleanup`, `onDestroy`
		callbacks run only on final teardown and survive re-runs.
		]]
		OnDestroy = function(self: any, Callback: (oldValue: any) -> ())
			OnDestroy(rawget(self, 1), Callback)
		end,
		--[[
		Runs `fn()` whenever this node transitions from zero to one or more live observers.
		]]
		OnObserved = function(self: any, Callback: () -> ())
			OnHook(rawget(self, 1), 1, Callback)
		end,
		--[[
		Runs `fn()` whenever this node transitions from observed back to zero live observers.
		]]
		OnUnobserved = function(self: any, Callback: () -> ())
			OnHook(rawget(self, 1), 2, Callback)
		end,
	}
	Node.__type, Node.__index = Node, Node
	const function DeriveMT(Overrides: { [string]: any }, DropSet: boolean): any
		const Metatable: any = table.clone(Node)
		if DropSet then
			Metatable.Set, Metatable.Update = nil, nil
		end
		for Key, V in Overrides do
			Metatable[Key] = V
		end
		Metatable.__index = Metatable
		return table.freeze(Metatable)
	end
	@native
	const function SignalSet(self: any, ValueLocal: any, Force: boolean?): any
		return SetSignal(rawget(self, 1), ValueLocal, Force)
	end
	@native
	const function SignalPeek(self: any): any
		return rawget(self, 1)[VALUE]
	end
	@native
	const function SignalGet(self: any): any
		const NodeLocal = rawget(self, 1)
		const RLocal = TrackingNode
		if RLocal then
			const Index = TrackingIndex
			if RLocal[Index] == NodeLocal then
				TrackingIndex = Index + 2
				return NodeLocal[VALUE]
			elseif NodeLocal[SEEN] ~= TrackingRun then
				Track(NodeLocal)
			end
		end
		return NodeLocal[VALUE]
	end
	@native
	const function SignalCall(self: any, ValueLocal: any?, Force: boolean?): any
		const NodeLocal = rawget(self, 1)
		if ValueLocal == nil and not Force then
			const RLocal = TrackingNode
			if RLocal then
				const Index = TrackingIndex
				if RLocal[Index] == NodeLocal then
					TrackingIndex = Index + 2
					return NodeLocal[VALUE]
				elseif NodeLocal[SEEN] ~= TrackingRun then
					Track(NodeLocal)
				end
			end
			return NodeLocal[VALUE]
		end
		return SetSignal(NodeLocal, ValueLocal, Force)
	end
	@native
	const function ComputedPeek(self: any): any
		const NodeLocal = rawget(self, 1)
		if NodeLocal[STAMP] > LiveMax and NodeLocal[STAMP] ~= Epoch then
			Pull(NodeLocal)
		end
		return NodeLocal[VALUE]
	end
	@native
	const function ComputedGet(self: any): any
		const NodeLocal = rawget(self, 1)
		const RLocal = TrackingNode
		if RLocal then
			const Index = TrackingIndex
			if RLocal[Index] == NodeLocal then
				TrackingIndex = Index + 2
				const St = NodeLocal[STAMP]
				return if St <= LiveMax or St == Epoch then NodeLocal[VALUE] else (MemoSlow(NodeLocal, 1))
			elseif NodeLocal[SEEN] ~= TrackingRun then
				return (MemoSlow(NodeLocal, 2))
			end
		end
		const St = NodeLocal[STAMP]
		return if St <= LiveMax or St == Epoch then NodeLocal[VALUE] else (MemoSlow(NodeLocal, 0))
	end
	@native
	const function ComputedCall(self: any, ValueLocal: any?, Force: boolean?): any
		if ValueLocal ~= nil or Force then
			error("cannot write to a read-only computed node", 2)
		end
		const NodeLocal = rawget(self, 1)
		const RLocal = TrackingNode
		if RLocal then
			const Index = TrackingIndex
			if RLocal[Index] == NodeLocal then
				TrackingIndex = Index + 2
				const St = NodeLocal[STAMP]
				return if St <= LiveMax or St == Epoch then NodeLocal[VALUE] else (MemoSlow(NodeLocal, 1))
			elseif NodeLocal[SEEN] ~= TrackingRun then
				return (MemoSlow(NodeLocal, 2))
			end
		end
		const St = NodeLocal[STAMP]
		return if St <= LiveMax or St == Epoch then NodeLocal[VALUE] else (MemoSlow(NodeLocal, 0))
	end
	const SignalMT = DeriveMT({
		__call = SignalCall,
		Peek = SignalPeek,
		Get = SignalGet,
		Set = SignalSet,
	}, false)
	const ComputedMT = DeriveMT({
		__call = ComputedCall,
		Peek = ComputedPeek,
		Get = ComputedGet,
	}, true)
	Register(Node, Node.Destroy)
	Register(SignalMT, Node.Destroy)
	Register(ComputedMT, Node.Destroy)
	return Node, SignalMT, ComputedMT
end)()

@native
const function IsNodeMT(Metatable: any): boolean
	return Metatable ~= nil
		and (
			Metatable == SignalMT
			or Metatable == ComputedMT
			or Metatable == Node
			or (type(Metatable) == "table" and Metatable.__type == Node)
		)
end
@native
const function IsNode(Object: unknown): boolean
	return IsNodeMT(getmetatable(Object :: any))
end
@native
const function IsReactive(V: unknown): boolean
	return type(V) == "function" or IsNode(V)
end

-- Untracking, owners & isolation --------------------------------------------------------------------------------------

@native
const function SuspendTracking(): (any, any, boolean, any)
	const Count, POwner, PSet, PEval = TrackingNode, ActiveOwner, OwnerSet, EvaluatingNode
	TrackingNode, ActiveChildren = nil, nil
	if Count then
		if PEval == nil and Count ~= RunningEffect then
			EvaluatingNode = Count
		end
		if not PSet then
			ActiveOwner, OwnerSet, OwnExtra = Count, true, true
		end
	end
	return Count, POwner, PSet, PEval
end
@native
const function ReadValue(ObjectLocal: any, Tracked: boolean): any
	const Kind = type(ObjectLocal)
	if Kind == "table" then
		const Metatable = getmetatable(ObjectLocal)
		if Metatable == SignalMT then
			return if Tracked then GetSignal(rawget(ObjectLocal, 1)) else rawget(ObjectLocal, 1)[VALUE]
		elseif Metatable == ComputedMT then
			return if Tracked then GetMemo(rawget(ObjectLocal, 1)) else PeekComputed(rawget(ObjectLocal, 1))
		elseif IsNodeMT(Metatable) then
			const Rf: ((any) -> ())? = (Metatable :: any).__refresh
			if Rf ~= nil then
				Rf(ObjectLocal)
			end
			return if Tracked then GetData(rawget(ObjectLocal, 1)) else PeekData(rawget(ObjectLocal, 1))
		end
	elseif Kind == "function" then
		if Tracked or TrackingNode == nil then
			return (ObjectLocal :: () -> any)()
		end
		const Count, POwner, PSet, PEval = SuspendTracking()
		const Succeeded, Result = pcall(ObjectLocal :: () -> any)
		TrackingNode, ActiveChildren, ActiveOwner, OwnerSet, EvaluatingNode, OwnExtra =
			Count, nil, POwner, PSet, PEval, PSet or ActiveContext ~= nil
		if not Succeeded then
			error(Result, 0)
		end
		return Result
	end
	return ObjectLocal
end
@native
const function CleanupLocal<T>(Object: T & Clean.CheckCleanable<T, false>)
	const OwnerLocal = CurrentOwner()
	if not OwnerLocal then
		error("cannot cleanup outside a reactive owner", 2)
	elseif type(Object) ~= "function" and not IsCleanable(Object) then
		error(`cannot cleanup given object: {typeof(Object)}`, 2)
	end
	AnyCleanups = true
	const C = ChildrenOf(OwnerLocal)
	if C.Fns then
		table.insert(C.Fns, Object)
	else
		C.Fns = { Object }
	end
end
const RootOwnerTokens: { [any]: any } = setmetatable({}, { __mode = "kv" })
@native
const function GetOwner(): Owner?
	const O, ContextValue = CurrentOwner(), ActiveContext
	if O ~= nil and O.Ctx ~= ContextValue then
		const Tokens = if ContextValue ~= nil
			then (ContextValue.Tokens or setmetatable({}, { __mode = "kv" }))
			else RootOwnerTokens
		if ContextValue ~= nil then
			ContextValue.Tokens = Tokens
		end
		const Tok = Tokens[O] or { [HEIGHT] = OWNER_TOKEN, Owner = O, Ctx = ContextValue }
		Tokens[O] = Tok
		return Tok
	end
	return O
end
Clock._internal.SetOwnerHooks(GetOwner, CleanupLocal)

@native
const function Suspend(): (boolean, any, any, boolean, any, any, any)
	const PNode, POwner, PSet, PEval, PCh = TrackingNode, ActiveOwner, OwnerSet, EvaluatingNode, ActiveChildren
	if PNode == nil and POwner == nil and not PSet and PEval == nil and PCh == nil then
		return false, nil, nil, false, nil, nil, nil
	end
	const PCtx = ActiveContext
	TrackingNode, ActiveOwner, OwnerSet, OwnExtra, EvaluatingNode, ActiveChildren =
		nil, nil, false, PCtx ~= nil, nil, nil
	return true, PNode, POwner, PSet, PCtx, PEval, PCh
end
@native
const function Restore(Active: boolean, PNode: any, POwner: any, PSet: boolean, PCtx: any, PEval: any, PCh: any)
	if Active then
		TrackingNode, ActiveOwner, OwnerSet, EvaluatingNode, ActiveChildren = PNode, POwner, PSet, PEval, PCh
		SetCtx(PCtx)
		OwnExtra = PSet or PCtx ~= nil
	end
end
const function FinishScoped(
	Count: any,
	O: any,
	S: boolean,
	C: any,
	Ev: any,
	Ch: any,
	Lbl: string?,
	OwnerLocal: any,
	Root: any,
	Succeeded: boolean,
	...: any
): ...any
	Restore(true, Count, O, S, C, Ev, Ch)
	if Root then
		DisposeOne(Root)
	elseif OwnerLocal and IsDisposed(OwnerLocal) then
		Reap(OwnerLocal)
	end
	if not Succeeded then
		const Failure = ...
		error(if Lbl and type(Failure) == "string" then `error while running {Lbl}():\n{Failure}` else Failure, 0)
	end
	return ...
end
const function WithOwner(NodeLocal: any, Callback: () -> ...any): ...any
	const Raw: any = if NodeLocal == nil then nil elseif IsNode(NodeLocal) then rawget(NodeLocal, 1) else NodeLocal
	const IsTok = Raw ~= nil and Raw[HEIGHT] == OWNER_TOKEN
	local OwnerLocal: node? = if IsTok then Raw.Owner else Raw
	const PNode, POwner, PSet, PCtx, PEval = TrackingNode, ActiveOwner, OwnerSet, ActiveContext, EvaluatingNode
	local Root = nil
	if OwnerLocal then
		SetCtx(if IsTok then Raw.Ctx else OwnerLocal.Ctx)
		if IsDisposed(OwnerLocal) then
			Root = { nil, SCOPE, INF, true, false, false, true, false, false, false } :: node
			OwnerLocal = Root
		end
	else
		SetCtx(nil)
	end
	ActiveOwner, OwnerSet, OwnExtra, ActiveChildren = OwnerLocal, true, true, nil
	return FinishScoped(
		PNode,
		POwner,
		PSet,
		PCtx,
		PEval,
		nil,
		"withOwner",
		OwnerLocal,
		Root,
		xpcall(Callback, Traceback)
	)
end
@native
function Untrack<A..., R...>(Callback: (A...) -> R..., ...: A...): R...
	if type(Callback) ~= "function" then
		error("Interfacer.Untrack expects a function", 2)
	end
	const Count, O, S, Ev = SuspendTracking()
	return FinishScoped(
		Count,
		O,
		S,
		ActiveContext,
		Ev,
		nil,
		"untrack",
		nil,
		nil,
		(xpcall :: (...any) -> (boolean, ...any))(Callback, Traceback, ...)
	)
end
const function Isolate<A..., R...>(Callback: (A...) -> R..., ...: A...): R...
	const Active, Count, O, S, C, Ev, Ch = Suspend()
	if not Active then
		return Callback(...)
	end
	return FinishScoped(Count, O, S, C, Ev, Ch, nil, nil, nil, (pcall :: (...any) -> (boolean, ...any))(Callback, ...))
end

-- Public types --------------------------------------------------------------------------------------------------------

--[[
Bound scope handle returned by `Interfacer.Here()` that runs functions inside the scope active when `here()` ran.
]]
export type Here = <R...>(fn: () -> R...) -> R...
type Hooks = {
	read OnObserved: (self: unknown, fn: () -> ()) -> (),
	read OnUnobserved: (self: unknown, fn: () -> ()) -> (),
}
type OpReader<T> = { read Get: (self: unknown) -> T }
type OpNum = number | OpReader<number>
type OpStr = string | OpReader<string>
type OpCatArg = string | number | OpReader<string | number>
type OpVec3 = Vector3 | OpReader<Vector3>
type OpVec2 = Vector2 | OpReader<Vector2>
type OpVec = vector | OpReader<vector>
type OpUDim = UDim | OpReader<UDim>
type OpUDim2 = UDim2 | OpReader<UDim2>
type OpCFrame = CFrame | OpReader<CFrame>
--- @ignore
export type OpAdd =
	((self: OpNum, rhs: OpNum) -> number)
	& ((self: OpVec3, rhs: OpVec3) -> Vector3)
	& ((self: OpVec2, rhs: OpVec2) -> Vector2)
	& ((self: OpVec, rhs: OpVec) -> vector)
	& ((self: OpUDim, rhs: OpUDim) -> UDim)
	& ((self: OpUDim2, rhs: OpUDim2) -> UDim2)
	& ((self: OpCFrame, rhs: OpVec3) -> CFrame)
--- @ignore
export type OpMul =
	((self: OpNum, rhs: OpNum) -> number)
	& ((self: OpVec3, rhs: OpVec3 | OpNum) -> Vector3)
	& ((self: OpVec2, rhs: OpVec2 | OpNum) -> Vector2)
	& ((self: OpVec, rhs: OpVec | OpNum) -> vector)
	& ((self: OpCFrame, rhs: OpCFrame) -> CFrame)
	& ((self: OpCFrame, rhs: OpVec3) -> Vector3)
--- @ignore
export type OpDiv =
	((self: OpNum, rhs: OpNum) -> number)
	& ((self: OpVec3, rhs: OpVec3 | OpNum) -> Vector3)
	& ((self: OpVec2, rhs: OpVec2 | OpNum) -> Vector2)
	& ((self: OpVec, rhs: OpVec | OpNum) -> vector)
--- @ignore
export type OpMod = (self: OpNum, rhs: OpNum) -> number
--- @ignore
export type OpUnm =
	((self: OpReader<number>) -> number)
	& ((self: OpReader<Vector3>) -> Vector3)
	& ((self: OpReader<Vector2>) -> Vector2)
	& ((self: OpReader<vector>) -> vector)
--- @ignore
export type OpCmp =
	((self: OpReader<number>, rhs: OpReader<number>) -> boolean)
	& ((self: OpReader<string>, rhs: OpReader<string>) -> boolean)
--- @ignore
export type OpCat = (self: OpCatArg, rhs: OpCatArg) -> string
--- @ignore
export type Operators<T> = {
	read __call: (self: unknown, _: nil) -> T,
	read __concat: OpCat,
	read __tostring: (self: unknown) -> string,
	read __unm: OpUnm,
	read __add: OpAdd,
	read __sub: OpAdd,
	read __mul: OpMul,
	read __div: OpDiv,
	read __idiv: OpDiv,
	read __mod: OpMod,
	read __pow: OpMod,
	read __lt: OpCmp,
	read __le: OpCmp,
	read __index: Hooks,
}
--- @ignore
export type StateOperators<T> = {
	read __call: ((self: unknown, value: T?) -> T) & ((self: unknown, value: T, force: boolean) -> T),
	read __concat: OpCat,
	read __tostring: (self: unknown) -> string,
	read __unm: OpUnm,
	read __add: OpAdd,
	read __sub: OpAdd,
	read __mul: OpMul,
	read __div: OpDiv,
	read __idiv: OpDiv,
	read __mod: OpMod,
	read __pow: OpMod,
	read __lt: OpCmp,
	read __le: OpCmp,
	read __index: Hooks,
}
--[[
Cleanup scope created by `Interfacer.Scope` that tears down its children and `onDestroy` callbacks when destroyed.
]]
export type Scope = {
	--[[
	Tears down every child scope, reaction, instance, and `cleanup` registered inside this scope.
	]]
	read Destroy: (self: unknown) -> (),
	--[[
	Registers `fn` to run when this scope is destroyed.
	]]
	read OnDestroy: (self: unknown, fn: (oldValue: unknown) -> ()) -> (),
}
--[[
Read-only reactive node holding `T` (a computed or effect). Covariant in `T` so `Node<"a">` is assignable to
`Node<string>`, and `State<T>` is assignable to `Node<T>`.
]]
export type Node<T = unknown> = setmetatable<
	{
		--[[
	Reads the node's current value without subscribing the caller.
	]]
		read Peek: (self: unknown) -> T,
		--[[
	Reads the node's current value (`node()` does the same) and subscribes the active
	[computed](https://flux.kohl.gg/guide/concepts/computeds) or [effect](https://flux.kohl.gg/guide/concepts/effects).
	]]
		read Get: (self: unknown) -> T,
		--[[
	Disconnects the node from its sources and observers, then runs its pending
	[`Interfacer.Cleanup`](https://flux.kohl.gg/guide/concepts/effects#cleanup-with-flux-cleanup) values and `onDestroy`
	callbacks. Later reads return `nil`.
	]]
		read Destroy: (self: unknown) -> (),
		--[[
	Registers `fn` to run with the node's last value when the node is destroyed. Unlike `Interfacer.Cleanup`, `onDestroy`
	callbacks run only on final teardown and survive re-runs.
	]]
		read OnDestroy: (self: unknown, fn: (oldValue: T) -> ()) -> (),
		--- @ignore
		read __fluxProp: T,
	},
	Operators<T>
>
--[[
Writable signal node whose `:set(value)` and call-write arguments are type-checked against `T`. Assignable wherever
`Node<T>` or `Reactive<T>` is expected.
]]
export type State<T = unknown> = setmetatable<
	{
		--[[
	Reads the node's current value without subscribing the caller.
	]]
		read Peek: (self: unknown) -> T,
		--[[
	Reads the node's current value (`node()` does the same) and subscribes the active
	[computed](https://flux.kohl.gg/guide/concepts/computeds) or [effect](https://flux.kohl.gg/guide/concepts/effects).
	]]
		read Get: (self: unknown) -> T,
		--[[
	Writes `value` (`node(value)` does the same) and skips propagation when it equals the current value under
	SameValueZero (`NaN == NaN` does not re-propagate) or the node's `equals` comparator. Pass `force = true` to notify
	dependents anyway.
	]]
		read Set: (self: unknown, value: T, force: boolean?) -> T,
		--[[
	Notifies the node's dependents without changing its value, or updates it untracked via `fn(current)` when `fn` is
	provided.
	]]
		read Update: <N>(self: N, fn: ((current: T) -> T)?) -> N,
		--[[
	Disconnects the node from its sources and observers, then runs its pending
	[`Interfacer.Cleanup`](https://flux.kohl.gg/guide/concepts/effects#cleanup-with-flux-cleanup) values and `onDestroy`
	callbacks. Later reads return `nil`.
	]]
		read Destroy: (self: unknown) -> (),
		--[[
	Registers `fn` to run with the node's last value when the node is destroyed. Unlike `Interfacer.Cleanup`, `onDestroy`
	callbacks run only on final teardown and survive re-runs.
	]]
		read OnDestroy: (self: unknown, fn: (oldValue: T) -> ()) -> (),
		--- @ignore
		read __fluxProp: T,
	},
	StateOperators<T>
>
--- @ignore
type NodeReader<T = unknown> = setmetatable<{
	read Peek: (self: unknown) -> T,
	read Get: (self: unknown) -> T,
	read __fluxProp: T,
}, {}>
--[[
Plain `T`, `Node<T>`, or `() -> T` getter function. Read it with `Interfacer.Read` or `Interfacer.Raw`.
]]
export type Reactive<T> = T | NodeReader<T> | (() -> T)
--[[
Owner handle from `Interfacer.GetOwner`, passed to `Interfacer.WithOwner` to restore scope and context.
]]
export type Owner = { unknown }
--[[
Extracts the underlying value type `T` from a `Node<T>`, getter `() -> T`, or plain `T` (distributing over unions).
]]
export type function Unwrap(ValueLocal: type): type
	const function Returned(Callback: type): type
		const H = Callback:returns().head
		return if H and H[1] then H[1] else types.singleton(nil)
	end
	const function NodeVal(TLocal: type): type?
		const G = if TLocal:is("table") then TLocal:readproperty(types.singleton("Get")) else nil
		return if G and G:is("function") and TLocal:readproperty(types.singleton("Peek")) then Returned(G) else nil
	end
	const function UnwrapLocal(TLocal: type): type
		if TLocal:is("union") then
			const Parts: { type } = {}
			const function Add(P: type)
				if P:is("union") then
					for _, M in P:components() do
						Add(M)
					end
				elseif not table.find(Parts, P) then
					table.insert(Parts, P)
				end
			end
			for _, P in TLocal:components() do
				Add(UnwrapLocal(P))
			end
			return if #Parts == 1 then Parts[1] else types.unionof(table.unpack(Parts))
		elseif TLocal:is("intersection") then
			for _, P in TLocal:components() do
				const F = NodeVal(P)
				if F then
					return F
				end
			end
			return TLocal
		end
		return if TLocal:is("function") then Returned(TLocal) else (NodeVal(TLocal) or TLocal)
	end
	return UnwrapLocal(ValueLocal)
end
--- @ignore
export type function NoInfer(TLocal: type): type
	return TLocal
end
--- @ignore
export type function NonFunction(TLocal: type): type
	if not TLocal:is("union") then
		return if TLocal:is("function") then types.never else TLocal
	end
	const Keep: { type } = {}
	for _, C in TLocal:components() do
		if not C:is("function") then
			table.insert(Keep, C)
		end
	end
	return if #Keep == 0 then types.never elseif #Keep == 1 then Keep[1] else types.unionof(table.unpack(Keep))
end

-- Constructors & exports ----------------------------------------------------------------------------------------------

const function WrapComputedEquals(NodeLocal: any, Callback: any, EqualsLocal: any, ...: any)
	LiveCompEquals, SlowCommit, NodeLocal.Equals = LiveCompEquals + 1, true, EqualsLocal
	local Init = false
	NodeLocal[FN] = function(Previous: any)
		const V = Callback(Previous)
		if Init then
			const PNode, PEval = TrackingNode, EvaluatingNode
			TrackingNode, EvaluatingNode = nil, NodeLocal
			const OkEq, Same = pcall(EqualsLocal, Previous, V)
			TrackingNode, EvaluatingNode = PNode, PEval
			if not OkEq then
				error(Same, 0)
			elseif Same then
				return if type(Previous) == "number" and Previous ~= Previous then SAME_VALUE else Previous
			end
		else
			Init = true
		end
		if SameVal(V, Previous) and NodeLocal[FN] ~= nil then
			ForceCommitNode = NodeLocal
		end
		return V
	end
end
@native
const function MakeSignalGetter(Count: any): () -> any
	@native
	const function Get(): any
		const RLocal = TrackingNode
		if RLocal then
			const Index = TrackingIndex
			if RLocal[Index] == Count then
				TrackingIndex = Index + 2
				return Count[VALUE]
			elseif Count[SEEN] ~= TrackingRun then
				Track(Count)
			end
		end
		return Count[VALUE]
	end
	return Get
end
@native
const function MakeMemoGetter(Count: any): () -> any
	@native
	const function Get(): any
		const RLocal = TrackingNode
		if RLocal then
			const Index = TrackingIndex
			if RLocal[Index] == Count then
				TrackingIndex = Index + 2
				const St = Count[STAMP]
				if St <= LiveMax or St == Epoch then
					return Count[VALUE]
				end
				return (MemoSlow(Count, 1))
			elseif Count[SEEN] ~= TrackingRun then
				return (MemoSlow(Count, 2))
			end
		end
		const St = Count[STAMP]
		if St <= LiveMax or St == Epoch then
			return Count[VALUE]
		end
		return (MemoSlow(Count, 0))
	end
	return Get
end
@native
const function MakeSignalSetter(
	NodeLocal: any,
	EqualsLocal: ((any, any) -> boolean)?
): (value: any, force: boolean?) -> any
	if EqualsLocal then
		return @native function(V: any, F: boolean?): any
			if not NodeLocal[OBSERVERS] then
				return V
			end
			return if not F and CheckEquals(EqualsLocal, NodeLocal[VALUE], V) then V else SetSignal(NodeLocal, V, true)
		end
	end
	return @native function(V: any, F: boolean?): any
		return SetSignal(NodeLocal, V, F)
	end
end
@native
const function CreateSignal<T>(
	Initial: T,
	EqualsLocal: ((a: T, b: T) -> boolean)?
): (() -> T, (value: T, force: boolean?) -> T)
	const NodeLocal: any = { Initial, nil, 0, 0, 0 }
	@native
	const function Get(): any
		const RLocal = TrackingNode
		if RLocal then
			const Index = TrackingIndex
			if RLocal[Index] == NodeLocal then
				TrackingIndex = Index + 2
				return NodeLocal[VALUE]
			elseif NodeLocal[SEEN] ~= TrackingRun then
				Track(NodeLocal)
			end
		end
		return NodeLocal[VALUE]
	end
	if EqualsLocal then
		const Equals: any = EqualsLocal
		@native
		const function SetWithEquality(Value: any, Force: boolean?): any
			return if not Force and CheckEquals(Equals, NodeLocal[VALUE], Value)
				then Value
				else SetSignal(NodeLocal, Value, true)
		end
		return Get :: any, SetWithEquality :: any
	end
	return Get :: any, @native function(V: any, F: boolean?): any
		return SetSignal(NodeLocal, V, F)
	end :: any
end
@native
const function CreateMemo<T>(Callback: (prev: NoInfer<T>?) -> T, EqualsLocal: ((a: T, b: T) -> boolean)?): () -> T
	const NodeLocal: any = { nil, 1, 0, false, 0, 0, Callback, SRC1, false, false, nil, nil }
	if EqualsLocal then
		WrapComputedEquals(NodeLocal, Callback, EqualsLocal)
	end
	const C = ActiveChildren
	if C then
		const Key = C[1] + 1
		C[1], C[Key] = Key, NodeLocal
	elseif OwnExtra or TrackingNode or ActiveOwner then
		AttachChild(NodeLocal)
	end
	@native
	const function Get(): any
		const RLocal = TrackingNode
		if RLocal then
			const Index = TrackingIndex
			if RLocal[Index] == NodeLocal then
				TrackingIndex = Index + 2
				const St = NodeLocal[STAMP]
				if St <= LiveMax or St == Epoch then
					return NodeLocal[VALUE]
				end
				return (MemoSlow(NodeLocal, 1))
			elseif NodeLocal[SEEN] ~= TrackingRun then
				return (MemoSlow(NodeLocal, 2))
			end
		end
		const St = NodeLocal[STAMP]
		if St <= LiveMax or St == Epoch then
			return NodeLocal[VALUE]
		end
		return (MemoSlow(NodeLocal, 0))
	end
	return Get :: any
end
@native
const function CreateEffect(Callback: (() -> ...unknown) | ((prev: nil) -> ...unknown))
	const NodeLocal: any = { Callback, INF, 0, E_SRC1, false, nil, nil }
	const C = ActiveChildren
	if C then
		const Key = C[1] + 1
		C[1], C[Key] = Key, NodeLocal
	elseif OwnExtra or TrackingNode or ActiveOwner then
		AttachChild(NodeLocal)
	else
		Warn(
			"[Interfacer] Interfacer.CreateEffect called outside an owning scope; it will run forever and cannot be disposed"
		)
	end
	const Qt = QueueTail + 1
	QueueTail, Queue[Qt] = Qt, NodeLocal
	if WakeHook ~= nil and not Flushing and HeapMin == INF and Qt == QueueHead then
		(WakeHook :: () -> ())()
	end
end

@native
const function ScopeImpl(Callback: (scope: Scope) -> ...any): (Scope, any)
	const Inner = { nil, SCOPE, INF, true, false, false, true, false, false, false }
	AttachChild(Inner)
	const NodeLocal: any = setmetatable({ Inner }, Node)
	const PNode, POwner, PSet, PIdx, PNew, PEval =
		TrackingNode, ActiveOwner, OwnerSet, TrackingIndex, NewDependencies, EvaluatingNode
	if PEval == nil and PNode ~= nil and PNode ~= RunningEffect then
		EvaluatingNode = PNode
	end
	TrackingNode, ActiveOwner, OwnerSet, ActiveChildren = nil, Inner, false, nil
	const Succeeded, ResultLocal = xpcall(Callback, Traceback, NodeLocal)
	TrackingNode, ActiveOwner, OwnerSet, TrackingIndex, NewDependencies, EvaluatingNode, ActiveChildren, OwnExtra =
		PNode, POwner, PSet, PIdx, PNew, PEval, nil, PSet or ActiveContext ~= nil
	if Inner[FN] == false then
		Reap(Inner)
	end
	if not Succeeded then
		DisposeOne(Inner)
		error(if type(ResultLocal) == "string" then `error while running scope():\n{ResultLocal}` else ResultLocal, 0)
	end
	return NodeLocal, ResultLocal
end
@native
const function MakeComputedNode(Callback: any, EqualsLocal: any): any
	const NodeLocal: any = { nil, 1, 0, false, 0, 0, Callback, SRC1, false, false, nil, nil }
	if EqualsLocal then
		WrapComputedEquals(NodeLocal, Callback, EqualsLocal)
	end
	AttachChild(NodeLocal)
	return NodeLocal
end
@native
const function MakeEffectNode(Callback: (...any) -> ...any): any
	const NodeLocal: any = { Callback, INF, 0, E_SRC1, false, nil, nil }
	AttachChild(NodeLocal)
	const Qt = QueueTail + 1
	QueueTail, Queue[Qt] = Qt, NodeLocal
	if WakeHook ~= nil and not Flushing and HeapMin == INF and Qt == QueueHead then
		(WakeHook :: () -> ())()
	end
	return NodeLocal
end
@native
const function SignalImpl(Init: any, Equals: any): any
	const Count: any = { Init, nil, 0, 0, 0 }
	if Equals then
		Count.Equals, LiveSigEquals, HasSigEquals = Equals, LiveSigEquals + 1, true
	end
	return setmetatable({ Count }, SignalMT)
end
@native
const function ComputedImpl(Callback: any, Equals: any): any
	return setmetatable({ MakeComputedNode(Callback, Equals) }, ComputedMT)
end
@native
const function EffectImpl(Callback: (...any) -> ...any): any
	return setmetatable({ MakeEffectNode(Callback) }, Node)
end
@native
const function GetterImpl(NodeLocal: any): any
	const Metatable = getmetatable(NodeLocal)
	if Metatable == SignalMT then
		return MakeSignalGetter(rawget(NodeLocal, 1))
	elseif Metatable == ComputedMT then
		return MakeMemoGetter(rawget(NodeLocal, 1))
	elseif IsNodeMT(Metatable) then
		const Inner, Rf: ((any) -> ())? =
			rawget(NodeLocal, 1), if Metatable ~= Node then (Metatable :: any).__refresh else nil
		return function(): any
			if Rf ~= nil then
				Rf(NodeLocal)
			end
			return GetData(Inner)
		end
	end
	error(`Interfacer.Getter expects a node, got {CompatTypeof(NodeLocal)}`, 2)
end
@native
const function SetterImpl(NodeLocal: any): any
	const Metatable = getmetatable(NodeLocal)
	if Metatable == SignalMT then
		const Inner = rawget(NodeLocal, 1)
		return MakeSignalSetter(Inner, Inner.Equals)
	elseif Metatable == ComputedMT then
		error("Interfacer.Setter expects a writable signal, got computed", 2)
	elseif IsNodeMT(Metatable) then
		const SetM: ((any, any, boolean?) -> any)? = if Metatable ~= Node
				and type((Metatable :: any).Set) == "function"
			then (Metatable :: any).Set
			else nil
		const Inner = rawget(NodeLocal, 1)
		if SetM == nil and Inner[HEIGHT] ~= nil then
			error("Interfacer.Setter expects a writable signal", 2)
		end
		return function(V: any, F: boolean?): any
			return if SetM ~= nil then SetM(NodeLocal, V, F) else SetData(Inner, V, F)
		end
	end
	error(`Interfacer.Setter expects a node, got {CompatTypeof(NodeLocal)}`, 2)
end
@native
const function RunDisposer(Object: any, IsRaw: boolean)
	const Count, PEval = TrackingNode, EvaluatingNode
	if PEval == nil and Count ~= nil and Count ~= RunningEffect then
		EvaluatingNode = Count
	end
	TrackingNode, ActiveChildren = nil, nil
	const Metatable = if not IsRaw and type(Object) == "table" then getmetatable(Object) else nil
	if IsRaw then
		DisposeOne(Object)
	elseif Metatable == Node or Metatable == SignalMT or Metatable == ComputedMT then
		DisposeOne(rawget(Object, 1))
	else
		CleanLocal(Object)
	end
	TrackingNode, EvaluatingNode, ActiveChildren = Count, PEval, nil
end
const SafeCreate = Safe.Create({
	Computed = ComputedImpl,
	Signal = SignalImpl,
	OnDestroy = OnDestroy,
	Warn = Warn,
	RunProtected = function(TryFn: () -> any): (boolean, any, any)
		const self, POwner, PSet, PCtx, PEval = TrackingNode, ActiveOwner, OwnerSet, ActiveContext, EvaluatingNode
		const Succeeded, ResultLocal = pcall(TryFn)
		if Succeeded then
			return true, ResultLocal, self
		end
		Restore(true, self, POwner, PSet, PCtx, PEval, nil)
		if self and self[CHILDREN] then
			DisposeChildren(self, CHILDREN, self[VALUE], false)
		end
		return false, ResultLocal, if self and self[FN] ~= nil then self else nil
	end,
	Recover = function(OwnerLocal: any, Handler: (unknown, () -> ()) -> any, Failure: unknown, Reset: () -> ()): any
		const Count, POwner, PSet = TrackingNode, ActiveOwner, OwnerSet
		TrackingNode, ActiveChildren, ActiveOwner, OwnerSet, OwnExtra = nil, nil, OwnerLocal, true, true
		const Succeeded, ResultLocal = pcall(Handler, Failure, Reset)
		TrackingNode, ActiveChildren, ActiveOwner, OwnerSet, OwnExtra =
			Count, nil, POwner, PSet, PSet or ActiveContext ~= nil
		if not Succeeded then
			error(ResultLocal, 0)
		end
		return ResultLocal
	end,
})
const function SafeImpl(TryFn: any, Fallback: any, EqualsLocal: any): any
	return SafeCreate(TryFn, Fallback, EqualsLocal)
end

const Graph = {
	--[[
	Creates a writable [signal](https://flux.kohl.gg/guide/concepts/signals) holding `initial`. Uses `equals`
	(default SameValueZero, so `NaN == NaN` does not re-propagate) to skip unchanged writes. Signals are not owned
	by enclosing scopes and are garbage-collected once unreferenced.

	```luau
	const count = Interfacer.Signal(0)
	count(count() + 1)
	```
	]]
	Signal = SignalImpl :: <T>(initial: T, equals: ((a: T, b: T) -> boolean)?) -> State<T>,
	--[[
	Creates a lazily cached [computed](https://flux.kohl.gg/guide/concepts/computeds) node derived from `fn`.
	Re-evaluates only when read after a dependency changes, and runs `equals` (default SameValueZero, so
	`NaN == NaN` does not re-propagate) untracked to keep the previous cached value and stop propagation when
	unchanged. Live self-cycles throw a cycle error; dormant or unobserved self-reads keep their cached value until
	observed.

	```luau
	const total = Interfacer.Computed(function()
		return price() * quantity()
	end)
	```
	]]
	Computed = ComputedImpl :: <T>(fn: (prev: NoInfer<T>?) -> T, equals: ((a: T, b: T) -> boolean)?) -> Node<T>,
	--[[
	Schedules `fn` to run on the next flush and re-run whenever any node it reads changes. Owned by the enclosing
	scope or stopped manually with `node:Destroy()`.

	```luau
	Interfacer.Effect(function()
		print("count is", count())
	end)
	```
	]]
	Effect = EffectImpl :: (fn: (() -> ...unknown) | ((prev: nil) -> ...unknown)) -> Node<nil>,
	--[[
	Returns a plain function that reads `node` with tracking and skips wrapper `__call` overhead in hot loops.

	```luau
	const count = Interfacer.Signal(0)
	const getCount = Interfacer.Getter(count)
	Interfacer.Effect(function()
		print(getCount())
	end)
	```
	]]
	Getter = GetterImpl :: <T>(node: Node<T>) -> () -> T,
	--[[
	Returns a plain function that writes `node` (`setter(value, force)`) and skips wrapper `__call` overhead in hot
	loops.
	]]
	Setter = SetterImpl :: <T>(node: State<T>) -> (value: T, force: boolean?) -> T,
	--[[
	Creates a lightweight signal without a node wrapper and returns `(getter, setter)`. Uses SameValueZero equality
	(`NaN == NaN` does not re-propagate) unless `equals` is given. Faster and smaller than `Interfacer.Signal`, with no
	methods (`Destroy`, `onObserved`, and so on).

	```luau
	const count, SetCount = Interfacer.CreateSignal(0)
	Interfacer.Effect(function()
		print(count())
	end)
	setCount(count() + 1)
	```
	]]
	CreateSignal = CreateSignal,
	--[[
	Creates a lightweight computed without a node wrapper and returns its tracked getter function. Owned by the
	active scope or reaction like `Interfacer.Computed`, with the same SameValueZero default equality and cycle rules.

	```luau
	const count, SetCount = Interfacer.CreateSignal(1)
	const doubled = Interfacer.CreateMemo(function()
		return count() * 2
	end)
	```
	]]
	CreateMemo = CreateMemo,
	--[[
	Creates a lightweight effect without returning a node wrapper. Owned by the active scope or reaction like
	`Interfacer.Effect`.

	```luau
	const count, SetCount = Interfacer.CreateSignal(0)
	Interfacer.CreateEffect(function()
		print("count is", count())
	end)
	```
	]]
	CreateEffect = CreateEffect,
	--[[
	Runs all queued [effects](https://flux.kohl.gg/guide/concepts/effects) immediately instead of waiting for the
	next frame.
	]]
	Flush = Flush,
	--[[
	Runs `fn` in a new owner [scope](https://flux.kohl.gg/guide/concepts/scopes) and returns `(scope, result)`.
	Calling `scope:Destroy()` tears down every computed, effect, instance, and `cleanup` created inside `fn`.

	```luau
	const scope, Frame = Interfacer.Scope(function()
		return Interfacer.New "Frame" { Parent = gui }
	end)
	scope:Destroy() -- destroys the frame and everything bound to it
	```
	]]
	Scope = ScopeImpl :: ((fn: (scope: Scope) -> ()) -> Scope) & (<T>(fn: (scope: Scope) -> T) -> (Scope, T)),
	--[[
	Captures the active scope into a reusable runner function (`runHere(fn)`). Returns `nil` once that scope is
	destroyed.
	]]
	Here = function(): Here
		if CurrentOwner() == nil then
			error("Interfacer.Here() must be called inside a reactive scope or effect", 2)
		end
		const Home = ScopeImpl(Noop)
		const Inner = rawget(Home :: any, 1)
		return function<R...>(Callback: () -> R...): R...
			return if Inner[FN] ~= false then WithOwner(Home, Callback) else nil :: any
		end
	end,
	--[[
	Registers `obj` to be disposed via
	[`Interfacer.Dispose`](https://flux.kohl.gg/guide/concepts/scopes#disposing-by-hand-with-flux-dispose) before the
	running reaction re-runs and when its owner is destroyed. Cleanup functions receive
	`(previousValue, isDestroyed)`.

	```luau
	Interfacer.Effect(function()
		const connection = button.Activated:Connect(onClick)
		Interfacer.Cleanup(connection)
	end)
	```
	]]
	Cleanup = CleanupLocal,
	--[[
	Tears down `obj` immediately (functions, instances, connections, threads, objects with `Destroy`/`Disconnect`
	methods, or dense and sparse numeric arrays like `{ nil, fn }` traversed with cycle protection). Plain
	non-numeric record tables stay untouched. Runs untracked and warns on error instead of throwing.

	```luau
	const connections = { part.Touched:Connect(onTouched), part.Destroying:Connect(onGone) }
	Interfacer.Dispose(connections)
	```
	]]
	Dispose = function<T>(Object: T & Clean.CheckCleanable<T, true>)
		RunDisposer(Object, false)
	end,
	--[[
	Returns the active reactive owner, or `nil` at the root. Pass it to
	[`Interfacer.WithOwner`](https://flux.kohl.gg/guide/concepts/scopes#capturing-the-active-scope) to attach deferred
	work to the same scope.
	]]
	GetOwner = GetOwner,
	--[[
	Runs `fn` with `owner` (from `Interfacer.GetOwner`, a node, or `nil` for unowned roots) as the active owner and
	restores its captured [context](https://flux.kohl.gg/guide/concepts/context#deferred-code). If `owner` is
	already destroyed, anything created inside `fn` disposes as soon as `fn` finishes.
	]]
	WithOwner = WithOwner :: <T...>(node: Scope | Node<unknown> | Owner | nil, fn: () -> T...) -> T...,
	--[[
	Runs `fn` without dependency [tracking](https://flux.kohl.gg/guide/concepts/tracking) and returns its result.

	```luau
	Interfacer.Effect(function()
		const id = selected() -- tracked
		const name = Interfacer.Untrack(function()
			return names()[id]
		end) -- not tracked
	end)
	```
	]]
	Untrack = Untrack :: <A..., R...>(fn: (A...) -> R..., A...) -> R...,
	--[[
	Reads a `Reactive` value (node, getter function, or plain value) without subscribing the running reaction.
	]]
	Raw = (function(O: any): any
		return ReadValue(O, false)
	end) :: <T>(object: T) -> Unwrap<T>,
	--[[
	Reads a `Reactive` value (node, getter function, or plain value) and subscribes the running reaction when the
	source is dynamic.

	```luau
	const function Label(props: { text: Interfacer.Reactive<string> })
		return Interfacer.New "TextLabel" {
			Text = function()
				return string.upper(Interfacer.Read(props.Text))
			end,
		}
	end
	```
	]]
	Read = (function(O: any): any
		return ReadValue(O, true)
	end) :: <T>(object: T) -> Unwrap<T>,
	--[[
	Creates a [computed](https://flux.kohl.gg/guide/concepts/computeds) that evaluates `tryFn` and returns
	`fallback` (a static value or an untracked `(err, reset) -> T` function) if `tryFn` throws. Partial child scopes
	and cleanups from `tryFn` dispose before `fallback` runs. Recovers automatically on tracked dependency changes
	or when `reset()` is called asynchronously or from an event handler (calling `reset()` synchronously inside
	`fallback` warns and is ignored).
	]]
	Safe = SafeImpl :: (<T>(
		tryFn: () -> T,
		fallback: (err: unknown, reset: () -> ()) -> T,
		equals: ((a: T, b: T) -> boolean)?
	) -> Node<T>) & (<T>(tryFn: () -> T, fallback: NonFunction<T>, equals: ((a: T, b: T) -> boolean)?) -> Node<T>),
	--[[
	Creates a [context](https://flux.kohl.gg/guide/concepts/context) with the given `default` value for passing data
	down a component tree without prop drilling.

	```luau
	const Theme = Interfacer.Context("dark")
	Theme:Provide("light", function()
		return App {}
	end)
	```
	]]
	Context = Context.Context,
	--[[
	Wraps `fn` so every call sees the [context](https://flux.kohl.gg/guide/concepts/context#deferred-code) values
	active when `bindContext` ran. Event handlers in `Interfacer.New` and `Interfacer.Edit` do this automatically.

	```luau
	const onClick = Interfacer.BindContext(function()
		print(ThemeContext:Get()) -- the value provided where onClick was made
	end)
	```
	]]
	BindContext = Context.BindContext,
	--[[
	Returns `true` if `object` is a Interfacer [node](https://flux.kohl.gg/guide/concepts/signals).
	]]
	IsNode = IsNode,
	--[[
	Returns `true` if `value` is a reactive source (a Interfacer [node](https://flux.kohl.gg/guide/concepts/signals) or a
	getter function).
	]]
	IsReactive = IsReactive,
	--[[
	Returns `true` inside an active dependency-tracking reaction (`computed` or `effect` evaluation).
	]]
	IsTracking = function(): boolean
		return TrackingNode ~= nil
	end,
	--- @ignore
	_internal = table.freeze({
		New = function(Object: any, IsEff: boolean?, Equals: any): any
			return if IsNode(Object)
				then Object
				elseif type(Object) == "function" then (if IsEff
					then EffectImpl(Object)
					else ComputedImpl(Object, Equals))
				else SignalImpl(Object, Equals)
		end,
		IsDynamic = IsReactive,
		IsRawStale = function(Inner: any): boolean
			return Inner[STAMP] == 0
		end,
		IsSignal = function(Count: any): boolean
			return type(Count) == "table" and getmetatable(Count) == SignalMT
		end,
		IsComputed = function(Count: any): boolean
			return type(Count) == "table" and getmetatable(Count) == ComputedMT
		end,
		SignalGet = SignalMT.Get,
		SignalSet = SignalMT.Set,
		RawSignal = function(Init: any): any
			return { Init, nil, 0, 0, 0 }
		end,
		RawSignalGet = GetSignal,
		WrapSignal = function(Inner: any): any
			return setmetatable({ Inner }, SignalMT)
		end,
		DisposeRawSignal = DisposeOne,
		ComputedGet = ComputedMT.Get,
		SyncEffect = SyncEffect,
		DisposeRaw = function(Inner: any)
			if Inner ~= nil and Inner[E_FN] ~= nil then
				RunDisposer(Inner, true)
			end
		end,
		Version = function(Count: any): number
			const Inner = rawget(Count, 1)
			const H = Inner[HEIGHT]
			return if H == nil then Inner[SIG_CHANGED] elseif H == INF or H == SCOPE then 0 else Inner[CHANGED]
		end,
		IsObserved = IsObserved,
		IsLiveTracking = function(): boolean
			return TrackingNode ~= nil and (LivePull or TrackingNode[HEIGHT] == INF or TrackingNode[OBSERVERS] ~= false)
		end,
		LiveHooks = function(): number
			return LiveHooks
		end,
		IsCleanable = IsCleanable,
		Register = Register,
		WatchUnobserved = WatchUnobserved,
		GetCtx = function(): any
			return ActiveContext
		end,
		Isolate = Isolate,
		Suspend = Suspend,
		Restore = Restore,
		HasPending = HasPending,
		Snapshot = function(): (any, any, boolean, any, any, any)
			return TrackingNode, ActiveOwner, OwnerSet, ActiveContext, EvaluatingNode, ActiveChildren
		end,
		SetWake = function(Callback: (() -> ())?): (() -> ())?
			const P = WakeHook
			WakeHook = Callback
			return P
		end,
		KindOf = KindOf,
		SignalMT = SignalMT,
		Node = table.freeze(Node),
		IsStale = function(NodeLocal: any): boolean
			const Inner = rawget(NodeLocal, 1)
			if Inner[STAMP] == 0 or HeapMin == INF then
				return Inner[STAMP] == 0
			end
			const IsEff = Inner[HEIGHT] == INF
			for Index = if IsEff then E_SRC1 else SRC1, Inner[if IsEff then E_NSRC else NSRC] - 2, 2 do
				const S = Inner[Index]
				if S[HEIGHT] ~= nil and S[STAMP] > LiveMax and S[STAMP] ~= Epoch then
					return true
				end
			end
			return false
		end,
		IsObservedOrTracking = function(NodeObj: any): boolean
			const Inner = rawget(NodeObj, 1)
			return IsObserved(NodeObj)
				or (
					Inner ~= nil
					and (
						(
							TrackingNode ~= nil
							and (LivePull or TrackingNode[HEIGHT] == INF or TrackingNode[OBSERVERS] ~= false)
							and ReadThisRunFrom(TrackingNode, TrackingIndex, NewDependencies, TrackingRun, Inner)
						) or (NestedRunning > 0 and ScanOuterEffects(Inner, nil, false))
					)
				)
		end,
		OffDestroy = function(NodeObj: any, Callback: (oldValue: any) -> ())
			const Inner = rawget(NodeObj, 1)
			const Destroys = Inner and Inner.Destroys
			const Index = if Destroys then table.find(Destroys, Callback) else nil
			if Index then
				const Count = #Destroys
				if Count == 1 then
					Inner.Destroys = nil
					DropDestroyCount()
				else
					Destroys[Index], Destroys[Count] = Destroys[Count], nil
				end
			end
		end,
		PruneWhenUnobserved = function(NodeObj: any, Callback: () -> ()): () -> ()
			const Inner = rawget(NodeObj, 1)
			if not Inner or IsDisposed(Inner) then
				return Noop
			elseif IsObserved(NodeObj) then
				return WatchUnobserved(NodeObj, Callback)
			end
			local Active, Detach: (() -> ())? = true, nil
			PendingPrunes = PendingPrunes or {}
			table.insert(PendingPrunes :: { () -> () }, function()
				if Active and IsObserved(NodeObj) then
					Detach = WatchUnobserved(NodeObj, function()
						if Active then
							Callback()
						end
					end)
				elseif Active then
					Active = false
					Callback()
				end
			end)
			return function()
				if Active then
					Active = false
					if Detach ~= nil then
						Detach()
						Detach = nil
					end
				end
			end
		end,
	}),
}

return table.freeze(Graph)
