--!nonstrict
local Helpers
if game ~= nil then
	Helpers =
		require(game:GetService("ReplicatedStorage"):WaitForChild("InterfacerPrimitives.unit"):WaitForChild("Helpers")) :: any
else
	Helpers = require("./Helpers")
end

const Interfacer = Helpers.Interfacer
const LookupCache = Helpers.InterfacerPrimitives.LookupCache

const test = Helpers.test
const ctest = Helpers.ctest
const expect = Helpers.expect

test("lookup cache · LRU eviction, watch/keep pinning, clear and error non-caching", function()
	const cache = LookupCache.New(2)
	local watchedA = 0
	const stopWatch = cache.Watch("a", function()
		watchedA += 1
	end)

	cache.Set("a", 10)
	cache.Set("b", 20)
	expect.eq(cache.Size(), 2)
	expect.eq(watchedA, 1)

	expect.eq(cache.Get("a"), 10)
	cache.Set("c", 30)
	expect.eq(cache.Size(), 2)
	expect.eq(cache.Get("b"), nil, "evicts oldest untouched entry")
	expect.eq(cache.Get("a"), 10)
	expect.eq(cache.Get("c"), 30)

	const releaseD = cache.Keep("d")
	cache.Set("d", 40)
	expect.eq(cache.Get("c"), nil, "unpinned entry evicted before watched/kept entries")
	expect.eq(cache.Get("a"), 10, "watched entry pinned against eviction")
	expect.eq(cache.Get("d"), 40, "kept entry pinned against eviction")

	const releaseE = cache.Keep("e")
	cache.Set("e", 50)
	expect.eq(cache.Size(), 3, "pinned entries allow temporary overflow until released")
	releaseE()
	expect.eq(cache.Get("e"), nil, "releasing third entry when over capacity trims unpinned entry")
	expect.eq(cache.Size(), 2)
	stopWatch()
	expect.eq(cache.Get("a"), 10, "at capacity, unwatching alone keeps entry cached until next overflow")
	releaseD()
	releaseD()
	expect.eq(cache.Size(), 2)

	local clears = 0
	const stopA = cache.Watch("a", function()
		clears += 1
	end)
	cache.Set("a", nil)
	expect.eq(clears, 1)
	expect.eq(cache.Size(), 1)
	cache.Clear()
	expect.eq(cache.Size(), 0)
	expect.eq(clears, 2, "clear notifies active watchers")
	stopA()

	local calls = 0
	local parked: thread? = nil
	const results = {}
	const function runWaiter(id: number)
		const co = coroutine.create(function()
			results[id] = cache.Once("slot1", function()
				calls += 1
				parked = coroutine.running()
				return coroutine.yield()
			end)
		end)
		const ok, err = coroutine.resume(co)
		if not ok then
			error(err)
		end
	end
	runWaiter(1)
	runWaiter(2)
	expect.eq(calls, 1, "concurrent callers share one in-flight lookup")
	const worker = parked :: thread
	const ok, err = coroutine.resume(worker, "answer")
	if not ok then
		error(err)
	end
	expect.eq(results, { "answer", "answer" }, "both waiters receive the single lookup result")

	local attempts = 0
	const failOut = cache.Once("errSlot", function()
		attempts += 1
		error("network down", 0)
	end)
	expect.eq(failOut, nil, "erroring finder yields nil")
	const retryOut = cache.Once("errSlot", function()
		attempts += 1
		return "recovered"
	end)
	expect.eq(retryOut, "recovered", "error is not cached and slot retries cleanly")
	expect.eq(attempts, 2)

	const unbounded = LookupCache.New()
	local warmWatched = 0
	const stopWarm = unbounded.Watch("warm", function()
		warmWatched += 1
	end)
	unbounded.Set("warm", 7)
	unbounded.Set("warm", 7)
	expect.eq(warmWatched, 2, "set notifies active watchers")
	unbounded.Set("x", 1)
	unbounded.Set("y", 2)
	unbounded.Set("z", 3)
	expect.eq(unbounded.Size(), 4)
	stopWarm()
end)

ctest("lookup cache · canceling a waiting thread in flight does not deadlock remaining or future callers", function()
	const cache = LookupCache.New(4)
	const gate = Instance.new("BindableEvent")
	local calls = 0
	local firstDone, secondDone = false, false
	local secondValue: any = nil

	const firstThread = task.spawn(function()
		cache.Once("shared", function()
			calls += 1
			gate.Event:Wait()
			return "ok"
		end)
		firstDone = true
	end)
	task.spawn(function()
		secondValue = cache.Once("shared", function()
			calls += 1
			return "unexpected"
		end)
		secondDone = true
	end)

	task.cancel(firstThread)
	gate:Fire()
	expect(
		Helpers.advanceUntil(function(): boolean
			return secondDone
		end, 1),
		"second waiter resumes even after first caller is cancelled"
	)
	expect.eq(firstDone, false)
	expect.eq(secondValue, "ok")
	expect.eq(calls, 1)

	const thirdValue = cache.Once("shared", function()
		calls += 1
		return "fresh"
	end)
	expect.eq(thirdValue, "fresh", "slot is cleared for future calls after cancellation")
	expect.eq(calls, 2)
	gate:Destroy()
end)

test("lookup cache · LRU ordering, watch refcounting, trim before notify, and generation discard", function()
	const cache = LookupCache.New(2)
	local observedSizeOnNotify = -1
	local evictedDuringNotify = nil
	local seenCalls = 0
	const function sharedCb()
		seenCalls += 1
	end

	const stop1 = cache.Watch("c", function()
		observedSizeOnNotify = cache.Size()
		evictedDuringNotify = cache.Get("b")
	end)
	cache.Set("a", 1)
	cache.Set("b", 2)
	-- Access "a" so "b" becomes LRU, then set "c" -> "b" is trimmed before "c" watcher fires.
	expect.eq(cache.Get("a"), 1)
	cache.Set("c", 3)
	expect.eq(observedSizeOnNotify, 2, "trim runs before notify")
	expect.eq(evictedDuringNotify, nil, "LRU entry evicted before watcher runs")
	expect.eq(cache.Get("a"), 1, "recently touched entry retained")
	stop1()

	-- Re-insert "b" and touch middle/tail nodes to exercise all LRU unlink paths.
	cache.Set("b", 2)
	cache.Set("d", 4)
	expect.eq(cache.Size(), 2)
	expect.eq(cache.Get("d"), 4)
	cache.Set("d", nil)
	expect.eq(cache.Size(), 1)

	-- Duplicate watch disposers refcount and remain idempotent.
	const w1 = cache.Watch("k", sharedCb)
	const w2 = cache.Watch("k", sharedCb)
	w1()
	w1()
	cache.Set("k", 9)
	expect.eq(seenCalls, 1, "second watch stays active after idempotent double-stop of first")
	w2()
	cache.Set("k", 10)
	expect.eq(seenCalls, 1, "last watch stops cleanly")

	-- Generation bump on clear() discards stale in-flight once() results.
	local parked: thread? = nil
	local staleResult: any = "sentinel"
	const co = coroutine.create(function()
		staleResult = cache.Once("slotGen", function()
			parked = coroutine.running()
			return coroutine.yield()
		end)
	end)
	const ok, err = coroutine.resume(co)
	if not ok then
		error(err)
	end
	cache.Clear()
	const ok2, err2 = coroutine.resume(parked :: thread, "staleAnswer")
	if not ok2 then
		error(err2)
	end
	expect.eq(staleResult, nil, "cleared generation discards stale in-flight result")
	expect.eq(cache.Get("slotGen"), nil)
end)

test("lookup cache · watch auto-registers Interfacer.Cleanup inside active scope while remaining idempotent", function()
	const cache = LookupCache.New(4)
	local hits = 0
	local manualStop: (() -> ())? = nil
	const scope = Interfacer.Scope(function()
		manualStop = cache.Watch("auto", function()
			hits += 1
		end)
	end)
	cache.Set("auto", 1)
	expect.eq(hits, 1)

	scope:Destroy()
	cache.Set("auto", 2)
	expect.eq(hits, 1, "scope teardown automatically disconnects cache.watch")

	-- Manual stop after scope teardown is a safe idempotent no-op.
	if manualStop ~= nil then
		manualStop()
	end
	cache.Set("auto", 3)
	expect.eq(hits, 1)
end)
