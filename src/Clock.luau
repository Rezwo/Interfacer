--!strict
--!optimize 2
--[[
Shared clock for timers, frame callbacks, and deterministic stepping in tests.
Defaults to live mode in Roblox (`os.clock()`, `workspace:GetServerTimeNow()`, `task.*`, `RunService`) and manual mode
outside Roblox (`Clock.Manual(false)` opts into live mode outside Roblox).

```luau
const Clock = Interfacer.Clock
Clock.Manual(true)
Clock.Delay(1, function() print("one second later") end)
Clock.Step(1) -- advances 1 second in 1/60s frames
```
]]

const IS_ROBLOX, EPOCH, EPSILON, DRAIN_LIMIT, OsClock = game ~= nil, 1767225600, 1e-9, 10000, os.clock

--[[
Frame phase passed to `Interfacer.Clock.Connect`: `"PreRender"`, `"RenderStepped"`, `"PostSimulation"`, or `"Heartbeat"`.
]]
export type Phase = "PreRender" | "RenderStepped" | "PostSimulation" | "Heartbeat"

--[[
Single-slot timer handle created by `Interfacer.Clock.Slot()`. Cancels prior pending callbacks on reschedule and on
owning-scope cleanup.
]]
export type Slot = {
	--[[
	Cancels any pending callback in this slot and defers `fn(...)` to the end of the frame.
	]]
	read Defer: <A...>(fn: (A...) -> ...unknown, A...) -> (),
	--[[
	Cancels any pending callback in this slot and schedules `fn(...)` after `seconds`.
	]]
	read Delay: <A...>(seconds: number, fn: (A...) -> ...unknown, A...) -> (),
	--[[
	Cancels any pending callback currently scheduled in this slot.
	]]
	read Cancel: () -> (),
	--[[
	Returns `true` while a scheduled callback is still pending in this slot.
	]]
	read Active: () -> boolean,
	--[[
	Cancels any pending callback in this slot. Alias for `cancel` so slots satisfy `Cleanable`.
	]]
	read Destroy: (self: unknown) -> (),
}

--- @ignore
type TaskLib = {
	spawn: (...any) -> thread,
	delay: (number?, any, ...any) -> thread,
	wait: (number?) -> number,
	defer: (any, ...any) -> thread,
	cancel: (thread) -> (),
}

--- @ignore
type Subscriber = { Fn: (dt: number) -> (), Active: boolean, Live: boolean, Conn: RBXScriptConnection? }

const EngineTask: TaskLib? = task :: any
const RunService: any = if IS_ROBLOX then (select(2, pcall(game.GetService :: any, game, "RunService"))) else nil
local Manual, VirtualNow, HeapSize, Sequence, QHead, QTail, Stepping, ResetGen = not IS_ROBLOX, 0, 0, 0, 1, 0, false, 0
local ManualHook: ((boolean) -> ())?, FrameHook: ((number) -> ())?, GetOwnerHook: (() -> any)?, CleanupHook: ((any) -> ())? =
	nil, nil, nil, nil
local Report: (...any) -> () = if IS_ROBLOX then warn else print
const HeapDue: { number }, HeapSeq: { number }, HeapItem: { any } = {}, {}, {}
const TimerOf: { [thread]: number }, DeferredOf: { [thread]: number }, Q: { any } = {}, {}, {}
const Render: { Subscriber }, HeartbeatLocal: { Subscriber }, FrameScratch: { Subscriber } = {}, {}, {}

const function ToThread(FnOrThread: any): thread
	return if type(FnOrThread) == "thread" then FnOrThread else coroutine.create(FnOrThread)
end
@native
const function PushTimer(Due: number, S: number, Item: any)
	HeapSize += 1
	local Index = HeapSize
	while Index > 1 do
		const P = Index // 2
		const PDue = HeapDue[P]
		if Due > PDue or (Due == PDue and S >= HeapSeq[P]) then
			break
		end
		HeapDue[Index], HeapSeq[Index], HeapItem[Index], Index = PDue, HeapSeq[P], HeapItem[P], P
	end
	HeapDue[Index], HeapSeq[Index], HeapItem[Index] = Due, S, Item
end
@native
const function PopTimer(): (number, number, any)
	const Due, S, Item, Count = HeapDue[1], HeapSeq[1], HeapItem[1], HeapSize
	HeapSize = Count - 1
	if Count == 1 then
		HeapItem[1] = nil
		return Due, S, Item
	end
	const LDue, LSeq, LItem, Size = HeapDue[Count], HeapSeq[Count], HeapItem[Count], Count - 1
	HeapItem[Count] = nil
	local Index = 1
	while true do
		const L = Index * 2
		if L > Size then
			break
		end
		const R = L + 1
		const Sm = if R <= Size
				and (HeapDue[R] < HeapDue[L] or (HeapDue[R] == HeapDue[L] and HeapSeq[R] < HeapSeq[L]))
			then R
			else L
		const SDue, SSeq = HeapDue[Sm], HeapSeq[Sm]
		if LDue < SDue or (LDue == SDue and LSeq <= SSeq) then
			break
		end
		HeapDue[Index], HeapSeq[Index], HeapItem[Index], Index = SDue, SSeq, HeapItem[Sm], Sm
	end
	HeapDue[Index], HeapSeq[Index], HeapItem[Index] = LDue, LSeq, LItem
	return Due, S, Item
end
const function Resume(Thread: thread, ...: any)
	if coroutine.status(Thread) ~= "suspended" then
		return
	elseif (IS_ROBLOX or not Manual) and EngineTask ~= nil and EngineTask.spawn ~= nil then
		EngineTask.spawn(Thread, ...)
		return
	end
	const Succeeded, Failure = coroutine.resume(Thread, ...)
	if not Succeeded then
		Report(debug.traceback(Thread, `[Interfacer] Clock: error in a resumed thread: {Failure}`))
	end
end
const function ResumeArgs(Th: thread, Arguments: any)
	if Arguments ~= nil then
		Resume(Th, table.unpack(Arguments, 1, Arguments.n))
	else
		Resume(Th)
	end
end
const function ScheduleTimer(Seconds: number?, Thread: thread, Start: number?, Arguments: any)
	DeferredOf[Thread], Sequence = nil, Sequence + 1
	TimerOf[Thread] = Sequence
	PushTimer(VirtualNow + (if Seconds ~= nil and Seconds == Seconds and Seconds > 0 then Seconds else 0), Sequence, {
		Thread,
		Start,
		Arguments,
	})
end
const function CanWait(): boolean
	if not coroutine.isyieldable() then
		return false
	elseif IS_ROBLOX then
		return true
	end
	local Level = 2
	local Bottom: ((...any) -> ...any)? = nil
	while true do
		const Callback = debug.info(Level, "f")
		if Callback == nil then
			break
		end
		Bottom, Level = Callback :: (...any) -> ...any, Level + 1
	end
	if Bottom == nil or debug.info(Bottom, "s") == "[C]" then
		return true
	end
	const Params, Vararg = debug.info(Bottom, "a")
	return not (debug.info(Bottom, "l") <= 1 and Params == 0 and Vararg)
end

--[[
Shared time source for timers, frame callbacks, and deterministic test stepping (`Interfacer.Clock`).
]]
const Clock = {}

--[[
Returns monotonic time in seconds for measuring intervals: `os.clock()` in live mode, or virtual time on a manual clock.
]]
@native
function Clock.Now(): number
	return if Manual then VirtualNow else OsClock()
end

--[[
Returns Unix time in seconds for timestamps shared across players: `workspace:GetServerTimeNow()` in Roblox,
`os.time()` outside Roblox, or `2026-01-01T00:00:00Z + now()` on a manual clock.
]]
function Clock.Wall(): number
	return if Manual
		then EPOCH + VirtualNow
		elseif IS_ROBLOX and workspace ~= nil then workspace:GetServerTimeNow()
		else os.time()
end

--[[
Runs `fn(...)` (or resumes a thread) after `seconds`, like `task.delay`. Returns the scheduled thread for `cancel`.
]]
function Clock.Delay<A...>(Seconds: number?, Callback: ((A...) -> ...unknown) | thread, ...: A...): thread
	if not Manual then
		assert(
			EngineTask ~= nil and EngineTask.delay ~= nil,
			"Clock.Delay requires a task scheduler or Clock.Manual(true)"
		)
		return EngineTask.delay(Seconds, Callback, ...)
	end
	const Th = ToThread(Callback)
	ScheduleTimer(Seconds, Th, nil, if select("#", ...) == 0 then nil else (table.pack :: any)(...))
	return Th
end

--[[
Yields the running thread for `seconds` (default one frame), like `task.wait`, and returns the elapsed wait time.
On a manual clock, `wait` suspends until `step` passes the deadline and requires a yieldable coroutine.
]]
function Clock.Wait(Seconds: number?): number
	if not Manual then
		assert(
			EngineTask ~= nil and EngineTask.wait ~= nil,
			"Clock.Wait requires a task scheduler or Clock.Manual(true)"
		)
		return EngineTask.wait(Seconds)
	end
	assert(CanWait(), "Clock.Wait on a manual clock needs a yieldable coroutine; run it in a thread a step can resume")
	ScheduleTimer(Seconds, coroutine.running(), VirtualNow, nil)
	return coroutine.yield()
end

--[[
Runs `fn(...)` (or resumes a thread) once current work finishes, like `task.defer`. On a manual clock it waits for
`drain()` (called by every `step` frame). Returns the scheduled thread for `cancel`.
]]
function Clock.Defer<A...>(Callback: ((A...) -> ...unknown) | thread, ...: A...): thread
	if not Manual then
		if EngineTask ~= nil and EngineTask.defer ~= nil then
			return EngineTask.defer(Callback, ...)
		end
		const Th = ToThread(Callback)
		Resume(Th, ...)
		return Th
	end
	const Th = ToThread(Callback)
	TimerOf[Th], Sequence = nil, Sequence + 1
	DeferredOf[Th] = Sequence
	Q[QTail + 1], Q[QTail + 2], Q[QTail + 3], QTail =
		Sequence, Th, if select("#", ...) == 0 then nil else (table.pack :: any)(...), QTail + 3
	return Th
end

--[[
Cancels a pending thread from `delay`, `defer`, or `wait`, like `task.cancel`.
]]
function Clock.Cancel(Thread: thread)
	if Manual then
		TimerOf[Thread], DeferredOf[Thread] = nil, nil
	end
	if (not Manual or IS_ROBLOX) and EngineTask ~= nil and EngineTask.cancel ~= nil then
		if not Manual or coroutine.status(Thread) == "suspended" then
			EngineTask.cancel(Thread)
		end
	elseif coroutine.status(Thread) == "suspended" then
		coroutine.close(Thread)
	end
end

--[[
Calls `fn(dt)` every frame at `phase` (`"PreRender"`, `"RenderStepped"`, `"PostSimulation"`, or `"Heartbeat"`) and
returns a disconnect function. A manual clock invokes subscribers from `step` instead of engine frames.
]]
function Clock.Connect(PhaseLocal: Phase, Callback: (dt: number) -> ()): () -> ()
	const List = if PhaseLocal == "Heartbeat" or PhaseLocal == "PostSimulation"
		then HeartbeatLocal
		elseif PhaseLocal == "PreRender" or PhaseLocal == "RenderStepped" then Render
		else error(
			`Clock.Connect: unknown phase "{PhaseLocal}" (PreRender, RenderStepped, PostSimulation or Heartbeat)`,
			2
		)
	const Live = not Manual
	assert(not Live or RunService ~= nil, "Clock.Connect requires Roblox RunService or Clock.Manual(true)")
	const Entry: Subscriber = { Fn = Callback, Active = true, Live = Live, Conn = nil }
	const EngineSignal = if Live
		then (RunService[PhaseLocal] or (if PhaseLocal == "PostSimulation" then RunService.Heartbeat else nil))
		else nil
	Entry.Conn = if Live
		then EngineSignal:Connect(function(DeltaTime: number)
			if not Manual and Entry.Active then
				Callback(DeltaTime)
			end
		end)
		else nil
	List[#List + 1] = Entry
	return function()
		if not Entry.Active then
			return
		end
		Entry.Active = false
		if Entry.Conn ~= nil then
			Entry.Conn:Disconnect()
			Entry.Conn = nil
		end
		const Idx = table.find(List, Entry)
		if Idx then
			table.remove(List, Idx)
		end
	end
end

--[[
Creates a single-slot timer handle over `Clock.Defer` and `Clock.Delay`. Scheduling a new callback cancels any
previous pending thread, and owning-scope cleanup cancels pending work automatically.
]]
function Clock.Slot(): Slot
	local Current: thread?, Gen, FiredGen = nil, 0, -1
	const function Cancel()
		const P = Current
		Current, Gen = nil, Gen + 1
		if P ~= nil and P ~= coroutine.running() and coroutine.status(P) == "suspended" then
			Clock.Cancel(P)
		end
	end
	const function RunSlot(MyGen: number, Callback: (...any) -> ...any, ...: any)
		FiredGen, Current = MyGen, if Gen == MyGen then nil else Current
		Callback(...)
	end
	const function Schedule(IsDelay: boolean, Seconds: number?, Callback: (...any) -> ...any, ...: any)
		Cancel()
		const MyGen = Gen
		const S = if IsDelay
			then Clock.Delay(Seconds, RunSlot, MyGen, Callback, ...)
			else Clock.Defer(RunSlot, MyGen, Callback, ...)
		Current = if FiredGen ~= MyGen and Gen == MyGen then S else Current
	end
	if GetOwnerHook ~= nil and GetOwnerHook() ~= nil and CleanupHook ~= nil then
		CleanupHook(Cancel)
	end
	return table.freeze({
		Defer = function<A...>(Callback: (A...) -> ...any, ...: A...)
			Schedule(false, nil, Callback :: any, ...)
		end,
		Delay = function<A...>(Seconds: number, Callback: (A...) -> ...any, ...: A...)
			Schedule(true, Seconds, Callback :: any, ...)
		end,
		Cancel = Cancel,
		Destroy = Cancel,
		Active = function(): boolean
			const Alive = Current ~= nil
				and not (Manual and TimerOf[Current] == nil and DeferredOf[Current] == nil)
				and coroutine.status(Current) == "suspended"
			Current = if Alive then Current else nil
			return Alive
		end,
	})
end
--[[
Toggles manual clock mode for deterministic tests (defaults to `false` live mode in Roblox and `true` outside Roblox).
Disabling manual mode clears pending tasks via `Clock.Reset()`.
]]
function Clock.Manual(OnLocal: boolean)
	if OnLocal == Manual then
		return
	elseif OnLocal then
		VirtualNow, Manual = math.max(VirtualNow, OsClock()), true
	else
		Clock.Reset()
		Manual = false
	end
	if ManualHook ~= nil then
		ManualHook(Manual)
	end
end

--[[
Returns `true` when the clock is in manual mode (tests only).
]]
function Clock.IsManual(): boolean
	return Manual
end

--[[
Runs deferred work until none remains, including callbacks deferred during execution (tests only).
Errors after 10,000 calls if deferred work never settles.
]]
function Clock.Drain()
	local CountLocal = 0
	while QHead <= QTail do
		CountLocal += 1
		if CountLocal > DRAIN_LIMIT then
			table.clear(Q)
			table.clear(DeferredOf)
			QHead, QTail = 1, 0
			error(`Clock.Drain: deferred work did not settle after {DRAIN_LIMIT} calls`, 2)
		end
		const S, Th, Arguments = Q[QHead], Q[QHead + 1], Q[QHead + 2]
		Q[QHead + 1], Q[QHead + 2], QHead = nil, nil, QHead + 3
		if DeferredOf[Th] == S then
			DeferredOf[Th] = nil
			ResumeArgs(Th, Arguments)
		end
	end
	QHead, QTail = 1, 0
end
const function RunSubscribers(List: { Subscriber }, DeltaTime: number, Gen: number): boolean
	const Count = #List
	if Count == 0 then
		return true
	end
	table.move(List, 1, Count, 1, FrameScratch)
	for Index = 1, Count do
		const Subscription = FrameScratch[Index]
		FrameScratch[Index] = nil :: any
		if Subscription.Active then
			Subscription.Fn(DeltaTime)
			if ResetGen ~= Gen or not Manual then
				for Cursor = Index + 1, Count do
					FrameScratch[Cursor] = nil :: any
				end
				return false
			end
		end
	end
	Clock.Drain()
	return ResetGen == Gen and Manual
end
const function RunFrame(DeltaTime: number)
	const Gen, Last, Tol = ResetGen, Sequence, math.max(EPSILON, math.abs(VirtualNow) * 1e-12)
	local DefBuf: { any }?, DefN = nil, 0
	while HeapSize > 0 and HeapDue[1] <= VirtualNow + Tol do
		const Due, S, Item = PopTimer()
		const Th = Item[1]
		if TimerOf[Th] ~= S then
			continue
		elseif S > Last then
			const Buf = DefBuf or {}
			DefBuf, Buf[DefN + 1], Buf[DefN + 2], Buf[DefN + 3], DefN = Buf, Due, S, Item, DefN + 3
			continue
		end
		TimerOf[Th] = nil
		if Item[2] then
			Resume(Th, VirtualNow - Item[2])
		else
			ResumeArgs(Th, Item[3])
		end
		if ResetGen ~= Gen or not Manual then
			return
		end
	end
	if DefBuf ~= nil then
		for Index = 1, DefN, 3 do
			if TimerOf[DefBuf[Index + 2][1]] == DefBuf[Index + 1] then
				PushTimer(DefBuf[Index], DefBuf[Index + 1], DefBuf[Index + 2])
			end
		end
	end
	Clock.Drain()
	if ResetGen ~= Gen or not Manual or not RunSubscribers(Render, DeltaTime, Gen) then
		return
	elseif FrameHook then
		FrameHook(DeltaTime)
		if ResetGen ~= Gen or not Manual then
			return
		end
		Clock.Drain()
	end
	if ResetGen == Gen and Manual then
		RunSubscribers(HeartbeatLocal, DeltaTime, Gen)
	end
end
--[[
Advances a manual clock by `seconds` in frames of at most `frameLength` seconds (default `1 / 60`) (tests only).
Calling `step(0)` runs one zero-length frame: due timers, frame subscribers, a Interfacer frame step, and deferred work.
]]
function Clock.Step(Seconds: number, FrameLength: number?)
	assert(Manual, "Clock.Step needs a manual clock; call Clock.Manual(true) first")
	assert(not Stepping, "Clock.Step cannot be called re-entrantly")
	const Length = if FrameLength == nil then 1 / 60 else FrameLength
	assert(
		type(Seconds) == "number" and Seconds >= 0 and Seconds < math.huge,
		"Clock.Step: seconds must be a finite non-negative number"
	)
	assert(
		type(Length) == "number" and Length > 0 and Length < math.huge,
		"Clock.Step: the frame length must be a finite positive number"
	)
	const Start, Frames = VirtualNow, math.max(math.ceil(Seconds / Length - EPSILON), 1)
	Stepping = true
	const Succeeded, Failure = (pcall :: (...any) -> (boolean, any))(function()
		for Index = 1, Frames do
			if not Manual then
				break
			end
			VirtualNow = if Index == Frames then Start + Seconds else Start + Index * Length
			RunFrame(if Index < Frames then Length else math.max(Seconds - (Frames - 1) * Length, 0))
		end
	end)
	Stepping = false
	if not Succeeded then
		error(Failure, 0)
	end
end
--[[
Drops every pending timer, `wait`, deferred call, and manual frame subscriber while keeping `now()` unchanged (tests only).
]]
function Clock.Reset()
	ResetGen += 1
	const Running = coroutine.running()
	for _, Map in { TimerOf, DeferredOf } do
		for Th in Map do
			if Th ~= Running and coroutine.status(Th) == "suspended" then
				const _okClose = pcall(coroutine.close, Th)
			end
		end
		table.clear(Map)
	end
	for Index = 1, HeapSize do
		HeapItem[Index] = nil
	end
	HeapSize, QHead, QTail = 0, 1, 0
	table.clear(Q)
	for _, List in { Render, HeartbeatLocal } do
		local W = 1
		for R = 1, #List do
			const E = List[R]
			if E.Live and E.Active then
				List[W], W = E, W + 1
			else
				E.Active = false
			end
		end
		for Index = W, #List do
			List[Index] = nil :: any
		end
	end
end
return table.freeze({
	Clock = table.freeze(Clock),
	--- @ignore
	_internal = table.freeze({
		SetFrame = function(Callback: ((dt: number) -> ())?)
			FrameHook = Callback
		end,
		SetManualHook = function(Callback: ((isManual: boolean) -> ())?)
			ManualHook = Callback
		end,
		SetReport = function(Callback: (message: string) -> ())
			Report = Callback
		end,
		SetOwnerHooks = function(G: () -> any, CLocal: (obj: any) -> ())
			GetOwnerHook, CleanupHook = G, CLocal
		end,
		Spawn = function(FnOrThread: any, ...: any): thread
			if (IS_ROBLOX or not Manual) and EngineTask ~= nil and EngineTask.spawn ~= nil then
				return EngineTask.spawn(FnOrThread, ...)
			end
			const Th = ToThread(FnOrThread)
			Resume(Th, ...)
			return Th
		end,
	}),
})
