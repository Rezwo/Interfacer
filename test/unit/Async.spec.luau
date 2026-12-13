--!nonstrict
const env = if game ~= nil
	then require(game:GetService("ReplicatedStorage"):WaitForChild("Interfacer.lib"):WaitForChild("env")) :: any
	else require("../lib/env") :: any
const Interfacer, sert = env.Interfacer, env.sert

const test = sert.test
const expect = sert
const new = Interfacer
const flush = Interfacer.Flush
const Async = Interfacer.Async
const untrackFn = Interfacer.Untrack

test("async · source change re-triggers; the fetcher's own reads are untracked", function()
	-- dependencies arrive only through the SOURCE; nothing the (untracked) fetcher
	-- reads becomes a dependency, avoiding the "which reads happened pre-yield?" trap
	const src = new(1)
	const other = new(10)
	local fetchRuns = 0
	local fetchThread
	const a = Async(src, function(v)
		fetchRuns += 1
		fetchThread = coroutine.running()
		coroutine.yield()
		return v + other:Get() -- read inside the fetcher: must NOT be a dependency
	end)
	flush()
	expect(fetchRuns == 1 and a.Loading:Get() == true, "fetch starts on flush")
	coroutine.resume(fetchThread)
	expect(a.Loading:Get() == false and a.Data:Get() == 11, "fetch resolves (1 + 10)")
	other:Set(20)
	flush()
	expect(fetchRuns == 1, "a read inside the fetcher is not a dependency")
	src:Set(2)
	flush()
	expect(fetchRuns == 2, "source change re-triggers the fetch")
	coroutine.resume(fetchThread)
	expect(a.Data:Get() == 22, "refetch resolves with the new source value (2 + 20)")
	a:Destroy()
end)

test("async · fetcher erroring synchronously sets error; source change recovers", function()
	const gate = new(1)
	local fetchRuns = 0
	const a = Async(gate, function(g)
		fetchRuns += 1
		if g == 1 then
			error("sync fetch failure")
		end
		return g * 10
	end)
	flush()
	expect(fetchRuns == 1 and a.Loading:Get() == false and a.Data:Get() == nil, "loading false and data nil on failure")
	expect(string.find(tostring(a.Error:Get()), "sync fetch failure", 1, true) ~= nil, "the error is captured")
	gate:Set(2)
	flush()
	expect(
		fetchRuns == 2 and a.Data:Get() == 20 and a.Error:Get() == nil and a.Loading:Get() == false,
		"source change re-triggers, recovers"
	)
	a:Destroy()
end)

test("async · mutate sets data without fetching and drops in-flight fetch", function()
	const source = new(1)
	local fetchRuns = 0
	local fetchThread
	const a = Async(source, function(v)
		fetchRuns += 1
		fetchThread = coroutine.running()
		coroutine.yield()
		return v * 10
	end)
	flush()
	expect(fetchRuns == 1 and a.State:Get() == "pending", "initial fetch in flight")
	a:Mutate(999)
	expect(a.Data:Get() == 999 and a.State:Get() == "ready", "mutate writes data immediately and resolves")
	expect(a.Loading:Get() == false, "mutate clears loading")
	expect(fetchRuns == 1, "mutate does not trigger a fetch")
	coroutine.resume(fetchThread) -- resolve the stale in-flight fetch
	expect(a.Data:Get() == 999 and a.State:Get() == "ready", "stale in-flight fetch is dropped, mutate value kept")
	a:Destroy()
end)

test("async · refetch re-runs with the live source value, a node's or a function's, flushed or not", function()
	const source = new(5)
	local fetchRuns = 0
	const seen = {}
	const a = Async(source, function(v)
		fetchRuns += 1
		seen[fetchRuns] = v
		return v * 2
	end)
	flush()
	expect(fetchRuns == 1 and a.Data:Get() == 10, "initial fetch")
	a:Refetch()
	expect(fetchRuns == 2 and seen[2] == 5, "refetch re-runs with current source value")
	expect(a.Data:Get() == 10 and a.Loading:Get() == false, "synchronous refetch resolves")
	source:Set(7) -- write source but do NOT flush the effect
	a:Refetch()
	expect(seen[fetchRuns] == 7, "refetch reads the live source value, not the flushed one")
	a:Destroy()

	const fromFn = Async(function()
		return source:Get() * 2
	end, function(v)
		table.insert(seen, v)
		return v
	end)
	flush()
	source:Set(10) -- no flush
	fromFn:Refetch()
	expect(seen[#seen] == 20, "a function source is re-evaluated on refetch")
	fromFn:Destroy()
end)

test("async · refetch, mutate and an in-flight fetch after Destroy are safe no-ops", function()
	local fetches = 0
	const source = new(1)
	const a = Async(source, function(v)
		fetches += 1
		return v
	end)
	flush()
	expect(fetches == 1, "initial fetch ran once")
	a:Destroy()
	expect((pcall(function()
		a:Refetch()
	end)) == true, "refetch after destroy does not error")
	expect((pcall(function()
		a:Mutate(5)
	end)) == true, "mutate after destroy does not error")
	flush()
	-- true no-ops, not just non-throwing: the post-Destroy guard returns before
	-- re-running the fetcher, so the count stays put
	expect(fetches == 1, "no fetch ran after Destroy")

	-- destroy() must bump the race guard, else the suspended fetcher resumes, passes
	-- the `currentId == _fetchId` check, and writes to now-nil state nodes (crash)
	local resumeThread
	const parked = Async(function()
		resumeThread = coroutine.running()
		coroutine.yield() -- in-flight: resolves only after Destroy
		return 7
	end, nil)
	flush() -- effect runs, spawns the fetcher, which yields
	parked:Destroy()
	const ok = coroutine.resume(resumeThread)
	expect(ok == true, "an in-flight fetcher resolving after Destroy does not error")
end)

test("async · refetch leaves its caller's tracking alone: an effect, a scope body, untrack(fn)", function()
	const source = new(1)
	const a = Async(source, function(v)
		return v
	end)
	flush()
	local outerRuns = 0
	const e = Interfacer.Effect(function()
		outerRuns += 1
		a:Refetch() -- must not capture `source` as a dep of `e`
	end)
	flush()
	expect(outerRuns == 1, "enclosing effect ran once")
	source:Set(2)
	flush()
	-- e re-runs ONLY if it captured source; refetch's raw() read must prevent that
	expect(outerRuns == 1, "refetch's untracked read did not subscribe the outer effect")
	e:Destroy()

	local seen
	const root = Interfacer.Scope(function()
		a:Refetch()
		seen = Interfacer.IsTracking()
	end)
	expect(seen == false, "refetch() did not switch tracking on in a scope body")
	root:Destroy()

	const dep = new(1)
	local runs = 0
	const inner = Interfacer.Effect(function()
		runs += 1
		untrackFn(function()
			a:Refetch()
			dep:Get()
		end)
	end)
	flush()
	dep:Set(2)
	flush()
	expect(runs == 1, "the read after refetch() inside untrack(fn) did not subscribe")
	inner:Destroy()
	a:Destroy()
end)

test("async · latest in-flight wins; stale resolution discarded", function()
	-- hold two in-flight fetches at once (each parks on yield) and choose the resume
	-- order. Resuming the OLDER one LAST must not clobber the newer: runFetcher's
	-- `currentId == self._fetchId` guard drops the stale write.
	const src = new(1)
	const threads = {} -- threads[inputValue] = parked coroutine
	local fetchRuns = 0
	const a = Async(src, function(v)
		fetchRuns += 1
		threads[v] = coroutine.running()
		coroutine.yield()
		return v * 100
	end)

	flush() -- starts the fetch for v = 1, which parks on yield
	expect(fetchRuns == 1 and threads[1] ~= nil, "first fetch (v=1) is in flight and parked")
	expect(a.Loading:Get() == true, "loading is true during the pending window")
	expect(a.Data:Get() == nil, "no data resolved yet")

	src:Set(2)
	flush() -- starts the fetch for v = 2 while v = 1 is still parked
	expect(fetchRuns == 2 and threads[2] ~= nil, "second fetch (v=2) is now also in flight")
	expect(a.Loading:Get() == true, "still loading with the newer fetch pending")

	-- Resume the NEWER fetch first: it wins the race and resolves.
	coroutine.resume(threads[2])
	expect(a.Data:Get() == 200, "newer fetch (v=2) resolves and wins")
	expect(a.Loading:Get() == false, "loading clears once the latest fetch resolves")

	-- Now resume the OLDER, stale fetch LAST. Its result (100) must be discarded.
	coroutine.resume(threads[1])
	expect(a.Data:Get() == 200, "stale older fetch (v=1) does NOT clobber the newer result")
	expect(a.Loading:Get() == false, "stale resolution does not re-toggle loading")
	expect(a.Error:Get() == nil, "stale resolution leaves error untouched")
	a:Destroy()
end)

test("async · state and loading: unresolved → pending → ready → refreshing → ready", function()
	-- the resolved flag (not data presence) drives state, so an initialValue reads as
	-- unresolved/pending until the first real fetch completes, then ready/refreshing after
	local fetchThread
	local result = 42
	const a = Async(function()
		fetchThread = coroutine.running()
		coroutine.yield()
		return result
	end, 0)
	expect(a.Data:Get() == 0, "data starts at the initial value")
	expect(a.State:Get() == "unresolved", "unresolved before the first flush, despite an initial value")
	expect(a.Loading:Get() == false, "not loading before the effect flushes")
	flush()
	expect(a.State:Get() == "pending", "pending while the first fetch is in flight (no resolved value yet)")
	expect(a.Loading:Get() == true and a.Data:Get() == 0, "loading, data still the initial value")
	coroutine.resume(fetchThread)
	expect(a.State:Get() == "ready" and a.Data:Get() == 42, "ready once the fetch resolves")
	expect(a.Loading:Get() == false and a.Error:Get() == nil, "loading cleared, no error")
	a:Refetch()
	expect(a.State:Get() == "refreshing", "refreshing while a refetch runs over an already-resolved value")
	coroutine.resume(fetchThread)
	expect(a.State:Get() == "ready", "back to ready after the refetch resolves")
	result = nil
	a:Refetch()
	coroutine.resume(fetchThread)
	expect(a.State:Get() == "ready" and a.Data:Get() == nil, "a nil result is ready too, not unresolved")
	a:Destroy()
end)

test("async · retry after a never-resolved error is pending, not refreshing", function()
	-- the first fetch errors before ever resolving, so a refetch shows pending
	-- (no prior value) rather than refreshing
	local fetchThread, first = nil, true
	const a = Async(function()
		fetchThread = coroutine.running()
		coroutine.yield()
		if first then
			first = false
			error("boom")
		end
		return 7
	end, nil)
	flush()
	expect(a.State:Get() == "pending", "first fetch is pending")
	coroutine.resume(fetchThread)
	expect(a.State:Get() == "errored", "errored after the failure")
	a:Refetch()
	expect(a.State:Get() == "pending", "retry is pending since nothing ever resolved")
	coroutine.resume(fetchThread)
	expect(a.State:Get() == "ready" and a.Data:Get() == 7, "ready after the successful retry")
	a:Destroy()
end)

test("async · a falsy source gates the fetch until it turns truthy", function()
	-- nil/false source = "not ready": the fetcher is skipped and state stays unresolved
	const gate = new(nil :: any)
	local runs = 0
	const a = Async(gate, function(g)
		runs += 1
		return g * 100
	end, "init")
	flush()
	expect(runs == 0, "fetcher not called while the source is nil")
	a:Refetch()
	expect(runs == 0, "refetch does not bypass the gate")
	expect(a.State:Get() == "unresolved" and a.Loading:Get() == false, "unresolved and not loading while gated")
	gate:Set(3)
	flush()
	expect(runs == 1 and a.Data:Get() == 300, "fetches once the source turns truthy")
	expect(a.State:Get() == "ready", "ready after the gated fetch resolves")
	gate:Set(false)
	flush()
	expect(runs == 1, "a falsy source again does not refetch")
	expect(a.State:Get() == "ready", "the latest value is retained while re-gated")
	a:Destroy()
end)

test("async · fetcher receives the previous value and the refetching payload", function()
	local seen, fetchThread = {}, nil
	const a = Async(function(_input, previous, refetching)
		seen[#seen + 1] = { Value = previous, refetching = refetching }
		fetchThread = coroutine.running()
		coroutine.yield()
		return (previous or 0) + 1
	end, 10)
	flush()
	coroutine.resume(fetchThread)
	expect(a.Data:Get() == 11, "first run sees previous == initial value (10 + 1)")
	expect(seen[1].refetching == false, "a source/initial run reports refetching = false")
	a:Refetch("manual")
	coroutine.resume(fetchThread)
	expect(a.Data:Get() == 12, "refetch sees the previous resolved value (11 + 1)")
	expect(seen[2].refetching == "manual", "the refetch payload is forwarded as the refetching arg")
	a:Destroy()
end)

test("async · fetchers yielding on the scheduler resolve and fail", function()
	-- Fetchers yield a frame (Interfacer.Clock.wait: virtual headless), not a set time, and both run at once; env.frames
	-- steps frames until the results are in.
	const wait = Interfacer.Clock.Wait
	const res = Interfacer.Async(function()
		wait()
		return 42
	end, 0)
	const failing = Interfacer.Async(function()
		wait()
		error("boom")
	end)
	flush()
	expect(res.Loading() == true, "loading once the fetch starts")
	expect(
		env.frames(function()
			return not res.Loading() and failing.Error() ~= nil
		end),
		"every fetch settles after a real yield"
	)
	expect(res.Data() == 42 and res.Error() == nil, "resolves")
	expect(string.find(tostring(failing.Error()), "boom", 1, true) ~= nil, "an error across a yield is captured")
	expect(failing.Loading() == false and failing.Data() == nil, "loading cleared, no data")
	res:Destroy()
	failing:Destroy()
end)

test("gate · gating the source off drops an in-flight fetch", function()
	const gate = new(1)
	local fetchThread
	const a = Async(gate, function(v)
		fetchThread = coroutine.running()
		coroutine.yield() -- park the fetch in flight
		return v * 100
	end, "init")
	flush() -- spawns the fetch, which parks at the yield
	expect(a.Loading() == true, "loading while the fetch is in flight")

	gate(false) -- gate off while the fetch is still parked
	flush()
	coroutine.resume(fetchThread) -- the now-stale fetch resolves

	expect(a.Data() == "init", "the stale in-flight result is discarded")
	expect(a.State() == "unresolved", "the gated-off node reads as unresolved")
	a:Destroy()
end)

test("gate · gating off after an error clears the error", function()
	const gate = new(1)
	const a = Async(gate, function()
		error("boom")
	end, "x")
	flush() -- the synchronous fetcher throws
	expect(a.State() == "errored", "errored after the fetcher throws")

	gate(false)
	flush()
	expect(a.Error() == nil, "error cleared when gated off")
	expect(a.State() == "unresolved", "gated-off node reads as unresolved, not errored")
	a:Destroy()
end)

local pendingAsyncState: any = nil
const asyncLifecycleSpec = {
	init = function()
		const state = {
			requestSeq = 0,
			activeSeq = nil :: number?,
			inFlight = {} :: { [number]: { seq: number, Input: any, settled: boolean } },
			status = "unresolved" :: string,
			Value = "init" :: any,
			Error = nil :: string?,
			resolved = false,
			gated = false,
			sourceVal = 1,
			mutatedAtSeq = 0,
			lastMutateValue = nil :: any,
			destroyed = false,
			snapshotAtDestroy = nil :: { status: string, Value: any, Error: string?, Loading: boolean }?,
			staleOverwrote = false,
			inFlightOverwroteMutate = false,
			updatedAfterDestroy = false,
		}
		pendingAsyncState = state
		return state
	end,
	setup = function()
		const state = pendingAsyncState
		pendingAsyncState = nil
		const source = Interfacer.Signal(1 :: any)
		const sut: any = {
			State = state,
			source = source,
			threads = {} :: { [number]: thread },
			Node = nil :: any,
			Scope = nil :: any,
		}
		sut.Scope = Interfacer.Scope(function()
			sut.Node = Async(source, function(v)
				state.requestSeq += 1
				const mySeq = state.requestSeq
				state.activeSeq = mySeq
				state.inFlight[mySeq] = {
					seq = mySeq,
					Input = v,
					settled = false,
				}
				sut.threads[mySeq] = coroutine.running()
				const ok, payload = coroutine.yield()
				if not ok then
					error(payload, 0)
				end
				return payload
			end, "init")
		end)
		flush()
		state.status = "pending"
		return sut
	end,
	teardown = function(sut)
		if sut.Scope ~= nil then
			sut.Scope:Destroy()
			sut.Scope = nil
		end
		for _, th in sut.threads do
			if coroutine.status(th) == "suspended" then
				coroutine.close(th)
			end
		end
		table.clear(sut.threads)
		env.Reset()
		const idleErr = env.idle(Interfacer)
		if idleErr ~= nil then
			error(idleErr, 0)
		end
	end,
	commands = {
		ChangeSource = {
			gen = function(_state, g)
				return g:int(1, 8)
			end,
			run = function(sut, val)
				const state = sut.State
				const beforeSeq = state.requestSeq
				sut.source(val)
				flush()
				return state.requestSeq > beforeSeq
			end,
			next = function(state, val, spawned)
				state.sourceVal = val
				if not state.destroyed then
					state.gated = false
					if spawned then
						state.Error = nil
						state.status = if state.resolved then "refreshing" else "pending"
					end
				end
			end,
		},
		ToggleGate = {
			gen = function(_state, g)
				return g:bool()
			end,
			run = function(sut, gatedOff)
				const state = sut.State
				const beforeSeq = state.requestSeq
				if gatedOff then
					sut.source(false)
				else
					sut.source(state.sourceVal)
				end
				flush()
				return state.requestSeq > beforeSeq
			end,
			next = function(state, gatedOff, spawned)
				if state.destroyed then
					return
				end
				state.gated = gatedOff
				if gatedOff then
					state.activeSeq = nil
					state.Error = nil
					state.status = if state.resolved then "ready" else "unresolved"
				elseif spawned then
					state.Error = nil
					state.status = if state.resolved then "refreshing" else "pending"
				end
			end,
		},
		Refetch = {
			run = function(sut)
				const state = sut.State
				const beforeSeq = state.requestSeq
				sut.Node:Refetch("manual")
				return state.requestSeq > beforeSeq
			end,
			next = function(state, _, spawned)
				if not state.destroyed and not state.gated and spawned then
					state.Error = nil
					state.status = if state.resolved then "refreshing" else "pending"
				end
			end,
		},
		Mutate = {
			gen = function(_state, g)
				return `mut-{g:int(1, 50)}`
			end,
			run = function(sut, val)
				sut.Node:Mutate(val)
			end,
			next = function(state, val)
				if state.destroyed then
					return
				end
				state.activeSeq = nil
				state.mutatedAtSeq = state.requestSeq
				state.lastMutateValue = val
				state.resolved = true
				state.Value = val
				state.Error = nil
				state.status = "ready"
			end,
		},
		ResolveInFlight = {
			gen = function(state, g)
				const pending: { number } = {}
				for seq, entry in state.inFlight do
					if not entry.settled then
						table.insert(pending, seq)
					end
				end
				if #pending == 0 then
					return 0
				end
				table.sort(pending)
				return g:pick(pending)
			end,
			run = function(sut, seq)
				const state = sut.State
				if seq == 0 then
					return
				end
				const entry = state.inFlight[seq]
				entry.settled = true
				const th = sut.threads[seq]
				const payload = `res-{seq}-{entry.Input}`
				const isStale = state.destroyed or state.activeSeq ~= seq
				const wasMutatedAfter = state.mutatedAtSeq >= seq and state.activeSeq == nil
				const beforeVal = if not state.destroyed then sut.Node.Data:Peek() else nil
				if th ~= nil and coroutine.status(th) == "suspended" then
					coroutine.resume(th, true, payload)
				end
				if state.destroyed then
					if sut.Node._effect ~= nil then
						state.updatedAfterDestroy = true
					end
				elseif isStale then
					if sut.Node.Data:Peek() ~= beforeVal then
						state.staleOverwrote = true
						if wasMutatedAfter then
							state.inFlightOverwroteMutate = true
						end
					end
				end
				return payload
			end,
			next = function(state, seq, payload)
				if seq == 0 or state.destroyed then
					return
				end
				if state.activeSeq == seq then
					state.activeSeq = nil
					state.resolved = true
					state.Value = payload
					state.Error = nil
					state.status = "ready"
				end
			end,
		},
		RejectInFlight = {
			gen = function(state, g)
				const pending: { number } = {}
				for seq, entry in state.inFlight do
					if not entry.settled then
						table.insert(pending, seq)
					end
				end
				if #pending == 0 then
					return 0
				end
				table.sort(pending)
				return g:pick(pending)
			end,
			run = function(sut, seq)
				const state = sut.State
				if seq == 0 then
					return
				end
				const entry = state.inFlight[seq]
				entry.settled = true
				const th = sut.threads[seq]
				const errMsg = `err-{seq}`
				const isStale = state.destroyed or state.activeSeq ~= seq
				const wasMutatedAfter = state.mutatedAtSeq >= seq and state.activeSeq == nil
				const beforeState = if not state.destroyed then sut.Node.State:Peek() else nil
				if th ~= nil and coroutine.status(th) == "suspended" then
					coroutine.resume(th, false, errMsg)
				end
				if state.destroyed then
					if sut.Node._effect ~= nil then
						state.updatedAfterDestroy = true
					end
				elseif isStale then
					if sut.Node.State:Peek() ~= beforeState or sut.Node.Error:Peek() == errMsg then
						state.staleOverwrote = true
						if wasMutatedAfter then
							state.inFlightOverwroteMutate = true
						end
					end
				end
				return errMsg
			end,
			next = function(state, seq, errMsg)
				if seq == 0 or state.destroyed then
					return
				end
				if state.activeSeq == seq then
					state.activeSeq = nil
					state.Error = errMsg
					state.status = "errored"
				end
			end,
		},
		Destroy = {
			weight = 1,
			run = function(sut)
				const state = sut.State
				if not state.destroyed then
					state.snapshotAtDestroy = {
						status = sut.Node.State:Peek(),
						Value = sut.Node.Data:Peek(),
						Error = sut.Node.Error:Peek(),
						Loading = sut.Node.Loading:Peek(),
					}
				end
				sut.Scope:Destroy()
			end,
			next = function(state)
				state.destroyed = true
				state.activeSeq = nil
			end,
		},
	},
	invariants = {
		staleRequestNeverOverwritesLatest = function(state)
			expect(not state.staleOverwrote, "stale request never overwrites latest")
		end,
		inFlightNeverOverwritesManualMutate = function(state)
			expect(not state.inFlightOverwroteMutate, "in-flight request never overwrites manual mutate")
		end,
		neverUpdatedAfterDestroy = function(state, sut)
			if state.destroyed then
				expect(not state.updatedAfterDestroy and sut.Node._effect == nil, "never updated after Destroy")
			end
		end,
		lifecycleMatchesReference = function(state, sut)
			if state.destroyed then
				expect(
					sut.Node._effect == nil
						and sut.Node.Data:Peek() == nil
						and sut.Node.Error:Peek() == nil
						and sut.Node.Loading:Peek() == nil
						and sut.Node.State:Peek() == nil,
					"destroyed Async node cleared its internal effect and returns nil on node reads"
				)
				return
			end
			const expectedLoading = state.activeSeq ~= nil
			expect.eq(sut.Node.State:Peek(), state.status, "Async.state matches reference status")
			expect.eq(sut.Node.Loading:Peek(), expectedLoading, "Async.loading matches reference activeSeq")
			expect.eq(sut.Node.Data:Peek(), state.Value, "Async.data matches reference value")
			expect.eq(sut.Node.Error:Peek(), state.Error, "Async.error matches reference error")
		end,
	},
}

sert.model(
	"async · lifecycle state machine holds across source changes, gates, mutate, out-of-order resolution and destroy",
	asyncLifecycleSpec,
	{
		runs = 120,
		length = 30,
	}
)

test("async · overlapping fetches never overwrite a later mutate or resolve after Destroy", function()
	const src = Interfacer.Signal(1)
	const parked: { thread } = {}
	const a = Async(src, function(v)
		table.insert(parked, coroutine.running())
		return coroutine.yield() or v
	end, "init")
	flush()
	src(2)
	flush()
	expect(#parked == 2, "two overlapping fetches parked")

	a:Mutate("manual")
	coroutine.resume(parked[1], "stale-1")
	coroutine.resume(parked[2], "stale-2")
	expect(a.Data() == "manual" and a.Loading() == false, "neither overlapping fetch overwrites manual mutate")
	a:Destroy()

	const src2 = Interfacer.Signal(1)
	const parked2: { thread } = {}
	const b = Async(src2, function(v)
		table.insert(parked2, coroutine.running())
		return coroutine.yield() or v
	end, "init")
	flush()
	src2(2)
	flush()
	expect(#parked2 == 2, "two overlapping fetches parked before Destroy")
	b:Destroy()
	coroutine.resume(parked2[1], "after-destroy-1")
	coroutine.resume(parked2[2], "after-destroy-2")
	expect(
		b._effect == nil and b.Data() == nil and b.Error() == nil and b.Loading() == nil and b.State() == nil,
		"neither overlapping fetch mutates state after Destroy"
	)
end)

test("async · mutate(nil) clears data and resets loading and error state", function()
	const src = new("key")
	const resource = Async(src, function(v)
		return `val:{v}`
	end, "seed")
	flush()
	expect(resource.Data:Get() == "val:key" and resource.State:Get() == "ready", "initial fetch resolves")

	resource:Mutate(nil)
	expect(resource.Data:Get() == nil, "mutate(nil) writes nil into data")
	expect(resource.Loading:Get() == false and resource.Error:Get() == nil, "mutate(nil) clears loading and error")
	expect(resource.State:Get() == "ready", "mutate(nil) transitions state to ready")
	resource:Destroy()
	src:Destroy()
end)

test("async · pre-flush refetch and mutate skip duplicate flush run (including NaN inputs)", function()
	const nan = 0 / 0
	const src1 = new(nan)
	local runs1 = 0
	local lastRef: any = nil
	const a1 = Async(src1, function(_v, _prev, refetching)
		runs1 += 1
		lastRef = refetching
		return "done"
	end)
	a1:Refetch("init")
	flush()
	env.settle()
	expect(
		runs1 == 1 and lastRef == "init" and a1.Data:Get() == "done" and a1.State:Get() == "ready",
		"pre-flush refetch on NaN input runs once without duplicate effect flush"
	)

	src1:Set(42)
	flush()
	env.settle()
	expect(runs1 == 2, "changing source away from NaN triggers subsequent fetch")
	a1:Destroy()
	src1:Destroy()

	const src2 = new(10)
	local runs2 = 0
	const a2 = Async(src2, function(v)
		runs2 += 1
		return v * 2
	end)
	a2:Mutate(99)
	flush()
	env.settle()
	expect(
		runs2 == 0 and a2.Data:Get() == 99 and a2.State:Get() == "ready" and not a2.Loading:Get(),
		"pre-flush mutate suppresses initial fetcher run and settles ready"
	)
	a2:Destroy()
	src2:Destroy()
end)

test("async · re-entrant Destroy inside onDestroy is a safe no-op", function()
	const src = new(1)
	const a = Async(src, function(v)
		return v
	end)
	local destroyCalls = 0
	a.State:OnDestroy(function()
		destroyCalls += 1
		a:Destroy()
	end)
	a:Destroy()
	a:Destroy()
	expect(destroyCalls == 1 and a._effect == nil, "re-entrant Destroy clears once without indexing nil")
	src:Destroy()
end)

test("async · post-Destroy node reads return nil and refetch/mutate/in-flight fetches stay no-ops", function()
	const src = new(1)
	const parked: { thread } = {}
	local calls = 0
	const res = Async(src, function(v)
		calls += 1
		if v == 2 then
			table.insert(parked, coroutine.running())
			return coroutine.yield()
		end
		return `ok:{v}`
	end, "init")
	flush()
	expect(
		res.Data() == "ok:1" and res.State() == "ready" and res.Loading() == false and res.Error() == nil,
		"initial fetch resolves"
	)

	src(2)
	flush()
	expect(#parked == 1 and res.Loading() == true and res.State() == "refreshing", "second fetch parked in flight")

	res:Destroy()

	expect(res.Data() == nil, "res.data() returns nil after Destroy")
	expect(res.Error() == nil, "res.error() returns nil after Destroy")
	expect(res.Loading() == nil, "res.loading() returns nil after Destroy")
	expect(res.State() == nil, "res.state() returns nil after Destroy")
	expect(
		res.Data:Peek() == nil and res.Error:Peek() == nil and res.Loading:Peek() == nil and res.State:Peek() == nil,
		"peek() on destroyed Async nodes returns nil"
	)

	res:Refetch("after-destroy")
	res:Mutate("mutated-after-destroy")
	expect(calls == 2, "post-Destroy refetch does not invoke fetcher")
	expect(
		res.Data() == nil and res.Error() == nil and res.Loading() == nil and res.State() == nil,
		"post-Destroy refetch and mutate remain no-ops"
	)

	const ok = coroutine.resume(parked[1], "late-payload")
	expect(ok == true, "in-flight fetch resumes cleanly after Destroy")
	expect(
		res.Data() == nil and res.Error() == nil and res.Loading() == nil and res.State() == nil,
		"in-flight fetch remains discarded after Destroy"
	)

	src:Destroy()
end)
