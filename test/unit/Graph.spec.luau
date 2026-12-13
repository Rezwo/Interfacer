--!nonstrict
const env = if game
	then require(game:GetService("ReplicatedStorage"):WaitForChild("Interfacer.lib"):WaitForChild("env")) :: any
	else require("../lib/env") :: any
const Model = if game
	then require(game:GetService("ReplicatedStorage"):WaitForChild("Interfacer.lib"):WaitForChild("Model")) :: any
	else require("../lib/Model") :: any
const GraphModel = if game
	then require(game:GetService("ReplicatedStorage"):WaitForChild("Interfacer.lib"):WaitForChild("GraphModel")) :: any
	else require("../lib/GraphModel") :: any
const Graph = if game
	then require(game:GetService("ReplicatedStorage").Interfacer:WaitForChild("Graph")) :: any
	else require("../../src/Graph") :: any

const Interfacer = env.Interfacer
const sert = env.sert
const IS_ROBLOX = env.IS_ROBLOX
const test = sert.test
const rtest = sert.test.roblox
const expect = sert
const expectError = sert.throws
const new = Interfacer
const flush = Interfacer.Flush
const untrack = Interfacer.Untrack

test("value · read/write and call sugar", function()
	const v = Interfacer(10)
	expect(v:Get() == 10, ":get() returns the value")
	expect(v() == 10, "calling with no args reads")
	v:Set(20)
	expect(v() == 20, ":set() writes")
	v(30)
	expect(v:Get() == 30, "calling with an arg writes")

	const a, b = Interfacer(1), Interfacer(1)
	a:Set(50)
	b(50)
	expect(a:Get() == b(), "set()/() and get()/() are interchangeable")
end)

test("value · isNode detection", function()
	expect(Interfacer.IsNode(Interfacer(1)) == true, "value node is a node")
	expect(Interfacer.IsNode(Interfacer(function()
		return 1
	end)) == true, "computed is a node")
	expect(Interfacer.IsNode(5) == false, "number is not a node")
	expect(Interfacer.IsNode("x") == false, "string is not a node")
	expect(Interfacer.IsNode({}) == false, "plain table is not a node")
	expect(Interfacer.IsNode(nil) == false, "nil is not a node")
end)

test("value · operator overloading", function()
	const x = Interfacer(6)
	expect(x + 4 == 10, "__add")
	expect(x - 1 == 5, "__sub")
	expect(x * 2 == 12, "__mul")
	expect(x / 2 == 3, "__div")
	expect(x // 4 == 1, "__idiv")
	expect(x % 4 == 2, "__mod")
	expect(x ^ 2 == 36, "__pow")
	expect(-x == -6, "__unm")
	expect((x .. "!") == "6!", "__concat")
	expect(tostring(x) == "6", "__tostring")

	const y = Interfacer(5)
	expect(x + y == 11, "node + node")
	expect((x < y) == false, "__lt")
	expect((x > y) == true, "__lt (swapped)")
	expect((y <= x) == true, "__le")
end)

test("value · update() re-fires dependents without writing", function()
	const items = Interfacer({ "Sword" })
	const count = Interfacer.Computed(function()
		return #items()
	end)
	expect(count() == 1, "baseline evaluation")
	table.insert(items:Peek(), "Shield")
	expect(count() == 1, "in-place mutation alone does not propagate")
	expect(items:Update() == items, "update() returns the node")
	expect(count() == 2, "and its dependents re-run with the same reference")
end)

test("computed · direct write via :set, :update, and call shorthand is rejected", function()
	const base = Interfacer.Signal(2)
	const comp: any = Interfacer.Computed(function()
		return base() * 5
	end)
	local seen = 0
	const eff = Interfacer.Effect(function()
		seen = comp()
	end)
	flush()
	expect(seen == 10, "initial computed value")

	expect(comp.Set == nil and comp.Update == nil, "computed does not expose :set or :update")
	expectError(function()
		comp(77)
	end, "read-only computed")
	expectError(function()
		Interfacer.Setter(comp)
	end, "writable signal")
	expect(seen == 10 and comp:Peek() == 10, "computed remains unmodified after rejected writes")

	base:Set(3)
	flush()
	expect(seen == 15, "upstream signal change re-evaluates the computed")
	eff:Destroy()
end)

test("createSignal, createMemo & createEffect · lightweight tuple and function primitives", function()
	const count, setCount = Interfacer.CreateSignal(2, function(a, b)
		return math.abs(a - b) < 2
	end)
	local memoRuns = 0
	local memoCleaned = 0
	local effectSeen = 0
	const scope, doubled = Interfacer.Scope(function()
		const d = Interfacer.CreateMemo(function()
			memoRuns += 1
			Interfacer.Cleanup(function()
				memoCleaned += 1
			end)
			return count() * 2
		end, function(a, b)
			return a == b
		end)
		Interfacer.CreateEffect(function()
			effectSeen = d()
		end)
		expect(d() == 4 and memoRuns == 1, "createMemo evaluates lazily")
		return d
	end)
	flush()
	expect(effectSeen == 4, "createEffect ran on flush")

	setCount(3)
	flush()
	expect(effectSeen == 4 and memoRuns == 1, "createSignal custom equals skipped propagation")

	setCount(3, true)
	flush()
	expect(effectSeen == 6 and memoRuns == 2 and memoCleaned == 1, "forced setCount propagated")

	setCount(10)
	flush()
	expect(effectSeen == 20 and memoRuns == 3 and memoCleaned == 2, "setCount beyond tolerance propagated")

	scope:Destroy()
	expect(memoCleaned == 3, "scope teardown cleaned up createMemo")
	setCount(50)
	flush()
	expect(
		effectSeen == 20 and doubled() == nil and memoRuns == 3,
		"scope teardown stopped createEffect and createMemo"
	)
end)

test("getter & setter · extract fast reader and writer functions from nodes", function()
	const sig = Interfacer.Signal(10)
	const getSig = Interfacer.Getter(sig)
	const setSig = Interfacer.Setter(sig)
	expect(getSig() == 10, "signal getter reads value")
	setSig(25)
	expect(getSig() == 25 and sig:Peek() == 25, "signal setter writes value")
	setSig(nil :: any)
	expect(getSig() == nil, "signal setter writes nil without force")
	setSig(4)

	const comp = Interfacer.Computed(function()
		return getSig() * 3
	end)
	const getComp = Interfacer.Getter(comp)
	expect(getComp() == 12, "computed getter reads and pulls")
	expectError(function()
		Interfacer.Setter(comp :: any)
	end, "writable signal")
	setSig(5)
	expect(getComp() == 15, "upstream change recomputes computed")

	const sc = Interfacer.Scope(function() end)
	const nodeMT = getmetatable(sc :: any)
	const genericNode: any = setmetatable({ (sig :: any)[1] }, nodeMT)
	const getGeneric = Interfacer.Getter(genericNode)
	const setGeneric = Interfacer.Setter(genericNode)
	setGeneric(77)
	expect(getGeneric() == 77 and genericNode:Get() == 77 and genericNode:Peek() == 77, "generic node getter/setter")

	expectError(function()
		Interfacer.Setter(sc :: any)
	end, "writable signal")
	sc:Destroy()

	const spr = Interfacer.Spring(0, 200, 1)
	const setSpring = Interfacer.Setter(spr :: any)
	setSpring(10)
	Interfacer.Motion.Step(0.1)
	expect(spr:Peek() > 0 and spr:Peek() <= 10, "Interfacer.Setter delegates to custom Node :set (Spring)")
	spr:Destroy()

	expectError(function()
		Interfacer.Getter("not a node" :: any)
	end, "Interfacer.Getter expects a node")
	expectError(function()
		Interfacer.Setter("not a node" :: any)
	end, "Interfacer.Setter expects a node")
end)

test("computed · self-referential computed does not overflow stack on upstream write", function()
	const trigger = Interfacer.Signal(1)
	local comp: any
	comp = Interfacer.Computed(function(prev)
		const t = trigger()
		if t > 1 then
			const _ = comp()
		end
		return (prev or 0) + t
	end)
	expect(comp() == 1, "first evaluation")
	trigger:Set(2)
	expect(comp() == 3, "second evaluation with self-read")
	trigger:Set(3)
	expect(comp() == 6, "third evaluation did not cycle in raise()")
	comp:Destroy()
end)

test("effect · nested synchronous effect creation does not clobber outer selfWritten requeue", function()
	const sig = Interfacer.Signal(0)
	local outerRuns = 0
	local innerRuns = 0
	const outer = Interfacer.Effect(function()
		outerRuns += 1
		const v = sig()
		if v == 1 then
			sig:Set(2)
			const inner = Interfacer.Effect(function()
				innerRuns += 1
			end)
			inner:Destroy()
		end
	end)
	flush()
	expect(outerRuns == 1, "initial outer run")

	sig:Set(1)
	flush()
	expect(outerRuns == 3, "outer effect re-ran for v=1 and again for its self-write v=2")
	expect(sig:Peek() == 2, "self-write landed")
	outer:Destroy()
end)

test("computed · raw and read pass plain values through; read tracks a getter's reads", function()
	expect(Interfacer.Raw(7) == 7, "raw passes through plain values")
	expect(Interfacer.Read(7) == 7, "read passes through plain values")

	const source = Interfacer(1)
	const getter = function()
		return source() * 10
	end
	local getterReadRuns, getterRawRuns, seenRead, seenRaw = 0, 0, nil, nil
	const reader = Interfacer.Effect(function()
		getterReadRuns += 1
		seenRead = Interfacer.Read(getter)
	end)
	const rawReader = Interfacer.Effect(function()
		getterRawRuns += 1
		seenRaw = Interfacer.Raw(getter)
	end)
	flush()
	expect(seenRead == 10 and seenRaw == 10, "both call the getter")
	source(2)
	flush()
	expect(seenRead == 20 and getterReadRuns == 2, "read subscribes to the getter's reads")
	expect(getterRawRuns == 1, "raw subscribes nothing")
	reader:Destroy()
	rawReader:Destroy()
end)

test("graph · diamond is glitch-free (single recompute)", function()
	const a = Interfacer(1)
	const b = Interfacer(function()
		return a + 1
	end)
	const c = Interfacer(function()
		return a + 2
	end)
	local dRuns = 0
	const d = Interfacer(function()
		dRuns += 1
		return b + c
	end)
	expect(d() == 5 and dRuns == 1, "1 -> b=2,c=3 -> d=5")
	a(5)
	expect(d() == 13, "5 -> b=6,c=7 -> d=13")
	expect(dRuns == 2, "d recomputes exactly once despite two changed parents")
	expect(d() == 13 and dRuns == 2, "still cached")
end)

test("effect · deferred, runs on flush, re-runs on change", function()
	const v = Interfacer(0)
	local runs, last = 0, nil
	const e = Interfacer.Effect(function()
		runs += 1
		last = v()
	end)
	expect(runs == 0, "effect is deferred, not run on creation")
	flush()
	expect(runs == 1 and last == 0, "effect runs on flush")
	v(7)
	flush()
	expect(runs == 2 and last == 7, "effect re-runs after dependency change")
	e:Destroy()
end)

test("effect · cleanup outside a reactive context errors, blaming the caller", function()
	const message = expectError(function()
		Interfacer.Cleanup(function() end)
	end, "reactive")
	if not IS_ROBLOX then
		expect(string.find(message, "Graph.spec", 1, true) ~= nil, "position points at the caller: " .. message)
	end
end)

test("effect · cleanup rejects uncleanable objects, naming the type", function()
	const scope = Interfacer.Scope(function()
		expectError(function()
			Interfacer.Cleanup({ Label = "not an array" } :: any)
		end, "cannot cleanup given object: table")
		expectError(function()
			Interfacer.Cleanup(5 :: any)
		end, "cannot cleanup given object: number")
	end)
	scope:Destroy()
end)

test("flush · re-entrant flush from an effect is a no-op", function()
	const a = new(1)
	const b = new(0)
	local innerRuns = 0
	const inner = Interfacer.Effect(function()
		b:Get()
		innerRuns += 1
	end)
	flush()
	local tailRan = 0
	const outer = Interfacer.Effect(function()
		a:Get()
		b:Set(b:Peek() + 1)
		flush()
		tailRan += 1
	end)
	flush()
	expect(tailRan == 1, "effect body completes")
	a:Set(2)
	flush()
	expect(tailRan == 2 and innerRuns >= 2, "completes on re-run, inner kept flowing")
	inner:Destroy()
	outer:Destroy()
end)

test("untrack · restores context on error and rethrows", function()
	const dep = new(1)
	local caught = false
	const c = new(function()
		pcall(function()
			untrack(function()
				error("boom")
			end)
		end)
		caught = true
		return dep:Get()
	end)
	expect(c:Get() == 1 and caught, "untrack error contained")
	dep:Set(2)
	expect(c:Get() == 2, "tracking restored after untrack error")
end)

test("untrack · preserves the reactive owner (cleanup)", function()
	const dep = new(1)
	local cleanups = 0
	const c = new(function()
		const v = dep:Get()
		untrack(function()
			Interfacer.Cleanup(function()
				cleanups += 1
			end)
		end)
		return v
	end)
	expect(c:Get() == 1 and cleanups == 0, "cleanup inside untrack registers")
	dep:Set(2)
	expect(c:Get() == 2 and cleanups == 1, "cleanup inside untrack runs on re-eval")
end)

test("untrack · multi-return passthrough", function()
	const a, b, c = untrack(function()
		return 1, nil, 3
	end)
	expect(a == 1 and b == nil and c == 3, "untrack multi-return")
end)

test("scope · returns its body's results; Destroy leaves the plain signals it made", function()
	const root, signal = Interfacer.Scope(function()
		return Interfacer(99)
	end)
	expect(signal() == 99, "scope returns what its body returned")
	root:Destroy()
	expect(signal() == 99, "a plain signal is not owned: it survives the scope (GC-managed)")
end)

test("prev · computed receives its previous value as the first arg", function()
	const trigger = new(0)
	const prevs = {}
	local runs = 0
	const c = new(function(prev)
		runs += 1
		prevs[runs] = prev
		return trigger:Get()
	end)
	expect(c:Get() == 0, "first eval value")
	expect(runs == 1 and prevs[1] == nil, "first run prev is nil (no prior value)")
	trigger:Set(5)
	expect(c:Get() == 5, "second eval value")
	expect(runs == 2 and prevs[2] == 0, "second run sees the prior value 0")
end)

test("dispose · destroying a source prunes only that source from observers", function()
	const a = new(1)
	const b = new(2)
	const c = Interfacer.Computed(function()
		return (a() or 0) + b()
	end)
	local seen
	const e = Interfacer.Effect(function()
		seen = c()
	end)
	flush()
	expect(seen == 3, "reads both sources")
	a:Destroy()
	b(5)
	flush()
	expect(seen == 5, `b still drives it, saw {seen}`)
	e:Destroy()
end)

test("value · node(nil) is a read; force or :set writes nil", function()
	const s = new(42)
	expect(s() == 42, "node() reads the value")
	expect(s(nil) == 42, "node(nil) is a read, not a write")
	expect(s() == 42, "node(nil) left the value unchanged")
	s(nil, true)
	expect(s() == nil, "node(nil, true) force-writes nil")
	s:Set(99)
	s:Set(nil)
	expect(s() == nil, "node:set(nil) writes nil without force")
end)

test("cleanup · takes what Interfacer.Dispose takes, arrays included", function()
	local ran = 0
	local disposed = false
	const s = Interfacer.Scope(function()
		Interfacer.Cleanup({
			function()
				ran += 1
			end,
			{
				function()
					ran += 1
				end,
			},
		})
		Interfacer.Cleanup({
			Destroy = function()
				disposed = true
			end,
		})
		const later = {}
		Interfacer.Cleanup(later)
		table.insert(later, function()
			ran += 1
		end)
	end)
	expect(ran == 0 and not disposed, "nothing runs before the scope is destroyed")
	s:Destroy()
	expect(ran == 3, "every function in the nested arrays ran, one added after cleanup took its array")
	expect(disposed, "a table with Destroy was destroyed")
end)

test("effect · a write that invalidates a computed it just read re-runs it in the same flush", function()
	const source = Interfacer(1)
	const doubled = Interfacer(function()
		return source() * 2
	end)
	const seen = {}
	const e = Interfacer.Effect(function()
		table.insert(seen, doubled())
		if source:Peek() < 3 then
			source(source:Peek() + 1)
		end
	end)
	flush()
	expect(
		seen[1] == 2 and seen[2] == 4 and seen[3] == 6 and #seen == 3,
		"re-ran until its own writes settled: " .. table.concat(seen, ",")
	)
	source(10)
	flush()
	expect(seen[4] == 20 and #seen == 4, "stays reactive afterwards")
	e:Destroy()
end)

test("computed · a cache it fills while running is read on the run after", function()
	const cache = Interfacer({})
	const key = Interfacer("a")
	const label = Interfacer(function()
		const k = key()
		const hit = cache()[k]
		if hit then
			return hit
		end
		const current = cache:Peek()
		const filled = table.clone(current)
		filled[k] = string.upper(k)
		cache(filled)
		return "?"
	end)
	const seen = {}
	const scope = Interfacer.Scope(function()
		Interfacer.Effect(function()
			table.insert(seen, label())
		end)
	end)
	flush()
	expect(seen[#seen] == "A" and label:Peek() == "A", `the first key: {table.concat(seen, ",")}`)
	key("b")
	flush()
	expect(seen[#seen] == "B", `the next key: {table.concat(seen, ",")}`)
	cache({ b = "Bee" })
	flush()
	expect(seen[#seen] == "Bee", `stays reactive to the cache: {table.concat(seen, ",")}`)
	scope:Destroy()
end)

test("computed · an observer doesn't keep an answer its source wrote past, even an unchanged one", function()
	const names = Interfacer({})
	const row = Interfacer(0)
	const place = Interfacer(function()
		const id = row()
		const known = names()[id]
		if known then
			return known
		elseif id > 0 then
			names({ [id] = "Arena" })
		end
		return "Loading"
	end)
	const seen = {}
	const scope = Interfacer.Scope(function()
		Interfacer.Effect(function()
			table.insert(seen, place())
		end)
	end)
	flush()
	row(1)
	flush()
	expect(seen[#seen] == "Arena", `{table.concat(seen, ",")}`)
	scope:Destroy()
end)

test("effect · after writing what it read, tracked or not, it runs again behind the effects the write woke", function()
	for _, untracked in { false, true } do
		const loaded = Interfacer(0)
		const shown = Interfacer(0)
		const busy = Interfacer(false)
		local fetches = 0
		const function fetch()
			fetches += 1
			busy(true)
			loaded(loaded:Peek() + 1)
			busy(false)
		end
		const scope = Interfacer.Scope(function()
			Interfacer.Effect(function()
				shown(loaded())
			end)
			Interfacer.Effect(function()
				if not busy() and shown() < 3 then
					if untracked then
						Interfacer.Untrack(fetch)
					else
						fetch()
					end
				end
			end)
		end)
		flush()
		const label = `untracked {untracked}`
		expect(shown:Peek() == loaded:Peek(), `{label}: loaded {loaded:Peek()}, shown {shown:Peek()}`)
		expect(fetches == 3, `{label}: it waited for the view before asking again: {fetches} fetches`)
		scope:Destroy()
	end
end)

test("effect · a write from its own cleanup doesn't queue it twice", function()
	const a = Interfacer(0)
	local runs = 0
	const scope = Interfacer.Scope(function()
		Interfacer.Effect(function()
			runs += 1
			const v = a()
			Interfacer.Cleanup(function()
				if v == 1 then
					a(2)
				end
			end)
		end)
	end)
	flush()
	a(1)
	flush()
	a(3)
	flush()
	expect(runs == 3 and a:Peek() == 2, `the run after the cleanup reads its write: {runs} runs, a = {a:Peek()}`)
	scope:Destroy()
end)

test("computed · going live after an unrelated write doesn't run it again", function()
	const a = Interfacer(1)
	const other = Interfacer(0)
	local runs, built = 0, 0
	const c = Interfacer.Computed(function()
		runs += 1
		Interfacer.Computed(function()
			built += 1
			return 0
		end)
		return a()
	end)
	const scope = Interfacer.Scope(function()
		Interfacer.Effect(function()
			c()
			other(other:Peek() + 1)
		end)
	end)
	flush()
	expect(runs == 1, `pulled once, then subscribed without a re-run: {runs} runs`)
	a(2)
	flush()
	expect(runs == 2 and c() == 2, "a source change still re-runs it")
	scope:Destroy()
end)

test("effect · a signal it writes before reading it doesn't run it again", function()
	const total = Interfacer(0)
	local runs = 0
	const scope = Interfacer.Scope(function()
		Interfacer.Effect(function()
			runs += 1
			total(total:Peek() + 1)
			total()
		end)
	end)
	flush()
	expect(runs == 1 and total:Peek() == 1, `ran {runs} times, total {total:Peek()}`)
	scope:Destroy()
end)

test("node · a throwing onDestroy is reported and teardown continues", function()
	const source = Interfacer(1)
	local runsB, laterRan = 0, false
	const scope = Interfacer.Scope(function()
		const a = Interfacer.Effect(function() end)
		a:OnDestroy(function()
			error("onDestroy failure")
		end)
		a:OnDestroy(function()
			laterRan = true
		end)
		Interfacer.Effect(function()
			source()
			runsB += 1
		end)
		flush()
	end)
	sert.defer(function()
		scope:Destroy()
	end)
	const warnings = env.warnings(function()
		scope:Destroy()
	end)
	expect(#warnings == 1, `the throwing onDestroy was reported, got {#warnings} warnings`)
	expect(laterRan, "the callbacks after the throwing one still ran")
	source(2)
	flush()
	expect(runsB == 1, "the sibling effect was torn down with the scope")
end)

test("node · onDestroy callbacks run untracked", function()
	const probe, rerun = Interfacer(1), Interfacer(1)
	local runs, child = 0, nil
	const scope = Interfacer.Scope(function()
		Interfacer.Effect(function()
			runs += 1
			rerun()
			if child then
				child:Destroy()
				child = nil
			else
				child = Interfacer.Signal(0)
				child:OnDestroy(function()
					probe()
				end)
			end
		end)
		flush()
	end)
	sert.defer(function()
		scope:Destroy()
	end)
	rerun(2)
	flush()
	expect(runs == 2, "the second run destroyed the child and ran its onDestroy")
	probe(2)
	flush()
	expect(runs == 2, "the onDestroy read did not become a dependency of the effect")
	scope:Destroy()
end)

test("flush · a suppressed error inside a scope body keeps the scope as owner", function()
	const source = Interfacer(1)
	local lateRuns = 0
	local ownerAfter, warnings
	const scope = Interfacer.Scope(function()
		Interfacer.Effect(function()
			error("effect failure")
		end)
		warnings = env.warnings(flush)
		ownerAfter = Interfacer.GetOwner()
		Interfacer.Effect(function()
			source()
			lateRuns += 1
		end)
		flush()
	end)
	expect(#warnings == 1, `the effect's error was warned, got {#warnings} warnings`)
	expect(ownerAfter ~= nil, "owner survives the suppressed error")
	scope:Destroy()
	source(2)
	flush()
	expect(lateRuns == 1, "an effect created after the error is torn down with its scope")
end)

test("effect · destroying itself mid-run leaves no trace on its sources", function()
	const source = Interfacer(1)
	local e
	const scope = Interfacer.Scope(function()
		e = Interfacer.Effect(function()
			source()
			e:Destroy()
			return 5
		end)
		flush()
	end)
	expect(e:Peek() == nil, "the disposed effect reads nil")
	source(2)
	flush()
	scope:Destroy()
end)

test("computed · a throwing equals commits nothing and its observers recover", function()
	const source = Interfacer(1)
	local calls = 0
	const c = Interfacer.Computed(function()
		return source()
	end, function(a, b)
		calls += 1
		if calls == 1 then
			error("equals failure")
		end
		return a == b
	end)
	const seen = {}
	const scope = Interfacer.Scope(function()
		Interfacer.Effect(function()
			table.insert(seen, c())
		end)
		flush()
	end)
	source(2)
	const warnings = env.warnings(flush)
	expect(#warnings == 1, `the equals error was warned, got {#warnings} warnings`)
	expect(#seen == 1, "the effect did not observe a value it was never notified of")
	expect(c:Peek() == 2, "a later read re-runs the uncommitted computed")
	flush()
	expect(seen[2] == 2, "the read queued the settled effect, which then saw the value: " .. table.concat(seen, ","))
	source(3)
	flush()
	expect(seen[3] == 3, "and stays reactive afterwards")
	scope:Destroy()
end)

test("effect · settled by a source's error, it re-runs once the source recovers through a top-level read", function()
	const source = Interfacer(1)
	local broken = true
	const c = Interfacer.Computed(function()
		if broken then
			error("computed failure")
		end
		return source() * 10
	end)
	local seen, warnings = {}, nil
	const scope = Interfacer.Scope(function()
		Interfacer.Effect(function()
			table.insert(seen, c())
		end)
		warnings = env.warnings(flush)
	end)
	expect(#warnings == 1, `the effect's error was warned, got {#warnings} warnings`)
	expect(#seen == 0, "nothing observed while the source is broken")
	broken = false
	expect(c:Peek() == 10, "a top-level read recovers the computed")
	flush()
	expect(seen[1] == 10, "the settled effect was queued by the recovery and ran: " .. table.concat(seen, ","))
	source(2)
	flush()
	expect(seen[2] == 20, "and stays reactive afterwards")
	scope:Destroy()
end)

-- Model-based properties ------------------------------------------------------------------------------------------

const function model(options)
	return function(g)
		env.warnings(function()
			GraphModel.Run(Interfacer, GraphModel.generate(g, options), options)
		end)
	end
end

sert.prop("graph · random programs agree with the reference", model({}), { runs = 200, exhaustive = { size = 3 } })

sert.prop(
	"graph · createSignal, createMemo, createEffect, getter and setter agree with the reference",
	model({ solid = true }),
	{ runs = 150, exhaustive = { size = 3 } }
)

sert.prop(
	"graph · fault injection recovers and restores global state (expected warn)",
	model({ faults = true }),
	{ runs = 100, exhaustive = { size = 3 }, regressions = { 1406592155, 3668587576 } }
)

sert.prop("graph · teardown runs exactly once", model({ teardown = true }), { runs = 150, exhaustive = { size = 3 } })

test("regression · a dead reader of a destroyed signal can go live", function()
	const s1 = Interfacer.Signal(0)
	const c3 = Interfacer.Computed(function()
		return s1()
	end)
	const c5 = Interfacer.Computed(function()
		return s1()
	end)
	const c6 = Interfacer.Computed(function()
		return c5()
	end)
	expect(c6() == 0 and c3() == 0, "read while alive")
	s1:Destroy()
	local seen
	const scope = Interfacer.Scope(function()
		Interfacer.Effect(function()
			seen = { c6(), c3() }
		end)
	end)
	flush()
	expect(seen ~= nil, "subscribing through it doesn't crash")
	expect(Interfacer.GetOwner() == nil, "no owner leaks")
	scope:Destroy()
end)

test("regression · a computed destroyed by a later read in the same run isn't revived", function()
	const s1 = Interfacer.Signal(0)
	const c2 = Interfacer.Computed(function()
		return s1() + 1
	end)
	local o4
	Interfacer.WithOwner(c2, function()
		o4 = Interfacer.Computed(function()
			return s1()
		end)
	end)
	const scope = Interfacer.Scope(function()
		Interfacer.Effect(function()
			o4()
			c2()
		end)
	end)
	flush()
	s1(2)
	flush()
	expect(o4() == nil, "a destroyed computed reads nil")
	expect(not Graph._internal.IsObserved(o4), "and nothing observes it")
	scope:Destroy()
end)

test("regression · nested untrack(fn) preserves outer tracking", function()
	const a = Interfacer(0)
	const b = Interfacer(10)
	local runs = 0
	const outer = Interfacer.Computed(function()
		runs += 1
		const bv = Interfacer.Untrack(function()
			return b()
		end)
		return a() + bv
	end)
	expect(outer() == 10, "reads")
	b(20)
	expect(outer() == 10 and runs == 1, "untracked read did not subscribe")
	a(1)
	expect(outer() == 21 and runs == 2, "outer read remained tracked")
end)

test("regression · an effect isn't re-run for a computed it pulled current itself", function()
	const s = Interfacer(0)
	const c = Interfacer.Computed(function()
		return s()
	end)
	const seen = {}
	const scope = Interfacer.Scope(function()
		Interfacer.Effect(function()
			const v = s()
			if v < 3 then
				s(v + 1)
			end
		end)
		Interfacer.Effect(function()
			table.insert(seen, c())
		end)
	end)
	flush()
	for i = 2, #seen do
		expect(seen[i] ~= seen[i - 1], `ran again with an unchanged value: {table.concat(seen, ",")}`)
	end
	expect(seen[#seen] == 3, "ends current")
	scope:Destroy()
end)

test("regression · a computed an error left keeps its error once its last reader goes", function()
	const fail = Interfacer(false)
	const c = Interfacer.Computed(function()
		if fail() then
			error("broken", 0)
		end
		return 1
	end)
	const scope = Interfacer.Scope(function()
		Interfacer.Effect(function()
			Interfacer.Untrack(function()
				return Interfacer.Raw(c)
			end)
			c()
		end)
	end)
	flush()
	fail(true)
	const warnings = env.warnings(flush)
	expect(#warnings == 1, `the effect's error was warned, got {#warnings} warnings`)
	expect(not pcall(function()
		return c:Peek()
	end), "still raises, not the last good value")
	scope:Destroy()
	fail(false)
	expect(c() == 1, "recovers")
end)

test(
	"regression · the loop guard disposes an effect that keeps waking itself, warns once and ends the flush",
	function()
		const s = Interfacer.Signal(0)
		local runs, cleanups, destroyed = 0, 0, 0
		const e = Interfacer.Effect(function()
			runs += 1
			Interfacer.Cleanup(function()
				cleanups += 1
			end)
			s:Set(s:Get() + 1)
		end)
		e:OnDestroy(function()
			destroyed += 1
		end)
		sert.defer(function()
			e:Destroy()
		end)
		const warnings = env.warnings(flush)
		expect(runs == 100, `it ran 100 times, then was disposed (ran {runs})`)
		expect(cleanups == 100 and destroyed == 1, "its cleanups and onDestroy ran")
		expect(#warnings == 1, `warned once, got {#warnings}`)
		expect(string.find(warnings[1], "Graph.spec", 1, true) ~= nil, `the warning names its source: {warnings[1]}`)
		s:Set(0)
		flush()
		expect(runs == 100, "disposed: a write doesn't run it again")
	end
)

test("regression · the loop guard also stops effects that keep waking each other", function()
	const x, y, s = Interfacer.Signal(0), Interfacer.Signal(0), Interfacer.Signal(0)
	const c = Interfacer.Computed(function()
		return s:Get()
	end)
	const a = Interfacer.Effect(function()
		y:Set(x:Get() + 1)
	end)
	const b = Interfacer.Effect(function()
		x:Set(y:Get() + 1)
	end)
	const e = Interfacer.Effect(function()
		s:Set(c:Get() + 1)
	end)
	const warnings = env.warnings(flush)
	expect(#warnings == 2, `one effect of the pair and the self-waking one were disposed, got {#warnings} warnings`)
	a:Destroy()
	b:Destroy()
	e:Destroy()
end)

test("regression · withOwner on a destroyed owner disposes what fn registered when it returns or throws", function()
	const scope = Interfacer.Scope(function() end)
	scope:Destroy()
	const s = Interfacer.Signal(0)
	local runs, cleanups = 0, 0
	Interfacer.WithOwner(scope, function()
		Interfacer.Effect(function()
			runs += s:Get()
		end)
		Interfacer.Cleanup(function()
			cleanups += 1
		end)
	end)
	expect(cleanups == 1, "the cleanup ran when withOwner returned")
	expect(not pcall(Interfacer.WithOwner, scope, function()
		Interfacer.Cleanup(function()
			cleanups += 1
		end)
		error("late callback failed", 0)
	end), "the error passes through")
	expect(cleanups == 2, "and on an error too")
	s:Set(1)
	flush()
	expect(runs == 0, "the effect was disposed before it ran")
end)

test("regression · a reader catching raw(throwing getter) keeps tracking and gets the original error", function()
	const s = Interfacer.Signal(1)
	const errObj = { code = 1 }
	local caught
	const c = Interfacer.Computed(function()
		const _, err = pcall(Interfacer.Raw, function()
			error(errObj)
		end)
		caught = err
		return s:Get()
	end)
	expect(c:Get() == 1 and caught == errObj, "the error value passes through unchanged")
	s:Set(2)
	expect(c:Get() == 2, "the read after the caught error is tracked")
end)

test("regression · a source destroyed by a read later in the same run leaves the reader intact", function()
	const s = Interfacer.Signal(0)
	const scope, c = Interfacer.Scope(function()
		return Interfacer.Computed(function()
			return s:Get()
		end)
	end)
	const x = Interfacer.Computed(function()
		if s:Get() == 1 then
			scope:Destroy()
		end
		return s:Get()
	end)
	local runs = 0
	const e = Interfacer.Effect(function()
		runs += 1
		c:Get()
		Interfacer.Untrack(function()
			return x:Get()
		end)
	end)
	flush()
	s:Set(1)
	const ok, err = pcall(flush)
	expect(ok, `the flush completes: {err}`)
	expect(runs == 2, `ran {runs} times`)
	e:Destroy()
end)

-- on -----------------------------------------------------------------------------------------------------------

test("on · each dependency shape: what fn receives, when it re-runs, and its own reads untracked", function()
	const a, b, other = new(1), new(2), new(0)
	const shapes = {
		{ a, 1, 3 },
		{
			function()
				return a:Get() * 2
			end,
			2,
			6,
		},
		{ { a, b }, { 1, 2 }, { 3, 2 } },
		{ { 1, 2, 3 }, { 1, 2, 3 }, nil },
	}
	for index, shape in shapes do
		a:Set(1)
		const inputs, prevs = {}, {}
		const c = new(Interfacer.On(shape[1], function(input, prevInput)
			other:Get()
			table.insert(inputs, input)
			table.insert(prevs, prevInput or false)
			return input
		end))
		c:Get()
		sert.eq(inputs[1], shape[2], `shape {index}: the first input`)
		expect(prevs[1] == false, `shape {index}: the first prevInput is nil`)
		other:Set(other:Peek() + 1)
		c:Get()
		expect(#inputs == 1, `shape {index}: a read inside fn doesn't re-run it`)
		a:Set(3)
		c:Get()
		if shape[3] == nil then
			expect(#inputs == 1, `shape {index}: static deps never re-run it`)
		else
			sert.eq(inputs[2], shape[3], `shape {index}: re-runs on a listed dep's change`)
			sert.eq(prevs[2], shape[2], `shape {index}: prevInput is the input before`)
		end
		c:Destroy()
	end

	local runs = 0
	const deferred = new(Interfacer.On(a, function(v)
		runs += 1
		return v * 100
	end, true))
	expect(deferred:Get() == nil and runs == 0, "defer: the first evaluation doesn't call fn")
	a:Set(4)
	expect(deferred:Get() == 400 and runs == 1, "defer: fires on the first change")
end)

-- onObserved / onUnobserved ------------------------------------------------------------------------------------

test("onObserved · fires on the first observer and the last one leaving, through computeds", function()
	const log = {}
	const s = Interfacer.Signal(0)
	sert.defer(function()
		s:Destroy()
	end)
	s:OnObserved(function()
		table.insert(log, "on")
	end)
	s:OnUnobserved(function()
		table.insert(log, "off")
	end)
	const c = Interfacer.Computed(function()
		return s() + 1
	end)
	sert.defer(function()
		c:Destroy()
	end)
	expect(c() == 1 and #log == 0, "a read outside any effect doesn't observe it")
	const scope = Interfacer.Scope(function()
		Interfacer.Effect(function()
			c()
		end)
		Interfacer.Effect(function()
			s()
		end)
	end)
	sert.defer(function()
		scope:Destroy()
	end)
	flush()
	expect(table.concat(log, ",") == "on", "observed once, though two effects depend on it")
	scope:Destroy()
	expect(table.concat(log, ",") == "on,off", "unobserved once")
	s(1)
	expect(c() == 2, "still readable")
	c:Destroy()
	s:Destroy()
end)

test("onObserved · a computed's hooks follow the effects that read it", function()
	const log = {}
	const s = Interfacer.Signal(0)
	const gate = Interfacer.Signal(true)
	const c = Interfacer.Computed(function()
		return s() * 2
	end)
	sert.defer(function()
		c:Destroy()
		s:Destroy()
		gate:Destroy()
	end)
	c:OnObserved(function()
		table.insert(log, "on")
	end)
	c:OnUnobserved(function()
		table.insert(log, "off")
	end)
	const scope = Interfacer.Scope(function()
		Interfacer.Effect(function()
			if gate() then
				c()
			end
		end)
	end)
	sert.defer(function()
		scope:Destroy()
	end)
	flush()
	gate(false)
	flush()
	gate(true)
	flush()
	expect(table.concat(log, ",") == "on,off,on", "follows the branch: " .. table.concat(log, ","))
	scope:Destroy()
	c:Destroy()
	s:Destroy()
	gate:Destroy()
end)

test("computed · an equal result is stored but doesn't notify observers", function()
	const source = Interfacer({ Id = 1, Name = "a" })
	const c = Interfacer.Computed(function()
		const v = source()
		return { Id = v.Id, Name = v.Name }
	end, function(a, b)
		return a.Id == b.Id
	end)
	local runs, seen = 0, nil
	const scope = Interfacer.Scope(function()
		Interfacer.Effect(function()
			runs += 1
			seen = c()
		end)
	end)
	flush()
	const before = runs
	source({ Id = 1, Name = "b" })
	flush()
	expect(runs == before, "equal by id, so the effect wasn't told")
	expect(seen.Name == "a", "the effect kept what it saw")
	expect(c().Name == "a", "a reader pulling keeps the old equal object")
	source({ Id = 2, Name = "c" })
	flush()
	expect(runs == before + 1 and seen.Name == "c", "an unequal one notifies")
	scope:Destroy()
end)

-- cleanup / dispose ---------------------------------------------------------------------------------------------------

test("dispose · one failing cleanup is warned and doesn't abort the rest, nested arrays included", function()
	local ran, nested = false, false
	const warnings = env.warnings(function()
		Interfacer.Dispose({
			function()
				error("cleanup failure")
			end,
			{
				function()
					nested = true
				end,
			},
			function()
				ran = true
			end,
		})
	end)
	expect(#warnings == 1, `the failure was warned once, got {#warnings} warnings`)
	expect(ran and nested, "every other function ran, the nested one too")
end)

test("dispose · a table is torn down by its first method of Destroy, destroy, Disconnect, disconnect", function()
	const order = { "Destroy", "destroy", "Disconnect", "disconnect" }
	for i, method in order do
		const called = {}
		const obj = {}
		for j = i, #order do
			obj[order[j]] = function(self)
				expect(self == obj, `{order[j]} is called as a method`)
				table.insert(called, order[j])
			end
		end
		Interfacer.Dispose(obj)
		expect(#called == 1 and called[1] == method, `{method} wins: called {table.concat(called, ",")}`)
	end
end)

test("dispose · a Interfacer node is destroyed, once", function()
	const node = new(7)
	sert.defer(function()
		node:Destroy()
	end)
	local destroyed = 0
	node:OnDestroy(function()
		destroyed += 1
	end)
	Interfacer.Dispose(node)
	expect(destroyed == 1 and node() == nil, "dispose(node) destroys it through Node.Destroy")
	expect(Interfacer.IsNode(node), "a destroyed node keeps its metatable (isNode stays true)")
	Interfacer.Dispose(node)
	expect(destroyed == 1, "a second dispose does not re-destroy")
end)

test("dispose · nil and primitives are silent no-ops", function()
	Interfacer.Dispose(nil)
	for _, value in { 42, "hello", true } :: { any } do
		Interfacer.Dispose(value)
	end
end, { smoke = true })

test("dispose · cancels a suspended thread, and tolerates a dead one", function()
	local resumed = false
	const co = coroutine.create(function()
		coroutine.yield()
		resumed = true
	end)
	coroutine.resume(co)
	Interfacer.Dispose(co)
	expect(coroutine.status(co) == "dead" and not resumed, "the suspended thread was cancelled")
	Interfacer.Dispose(co)
end)

test("dispose · destroys an Instance once, and an Instance is cleanable", function()
	const folder = env.Instance.new("Folder")
	expect(Graph._internal.IsCleanable(folder), "an Instance is cleanable")
	Interfacer.Dispose(folder)
	expect(not pcall(function()
		folder.Parent = env.Instance.new("Folder")
	end), "destroyed: its Parent is locked")
	Interfacer.Dispose(folder)
end)

rtest("dispose · disconnects a live RBXScriptConnection and tolerates double clean", function()
	const bindable = Instance.new("BindableEvent")
	const conn = bindable.Event:Connect(function() end)
	Interfacer.Dispose(conn)
	expect(conn.Connected == false, "Clean disconnects the connection")
	Interfacer.Dispose(conn)
	bindable:Destroy()
end)

test("register · dispose runs the registered teardown before any Destroy lookup", function()
	local seen
	local reads = 0
	const proxy = setmetatable({}, {
		__index = function(_, key)
			reads += 1
			return function() end
		end,
	})
	Graph._internal.Register(proxy, function(obj)
		seen = obj
	end)
	expect(Graph._internal.IsCleanable(proxy), "a registered table is cleanable")
	Interfacer.Dispose(proxy)
	expect(seen == proxy, "the teardown receives the table")
	expect(reads == 0, "the proxy's __index was never read")
end)

test("register · a teardown error is warned, not raised", function()
	const obj = {}
	Graph._internal.Register(obj, function()
		error("teardown failure")
	end)
	const warnings = env.warnings(function()
		Interfacer.Dispose(obj)
	end)
	expect(#warnings == 1, `warned once, got {#warnings} warnings`)
end)

test("register · nil unregisters", function()
	local ran = false
	const obj = { 1 }
	Graph._internal.Register(obj, function()
		ran = true
	end)
	Graph._internal.Register(obj, nil)
	Interfacer.Dispose(obj)
	expect(not ran, "the teardown is gone")
	expect(not Graph._internal.IsCleanable({ x = 1 }), "an unregistered keyed table is still not cleanable")
end)

-- Safe ----------------------------------------------------------------------------------------------------------------

test("safe · nil fallback is valid", function()
	const s = Interfacer.Safe(function(): number?
		error("always")
	end, nil)
	sert.defer(function()
		s:Destroy()
	end)
	expect(s:Get() == nil, "nil fallback")
end)

test("safe · a recovery fn that throws re-raises its own error unchanged", function()
	const s1 = Interfacer.Safe(function(): string
		error("inner")
	end, function(): string
		error("handler boom", 0)
	end)
	sert.defer(function()
		s1:Destroy()
	end)
	const ok, caught = pcall(s1.Get, s1)
	expect(not ok and caught == "handler boom", `the handler's message, not a wrapped copy (got {caught})`)

	const errObj = { code = 500 }
	const s2 = Interfacer.Safe(function(): string
		error("inner")
	end, function(): string
		error(errObj)
	end)
	sert.defer(function()
		s2:Destroy()
	end)
	const okTable, caughtTable = pcall(s2.Get, s2)
	expect(not okTable and caughtTable == errObj, "a thrown table re-raises as the same table")
end)

test("safe · regression: a reader catching a failing source under pcall re-runs", function()
	const x = Interfacer.Signal(0)
	const failing = Interfacer.Computed(function()
		if x:Get() == 1 then
			error("boom", 0)
		end
		return x:Get()
	end)
	const reader = Interfacer.Computed(function()
		return (pcall(failing.Get, failing))
	end)
	expect(reader:Get() == true, "baseline")
	x:Set(1)
	const ok, caught = pcall(reader.Get, reader)
	expect(ok and caught == false, `the reader's pcall catches the error (escaped: {caught})`)
	reader:Destroy()
	failing:Destroy()
end)

test("safe · regression: a reader that saw an error re-runs when its source heals", function()
	const x = Interfacer.Signal(1)
	const failing = Interfacer.Computed(function()
		if x:Get() == 0 then
			error("boom", 0)
		end
		return x:Get()
	end)
	const reader = Interfacer.Computed(function()
		return (pcall(failing.Get, failing))
	end)
	expect(failing:Get() == 1, "a good value first")
	x:Set(0)
	expect(reader:Get() == false, "the reader sees the error")
	x:Set(1)
	expect(reader:Get() == true, "healing back to the same value re-runs the reader")
	reader:Destroy()
	failing:Destroy()
end)

sert.prop("safe · value is f(input) or the fallback's, heals on change, recovery untracked", function(g)
	Model.isolated(function(owners)
		const faults, handlerThrows = {}, {}
		const recovery = g:pick({ "static", "fn", "fn that may throw" })
		const thrownTable = g:bool()
		for v = 0, 2 do
			faults[v] = g:bool()
			handlerThrows[v] = recovery == "fn that may throw" and g:bool()
		end
		const x, other, a = Interfacer.Signal(g:int(0, 2)), Interfacer.Signal(0), Interfacer.Signal(0)
		g:note(
			"%s recovery, faults %s%s%s, thrown %s",
			recovery,
			tostring(faults[0]),
			tostring(faults[1]),
			tostring(faults[2]),
			if thrownTable then "table" else "string"
		)

		local runs, cleanups, destroyed, seenErr = 0, 0, false, nil
		const function fallback(err)
			seenErr = err
			const bonus = other:Get()
			const v = x:Peek()
			if handlerThrows[v] then
				error(`handler {v}`, 0)
			end
			return 100 + bonus
		end
		local s
		const owner = Interfacer.Scope(function()
			s = Interfacer.Safe(function(): number
				runs += 1
				Interfacer.Cleanup(function()
					cleanups += 1
				end)
				const v = x:Get()
				if faults[v] then
					error(if thrownTable then { code = v } else `fault {v}`, 0)
				end
				return v * 10
			end, if recovery == "static" then -1 else fallback)
			s:OnDestroy(function()
				destroyed = true
			end)
		end)
		table.insert(owners, owner)
		const outer = Interfacer.Computed(function()
			const ok, value = pcall(s.Get, s)
			return { ok = ok, Value = value, a = a:Get() }
		end)
		table.insert(owners, outer)

		local evaluated, changed, raised = false, false, false
		const function expected(): (boolean, any)
			const v = x:Peek()
			if not faults[v] then
				return true, v * 10
			elseif recovery == "static" then
				return true, -1
			elseif handlerThrows[v] then
				return false, `handler {v}`
			end
			return true, 100 + other:Peek()
		end
		local cached: { any } = {}
		const function afterRead(before: number, via: string)
			const due = not evaluated or changed or raised
			const reran = runs - before
			if via == "direct" or not raised or changed or not evaluated then
				sert.eq(
					reran,
					if due then 1 else 0,
					`{via} read: runs only when the input changed or the last run raised`
				)
			end
			sert(reran <= 1, "at most one run per read")
			if reran == 1 then
				evaluated, changed = true, false
				const ok, value = expected()
				raised = not ok
				cached = { ok, value }
				const v = x:Peek()
				if faults[v] and recovery ~= "static" then
					if thrownTable then
						sert(type(seenErr) == "table" and seenErr.code == v, "the recovery fn gets the thrown table")
					else
						sert(
							string.find(tostring(seenErr), `fault {v}`, 1, true) ~= nil,
							"the recovery fn gets the error"
						)
					end
				end
			end
			const lastFaulted = faults[x:Peek()]
			sert.eq(
				cleanups,
				if lastFaulted then runs else runs - 1,
				"earlier runs (and any faulted tryFn run) ran cleanup before returning"
			)
		end
		const function matches(ok: boolean, value: any, where: string)
			sert.eq(ok, cached[1], `{where}: raises only when the recovery fn throws`)
			if ok then
				sert.eq(if type(value) == "table" then value[1] else value, cached[2], `{where}: value`)
			else
				sert(string.find(tostring(value), cached[2], 1, true) ~= nil, `{where}: the recovery fn's own error`)
			end
		end

		for _, op in
			g:list(function(g)
				return g:weighted({ { 3, "x" }, { 2, "other" }, { 1, "a" }, { 2, "read" }, { 2, "outer" } })
			end)
		do
			if op == "x" or op == "other" or op == "a" then
				const signal = if op == "x" then x elseif op == "other" then other else a
				const value = g:int(0, 2)
				g:note("%s = %d", op, value)
				if op == "x" and value ~= x:Peek() then
					changed = true
				end
				signal:Set(value)
			elseif op == "read" then
				g:note("read")
				const before = runs
				const ok, value = pcall(s.Get, s)
				afterRead(before, "direct")
				matches(ok, value, "direct read")
			else
				g:note("outer read")
				const before = runs
				const outerOk, result = pcall(outer.Get, outer)
				afterRead(before, "outer")
				sert(outerOk, `the reader re-runs and catches the error itself: {result}`)
				matches(result.ok, result.Value, "read under pcall")
				sert.eq(result.a, a:Peek(), "the reader still tracks what it reads after a failed read")
			end
		end

		owner:Destroy()
		sert(destroyed, "destroying its scope destroys the safe node")
		sert.eq(cleanups, runs, "and runs the last run's cleanup")
	end)
end, {
	runs = 200,
	size = 16,
	exhaustive = { size = 2 },
})

-- Context -------------------------------------------------------------------------------------------------------------

test("context · provide validates callback; bindContext validates fn and passes varargs", function()
	const ctx = Interfacer.Context("default")
	expectError(function()
		ctx:Provide("x", "not a function" :: any)
	end, "expects a function")
	expectError(function()
		Interfacer.BindContext(123 :: any)
	end, "expects a function")

	const rootBound = Interfacer.BindContext(function()
		return ctx:Get()
	end)
	expect(rootBound() == "default", "root-bound fn sees default outside provide")
	expect(ctx:Provide("later", rootBound) == "default", "root-bound fn preserves root defaults inside caller provide")

	local bound
	ctx:Provide("scoped", function()
		bound = Interfacer.BindContext(function(a: number, b: number)
			return ctx:Get(), a + b, a * b
		end)
	end)
	const tag, sum, prod = bound(3, 4)
	expect(tag == "scoped" and sum == 7 and prod == 12, "bound fn forwards args and multiple returns")
end)

const BOOM = "context model boom"
const VALUES: { any } = { "x", "y", false, nil }
const DEFAULTS = { "d1", "d2" }

type Frame = { Parent: Frame?, Context: number, Value: any }

const function lookup(chain: Frame?, context: number): any
	local frame = chain
	while frame do
		if frame.Context == context then
			return frame.Value
		end
		frame = frame.Parent
	end
	return DEFAULTS[context]
end

const function chainText(chain: Frame?): string
	const parts = {}
	local frame = chain
	while frame do
		table.insert(parts, 1, `{frame.Context}={frame.Value}`)
		frame = frame.Parent
	end
	return "[" .. table.concat(parts, " ") .. "]"
end

const function genCtxBody(g, depth: number, reaction: boolean, bound: boolean, length: number?): { any }
	return g:list(function(g)
		const nested = depth > 0
		const kind = g:weighted({
			{ 3, "probe" },
			{ 2, "read" },
			{ if bound then 0 else 2, "call" },
			{ if reaction then 0 else 2, "flush" },
			{ if nested then 3 else 0, "provide" },
			{ if nested then 2 else 0, "effect" },
			{ 2, "computed" },
			{ if nested and not reaction then 2 else 0, "scope" },
			{ if nested then 2 else 0, "withOwner" },
			{ if nested then 2 else 0, "bind" },
		})
		const st: any = { Kind = kind }
		if kind == "provide" then
			st.Context, st.Value, st.throws = g:int(1, 2), VALUES[g:int(1, 4)], g:bool(0.25)
			st.body = genCtxBody(g, depth - 1, reaction, bound)
		elseif kind == "effect" then
			st.body = genCtxBody(g, depth - 1, true, bound)
		elseif kind == "scope" then
			st.body = genCtxBody(g, depth - 1, reaction, bound)
		elseif kind == "withOwner" then
			st.Index, st.throws = g:int(1, 3), g:bool(0.25)
			st.body = genCtxBody(g, depth - 1, reaction, bound)
		elseif kind == "bind" then
			st.body = genCtxBody(g, depth - 1, true, true)
		elseif kind == "read" or kind == "call" then
			st.Index = g:int(1, 3)
			st.throws = kind == "call" and g:bool(0.25)
		end
		return st
	end, 0, length or math.min(3, g.size))
end

const function nth(list: { any }, index: number): any
	return if #list > 0 then list[(index - 1) % #list + 1] else nil
end

const function call(what: string, throws: boolean, fn: (...any) -> any, ...: any)
	if throws then
		const ok, err = pcall(fn, ...)
		sert(not ok and string.find(tostring(err), BOOM, 1, true) ~= nil, `{what} re-raises the body's error`)
	else
		sert.eq(fn(...), "returned", `{what} returns fn's result`)
	end
end

sert.prop("context · nested provide, reactions, scopes, withOwner and bindContext match the lexical chain", function(g)
	Model.isolated(function(owners)
		const program = genCtxBody(g, math.min(3, g.size + 1), false, false, g.size)
		const contexts = { Interfacer.Context("d1"), Interfacer.Context("d2") }
		const effects, computeds, scopes, bound = {}, {}, {}, {}
		local flushChain: Frame? = nil

		const function probe(chain: Frame?, where: string)
			for index, context in contexts do
				sert.eq(context:Get(), lookup(chain, index), `{where}: context {index} under {chainText(chain)}`)
			end
		end
		const function flushCtx(chain: Frame?, where: string)
			const previous = flushChain
			flushChain = chain
			Interfacer.Flush()
			flushChain = previous
			for index, record in effects do
				sert(record.ran, `effect {index} ran by the {where} flush`)
			end
			probe(chain, `after the {where} flush`)
		end

		local exec
		const function block(body: { any }, chain: Frame?, reaction: boolean, throws: boolean): string
			exec(body, chain, reaction)
			if throws then
				error(BOOM, 0)
			end
			return "returned"
		end
		function exec(body: { any }, chain: Frame?, reaction: boolean)
			for _, st in body do
				const kind = st.Kind
				g:note(
					"%s%s under %s%s",
					kind,
					if kind == "provide" then ` {st.Context}={st.Value}` elseif st.Index then ` #{st.Index}` else "",
					chainText(chain),
					if st.throws then " (throws)" else ""
				)
				if kind == "probe" then
					probe(chain, "probe")
				elseif kind == "provide" then
					const context = contexts[st.Context]
					const inner = { Parent = chain, Context = st.Context, Value = st.Value }
					call("provide", st.throws, context.Provide, context, st.Value, function()
						return block(st.body, inner, reaction, st.throws)
					end)
					probe(chain, "after provide")
				elseif kind == "effect" then
					const record = { ran = false }
					table.insert(effects, record)
					const node = Interfacer.Effect(function()
						record.ran = true
						exec(st.body, chain, true)
					end)
					node:OnDestroy(function()
						record.ran = true
					end)
					table.insert(owners, node)
				elseif kind == "computed" then
					const dep = Interfacer.Signal(0)
					const node = Interfacer.Computed(function()
						dep:Get()
						return { contexts[1]:Get(), contexts[2]:Get() }
					end)
					table.insert(owners, node)
					const record = { Node = node, dep = dep, creation = chain, Dead = false }
					node:OnDestroy(function()
						record.Dead = true
					end)
					table.insert(computeds, record)
				elseif kind == "read" then
					const record = nth(computeds, st.Index)
					if record and not record.Dead then
						Interfacer.Untrack(function()
							record.dep:Set(record.dep:Peek() + 1)
							const seen = record.Node:Get()
							const expectedChain = record.creation
							for index = 1, 2 do
								const where = `computed run: context {index} under {chainText(expectedChain)}`
								sert.eq(seen[index], lookup(expectedChain, index), where)
							end
						end)
					end
				elseif kind == "flush" then
					flushCtx(chain, "next")
				elseif kind == "scope" then
					const owner = Interfacer.Scope(function()
						exec(st.body, chain, reaction)
					end)
					table.insert(owners, owner)
					table.insert(scopes, { Owner = owner, creation = chain })
				elseif kind == "withOwner" then
					const record = nth(scopes, st.Index)
					if record then
						call("withOwner", st.throws, Interfacer.WithOwner, record.Owner, function()
							return block(st.body, record.creation, reaction, st.throws)
						end)
						probe(chain, "after withOwner")
					end
				elseif kind == "bind" then
					table.insert(bound, { creation = chain, body = st.body, Fn = Interfacer.BindContext(block) })
				elseif kind == "call" then
					const record = nth(bound, st.Index)
					if record then
						const inner = record.creation
						call("a bound callback", st.throws, record.Fn, record.body, inner, reaction, st.throws)
						probe(chain, "after a bound call")
					end
				end
			end
		end

		exec(program, nil, false)
		flushCtx(nil, "last")
	end)
end, { runs = 100, exhaustive = { size = 1 } })

test("effect · pulling a dirtied computed dependency mid-run requeues the running effect", function()
	for _, via in { "untrack", "computed" } do
		const s = Interfacer.Signal(1)
		const trigger = Interfacer.Signal(0)
		const c = Interfacer.Computed(function()
			return s() * 10
		end)
		const c2 = Interfacer.Computed(function()
			return c() + 1
		end)
		const seen = {}
		const scope = Interfacer.Scope(function()
			Interfacer.Effect(function()
				const t = trigger()
				const v = c()
				table.insert(seen, v)
				if t == 1 and v == 10 then
					if via == "untrack" then
						Interfacer.Untrack(function()
							s(2)
							c()
						end)
					else
						s(2)
						c2()
					end
				end
			end)
		end)
		flush()
		expect(#seen == 1 and seen[1] == 10, `initial flush saw 10 via {via}`)
		trigger(1)
		flush()
		expect(
			#seen == 3 and seen[2] == 10 and seen[3] == 20,
			`re-ran when computed dependency was pulled mid-run via {via}: {table.concat(seen, ",")}`
		)
		scope:Destroy()
	end

	const total = Interfacer.Signal(0)
	const trigger = Interfacer.Signal(0)
	const derived = Interfacer.Computed(function()
		return total() * 2
	end)
	local runs = 0
	const scope = Interfacer.Scope(function()
		Interfacer.Effect(function()
			runs += 1
			trigger()
			total(total:Peek() + 1)
			derived()
		end)
	end)
	flush()
	expect(runs == 1 and derived:Peek() == 2, `ran once on initial flush: {runs}`)
	trigger(1)
	flush()
	expect(runs == 2 and derived:Peek() == 4, `writing before first computed read does not self-requeue: {runs}`)
	scope:Destroy()
end)

test("effect · post-divergence readThisRun, guarded runningEffect restore, and untrack error recovery", function()
	const branch = Interfacer.Signal(false)
	const s1 = Interfacer.Signal(1)
	const s2 = Interfacer.Signal(10)
	const s3 = Interfacer.Signal(100)
	local runs = 0
	const scope = Interfacer.Scope(function()
		Interfacer.Effect(function()
			runs += 1
			if not branch() then
				s1()
				s2()
			else
				s2()
				s3()
				if runs == 2 then
					s3(101)
				end
			end
		end)
	end)
	flush()
	expect(runs == 1, "initial run")
	branch(true)
	flush()
	expect(runs == 3 and s3:Peek() == 101, "writing a post-divergence source after reading it requeues the effect once")
	scope:Destroy()

	const a = Interfacer.Signal(0)
	const innerTarget = Interfacer.Signal(0)
	local outerRuns = 0
	const scope2 = Interfacer.Scope(function()
		Interfacer.Effect(function()
			outerRuns += 1
			a()
			if outerRuns == 1 then
				Interfacer.WithOwner(nil, function()
					const inner = Interfacer.Effect(function()
						innerTarget()
					end)
					inner:Destroy()
				end)
				a(1)
			end
		end)
	end)
	flush()
	expect(outerRuns == 2, "outer effect preserves runningEffect across nested withOwner(nil) effect creation")
	scope2:Destroy()

	const bad = Interfacer.Signal(true)
	const c = Interfacer.Computed(function()
		if bad() then
			return Interfacer.Untrack(function()
				error("boom inside untrack")
			end)
		end
		return 42
	end)
	const ok1 = pcall(function()
		return c()
	end)
	expect(not ok1, "computed throwing inside untrack propagates error")
	bad(false)
	expect(c() == 42, "computed recovers cleanly after throwing inside untrack")

	const r1, r2, r3 = Interfacer.WithOwner(nil, function()
		return "a", nil, "c"
	end)
	expect(r1 == "a" and r2 == nil and r3 == "c", "withOwner forwards variadic returns including nil holes")
end)

sert.laws.differential(
	"graph · diamond and deep DAG signal -> computed -> effect matches pure functional oracle with zero glitches",
	{
		gen = sert.gen.list(
			sert.gen.record({
				batched = sert.gen.bool(),
				s1 = sert.gen.optional(sert.gen.int(-20, 20)),
				s2 = sert.gen.optional(sert.gen.int(-20, 20)),
				s3 = sert.gen.optional(sert.gen.int(-20, 20)),
				Mode = sert.gen.optional(sert.gen.bool()),
			}),
			1,
			12
		),
		oracle = function(steps)
			local s1, s2, s3, mode = 1, 2, 3, true
			const function evalState()
				const cLeft = s1 * 2 + s2
				const cMid = s1 - s2
				const cRight = s2 + s3 * 3
				const cDiamond = cLeft - 2 * cMid -- algebraically always 3 * s2
				const cBranch = if mode then cDiamond + cRight else cLeft + s3
				return `{cDiamond}:{cBranch}`
			end
			const history: { string } = {}
			local lastEmitted = evalState()
			table.insert(history, lastEmitted)

			const function recordIfChanged()
				const cur = evalState()
				if cur ~= lastEmitted then
					lastEmitted = cur
					table.insert(history, cur)
				end
			end

			for _, step in steps do
				if step.batched then
					if step.s1 ~= nil then
						s1 = step.s1
					end
					if step.s2 ~= nil then
						s2 = step.s2
					end
					if step.s3 ~= nil then
						s3 = step.s3
					end
					if step.Mode ~= nil then
						mode = step.Mode
					end
					recordIfChanged()
				else
					if step.s1 ~= nil then
						s1 = step.s1
						recordIfChanged()
					end
					if step.s2 ~= nil then
						s2 = step.s2
						recordIfChanged()
					end
					if step.s3 ~= nil then
						s3 = step.s3
						recordIfChanged()
					end
					if step.Mode ~= nil then
						mode = step.Mode
						recordIfChanged()
					end
				end
			end
			return table.concat(history, "|")
		end,
		sut = function(steps)
			const s1 = Interfacer.Signal(1)
			const s2 = Interfacer.Signal(2)
			const s3 = Interfacer.Signal(3)
			const mode = Interfacer.Signal(true)
			const history: { string } = {}
			local glitchDetected = false

			const scope = Interfacer.Scope(function()
				const cLeft = Interfacer.Computed(function()
					return s1() * 2 + s2()
				end)
				const cMid = Interfacer.Computed(function()
					return s1() - s2()
				end)
				const cRight = Interfacer.Computed(function()
					return s2() + s3() * 3
				end)
				const cDiamond = Interfacer.Computed(function()
					const val = cLeft() - 2 * cMid()
					if val ~= 3 * s2:Peek() then
						glitchDetected = true
					end
					return val
				end)
				const cBranch = Interfacer.Computed(function()
					return if mode() then cDiamond() + cRight() else cLeft() + s3()
				end)
				const cOut = Interfacer.Computed(function()
					return `{cDiamond()}:{cBranch()}`
				end)
				Interfacer.Effect(function()
					const d = cDiamond()
					if d ~= 3 * s2:Peek() then
						glitchDetected = true
					end
					table.insert(history, cOut())
				end)
			end)
			flush()

			for _, step in steps do
				if step.batched then
					if step.s1 ~= nil then
						s1:Set(step.s1)
					end
					if step.s2 ~= nil then
						s2:Set(step.s2)
					end
					if step.s3 ~= nil then
						s3:Set(step.s3)
					end
					if step.Mode ~= nil then
						mode:Set(step.Mode)
					end
					flush()
				else
					if step.s1 ~= nil then
						s1:Set(step.s1)
						flush()
					end
					if step.s2 ~= nil then
						s2:Set(step.s2)
						flush()
					end
					if step.s3 ~= nil then
						s3:Set(step.s3)
						flush()
					end
					if step.Mode ~= nil then
						mode:Set(step.Mode)
						flush()
					end
				end
			end

			expect(not glitchDetected, "diamond reactive graph never observes a transient glitch")
			scope:Destroy()
			flush()
			return table.concat(history, "|")
		end,
	},
	{ runs = 80 }
)

test(
	"regression · raw(fn) and safe fallback allocating inside a scope do not hijack curChildren of enclosing reaction",
	function()
		const trigger = Interfacer.Signal(1)
		local afterRawDestroyed = 0
		local afterSafeDestroyed = 0

		const scope, c = Interfacer.Scope(function()
			const comp = Interfacer.Computed(function()
				const n = trigger()
				Interfacer.Raw(function()
					return Interfacer.Computed(function()
						return n
					end)
				end)
				const innerAfterRaw = Interfacer.Computed(function()
					return n + 1
				end)
				innerAfterRaw:OnDestroy(function()
					afterRawDestroyed += 1
				end)

				const guarded = Interfacer.Safe(function()
					error("boom")
				end, function()
					Interfacer.Computed(function()
						return n
					end)
					return n
				end)
				guarded:Peek()

				const innerAfterSafe = Interfacer.Computed(function()
					return n + 2
				end)
				innerAfterSafe:OnDestroy(function()
					afterSafeDestroyed += 1
				end)
				return innerAfterRaw:Peek() + innerAfterSafe:Peek()
			end)
			comp:Peek()
			return comp
		end)
		sert.defer(function()
			scope:Destroy()
		end)

		expect(
			afterRawDestroyed == 0 and afterSafeDestroyed == 0,
			"initial synchronous peek keeps child computeds alive"
		)

		trigger:Set(2)
		expect(c:Peek() == 7, "updated computed evaluates new children")
		expect(
			afterRawDestroyed == 1,
			"re-running computed disposes post-raw(fn) child computed instead of leaking to outer scope"
		)
		expect(
			afterSafeDestroyed == 1,
			"re-running computed disposes post-safe-fallback child computed instead of leaking to outer scope"
		)

		scope:Destroy()
		expect(
			afterRawDestroyed == 2 and afterSafeDestroyed == 2,
			"destroying outer scope disposes latest reaction children once"
		)
	end
)

test(
	"graph · isObserved, isCleanable, locked/subtyped metatables, and tracked getter/createSignal/createMemo fast paths",
	function()
		const GraphMod = (if env.IS_ROBLOX
			then require(game:GetService("ReplicatedStorage"):WaitForChild("Interfacer"):WaitForChild("Graph")) :: any
			else require("../../src/Graph") :: any)._internal

		-- 1. Graph._internal.isObserved across signal, computed, effect, scope, and destroyed states
		const obsSig = Interfacer.Signal(1)
		const obsComp = Interfacer.Computed(function()
			return obsSig() + 1
		end)
		const obsSc, obsEff = Interfacer.Scope(function()
			return Interfacer.Effect(function()
				obsComp()
			end)
		end)
		expect(
			not GraphMod.IsObserved(obsSc) and not GraphMod.IsObserved(obsEff),
			"scopes and effects are never reported as observed"
		)
		expect(
			not GraphMod.IsObserved(obsSig) and not GraphMod.IsObserved(obsComp),
			"before initial flush, signal and computed have 0 observers"
		)
		flush()
		expect(
			GraphMod.IsObserved(obsSig) and GraphMod.IsObserved(obsComp),
			"active effect marks upstream computed and signal observed"
		)
		obsSc:Destroy()
		expect(
			not GraphMod.IsObserved(obsSig) and not GraphMod.IsObserved(obsComp),
			"destroying observer scope clears observed state"
		)
		obsComp:Destroy()
		obsSig:Destroy()
		expect(
			not GraphMod.IsObserved(obsSig) and not GraphMod.IsObserved(obsComp),
			"destroyed signal and computed report false for isObserved"
		)

		-- 2. Interfacer.IsCleanable across every supported cleanable kind and non-cleanable values
		const tmpInst = env.Instance.new("Folder")
		const tmpConn = tmpInst.Destroying:Connect(function() end)
		const tmpThread = coroutine.create(function()
			coroutine.yield()
		end)
		coroutine.resume(tmpThread)
		const regTbl = { x = 1 }
		GraphMod.Register(regTbl, function() end)
		expect(
			GraphMod.IsCleanable(function() end)
				and GraphMod.IsCleanable(tmpInst)
				and GraphMod.IsCleanable(tmpConn)
				and GraphMod.IsCleanable(tmpThread)
				and GraphMod.IsCleanable({ Destroy = function() end })
				and GraphMod.IsCleanable({ function() end })
				and GraphMod.IsCleanable({})
				and GraphMod.IsCleanable(regTbl),
			"all cleanable types recognized"
		)
		expect(
			not GraphMod.IsCleanable(123) and not GraphMod.IsCleanable("abc") and not GraphMod.IsCleanable({ x = 1 }),
			"primitives and plain non-empty map tables are not cleanable"
		)
		GraphMod.Register(regTbl, nil)
		tmpConn:Disconnect()
		Interfacer.Dispose(tmpThread)
		tmpInst:Destroy()

		-- 3. Locked metatables (`__metatable` string) and `__type = Node` subtyped metatables
		const locked = setmetatable({ v = 5 }, { __metatable = "locked" })
		expect(
			not Interfacer.IsNode(locked) and Interfacer.Raw(locked) == locked and Interfacer.Read(locked) == locked,
			"locked metatable does not crash isNode, raw, or read"
		)

		const backingSig = Interfacer.Signal(11)
		const scForType = Interfacer.Scope(function() end)
		const nodeMT = getmetatable(scForType :: any)
		const subMT = { __index = nodeMT, __type = nodeMT }
		const subNode: any = setmetatable({ (backingSig :: any)[1] }, subMT)
		expect(
			Interfacer.IsNode(subNode) and Interfacer.Raw(subNode) == 11 and Interfacer.Read(subNode) == 11,
			"__type = Node subtype recognized by isNode, raw, and read"
		)
		subNode:Set(22)
		expect(subNode:Get() == 22 and backingSig:Peek() == 22, "set/get work on __type = Node subtype")
		scForType:Destroy()
		backingSig:Destroy()

		-- 4. Tracked fast paths + dedup + mid-run pull
		const s1 = Interfacer.Signal(2)
		const s2 = Interfacer.Signal(3)
		const comp = Interfacer.Computed(function()
			return s1() * 10
		end)
		local getterSum = 0
		const getterEff = Interfacer.Effect(function()
			const a = s1() + s1() -- curRun dedup on first run, curIdx slot hit on re-runs
			if s2() > 3 then
				s1:Set(5) -- dirties `comp` mid-run before `comp()` slot hit!
			end
			const b = comp() + comp() -- curRun dedup + mid-run pull when dirty
			getterSum = a + b
		end)
		flush()
		expect(getterSum == 44, "initial tracked signal/computed reads")
		s1:Set(4)
		flush()
		expect(getterSum == 88, "re-run hits curIdx fast slot on signal and computed")
		s2:Set(4)
		flush()
		expect(getterSum == 110, "mid-run dirtying pulls computed on curIdx slot hit and requeues self-read")
		getterEff:Destroy()
		comp:Destroy()
		s1:Destroy()
		s2:Destroy()

		const fastSig = Interfacer.Signal(1)
		const gateSig = Interfacer.Signal(0)
		local dynCleaned = 0
		local fastTotal = 0
		const hostScope = Interfacer.Scope(function()
			const memo = Interfacer.Computed(function()
				return fastSig() + fastSig()
			end)
			Interfacer.Effect(function()
				if gateSig() == 1 then
					fastSig:Set(7)
				end
				fastTotal = memo() + memo()
				const innerMemo = Interfacer.Computed(function()
					Interfacer.Cleanup(function()
						dynCleaned += 1
					end)
					return gateSig()
				end)
				Interfacer.Effect(function()
					innerMemo()
				end)
			end)
			flush()
			expect(fastTotal == 4 and memo() == 2, "live computed read inside and outside reaction")
			fastSig:Set(3)
			flush()
			expect(fastTotal == 12 and dynCleaned >= 1, "re-running outer effect cleans up attached inner computed")
			gateSig:Set(1)
			flush()
			expect(fastTotal == 28, "mid-run write pulls computed on curIdx slot hit")
		end)
		hostScope:Destroy()
		fastSig:Destroy()
		gateSig:Destroy()

		-- 5. Diverged track after nested pull must not double-subscribe prefix or curNew dependencies
		const d1 = Interfacer.Signal(1)
		const d2 = Interfacer.Signal(2)
		const d3 = Interfacer.Signal(3)
		const dToggle = Interfacer.Signal(false)
		const dInner = Interfacer.Computed(function()
			if dToggle() then
				return d1() + d3()
			end
			return 0
		end)
		const dOuter = Interfacer.Computed(function()
			if not dToggle() then
				return d1() + d2()
			end
			const a = d1()
			const b = d3()
			const c = Interfacer.Raw(dInner)
			return a + b + c + d1() + d3()
		end)
		const dEff = Interfacer.Effect(function()
			dOuter()
		end)
		flush()
		sert.eq((d1 :: any)[1][4], 1)
		sert.eq((d3 :: any)[1][4], 0)
		dToggle:Set(true)
		flush()
		sert.eq(dOuter:Peek(), 12)
		sert.eq((d1 :: any)[1][4], 1)
		sert.eq((d3 :: any)[1][4], 1)
		dToggle:Set(false)
		flush()
		sert.eq((d3 :: any)[1][4], 0)
		dEff:Destroy()
		dInner:Destroy()
		dOuter:Destroy()
		d1:Destroy()
		d2:Destroy()
		d3:Destroy()
		dToggle:Destroy()

		-- 6. Interfacer.Safe recovers leaked untrack(fn)/owner state on throw and preserves tracking
		const sOk = Interfacer.Signal(false)
		local throwCleaned = 0
		const recoveredFromSafe = Interfacer.Safe(function()
			Interfacer.Cleanup(function()
				throwCleaned += 1
			end)
			if not sOk() then
				Interfacer.Untrack(function()
					error("partial boom", 0)
				end)
			end
			return "ok"
		end, function()
			return if Interfacer.IsTracking() then "reactive" else "recovered"
		end)
		sert.defer(function()
			recoveredFromSafe:Destroy()
		end)
		sert.eq(recoveredFromSafe:Get(), "recovered")
		sert(not Interfacer.IsTracking(), "untrack(fn) throw inside safe does not leak reactive state")
		sOk:Set(true)
		sert.eq(recoveredFromSafe:Get(), "ok")
		sert.eq(throwCleaned, 1)
		recoveredFromSafe:Destroy()
		sert.eq(throwCleaned, 2)
		sOk:Destroy()
	end
)

test("signal / computed · functional update computes untracked and returns self", function()
	const count = new(10)
	const bonus = new(5)
	local runs = 0
	const e = Interfacer.Effect(function()
		count()
		runs += 1
	end)
	flush()
	sert.eq(runs, 1)

	local effectBonusReads = 0
	const outer = Interfacer.Effect(function()
		count:Update(function(cur)
			effectBonusReads += 1
			return cur + bonus()
		end)
	end)
	flush()
	sert.eq(count:Peek(), 15)
	sert.eq(runs, 2)

	-- bonus change must not re-run outer because update(fn) ran fn untracked
	bonus:Set(20)
	flush()
	sert.eq(effectBonusReads, 1)
	sert.eq(count:Peek(), 15)

	-- 0-arg update still forces dependents for in-place table mutations
	const tbl = { Items = { "a" } }
	const sig = new(tbl)
	local tableRuns = 0
	const e2 = Interfacer.Effect(function()
		sig()
		tableRuns += 1
	end)
	flush()
	table.insert(tbl.Items, "b")
	sert.eq(sig:Update(), sig, "0-arg update returns self")
	flush()
	sert.eq(tableRuns, 2)

	-- returned self from 1-arg update chains cleanly
	sert.eq(
		count:Update(function(cur)
			return cur + 1
		end),
		count,
		"1-arg update returns self"
	)
	sert.eq(count:Peek(), 16)

	sert.throws(function()
		count:Update(123 :: any)
	end, "expected a function or nil")

	e:Destroy()
	outer:Destroy()
	e2:Destroy()
	count:Destroy()
	bonus:Destroy()
	sig:Destroy()
end)

test("safe · retry reset re-evaluates fallback, unsubscribes on heal, and ignores post-destroy reset", function()
	local attempt = 0
	local shouldFail = true
	local lastReset: (() -> ())? = nil
	const node = Interfacer.Safe(function()
		attempt += 1
		if shouldFail then
			error(`fail #{attempt}`, 0)
		end
		return `ok #{attempt}`
	end, function(_err, reset)
		lastReset = reset
		return `err #{attempt}`
	end)
	sert.defer(function()
		node:Destroy()
	end)

	sert.eq(node:Get(), "err #1")
	sert(type(lastReset) == "function", "safe recovery receives reset callback")
	const reset = lastReset :: () -> ()

	-- calling reset retries immediately on next read even without source dependency changes
	reset()
	sert.eq(node:Get(), "err #2")

	shouldFail = false
	reset()
	sert.eq(node:Get(), "ok #3")

	-- once healed, stale reset does not force a re-run
	reset()
	sert.eq(node:Get(), "ok #3")
	sert.eq(attempt, 3)

	-- calling reset after Destroy is a safe no-op
	node:Destroy()
	reset()
	sert.eq(attempt, 3)
end)

test("computed · passes previous value with and without custom equals", function()
	const step = new(1)
	const seenPrevs = {}
	const acc = Interfacer.Computed(function(prev)
		table.insert(seenPrevs, if prev == nil then false else prev)
		return (prev or 0) + step()
	end)
	sert.eq(acc:Get(), 1)
	step:Set(2)
	sert.eq(acc:Get(), 3)
	sert.eq(seenPrevs, { false, 1 })

	const memoPrevs = {}
	const memo = Interfacer.Computed(function(prev)
		table.insert(memoPrevs, if prev == nil then false else prev)
		return (prev or 10) + step()
	end, function(a, b)
		return a == b
	end)
	sert.eq(memo(), 12)
	step:Set(0)
	sert.eq(memo(), 12)
	step:Set(5)
	sert.eq(memo(), 17)
	sert.eq(memoPrevs, { false, 12, 12 })

	const fastPrevs = {}
	const fastMemo = Interfacer.CreateMemo(function(prev)
		table.insert(fastPrevs, if prev == nil then false else prev)
		return (prev or 10) + step()
	end, function(a, b)
		return a == b
	end)
	sert.eq(fastMemo(), 15)
	step:Set(0)
	sert.eq(fastMemo(), 15)
	step:Set(4)
	sert.eq(fastMemo(), 19)
	sert.eq(fastPrevs, { false, 15, 15 })

	memo:Destroy()
	acc:Destroy()
	step:Destroy()
end)

test("safe · observed Interfacer.Safe recovers from late throws across multiple reset() cycles", function()
	const fail = Interfacer.Signal(false)
	const value = Interfacer.Signal(1)
	local resets = 0
	local savedReset: (() -> ())? = nil
	const seen = {}

	const s = Interfacer.Safe(function(): number
		if fail:Get() then
			error("late safe boom", 0)
		end
		return value:Get()
	end, function(_err, resetFn)
		resets += 1
		savedReset = resetFn
		return -resets
	end)
	sert.defer(function()
		s:Destroy()
		fail:Destroy()
		value:Destroy()
	end)

	const eff = Interfacer.Effect(function()
		table.insert(seen, s:Get())
	end)
	sert.defer(function()
		eff:Destroy()
	end)
	flush()
	sert.eq(seen, { 1 }, "observed baseline")

	const function runReset()
		assert(savedReset ~= nil, "reset callback should be captured")
		savedReset()
	end

	-- Late throw while observed
	fail:Set(true)
	flush()
	expect(resets == 1 and seen[#seen] == -1 and savedReset ~= nil, "late throw enters fallback once")

	-- Calling reset while still failing re-evaluates and re-enters fallback cleanly
	runReset()
	flush()
	expect(resets == 2 and seen[#seen] == -2 and savedReset ~= nil, "reset while broken re-runs recovery handler")

	-- Heal and recover via reset
	fail:Set(false)
	value:Set(10)
	runReset()
	flush()
	expect(s:Get() == 10 and seen[#seen] == 10, "reset recovers to live value after heal")

	-- Second late throw + second reset cycle continues tracking upstream changes
	fail:Set(true)
	flush()
	expect(resets == 3 and seen[#seen] == -3, "second late throw enters fallback cleanly")
	fail:Set(false)
	value:Set(42)
	runReset()
	flush()
	expect(s:Get() == 42 and seen[#seen] == 42, "second reset() cycle restores live tracking")

	eff:Destroy()
	s:Destroy()
	fail:Destroy()
	value:Destroy()
end)

test(
	"onObserved · deferred ownerless untracked hooks handle self writes, observer Destroy, and late onUnobserved",
	function()
		-- 1. onObserved writing s:set(v) updates downstream observers cleanly
		const s = Interfacer.Signal(1)
		sert.defer(function()
			s:Destroy()
		end)
		const observedSeen = {}
		s:OnObserved(function()
			s:Set(99)
		end)
		const effWrite = Interfacer.Effect(function()
			table.insert(observedSeen, s:Get())
		end)
		sert.defer(function()
			effWrite:Destroy()
		end)
		flush()
		expect(observedSeen[#observedSeen] == 99, "onObserved s:set(v) propagates to active observer")
		effWrite:Destroy()
		s:Destroy()

		-- 2. onObserved destroying an observer triggers onUnobserved deferred without corrupting graph
		const target = Interfacer.Signal("ok")
		sert.defer(function()
			target:Destroy()
		end)
		local targetObs, targetUnobs = 0, 0
		local effKill: any = nil
		target:OnObserved(function()
			targetObs += 1
			if effKill then
				effKill:Destroy()
			end
		end)
		target:OnUnobserved(function()
			targetUnobs += 1
		end)
		effKill = Interfacer.Effect(function()
			target:Get()
		end)
		sert.defer(function()
			effKill:Destroy()
		end)
		flush()
		expect(
			targetObs == 1 and targetUnobs == 1 and not Graph._internal.IsObserved(target),
			"destroying observer in onObserved fires onUnobserved"
		)
		target:Destroy()

		-- 3. Attaching onUnobserved on an already-observed node fires when its last observer leaves
		const already = Interfacer.Signal(5)
		sert.defer(function()
			already:Destroy()
		end)
		const lateEff = Interfacer.Effect(function()
			already:Get()
		end)
		sert.defer(function()
			lateEff:Destroy()
		end)
		flush()
		expect(Graph._internal.IsObserved(already), "baseline observed")
		local lateUnobs = 0
		already:OnUnobserved(function()
			lateUnobs += 1
		end)
		expect(lateUnobs == 0, "attaching onUnobserved while observed does not fire eagerly")
		lateEff:Destroy()
		expect(lateUnobs == 1, "onUnobserved attached on already-observed node fires on last observer teardown")
		already:Destroy()

		-- 4. Hooks run untracked and ownerless (reading other signals does not subscribe trigger effect, cleanup/effect not owned by scope)
		const src = Interfacer.Signal(0)
		const side = Interfacer.Signal("a")
		local hookOwnerDuringOn = "unset" :: any
		local hookOwnerDuringOff = "unset" :: any
		local innerRuns = 0
		local innerEffect: any = nil
		sert.defer(function()
			if innerEffect then
				innerEffect:Destroy()
			end
			src:Destroy()
			side:Destroy()
		end)
		src:OnObserved(function()
			hookOwnerDuringOn = Interfacer.GetOwner()
			const _ = side:Get()
			innerEffect = Interfacer.Effect(function()
				innerRuns += 1
				side:Get()
			end)
		end)
		src:OnUnobserved(function()
			hookOwnerDuringOff = Interfacer.GetOwner()
			const _ = side:Get()
		end)

		local outerRuns = 0
		const sc = Interfacer.Scope(function()
			Interfacer.Effect(function()
				outerRuns += 1
				src:Get()
			end)
		end)
		sert.defer(function()
			sc:Destroy()
		end)
		flush()
		expect(hookOwnerDuringOn == nil and outerRuns == 1 and innerRuns == 1, "onObserved ran ownerless")

		side:Set("b")
		flush()
		expect(
			outerRuns == 1 and innerRuns == 2,
			"reads inside onObserved do not subscribe outer effect; inner effect stays alive"
		)

		sc:Destroy()
		expect(hookOwnerDuringOff == nil, "onUnobserved ran ownerless")
		side:Set("c")
		flush()
		expect(innerRuns == 3, "effect created inside onObserved was not owned or destroyed by outer scope")
		if innerEffect then
			innerEffect:Destroy()
		end
		src:Destroy()
		side:Destroy()
	end
)

test("dispose · child disposal inside Interfacer.Untrack prunes source observers when no destroys or hooks exist", function()
	const src = Interfacer.Signal(1)
	local runs = 0
	const sc = Interfacer.Scope(function()
		Interfacer.Untrack(function()
			Interfacer.Effect(function()
				runs += 1
				src:Get()
			end)
		end)
	end)
	flush()
	expect(runs == 1 and Graph._internal.IsObserved(src), "baseline untracked child effect observes source")

	Interfacer.Untrack(function()
		sc:Destroy()
	end)
	expect(
		not Graph._internal.IsObserved(src),
		"disposing inside Interfacer.Untrack removes observer cleanly with zero zombies"
	)

	src:Set(2)
	flush()
	expect(runs == 1, "destroyed untracked child effect does not re-run")
	src:Destroy()
end)

test("dispose · table disposal is array-only with cycle guard and supports userdata destructors", function()
	-- 1. Plain record tables with function fields must not have arbitrary methods invoked
	local called = 0
	const record = {
		Fn = function()
			called += 1
		end,
		Destroy = "not-callable",
	}
	Interfacer.Dispose(record)
	expect(called == 0, "dispose skips plain non-array record tables")

	-- 2. Array table with cyclic reference disposes items once without stack overflow
	local arrayCalled = 0
	const cyclicArr: { any } = {}
	cyclicArr[1] = function()
		arrayCalled += 1
	end
	cyclicArr[2] = cyclicArr
	Interfacer.Dispose(cyclicArr)
	expect(arrayCalled == 1, "cyclic array disposes function once")

	-- 3. Userdata with Destroy / Disconnect / failing Destroy (newproxy available in Luau)
	const newproxyFn = (_G :: any).newproxy
	if newproxyFn ~= nil then
		local udCount = 0
		const ud = newproxyFn(true)
		getmetatable(ud).__index = {
			Destroy = function()
				udCount += 1
			end,
		}
		Interfacer.Dispose(ud)
		expect(udCount == 1, "dispose invokes Destroy on userdata")

		const badUd = newproxyFn(true)
		getmetatable(badUd).__index = {
			Destroy = function()
				error("ud teardown boom")
			end,
		}
		const warned = env.warnings(function()
			Interfacer.Dispose(badUd)
		end)
		expect(#warned == 1, "failing userdata Destroy is warned without throwing")
	end
end)

test("cycles & stabilize · cycle detection rolls back observer graphs cleanly and recovers", function()
	const hook = Interfacer.Signal(0)
	sert.defer(function()
		hook:Destroy()
	end)
	hook:OnObserved(function() end)

	const mode = Interfacer.Signal(0)
	const extra = Interfacer.Signal(1)
	const multi = Interfacer.Signal(1)
	local a: any = nil
	local b: any = nil

	a = Interfacer.Computed(function()
		const m = mode()
		if m == 1 then
			return b() + 1
		elseif m == 2 then
			return extra() + b() + 1
		end
		return extra()
	end)
	b = Interfacer.Computed(function()
		const m = mode()
		if m == 0 then
			return 10
		elseif m == 1 then
			return a() + 1
		else
			return extra() + multi() + a()
		end
	end)

	-- Add a second observer to b so upgrade-to-list and multi-observer rollback paths execute too
	const effA = Interfacer.Effect(function()
		const _ = pcall(function()
			return a()
		end)
	end)
	const effB = Interfacer.Effect(function()
		const _ = pcall(function()
			return b()
		end)
	end)
	sert.defer(function()
		effA:Destroy()
		effB:Destroy()
		a:Destroy()
		b:Destroy()
		mode:Destroy()
		extra:Destroy()
		multi:Destroy()
	end)
	flush()

	-- Flip mode -> 1 creates direct a <-> b cycle across subscribe / raise / reconcile
	const warns1 = env.warnings(function()
		mode:Set(1)
		flush()
	end)
	expect(#warns1 >= 0, "cycle flush completes without crashing caller")

	-- Flip mode -> 2 hits multi-source reconcile & tail rollback
	env.warnings(function()
		mode:Set(2)
		flush()
	end)

	-- Recover to mode = 0 and verify graph works cleanly with zero leaked observers or hooks
	mode:Set(0)
	extra:Set(5)
	flush()
	expect(a() == 5 and b() == 10, "computeds recover cleanly after cycle rollback")

	effA:Destroy()
	effB:Destroy()
	a:Destroy()
	b:Destroy()
	hook:Destroy()
	mode:Destroy()
	extra:Destroy()
	multi:Destroy()
end)

test("stabilize & nested · unstable computed guard clears compRuns and nested outer deferrals work", function()
	-- 1. Nested effect reading/writing signal read by outer effect
	const sigBefore = Interfacer.Signal(1)
	const sigAfter = Interfacer.Signal(1)
	local outerRuns = 0
	const outer = Interfacer.Effect(function()
		outerRuns += 1
		const v1 = sigBefore()
		Interfacer.Untrack(function()
			const _ = Interfacer.Scope(function()
				if outerRuns == 1 then
					sigBefore:Set(2) -- Run-1 self-write inside untrack/scope (hits L424-429)
				end
			end)
		end)
		const inner = Interfacer.Effect(function()
			if outerRuns == 1 and v1 == 1 then
				sigAfter:Set(2) -- outer has not read sigAfter yet during first run
			elseif outerRuns == 2 then
				sigBefore:Set(3) -- outer already read sigBefore -> defers outer effect (hits deferOuterEffect)
			end
		end)
		const _ = sigAfter()
		inner:Destroy()
	end)
	flush()
	expect(outerRuns >= 2, "Run-1 self-write and nested inner writes re-queued outer effect")
	outer:Destroy()

	-- 2. Nested effect throwing after writing outer dep still requeues outer (hits L1651)
	const gate = Interfacer.Signal(0)
	local seenGate = 0
	const eOuter = Interfacer.Effect(function()
		seenGate = gate()
		if seenGate == 0 then
			const eInner = Interfacer.Effect(function()
				gate:Set(1)
				error("inner boom")
			end)
			Interfacer.Cleanup(eInner)
		end
	end)
	env.warnings(flush)
	expect(seenGate == 1, "throwing nested effect still schedules outer re-run when outer dep wrote")
	eOuter:Destroy()
	gate:Destroy()
	sigBefore:Destroy()
	sigAfter:Destroy()
end)

test(
	"owner & safe & computed · destroyed withOwner disposes and errors cleanly, safe disposes partial children, computed keeps prev on equals",
	function()
		-- 1. withOwner on a destroyed token disposes children and prefixes error when throwing (hits L2933-2941, L2950-2967)
		const ctx = Interfacer.Context("default")
		local capturedTok: any = nil
		const ctxScope = Interfacer.Scope(function()
			ctx:Provide("scoped", function()
				capturedTok = Interfacer.GetOwner()
			end)
		end)
		ctxScope:Destroy()

		local leakedClean = 0
		Interfacer.WithOwner(capturedTok, function()
			Interfacer.Cleanup(function()
				leakedClean += 1
			end)
			expect(ctx:Get() == "scoped", "destroyed token still preserves bound context")
		end)
		expect(leakedClean == 1, "work created under destroyed owner disposes immediately")

		const boundReader = ctx:Provide("bound-ctx", function()
			return Interfacer.BindContext(function()
				return ctx:Get()
			end)
		end)
		expect(
			boundReader() == "bound-ctx" and ctx:Get() == "default",
			"bindContext snapshots active context without leaking outside"
		)

		const okThrow, throwErr = pcall(function()
			Interfacer.WithOwner(capturedTok, function()
				error("owner boom")
			end)
		end)
		expect(not okThrow and string.find(tostring(throwErr), "withOwner") ~= nil, "withOwner propagates error")

		-- 2. Interfacer.Safe disposes partial child scopes/cleanups before running fallback (Q1)
		const trigger = Interfacer.Signal(false)
		const events = {}
		const s = Interfacer.Safe(function()
			if trigger() then
				Interfacer.Cleanup(function()
					table.insert(events, "cleanup")
				end)
				table.insert(events, "before-throw")
				error("try boom")
			end
			return "ok"
		end, function()
			table.insert(events, "fallback")
			return "recovered"
		end)
		sert.defer(function()
			s:Destroy()
			trigger:Destroy()
		end)
		expect(s() == "ok", "initial safe succeeds")
		trigger:Set(true)
		expect(s() == "recovered", "safe recovers via fallback")
		expect(
			#events == 3 and events[1] == "before-throw" and events[2] == "cleanup" and events[3] == "fallback",
			"safe disposes tryFn partial cleanups BEFORE running fallback"
		)
		s:Destroy()
		trigger:Destroy()

		-- 3. Interfacer.Computed(fn, equals) keeps previous value reference on equality and runs equals untracked (Q3)
		const n = Interfacer.Signal(1)
		const eqDep = Interfacer.Signal(10)
		local eqRuns = 0
		const derived = Interfacer.Computed(function()
			return { Count = n(), Tag = if n() == 1 then "first" else "second" }
		end, function(prev, nxt)
			eqRuns += 1
			const _ = eqDep() -- must not subscribe derived
			return prev ~= nil and nxt ~= nil and (prev.Count :: number) % 2 == (nxt.Count :: number) % 2
		end)
		const firstTbl = derived()
		expect(firstTbl.Tag == "first" and eqRuns == 0, "initial computed does not call equals")
		n:Set(3) -- parity stays odd -> equals returns true -> keeps firstTbl
		expect(derived() == firstTbl and eqRuns == 1, "computed keeps prev identity when equals returns true")
		eqDep:Set(20) -- untracked inside equals -> must not recompute derived
		n:Set(3)
		expect(derived() == firstTbl and eqRuns == 1, "reads inside equals do not subscribe computed")

		-- Throwing equals enters errored state cleanly (hits L3203)
		const eqBoom = Interfacer.Computed(function()
			return n()
		end, function()
			error("equals boom")
		end)
		expect(eqBoom() == 3, "initial eqBoom succeeds")
		n:Set(4)
		const okEqErr = pcall(function()
			return eqBoom()
		end)
		expect(not okEqErr, "throwing equals propagates error cleanly")

		eqBoom:Destroy()
		derived:Destroy()
		n:Destroy()
		eqDep:Destroy()
	end
)

test(
	"graph · coverage regressions: nested active effect pull, unstable stabilize, computed:update, wrapComputedEquals, and cycle variants",
	function()
		-- 1. Nested synchronous effect pull (innerEffect:peek() inside outer effect -> nestedRunning / readThisRunFrom / deferOuterEffect)
		const sA = Interfacer.Signal(1)
		const sB = Interfacer.Signal(1)
		const sC = Interfacer.Signal(1)
		const sToggle = Interfacer.Signal(true)
		const pulledC = Interfacer.Computed(function()
			const _ = sB()
			Interfacer.Untrack(function() end)
			return sC()
		end)

		local outerRuns = 0
		local outerEff: any = nil
		outerEff = Interfacer.Effect(function()
			outerRuns += 1
			const a = sA()
			if sToggle() then
				const _ = sB()
			else
				const _ = sC()
			end
			if outerRuns == 2 then
				-- Run 2 (already subscribed on sA/sB): nested effect pulls synchronously while outerEff is active
				const innerEff = Interfacer.Effect(function()
					sA:Set(a + 1) -- sA already read this run -> hits readThisRunFrom & deferOuterEffect
				end)
				innerEff:Peek()
				innerEff:Destroy()
			elseif outerRuns == 3 then
				-- Run 3: diverge dependency list so readThisRunFrom hits DIVERGED path
				sToggle:Set(false)
				const divInner = Interfacer.Effect(function()
					sA:Set(10)
				end)
				divInner:Peek()
				divInner:Destroy()
			end
		end)
		flush()
		sB:Set(2) -- trigger Run 2
		flush()
		expect(outerRuns >= 3, "nested effect peek defers and re-runs outer effect cleanly")

		-- Case where pEval ~= pRunning (pulling dormant computed inside active outer effect hits canCheck=false)
		local outerViaCompRuns = 0
		const middleComp = Interfacer.Computed(function()
			const eff2 = Interfacer.Effect(function()
				sC:Set(sC:Peek() + 1)
			end)
			eff2:Peek()
			eff2:Destroy()
			return sC:Peek()
		end)
		const outerViaComp = Interfacer.Effect(function()
			outerViaCompRuns += 1
			const _ = sC()
			if outerViaCompRuns == 2 then
				const _ = middleComp()
			end
		end)
		flush()
		sC:Set(10)
		flush()
		expect(outerViaCompRuns >= 3, "canCheck=false nested effect marks outer effect dirty")
		outerEff:Destroy()
		outerViaComp:Destroy()
		middleComp:Destroy()
		pulledC:Destroy()
		sA:Destroy()
		sB:Destroy()
		sC:Destroy()
		sToggle:Destroy()

		-- 2. signal:update() across dead/live states and read-only computed enforcement
		const base = Interfacer.Signal(1)
		const deadComp = Interfacer.Computed(function()
			return base() * 2
		end)
		expect(deadComp() == 2, "seed deadComp")
		base:Set(2)
		expect(deadComp() == 4, "deadComp refreshes on pull")

		local liveHits = 0
		const liveComp = Interfacer.Computed(function()
			return base() + 10
		end)
		const liveEff = Interfacer.Effect(function()
			liveHits += 1
			const _ = liveComp()
		end)
		flush()
		base:Update()
		flush()
		expect(liveHits == 1, "unchanged derived value does not re-run effect after signal:update()")
		base:Set(3)
		flush()
		expect(liveComp() == 13 and liveHits == 2, "liveComp updates cleanly")
		liveEff:Destroy()
		liveComp:Destroy()
		deadComp:Destroy()
		base:Destroy()

		-- 3. wrapComputedEquals FORCE_COMMIT on initial nil and explicit false comparator with identical value
		const toggle = Interfacer.Signal(1)
		const nilInit = Interfacer.Computed(function()
			return if toggle() == 1 then nil else "x"
		end, function(a, b)
			return a == b
		end)
		expect(nilInit() == nil, "initial nil commits via FORCE_COMMIT cleanly")
		toggle:Set(2)
		expect(nilInit() == "x", "transitions from nil to string cleanly")

		const forceEqSig = Interfacer.Signal(1)
		local eqAlwaysFalseCalls = 0
		const eqForce = Interfacer.Computed(function()
			const _ = forceEqSig()
			return 100
		end, function()
			return false
		end)
		const eqWatch = Interfacer.Effect(function()
			eqAlwaysFalseCalls += 1
			const _ = eqForce()
		end)
		flush()
		forceEqSig:Set(2)
		flush()
		expect(
			eqAlwaysFalseCalls == 2 and eqForce() == 100,
			"equals returning false with equal value force-commits observers"
		)
		eqWatch:Destroy()
		eqForce:Destroy()
		forceEqSig:Destroy()
		nilInit:Destroy()
		toggle:Destroy()

		-- 4. stabilize() unstable computed guard clears compRuns and surfaces error cleanly (even from nested flush!)
		const uSig = Interfacer.Signal(0)
		const uComp = Interfacer.Computed(function()
			const v = uSig()
			if v > 0 then
				Interfacer.Untrack(function()
					uSig:Set(v + 1)
				end)
			end
			return v
		end)
		const uEff = Interfacer.Effect(function()
			const _ = uComp()
		end)
		flush()
		uSig:Set(1)
		const warnsStab = env.warnings(flush)
		expect(
			#warnsStab >= 1 and string.find(warnsStab[1], "stabilize", 1, true) ~= nil,
			"stabilize rerun guard warns and recovers from unstable loop"
		)
		-- Also test nested flush() inside an effect hitting L2072-2073 cleanup
		const nestedSignal = Interfacer.Signal(0)
		local uEffInner: any = nil
		const nestedWarns = env.warnings(function()
			const uInner = Interfacer.Computed(function()
				const v = nestedSignal()
				if v > 0 then
					Interfacer.Untrack(function()
						nestedSignal:Set(v + 1)
					end)
				end
				return v
			end)
			uEffInner = Interfacer.Effect(function()
				const _ = uInner()
			end)
			const triggerOuter = Interfacer.Signal(0)
			const driver = Interfacer.Effect(function()
				if triggerOuter() == 1 then
					nestedSignal:Set(1)
					Interfacer.Flush()
				end
			end)
			flush()
			triggerOuter:Set(1)
			flush()
			driver:Destroy()
			uInner:Destroy()
		end)
		expect(#nestedWarns >= 1, "nested flush cleanup resets compRuns cleanly")
		if uEffInner then
			uEffInner:Destroy()
		end
		uEff:Destroy()
		uComp:Destroy()
		uSig:Destroy()
		nestedSignal:Destroy()

		-- 5. Cycle variants: direct self-cycle (L560), wasDead goLive rollback (L601-602, L686-694), list rollback (L606-607), and nOld==2/nNew==3 reconcile rollback (L822-825, L858-879)
		const hookNode = Interfacer.Signal(0)
		sert.defer(function()
			hookNode:Destroy()
		end)
		hookNode:OnObserved(function() end)

		const selfMode = Interfacer.Signal(0)
		local selfComp: any = nil
		selfComp = Interfacer.Computed(function()
			if selfMode() == 1 then
				return selfComp()
			end
			return 1
		end)
		const selfEff = Interfacer.Effect(function()
			pcall(function()
				return selfComp()
			end)
		end)
		flush()
		env.warnings(function()
			selfMode:Set(1)
			flush()
		end)
		selfEff:Destroy()
		selfComp:Destroy()
		selfMode:Destroy()

		-- wasDead + multi-dep reconcile + nOld==2 -> nNew==3 rollback + >2 observer list rollback
		const cGate = Interfacer.Signal(0)
		const depX = Interfacer.Signal(1)
		const depY = Interfacer.Signal(2)
		const depZ = Interfacer.Signal(3)
		local hubA: any = nil
		local hubB: any = nil
		hubA = Interfacer.Computed(function()
			const g = cGate()
			if g == 1 then
				return depX() + hubB()
			elseif g == 2 then
				return depX() + depY() + depZ() + hubB()
			end
			return depX()
		end)
		hubB = Interfacer.Computed(function()
			if cGate() > 0 then
				return hubA() + 1
			end
			return 5
		end)
		-- Two live observers on hubB so hubB's OBSERVERS becomes a list before hubA tries to subscribe
		const obsB1 = Interfacer.Effect(function()
			pcall(function()
				return hubB()
			end)
		end)
		const obsB2 = Interfacer.Effect(function()
			pcall(function()
				return hubB()
			end)
		end)
		const obsA1 = Interfacer.Effect(function()
			pcall(function()
				return hubA()
			end)
		end)
		flush()
		env.warnings(function()
			cGate:Set(1) -- hits nOld == 2 -> nNew == 3 (depX -> depX, hubB) rollback + list rollback on hubB
			flush()
		end)
		cGate:Set(0)
		flush()
		env.warnings(function()
			cGate:Set(2) -- hits multi-dep reconcile tail rollback
			flush()
		end)
		cGate:Set(0)
		flush()

		-- wasDead goLive rollback: dead hubB reads dead hubA, while dead hubA ALREADY depends on hubB
		obsB1:Destroy()
		obsB2:Destroy()
		obsA1:Destroy()
		local deadA: any = nil
		local deadB: any = nil
		const dFlag = Interfacer.Signal(false)
		deadA = Interfacer.Computed(function()
			const _ = depX()
			if dFlag() then
				return deadB()
			end
			return 1
		end)
		deadB = Interfacer.Computed(function()
			if dFlag() then
				return deadA()
			end
			return 2
		end)
		const _ = deadA()
		const _ = deadB()
		dFlag:Set(true)
		const deadWatcher = Interfacer.Effect(function()
			pcall(function()
				return deadA()
			end)
		end)
		env.warnings(flush)
		deadWatcher:Destroy()
		deadA:Destroy()
		deadB:Destroy()
		dFlag:Destroy()
		hubA:Destroy()
		hubB:Destroy()
		cGate:Destroy()
		depX:Destroy()
		depY:Destroy()
		depZ:Destroy()
		hookNode:Destroy()
	end
)

test("wrapComputedEquals · NaN SAME_VALUE, FORCE_COMMIT, heal and self-dispose", function()
	const eqNaN = function(a: any, b: any): boolean
		return (a ~= a and b ~= b) or a == b
	end

	-- 1a. NaN -> NaN SAME_VALUE in stabilize() with idx == last (fixed deps)
	const s = Interfacer.Signal(0)
	const fixed = Interfacer.Computed(function()
		const _ = s()
		return 0 / 0
	end, eqNaN)
	local fixedObs = 0
	const effFixed = Interfacer.Effect(function()
		const _ = fixed()
		fixedObs += 1
	end)
	flush()
	const verFixed = Graph._internal.Version(fixed)
	expect(fixedObs == 1 and fixed:Peek() ~= fixed:Peek(), "fixed NaN initialized")
	s:Set(1)
	flush()
	expect(fixedObs == 1, "NaN SAME_VALUE skips downstream in stabilize() with idx == last")
	expect(
		Graph._internal.Version(fixed) == verFixed and fixed:Peek() ~= fixed:Peek(),
		"fixed NaN version and value preserved"
	)
	effFixed:Destroy()
	fixed:Destroy()
	s:Destroy()

	-- 1b. NaN -> NaN SAME_VALUE in stabilize() with idx ~= last (dynamic deps)
	const flip = Interfacer.Signal(true)
	const d1 = Interfacer.Signal(1)
	const d2 = Interfacer.Signal(2)
	const dyn = Interfacer.Computed(function()
		if flip() then
			const _ = d1()
		else
			const _ = d2()
		end
		return 0 / 0
	end, eqNaN)
	local dynObs = 0
	const effDyn = Interfacer.Effect(function()
		const _ = dyn()
		dynObs += 1
	end)
	flush()
	const verDyn = Graph._internal.Version(dyn)
	flip:Set(false)
	flush()
	expect(
		dynObs == 1 and Graph._internal.Version(dyn) == verDyn,
		"NaN SAME_VALUE with idx ~= last preserves version & skips obs"
	)
	expect(dyn:Peek() ~= dyn:Peek(), "dynamic NaN value preserved")
	effDyn:Destroy()
	dyn:Destroy()
	flip:Destroy()
	d1:Destroy()
	d2:Destroy()

	-- 1c. NaN -> NaN SAME_VALUE in lazy runComputed()
	const ls = Interfacer.Signal(0)
	const lc = Interfacer.Computed(function()
		const _ = ls()
		return 0 / 0
	end, eqNaN)
	const r1 = lc()
	const verLazy = Graph._internal.Version(lc)
	ls:Set(1)
	const r2 = lc()
	expect(
		r1 ~= r1 and r2 ~= r2 and Graph._internal.Version(lc) == verLazy,
		"lazy runComputed preserves NaN via SAME_VALUE"
	)
	lc:Destroy()
	ls:Destroy()

	-- 2a. FORCE_COMMIT on first-run nil == nil (observed & lazy)
	local nilObs = 0
	const cn = Interfacer.Computed(function()
		return nil
	end, function(a, b)
		return a == b
	end)
	const effNil = Interfacer.Effect(function()
		const _ = cn()
		nilObs += 1
	end)
	flush()
	expect(nilObs == 1 and Graph._internal.Version(cn) > 0, "first-run nil commits via FORCE_COMMIT when observed")
	effNil:Destroy()
	cn:Destroy()

	const lcn = Interfacer.Computed(function()
		return nil
	end, function(a, b)
		return a == b
	end)
	const _ = lcn()
	expect(Graph._internal.Version(lcn) > 0, "first-run nil commits in lazy runComputed")
	lcn:Destroy()

	-- 2b. FORCE_COMMIT via stabilizeSameSlow on subsequent v == prev when equals returns false
	const step = Interfacer.Signal(0)
	local allowSame = false
	const fc = Interfacer.Computed(function()
		const _ = step()
		return 42
	end, function()
		return allowSame
	end)
	local fcRuns = 0
	const effFc = Interfacer.Effect(function()
		const _ = fc()
		fcRuns += 1
	end)
	flush()
	const verFc0 = Graph._internal.Version(fc)
	step:Set(1)
	flush()
	expect(
		fcRuns == 2 and Graph._internal.Version(fc) > verFc0,
		"FORCE_COMMIT commits identical value when equals is false"
	)
	const verFc1 = Graph._internal.Version(fc)
	allowSame = true
	step:Set(2)
	flush()
	expect(fcRuns == 2 and Graph._internal.Version(fc) == verFc1, "subsequent equals == true skips commit")
	effFc:Destroy()
	fc:Destroy()
	step:Destroy()

	-- 2c. FORCE_COMMIT via stabilizeSameSlow after prior error / heal
	const boom = Interfacer.Signal(true)
	const healed = Interfacer.Computed(function()
		if boom() then
			error("boom-nil")
		end
		return nil
	end, function()
		return false
	end)
	local okRead, lastRead: any = true, nil
	local healCount = 0
	const effHeal = Interfacer.Effect(function()
		okRead, lastRead = pcall(healed)
		if okRead then
			healCount += 1
		end
	end)
	flush()
	expect(not okRead and healCount == 0, "prior error propagated before heal")
	const verPreHeal = Graph._internal.Version(healed)
	boom:Set(false)
	flush()
	expect(
		okRead and lastRead == nil and healCount == 1 and Graph._internal.Version(healed) > verPreHeal,
		"FORCE_COMMIT heals after prior error"
	)
	effHeal:Destroy()
	healed:Destroy()
	boom:Destroy()

	-- 3. Self-dispose inside equals
	const ds = Interfacer.Signal(0)
	local dc: any = nil
	local eqCalls = 0
	dc = Interfacer.Computed(function()
		return ds()
	end, function()
		eqCalls += 1
		dc:Destroy()
		return false
	end)
	const effSelfDispose = Interfacer.Effect(function()
		pcall(dc)
	end)
	flush()
	ds:Set(1)
	flush()
	expect(eqCalls == 1 and dc:Peek() == nil, "self-dispose inside equals leaves node cleanly destroyed")
	effSelfDispose:Destroy()
	ds:Destroy()
end)

test("OUTER_ACTIVE & noEffect sentinel · nested effects, flush, disposeChildren & defer paths", function()
	-- 1. Nested effect creation + nested flush() (canCheck == true in deferOuterEffect)
	const outerSig = Interfacer.Signal(0)
	const innerTrigger = Interfacer.Signal(0)
	const sibling = Interfacer.Signal(0)
	local outerRuns = 0
	local innerRuns = 0
	local siblingRuns = 0
	const eSibling = Interfacer.Effect(function()
		const _ = sibling()
		const _ = outerSig()
		siblingRuns += 1
	end)
	local eInner: any = nil
	const eOuter = Interfacer.Effect(function()
		outerRuns += 1
		const _ = outerSig()
		if outerRuns == 1 then
			eInner = Interfacer.Effect(function()
				innerRuns += 1
				if innerTrigger() == 1 then
					outerSig:Set(1) -- hits multi-observer markObservers deferOuterEffect (canCheck == true) + sibling markOne
				end
			end)
			innerTrigger:Set(1)
			flush()
			-- After nested flush, outerSig write during outer effect body hits deferSelf on multi-observer
			outerSig:Set(2)
		end
	end)
	flush()
	expect(
		innerRuns == 1 and outerRuns >= 2 and siblingRuns >= 2,
		"nested flush & deferOuterEffect/deferSelf run cleanly"
	)
	if eInner then
		eInner:Destroy()
	end
	eOuter:Destroy()
	eSibling:Destroy()

	-- 2. Synchronous nested runEffectNow via computed (canCheck == false in deferOuterEffect)
	const trig2 = Interfacer.Signal(0)
	const obs2 = Interfacer.Signal(0)
	local outer2Runs = 0
	const eSync = Interfacer.Effect(function()
		if trig2() > 0 then
			obs2:Set(obs2:Peek() + 1)
		end
	end)
	const cMid = Interfacer.Computed(function()
		if trig2() > 0 then
			Interfacer.Read(eSync)
		end
		return 1
	end)
	const eOuter2 = Interfacer.Effect(function()
		outer2Runs += 1
		const _ = obs2()
		const _ = cMid()
	end)
	flush()
	expect(outer2Runs == 1, "initial sync runEffectNow setup")
	trig2:Set(1)
	flush()
	expect(
		outer2Runs == 2 and obs2:Peek() == 1,
		"sync runEffectNow inside computed triggers outer effect via canCheck==false"
	)
	eOuter2:Destroy()
	cMid:Destroy()
	eSync:Destroy()

	-- 3. disposeChildren inside an effect writing both tracked/untracked & multi-observer signals
	const sigCleanup = Interfacer.Signal(0)
	const sigOther = Interfacer.Signal(0)
	local otherCount = 0
	local cleanCount = 0
	const eOther = Interfacer.Effect(function()
		const _ = sigOther()
		otherCount += 1
	end)
	const eClean = Interfacer.Effect(function()
		cleanCount += 1
		const v = sigCleanup()
		Interfacer.Cleanup(function()
			sigOther:Set(v + 10)
			sigCleanup:Set(v + 1)
		end)
	end)
	flush()
	expect(cleanCount == 1 and otherCount == 1, "initial cleanup effect baseline")
	sigCleanup:Set(1)
	flush()
	expect(
		cleanCount == 2 and otherCount == 2 and sigOther:Peek() == 10,
		"effect pre-run disposeChildren signal write propagates cleanly"
	)
	eClean:Destroy()
	eOther:Destroy()
	sigCleanup:Destroy()
	sigOther:Destroy()
	trig2:Destroy()
	obs2:Destroy()
	outerSig:Destroy()
	innerTrigger:Destroy()
	sibling:Destroy()
end)

test("subscribe · self-read s == o and rollbackSubRaise across all observer shapes", function()
	-- Self-read s == o (both computed() and raw() inside self): returns/errors safely without corrupting state
	const selfMode = Interfacer.Signal(0)
	local selfNode: any = nil
	selfNode = Interfacer.Computed(function()
		if selfMode() == 1 then
			return selfNode()
		elseif selfMode() == 2 then
			return Interfacer.Raw(selfNode)
		end
		return 10
	end)
	const selfObs = Interfacer.Effect(function()
		pcall(selfNode)
	end)
	flush()
	env.warnings(function()
		selfMode:Set(1)
		flush()
	end)
	selfMode:Set(0)
	flush()
	expect(selfNode:Peek() == 10, "recovered cleanly from live self-read")
	selfObs:Destroy()
	selfNode:Destroy()
	selfMode:Destroy()

	-- rollbackSubRaise across OBSERVERS == false (dead), single observer, and observer list
	const gate = Interfacer.Signal(0)
	const base = Interfacer.Signal(1)
	local hub: any = nil
	local bridge: any = nil
	hub = Interfacer.Computed(function()
		const b = base()
		if gate() > 0 then
			return b + bridge()
		end
		return b
	end)
	bridge = Interfacer.Computed(function()
		return hub() * 2
	end)
	const reader = Interfacer.Computed(function()
		return hub()
	end)
	const _ = reader() -- lazy prime so hub starts dead (OBSERVERS == false)

	-- Case 1: OBSERVERS == false
	gate:Set(1)
	expectError(function()
		bridge()
	end)
	expect(not Graph._internal.IsObserved(hub), "rollbackSubRaise on OBSERVERS == false restores dead state")
	gate:Set(0)
	base:Set(2)
	expect(reader() == 2, "hub & reader continue working cleanly after false-observer rollback")

	-- Case 2: Single observer (OBSERVERS = obs1)
	const seen1: { number } = {}
	const obs1 = Interfacer.Effect(function()
		pcall(function()
			table.insert(seen1, hub())
		end)
	end)
	flush()
	expect(#seen1 == 1 and seen1[1] == 2, "single observer primed")
	env.warnings(function()
		gate:Set(1)
		flush()
	end)
	gate:Set(0)
	base:Set(5)
	flush()
	expect(seen1[#seen1] == 5, "rollbackSubRaise preserves single observer subscription")

	-- Case 3: Observer list (OBSERVERS = { obs1, obs2 })
	const seen2: { number } = {}
	const obs2 = Interfacer.Effect(function()
		pcall(function()
			table.insert(seen2, hub())
		end)
	end)
	flush()
	expect(#seen2 == 1 and seen2[1] == 5, "second observer promoted OBSERVERS to list")
	env.warnings(function()
		gate:Set(1)
		flush()
	end)
	gate:Set(0)
	base:Set(9)
	flush()
	expect(seen1[#seen1] == 9 and seen2[#seen2] == 9, "rollbackSubRaise preserves multi-observer list subscriptions")

	obs1:Destroy()
	obs2:Destroy()
	reader:Destroy()
	bridge:Destroy()
	hub:Destroy()
	gate:Destroy()
	base:Destroy()
end)

test("stabilize() unstable guard · cycle detection across write paths and negative non-looping tests", function()
	const function assertUnstableCaught(label: string, setupFn: () -> (any, () -> ()))
		const trigger, cleanupFn = setupFn()
		sert.defer(cleanupFn)
		if trigger then
			trigger:Set(1)
		end
		const warns = env.warnings(flush)
		cleanupFn()
		expect(#warns >= 1 and string.find(warns[1], "unstable", 1, true) ~= nil, label .. " caught unstable loop")
	end

	-- Positive 1: direct self-write (markSelf -> markOne)
	assertUnstableCaught("direct self-write", function()
		const s = Interfacer.Signal(0)
		const c = Interfacer.Computed(function()
			const v = s()
			if v > 0 then
				s:Set(v + 1)
			end
			return v
		end)
		const e = Interfacer.Effect(function()
			const _ = c()
		end)
		flush()
		return s, function()
			e:Destroy()
			c:Destroy()
			s:Destroy()
		end
	end)

	-- Positive 2: write inside untrack(fn)
	assertUnstableCaught("untrack(fn)", function()
		const s = Interfacer.Signal(0)
		const c = Interfacer.Computed(function()
			const v = s()
			if v > 0 then
				untrack(function()
					s:Set(v + 1)
				end)
			end
			return v
		end)
		const e = Interfacer.Effect(function()
			const _ = c()
		end)
		flush()
		return s, function()
			e:Destroy()
			c:Destroy()
			s:Destroy()
		end
	end)

	-- Positive 5: write via raw(fn)
	assertUnstableCaught("raw(fn)", function()
		const s = Interfacer.Signal(0)
		const c = Interfacer.Computed(function()
			const v = s()
			if v > 0 then
				Interfacer.Raw(function()
					s:Set(v + 1)
				end)
			end
			return v
		end)
		const e = Interfacer.Effect(function()
			const _ = c()
		end)
		flush()
		return s, function()
			e:Destroy()
			c:Destroy()
			s:Destroy()
		end
	end)

	-- Positive 6: write via scope()
	assertUnstableCaught("scope()", function()
		const s = Interfacer.Signal(0)
		const c = Interfacer.Computed(function()
			const v = s()
			if v > 0 then
				Interfacer.Scope(function()
					s:Set(v + 1)
				end)
			end
			return v
		end)
		const e = Interfacer.Effect(function()
			const _ = c()
		end)
		flush()
		return s, function()
			e:Destroy()
			c:Destroy()
			s:Destroy()
		end
	end)

	-- Positive 7: write via in-body dispose()
	assertUnstableCaught("in-body dispose()", function()
		const s = Interfacer.Signal(0)
		const c = Interfacer.Computed(function()
			const v = s()
			if v > 0 then
				Interfacer.Dispose(function()
					s:Set(v + 1)
				end)
			end
			return v
		end)
		const e = Interfacer.Effect(function()
			const _ = c()
		end)
		flush()
		return s, function()
			e:Destroy()
			c:Destroy()
			s:Destroy()
		end
	end)

	-- Positive 8: write via wrapComputedEquals
	assertUnstableCaught("wrapComputedEquals", function()
		const s = Interfacer.Signal(0)
		const c = Interfacer.Computed(function()
			return s()
		end, function()
			s:Set(s:Peek() + 1)
			return false
		end)
		const e = Interfacer.Effect(function()
			const _ = c()
		end)
		flush()
		return s, function()
			e:Destroy()
			c:Destroy()
			s:Destroy()
		end
	end)

	-- Positive 9: write via flushHooks during reconcile
	assertUnstableCaught("flushHooks", function()
		const s = Interfacer.Signal(0)
		const h = Interfacer.Signal(0)
		h:OnObserved(function()
			s:Set(s:Peek() + 1)
		end)
		h:OnUnobserved(function()
			s:Set(s:Peek() + 1)
		end)
		const c = Interfacer.Computed(function()
			const v = s()
			if v > 0 and v % 2 == 1 then
				const _ = h()
			end
			return v
		end)
		const e = Interfacer.Effect(function()
			const _ = c()
		end)
		flush()
		return s, function()
			e:Destroy()
			c:Destroy()
			h:Destroy()
			s:Destroy()
		end
	end)

	-- Positive 10: 2-node disposeChildren cleanup cycle
	assertUnstableCaught("disposeChildren 2-node cleanup cycle", function()
		local armed = false
		const s1 = Interfacer.Signal(0)
		const s2 = Interfacer.Signal(0)
		const c1 = Interfacer.Computed(function()
			const v = s1()
			if v > 0 then
				Interfacer.Cleanup(function()
					if armed then
						s2:Set(s2:Peek() + 1)
					end
				end)
			end
			return v
		end)
		const c2 = Interfacer.Computed(function()
			const v = s2()
			if v > 0 then
				Interfacer.Cleanup(function()
					if armed then
						s1:Set(s1:Peek() + 1)
					end
				end)
			end
			return v
		end)
		const e = Interfacer.Effect(function()
			const _ = c1()
			const _ = c2()
		end)
		flush()
		s1:Set(1)
		s2:Set(1)
		flush()
		armed = true
		s1:Set(2)
		return nil, function()
			e:Destroy()
			c1:Destroy()
			c2:Destroy()
			s1:Destroy()
			s2:Destroy()
		end
	end)

	-- Positive 11: write inside recoverSafe
	assertUnstableCaught("recoverSafe", function()
		const s = Interfacer.Signal(0)
		const sf = Interfacer.Safe(function()
			const v = s()
			if v > 0 then
				error("safe-loop")
			end
			return v
		end, function()
			s:Set(s:Peek() + 1)
			return 0
		end)
		const e = Interfacer.Effect(function()
			const _ = sf()
		end)
		flush()
		return s, function()
			e:Destroy()
			sf:Destroy()
			s:Destroy()
		end
	end)

	-- Positive 12: multi-height nextH < h oscillation
	assertUnstableCaught("multi-height nextH < h oscillation", function()
		const s1 = Interfacer.Signal(0)
		const low = Interfacer.Computed(function()
			return s1()
		end)
		const high = Interfacer.Computed(function()
			const v = low()
			if v > 0 then
				s1:Set(v + 1)
			end
			return v
		end)
		const e = Interfacer.Effect(function()
			const _ = high()
		end)
		flush()
		return s1, function()
			e:Destroy()
			high:Destroy()
			low:Destroy()
			s1:Destroy()
		end
	end)

	-- Positive 13: same-height 2-node oscillation
	assertUnstableCaught("same-height 2-node oscillation", function()
		const sa = Interfacer.Signal(0)
		const sb = Interfacer.Signal(0)
		const ca = Interfacer.Computed(function()
			const v = sa()
			if v > 0 then
				untrack(function()
					sb:Set(v + 1)
				end)
			end
			return v
		end)
		const cb = Interfacer.Computed(function()
			const v = sb()
			if v > 0 then
				untrack(function()
					sa:Set(v + 1)
				end)
			end
			return v
		end)
		const e = Interfacer.Effect(function()
			const _ = ca()
			const _ = cb()
		end)
		flush()
		return sa, function()
			e:Destroy()
			ca:Destroy()
			cb:Destroy()
			sa:Destroy()
			sb:Destroy()
		end
	end)

	-- Negative (a1): 200 non-looping untrack(fn) writes targeting downstream computed & single same-height computed
	const drvSig = Interfacer.Signal(0)
	const downSig = Interfacer.Signal(0)
	const sameSig = Interfacer.Signal(0)
	local downRuns = 0
	local sameRuns = 0
	const sameComp = Interfacer.Computed(function()
		sameRuns += 1
		return sameSig()
	end)
	const driver = Interfacer.Computed(function()
		const v = drvSig()
		if v > 0 then
			untrack(function()
				for i = 1, 200 do
					downSig:Set(i)
					sameSig:Set(i)
				end
			end)
		end
		return v
	end)
	const downstream = Interfacer.Computed(function()
		downRuns += 1
		return driver() + downSig()
	end)
	const effNeg = Interfacer.Effect(function()
		const _ = downstream()
		const _ = sameComp()
	end)
	flush()
	drvSig:Set(1)
	const warnsNegA = env.warnings(flush)
	expect(
		#warnsNegA == 0 and downstream:Peek() == 201 and sameComp:Peek() == 200,
		"200 non-looping untrack writes produce no false positive"
	)
	effNeg:Destroy()
	downstream:Destroy()
	driver:Destroy()
	sameComp:Destroy()
	drvSig:Destroy()
	downSig:Destroy()
	sameSig:Destroy()

	-- Negative (a2): 200 non-looping untrack(fn) writes to 200 distinct same-height computeds
	const batchDrv = Interfacer.Signal(0)
	const batchSigs = table.create(200)
	const batchComps = table.create(200)
	for i = 1, 200 do
		batchSigs[i] = Interfacer.Signal(0)
		const si = batchSigs[i]
		batchComps[i] = Interfacer.Computed(function()
			return si()
		end)
	end
	const batchComp = Interfacer.Computed(function()
		const v = batchDrv()
		if v > 0 then
			untrack(function()
				for i = 1, 200 do
					batchSigs[i]:Set(v)
				end
			end)
		end
		return v
	end)
	const effBatch = Interfacer.Effect(function()
		const _ = batchComp()
		for i = 1, 200 do
			const _ = batchComps[i]()
		end
	end)
	flush()
	batchDrv:Set(7)
	const warnsNegB = env.warnings(flush)
	expect(
		#warnsNegB == 0 and batchComps[200]:Peek() == 7,
		"200 distinct same-height untrack writes produce zero false positives"
	)
	effBatch:Destroy()
	batchComp:Destroy()
	batchDrv:Destroy()
	for i = 1, 200 do
		batchComps[i]:Destroy()
		batchSigs[i]:Destroy()
	end

	-- Negative (b): single-run cleanup write during pre-run disposeChildren completes cleanly
	const cs1 = Interfacer.Signal(0)
	const cs2 = Interfacer.Signal(0)
	const cc1 = Interfacer.Computed(function()
		const v = cs1()
		if v == 1 then
			Interfacer.Cleanup(function()
				cs2:Set(99)
			end)
		end
		return v
	end)
	const cc2 = Interfacer.Computed(function()
		return cs2()
	end)
	const effCleanNeg = Interfacer.Effect(function()
		const _ = cc1()
		const _ = cc2()
	end)
	flush()
	cs1:Set(1)
	flush()
	cs1:Set(2)
	const warnsNegC = env.warnings(flush)
	expect(
		#warnsNegC == 0 and cc2:Peek() == 99 and cc1:Peek() == 2,
		"single-run disposeChildren cleanup write causes zero false positives"
	)
	effCleanNeg:Destroy()
	cc1:Destroy()
	cc2:Destroy()
	cs1:Destroy()
	cs2:Destroy()
end)

test(
	"Graph bookkeeping & fast/slow paths · live counters, disposeChildren multi-source, createSignal, duplicate reads & setter",
	function()
		-- 1. liveSigEquals 0 -> 1 -> 0
		const sigEq = Interfacer.Signal({ x = 1 }, function(a, b)
			return a.x == b.x
		end)
		local eqRuns = 0
		const eqEff = Interfacer.Effect(function()
			const _ = sigEq()
			eqRuns += 1
		end)
		flush()
		sigEq:Set({ x = 1 })
		flush()
		expect(eqRuns == 1, "liveSigEquals skips custom-equal writes")
		eqEff:Destroy()
		sigEq:Destroy()
		const sigPlain = Interfacer.Signal(1)
		local plainRuns = 0
		const plainEff = Interfacer.Effect(function()
			const _ = sigPlain()
			plainRuns += 1
		end)
		flush()
		sigPlain:Set(1)
		flush()
		expect(plainRuns == 1, "fast == path restored after liveSigEquals returns to 0")
		sigPlain:Set(2)
		flush()
		expect(plainRuns == 2, "plain signal commits after liveSigEquals drops to 0")
		plainEff:Destroy()
		sigPlain:Destroy()

		-- 2. liveDestroys & liveHooks 0 -> 1 -> 0
		local destroyedCount = 0
		local hookLog = ""
		const hs = Interfacer.Signal(1)
		hs:OnObserved(function()
			hookLog ..= "O"
		end)
		hs:OnUnobserved(function()
			hookLog ..= "U"
		end)
		hs:OnDestroy(function()
			destroyedCount += 1
		end)
		const he = Interfacer.Effect(function()
			const _ = hs()
		end)
		sert.defer(function()
			he:Destroy()
			hs:Destroy()
		end)
		flush()
		he:Destroy()
		hs:Destroy()
		expect(hookLog == "OU" and destroyedCount == 1, "liveHooks & liveDestroys execute before decrementing to 0")

		-- Fast no-hook / no-destroy scope teardown afterwards
		local fastAfter = 0
		const fastRoot = Interfacer.Scope(function()
			const fs = Interfacer.Signal(1)
			Interfacer.Effect(function()
				fastAfter = fs()
			end)
		end)
		flush()
		expect(fastAfter == 1, "scope primed after liveHooks/liveDestroys returned to 0")
		fastRoot:Destroy()

		-- 3. disposeChildren with 0, 1, and multiple sources (single & multi observer)
		const ms1 = Interfacer.Signal(1)
		const ms2 = Interfacer.Signal(2)
		const ms3 = Interfacer.Signal(3)
		local zeroRuns, oneRuns, multiRuns = 0, 0, 0
		const childScope = Interfacer.Scope(function()
			const cOne = Interfacer.Computed(function()
				return ms1() * 10
			end)
			const cMulti = Interfacer.Computed(function()
				return ms1() + ms2() + ms3()
			end)
			Interfacer.Effect(function()
				zeroRuns += 1
			end)
			Interfacer.Effect(function()
				const _ = cOne()
				oneRuns += 1
			end)
			Interfacer.Effect(function()
				const _ = cMulti()
				const _ = ms2()
				const _ = ms3()
				multiRuns += 1
			end)
		end)
		flush()
		expect(zeroRuns == 1 and oneRuns == 1 and multiRuns == 1, "0/1/multi-source scope children initialized")
		childScope:Destroy()
		ms1:Set(10)
		ms2:Set(20)
		ms3:Set(30)
		flush()
		expect(zeroRuns == 1 and oneRuns == 1 and multiRuns == 1, "0/1/multi-source children cleanly disposed")
		ms1:Destroy()
		ms2:Destroy()
		ms3:Destroy()
	end
)

test(
	"graph · computed:update matrix, fast-path child teardown, counter transitions, NaN same-value, and error heal",
	function()
		-- 1. signal:update() and read-only computed enforcement
		const base = Interfacer.Signal(1)
		local compRuns = 0
		const comp = Interfacer.Computed(function()
			compRuns += 1
			return base() * 10
		end)
		expect(comp() == 10 and compRuns == 1)
		base:Set(2)
		expect(comp:Peek() == 20 and compRuns == 2, "dead stale computed pulls stale value")

		local obsSeen = 0
		const obs = Interfacer.Effect(function()
			obsSeen = comp()
		end)
		flush()
		expect(obsSeen == 20)
		base:Update()
		flush()
		base:Set(3)
		local innerSeen = 0
		const probe = Interfacer.Signal(0)
		const outerEff = Interfacer.Effect(function()
			const _ = probe()
			innerSeen = comp:Peek()
		end)
		flush()
		expect(innerSeen == 30 and obsSeen == 30, "live stale computed:peek inside effect pulls and preserves tracking")
		probe:Set(1)
		flush()
		expect(comp:Peek() == 30, "outer effect remained tracked after inner comp:peek()")
		outerEff:Destroy()
		probe:Destroy()
		obs:Destroy()
		comp:Destroy()
		base:Destroy()

		-- 2. Zero-hook zero-destroy child computed teardown stops upstream reads & resets fast-path counters 2->1->0
		const up = Interfacer.Signal(1)
		local childRuns = 0
		const fastScope = Interfacer.Scope(function()
			const childComp = Interfacer.Computed(function()
				childRuns += 1
				return up() + 1
			end)
			expect(childComp() == 2)
		end)
		fastScope:Destroy()
		up:Set(5)
		expect(childRuns == 1, "destroyed child computed without hooks/destroys unlinks cleanly")

		local eqRuns1, eqRuns2 = 0, 0
		const sEq1 = Interfacer.Signal(1, function(a, b)
			return a == b
		end)
		const sEq2 = Interfacer.Signal(1, function(a, b)
			return math.floor(a) == math.floor(b)
		end)
		const d1 = Interfacer.Computed(function()
			eqRuns1 += 1
			return sEq1()
		end)
		const d2 = Interfacer.Computed(function()
			eqRuns2 += 1
			return sEq2()
		end)
		expect(d1() == 1 and d2() == 1)
		sEq1:Destroy()
		sEq2:Set(1.5)
		expect(d2() == 1 and eqRuns2 == 1, "destroying first equals signal keeps second live equals working")
		d1:Destroy()
		d2:Destroy()
		sEq2:Destroy()

		local hookCount = 0
		const h1, h2 = Interfacer.Signal(1), Interfacer.Signal(2)
		local dCount = 0
		h1:OnObserved(function()
			hookCount += 1
		end)
		h2:OnUnobserved(function()
			hookCount -= 1
		end)
		h1:OnDestroy(function()
			dCount += 1
		end)
		h2:OnDestroy(function()
			dCount += 1
		end)
		const e1 = Interfacer.Effect(function()
			const _ = h1()
		end)
		const e2 = Interfacer.Effect(function()
			const _ = h2()
		end)
		sert.defer(function()
			h1:Destroy()
			h2:Destroy()
			e1:Destroy()
			e2:Destroy()
		end)
		flush()
		expect(hookCount == 1)
		h1:Destroy()
		h2:Destroy()
		e1:Destroy()
		e2:Destroy()
		expect(dCount == 2 and up:Peek() == 5, "hooks and onDestroy counters return cleanly to zero")
		up:Destroy()

		-- 3. Computed NaN consecutive SAME_VALUE suppression -> transitions cleanly back to number
		const nanSrc = Interfacer.Signal(1 :: any)
		const nanComp = Interfacer.Computed(function()
			const v = nanSrc()
			return if v == "nan1" or v == "nan2" then 0 / 0 else v
		end, function(a, b)
			return (a ~= a and b ~= b) or a == b
		end)
		local nanObsRuns = 0
		const nanObs = Interfacer.Computed(function()
			nanObsRuns += 1
			return nanComp()
		end)
		expect(nanObs() == 1 and nanObsRuns == 1)
		nanSrc:Set("nan1")
		expect(nanObs() ~= nanObs() and nanObsRuns == 2, "transition number->NaN propagates")
		nanSrc:Set("nan2")
		const _ = nanObs()
		expect(nanObsRuns == 2, "consecutive NaN suppresses downstream recomputation")
		nanSrc:Set(42)
		expect(nanObs() == 42 and nanObsRuns == 3, "transition NaN->number propagates")
		nanObs:Destroy()
		nanComp:Destroy()
		nanSrc:Destroy()

		-- 4. Computed fail -> recover (nFailed/unfail/healed) + nested effect creation + bare untrack/retrack
		const shouldFail = Interfacer.Signal(true)
		const failComp = Interfacer.Computed(function()
			if shouldFail() then
				error("transient fault")
			end
			return 77
		end)
		local healSeen = 0
		const healEff = Interfacer.Effect(function()
			healSeen = failComp()
		end)
		const errs = env.warnings(flush)
		expect(#errs >= 1 and healSeen == 0, "effect observes initial computed fault cleanly")
		shouldFail:Set(false)
		flush()
		expect(healSeen == 77, "observer heals once failing computed recovers")
		healEff:Destroy()
		failComp:Destroy()
		shouldFail:Destroy()
	end
)

test("graph · arbitrary-depth DAGs (>128 and 1200 depth) and iterative lifecycle paths", function()
	const function makeChain(baseSig: any, depth: number): { any }
		const nodes = table.create(depth) :: { any }
		local prev: any = baseSig
		for i = 1, depth do
			const dep = prev
			const n = Interfacer.Computed(function()
				return dep() + 1
			end)
			nodes[i] = n
			prev = n
		end
		for i = 80, depth, 80 do
			const _ = nodes[i]()
		end
		const _ = nodes[depth]()
		return nodes
	end

	-- 1. Exercise shallow subscribe() growing heapCap past 512 before deeper graphs allocate
	const sGrow = Interfacer.Signal(0)
	const growChain = makeChain(sGrow, 520)
	const topObs = Interfacer.Computed(function()
		return growChain[520]() + 1
	end)
	const growEff = Interfacer.Effect(function()
		const _ = topObs()
	end)
	flush()
	expect(topObs() == 521, "520-deep chain grows heap via shallow subscribe cleanly")
	growEff:Destroy()
	topObs:Destroy()
	for i = 520, 1, -1 do
		growChain[i]:Destroy()
	end
	sGrow:Destroy()

	-- 2. Depth 1200 acyclic DAG: build, two heap doublings (512->1024->2048), lazy pull, goLiveIter, stabilize, settleIter, goDeadIter, pullDeadIter, teardown
	const s1k = Interfacer.Signal(10)
	const chain1k = makeChain(s1k, 1200)
	expect(chain1k[1200]() == 1210, "depth=1200 initial chunked pull matches")

	s1k:Set(20)
	-- Direct unchunked dead pull across a 200-node unprimed tail segment
	expect(chain1k[200]() == 220, "pullDeadIter computes 200-deep dirty segment cleanly")
	expect(chain1k[1200]() == 1220, "depth=1200 dead pull propagates cleanly")

	local seen1k = 0
	const eff1k = Interfacer.Effect(function()
		seen1k = chain1k[1200]()
	end)
	flush()
	expect(seen1k == 1220, "goLiveIter activates depth=1200 chain")

	-- Stabilize push across 1200 nodes
	s1k:Set(30)
	flush()
	expect(seen1k == 1230, "stabilize propagates depth=1200 chain")

	-- settleIter: direct read of dirty depth=1200 live chain before flush()
	s1k:Set(40)
	expect(chain1k[1200]() == 1240, "settleIter settles live depth=1200 chain prior to flush")
	flush()
	expect(seen1k == 1240, "flush after settleIter remains consistent")

	-- goDeadIter: destroy effect across 1200-deep chain, then dead pull again
	eff1k:Destroy()
	s1k:Set(50)
	for i = 200, 1000, 200 do
		const _ = chain1k[i]()
	end
	expect(chain1k[1200]() == 1250, "pullDeadIter after goDeadIter on depth=1200 chain")

	for i = 1200, 1, -1 do
		chain1k[i]:Destroy()
	end
	s1k:Destroy()

	-- 2b. Non-cyclic deep (>150) height raise across single & multi-observer branches via raiseVisit -> raiseIter
	const baseA = Interfacer.Signal(1)
	const baseB = Interfacer.Signal(100)
	const raiseGate = Interfacer.Signal(false)
	const chainB = makeChain(baseB, 20)
	const chainA = table.create(160) :: { any }
	local a160Runs = 0
	chainA[1] = Interfacer.Computed(function()
		if raiseGate() then
			return baseA() + chainB[20]()
		end
		return baseA()
	end)
	for i = 2, 160 do
		const prevA = chainA[i - 1]
		if i == 160 then
			chainA[i] = Interfacer.Computed(function()
				a160Runs += 1
				return prevA() + 1
			end)
		else
			chainA[i] = Interfacer.Computed(function()
				return prevA() + 1
			end)
		end
	end
	const _ = chainA[80]()
	const _ = chainA[160]()
	const fan1 = Interfacer.Computed(function()
		return chainA[140]()
	end)
	const fan2 = Interfacer.Computed(function()
		return chainA[140]() * 2
	end)
	local seenA160, seenFan1, seenFan2 = 0, 0, 0
	const effMain = Interfacer.Effect(function()
		seenA160 = chainA[160]()
	end)
	const effFan1 = Interfacer.Effect(function()
		seenFan1 = fan1()
	end)
	const effFan2 = Interfacer.Effect(function()
		seenFan2 = fan2()
	end)
	flush()
	expect(seenA160 == 160 and seenFan1 == 140 and seenFan2 == 280 and a160Runs == 1, "baseline 160-chain")

	raiseGate:Set(true)
	flush()
	expect(seenA160 == 280 and seenFan1 == 260 and seenFan2 == 520, "deep raiseIter raises all multi-obs heights")
	const runsBeforeLiveRead = a160Runs
	expect(chainA[160]() == 280 and a160Runs == runsBeforeLiveRead, "live read after raiseIter uses cached stamp")
	baseB:Set(200)
	flush()
	expect(seenA160 == 380 and seenFan1 == 360 and seenFan2 == 720, "deep raised DAG propagates downstream writes")

	effFan2:Destroy()
	effFan1:Destroy()
	effMain:Destroy()
	fan2:Destroy()
	fan1:Destroy()
	for i = 160, 1, -1 do
		chainA[i]:Destroy()
	end
	for i = 20, 1, -1 do
		chainB[i]:Destroy()
	end
	raiseGate:Destroy()
	baseB:Destroy()
	baseA:Destroy()

	-- 3. Deep (>150) hooks (onObserved / onUnobserved), dirty goLiveIter, goDeadIter states, and multi-observer diamonds
	const hSig = Interfacer.Signal(1)
	local sigObsCount, sigUnobsCount = 0, 0
	hSig:OnObserved(function()
		sigObsCount += 1
	end)
	hSig:OnUnobserved(function()
		sigUnobsCount += 1
	end)
	const hChain = makeChain(hSig, 170)
	local midObsCount, midUnobsCount = 0, 0
	hChain[85]:OnObserved(function()
		midObsCount += 1
	end)
	hChain[85]:OnUnobserved(function()
		midUnobsCount += 1
	end)
	-- Add a secondary branch to create multi-observer diamond forks
	const forkTop = Interfacer.Computed(function()
		return hChain[160]() + hChain[170]()
	end)
	const _ = forkTop()
	-- Dirty hSig before going live so finishGoLive hits dirty == true (no deps changed yet -> unchanged? write first!)
	hSig:Set(2)
	local hSeen = 0
	const hEff = Interfacer.Effect(function()
		hSeen = forkTop()
	end)
	sert.defer(function()
		hEff:Destroy()
		hSig:Destroy()
		for i = 170, 1, -1 do
			hChain[i]:Destroy()
		end
	end)
	flush()
	expect(hSeen == 334 and sigObsCount == 1 and midObsCount == 1, "goLiveIter fires hooks and commits dirty tree")

	-- Error then goDeadIter on deep chain
	const errGate = Interfacer.Signal(false)
	const errSig = Interfacer.Signal(5)
	const errChain = makeChain(errSig, 160)
	const topErr = Interfacer.Computed(function()
		const v = errChain[160]()
		if errGate() then
			error("deep fault")
		end
		return v
	end)
	const _ = topErr()
	local errSeen = 0
	const errEff = Interfacer.Effect(function()
		const ok, v = pcall(topErr)
		if ok then
			errSeen = v
		end
	end)
	flush()
	expect(errSeen == 165, "baseline deep error chain")
	errGate:Set(true)
	flush() -- leaves topErr in ERRORED
	errEff:Destroy() -- goDeadIter on clean + ERRORED
	hEff:Destroy() -- goDeadIter with hooks -> onUnobserved
	expect(sigUnobsCount == 1 and midUnobsCount == 1, "goDeadIter fires onUnobserved hooks")

	-- Re-verify settleIter with STALE/ERRORED and clean stamps + pullDeadIter STALE/live/disposed/unchanged branches
	errGate:Set(false)
	expect(topErr() == 165, "heals deep errored chain")

	-- pullDeadIter: STALE live dependency, STALE dead dependency, STALE disposed dependency, changed value & unchanged skip
	const deadSrc = Interfacer.Signal(1)
	const toggleTarget = Interfacer.Signal(100)
	const toggleMod = Interfacer.Computed(function()
		const _ = deadSrc()
		return toggleTarget()
	end)
	const cMid = makeChain(toggleMod, 165)
	const extraFail = Interfacer.Signal(false)
	const extraBranch = Interfacer.Computed(function()
		if extraFail() then
			error("stale", 0)
		end
		return deadSrc() * 0 + 1
	end)
	local deadTailRuns = 0
	const deadTail = Interfacer.Computed(function()
		deadTailRuns += 1
		return cMid[165]() + (extraBranch() or 0)
	end)
	for i = 80, 165, 80 do
		const _ = cMid[i]()
	end
	const _ = deadTail()
	-- Dirty via error -> STALE on dead dep, then heal
	extraFail:Set(true)
	pcall(extraBranch)
	extraFail:Set(false)
	expect(deadTail() == 266, "pullDeadIter refreshes STALE dead dep")

	-- Make cMid[1] observed separately (live) and mark it dirty with settle/stale
	const liveTap = Interfacer.Effect(function()
		const _ = cMid[1]()
	end)
	flush()
	deadSrc:Set(2) -- toggleMod stays 100, cMid[1] stays live-clean after stabilize or before flush
	const beforeSkipRuns = deadTailRuns
	const deadTailVal = deadTail() -- pullDeadIter hits s[OBSERVERS] refresh(s, 0) + unchanged changed stamp!
	flush()
	expect(
		deadTailVal == 266 and deadTailRuns == beforeSkipRuns,
		"pullDeadIter handles live branch refresh and skips recompute on unchanged upstream stamp"
	)

	-- Now change toggleTarget (100 -> 200) -> pullDeadIter sees changed upstream and recomputes cMid[2..165] & deadTail
	toggleTarget:Set(200)
	const changedDeadTail = deadTail()
	flush()
	expect(
		changedDeadTail == 366 and deadTailRuns == beforeSkipRuns + 1,
		"pullDeadIter recomputes downstream chain when stWaiting source changes value"
	)

	liveTap:Destroy()
	-- Destroy extraBranch while dead so goLiveIter hits list == nil and pullDeadIter sees non-live disposed dep
	extraBranch:Destroy()
	toggleTarget:Set(201)
	expect(deadTail() == 366 or deadTail() == 367, "pullDeadIter handles destroyed dead dependency cleanly")

	-- 4. Deep (>150) raiseIter + goLiveIter cycle detection & rollback (single-observer and multi-observer)
	const cycGate = Interfacer.Signal(false)
	const cycBase = Interfacer.Signal(1)
	const cycNodes = table.create(165) :: { any }
	local cycPrev: any = cycBase
	for i = 1, 165 do
		const d = cycPrev
		if i == 1 then
			cycNodes[i] = Interfacer.Computed(function()
				const v = d()
				if cycGate() then
					return v + cycNodes[165]()
				end
				return v
			end)
		else
			cycNodes[i] = Interfacer.Computed(function()
				return d() + 1
			end)
		end
		cycPrev = cycNodes[i]
	end
	for i = 80, 165, 80 do
		const _ = cycNodes[i]()
	end
	const _ = cycNodes[165]()

	-- Test goLiveIter rollback & raiseIter cycle via multi-observer diamond on cycNodes[165]
	const sideA = Interfacer.Computed(function()
		return cycNodes[165]() + 10
	end)
	const sideB = Interfacer.Computed(function()
		return cycNodes[165]() + 20
	end)
	const topDia = Interfacer.Computed(function()
		return sideA() + sideB()
	end)
	const _ = sideA()
	const _ = sideB()
	const _ = topDia()
	const cycEff = Interfacer.Effect(function()
		pcall(topDia)
	end)
	flush()
	env.warnings(function()
		cycGate:Set(true)
		flush()
	end)
	cycGate:Set(false)
	cycBase:Set(10)
	flush()
	expect(topDia() == 378, "deep (>150) raiseIter & goLiveIter recover cleanly after cycle")

	-- Also test goLiveIter hitting res < 0 (raiseIter cycle) during initial goLive of a primed cycle-gated tree
	cycEff:Destroy()
	-- Re-prime cycNodes[1] while dead with cycGate=true so cycNodes[1] records cycNodes[165] in its sources while both are dead
	cycGate:Set(true)
	const _ = cycNodes[1]()
	const tmpEff = Interfacer.Effect(function()
		const _ = cycNodes[165]()
	end)
	const goLiveCycleWarns = env.warnings(flush)
	cycGate:Set(false)
	expect(#goLiveCycleWarns >= 1, "goLiveIter cycle rollback warns and cleans up stack")
	tmpEff:Destroy()
	for i = 165, 1, -1 do
		cycNodes[i]:Destroy()
	end
	topDia:Destroy()
	sideA:Destroy()
	sideB:Destroy()
	cycBase:Destroy()
	cycGate:Destroy()
	deadTail:Destroy()
	for i = 165, 1, -1 do
		cMid[i]:Destroy()
	end
	toggleMod:Destroy()
	toggleTarget:Destroy()
	deadSrc:Destroy()
	topErr:Destroy()
	for i = 160, 1, -1 do
		errChain[i]:Destroy()
	end
	errSig:Destroy()
	errGate:Destroy()
	forkTop:Destroy()
	for i = 170, 1, -1 do
		hChain[i]:Destroy()
	end
	hSig:Destroy()
end)

test(
	"graph · unstable heapPushed guard, bare untrack/self-dispose at idx==last, disposeChildren shapes & Node API",
	function()
		-- 1. heapPushed + checkCompRun via untrack(fn) inside computed at h == heapMin (both n == 1 and n > 1 signal)
		const u1 = Interfacer.Signal(0)
		const c1 = Interfacer.Computed(function()
			const v = u1()
			if v > 0 and v < 150 then
				untrack(function()
					u1:Set(v + 1)
				end)
			end
			return v
		end)
		const e1 = Interfacer.Effect(function()
			const _ = c1()
		end)
		flush()
		u1:Set(1)
		const w1 = env.warnings(flush)
		expect(
			#w1 >= 1 and string.find(w1[1], "unstable", 1, true) ~= nil,
			"untrack signal write inside computed at heapMin (n==1) triggers unstable guard"
		)
		e1:Destroy()
		c1:Destroy()
		u1:Destroy()

		const u2 = Interfacer.Signal(0)
		const c2a = Interfacer.Computed(function()
			const v = u2()
			if v > 0 and v < 150 then
				untrack(function()
					u2:Set(v + 1)
				end)
			end
			return v
		end)
		const c2b = Interfacer.Computed(function()
			return u2() * 2
		end)
		const e2 = Interfacer.Effect(function()
			const _ = c2a()
			const _ = c2b()
		end)
		flush()
		u2:Set(1)
		const w2 = env.warnings(flush)
		expect(
			#w2 >= 1 and string.find(w2[1], "unstable", 1, true) ~= nil,
			"untrack signal write inside computed at heapMin (n>1) triggers unstable guard"
		)
		e2:Destroy()
		c2a:Destroy()
		c2b:Destroy()
		u2:Destroy()

		-- 2. Self-disposing computed and effect when idx == last (DISPOSED_NSRC caught cleanly)
		const sdSig = Interfacer.Signal(0)
		local sdComp: any
		sdComp = Interfacer.Computed(function()
			const v = sdSig()
			if v > 0 then
				sdComp:Destroy()
			end
			return v
		end)
		const sdHold = Interfacer.Effect(function()
			const _ = sdComp()
		end)
		flush()
		sdSig:Set(1)
		flush()
		expect(sdComp:Peek() == nil, "self-disposing computed at idx==last reaps cleanly")
		sdHold:Destroy()

		const seSig = Interfacer.Signal(0)
		local seEff: any
		seEff = Interfacer.Effect(function()
			const v = seSig()
			if v > 0 then
				seEff:Destroy()
			end
		end)
		flush()
		seSig:Set(1)
		flush()
		seSig:Set(2)
		flush()
		expect(not Graph._internal.IsObserved(seSig), "self-disposing effect at idx==last reaps cleanly")
		sdSig:Destroy()
		seSig:Destroy()

		-- 4. Effect-subscribe cycle attribution in drain & reconcileEffect
		const ecGate = Interfacer.Signal(0)
		local ecA: any
		local ecB: any
		ecA = Interfacer.Computed(function()
			if ecGate() > 0 then
				return ecB() + 1
			end
			return 1
		end)
		ecB = Interfacer.Computed(function()
			return ecA() + 1
		end)
		const _ = ecB()
		ecGate:Set(1)
		const ecEff = Interfacer.Effect(function()
			const _ = ecA()
		end)
		const ecWarn = env.warnings(flush)
		expect(#ecWarn >= 1, "drain attributes initial effect-subscribe cycle cleanly")
		ecEff:Destroy()
		ecGate:Set(0)
		ecA:Destroy()
		ecB:Destroy()
		ecGate:Destroy()

		-- 5. 7-slot effects (0,1,2,6 srcs; grow/shrink) & ALL disposeChildren chained shapes + rollbackReconcileTail + defer=false + markList multi-obs
		const s0, s1, s2, s3, s4, s5, s6 =
			Interfacer.Signal(1),
			Interfacer.Signal(2),
			Interfacer.Signal(3),
			Interfacer.Signal(4),
			Interfacer.Signal(5),
			Interfacer.Signal(6),
			Interfacer.Signal(7)
		local effSeen = 0
		local deadCleanCount = 0
		local nestedEffRuns = 0
		local nestedScopeClean = 0
		local deadPlain: any
		local deadWithChild: any
		local cOne: any
		local cTwo: any
		local cZero: any
		local cChainMulti: any
		local extComp: any
		const scDispose = Interfacer.Scope(function()
			-- 0-source effect
			Interfacer.Effect(function()
				effSeen += 1
			end)
			-- Nested child scope (hits disposeOne branch in disposeChildren fast path)
			Interfacer.Scope(function()
				Interfacer.Cleanup(function()
					nestedScopeClean += 1
				end)
			end)
			-- Externally observed computed (hits disposeOne branch for observed child computed)
			extComp = Interfacer.Computed(function()
				return s5() + 10
			end)
			-- Unobserved (dead) computed without children
			deadPlain = Interfacer.Computed(function()
				return s1() + 5
			end)
			-- Unobserved (dead) computed WITH a child cleanup
			deadWithChild = Interfacer.Computed(function()
				Interfacer.Cleanup(function()
					deadCleanCount += 1
				end)
				return s2() + 5
			end)
			-- 1-source effect + 1-source chained computed + nested child effect (node[E_CHILDREN])
			cOne = Interfacer.Computed(function()
				return s1() + 1
			end)
			Interfacer.Effect(function()
				effSeen += cOne()
				Interfacer.Effect(function()
					nestedEffRuns += 1
					effSeen += s2()
				end)
			end)
			-- 1-source effect + 2-source chained computed (clearCompSrcs)
			cTwo = Interfacer.Computed(function()
				return s1() + s2()
			end)
			Interfacer.Effect(function()
				effSeen += cTwo()
			end)
			-- 1-source effect + 0-source chained computed
			cZero = Interfacer.Computed(function()
				return 42
			end)
			Interfacer.Effect(function()
				effSeen += cZero()
			end)
			-- Multi-source effect + chained computed + non-chained signal (disposeMultiEffect + disposeChained)
			cChainMulti = Interfacer.Computed(function()
				return s3() + s4()
			end)
			Interfacer.Effect(function()
				effSeen += s0() + cChainMulti()
			end)
			-- 6-source dynamic grow/shrink effect
			const wide = Interfacer.Computed(function()
				return s1() + s2() + s3() + s4() + s5() + s6()
			end)
			Interfacer.Effect(function()
				if s0() > 1 then
					effSeen += wide() + s1() + s2() + s3() + s4() + s5()
				else
					effSeen += wide()
				end
			end)
		end)
		local extVal = 0
		const extEff = Interfacer.Effect(function()
			extVal = extComp()
		end)
		sert.defer(function()
			extEff:Destroy()
		end)
		flush()
		expect(extVal == 16, "externally observed computed ran before disposeChildren")
		const _ = deadPlain()
		const _ = deadWithChild()
		s0:Set(2)
		flush()
		s0:Set(1)
		flush()
		scDispose:Destroy()
		extEff:Destroy()
		expect(
			deadCleanCount == 1
				and nestedScopeClean == 1
				and extComp:Peek() == nil
				and cOne:Peek() == nil
				and cTwo:Peek() == nil
				and cZero:Peek() == nil
				and cChainMulti:Peek() == nil
				and deadPlain:Peek() == nil
				and deadWithChild:Peek() == nil,
			"disposeChildren tears down chained/dead/external computeds and scopes cleanly"
		)
		const effSeenAfterDispose = effSeen
		const nestedRunsAfterDispose = nestedEffRuns
		s0:Set(10)
		s1:Set(11)
		s2:Set(12)
		s3:Set(13)
		s4:Set(14)
		s5:Set(15)
		s6:Set(16)
		flush()
		expect(
			effSeen == effSeenAfterDispose and nestedEffRuns == nestedRunsAfterDispose,
			"torn down effects and nested child effects do not re-run after disposeChildren"
		)
		s0:Set(1)
		s1:Set(2)
		s2:Set(3)
		s3:Set(4)
		s4:Set(5)
		s5:Set(6)
		s6:Set(7)
		expect(
			not Graph._internal.IsObserved(s0)
				and not Graph._internal.IsObserved(s1)
				and not Graph._internal.IsObserved(s3)
				and not Graph._internal.IsObserved(s6),
			"disposeChildren cleans 0/1/2/6-source effects and all chained computeds without leaks"
		)

		-- rollbackReconcileTail (nNew=6 diverging over nOld=6) + defer=false (multi-obs: 1 dirty + 1 effect) + markList (2+ obs)
		const mGate = Interfacer.Signal(0)
		const mHead = Interfacer.Signal(1)
		local cycY: any
		local tailComp: any
		tailComp = Interfacer.Computed(function()
			if mGate() == 0 then
				return s1() + s2() + s3()
			end
			return s1() + s4() + s5() + cycY()
		end)
		cycY = Interfacer.Computed(function()
			return tailComp() + 1
		end)
		const cycYTapped = Interfacer.Effect(function()
			pcall(cycY)
		end)
		const mMulti = Interfacer.Computed(function()
			return mHead() * 3
		end)
		const mObs1 = Interfacer.Computed(function()
			return mMulti() + 1
		end)
		local mObs2Runs = 0
		const mObsEff = Interfacer.Effect(function()
			mObs2Runs += 1
			const _ = mMulti()
			pcall(tailComp)
		end)
		const mObs1Tap = Interfacer.Effect(function()
			const _ = mObs1()
		end)
		flush()
		mHead:Set(99)
		const inEffMark = Interfacer.Effect(function()
			mHead:Set(100)
		end)
		flush()
		mHead:Set(2)
		flush() -- exercises defer=false on mMulti (mObs1 dirty + mObsEff clean/dirty mix)
		env.warnings(function()
			mGate:Set(1)
			flush() -- exercises rollbackReconcileTail
		end)
		mGate:Set(0)
		flush()
		expect(
			mObs2Runs >= 2 and tailComp:Peek() == 9,
			"rollbackReconcileTail and markList multi-observer paths succeed"
		)

		-- 6. Node API parity: call, get, peek, raw, read across live clean, dead clean, pull, hit, and miss
		const apiSig = Interfacer.Signal(10)
		const apiComp = Interfacer.Computed(function()
			return apiSig() * 2
		end)
		expect(apiComp() == 20 and apiComp:Get() == 20 and apiComp:Peek() == 20)
		expect(Interfacer.Raw(apiComp) == 20 and Interfacer.Read(apiComp) == 20)
		const apiReader = Interfacer.Effect(function()
			const _ = apiComp()
			const _ = apiComp:Get()
			const _ = Interfacer.Read(apiComp)
		end)
		flush()
		apiSig:Set(25)
		expect(apiComp() == 50 and apiComp:Get() == 50 and apiComp:Peek() == 50)
		expect(Interfacer.Raw(apiComp) == 50 and Interfacer.Read(apiComp) == 50)
		apiReader:Destroy()
		apiComp:Destroy()
		apiSig:Destroy()

		-- 7. rawFn, untrack(fn) self-cycle, and direct computed write markList (1-obs & N-obs, re==nil & re~=nil)
		const rawTrig = Interfacer.Signal(1)
		const rawHidden = Interfacer.Signal(10)
		local rawCleanCount = 0
		local rawCompRuns = 0
		const rawComp = Interfacer.Computed(function()
			rawCompRuns += 1
			const base = rawTrig()
			const h = Interfacer.Raw(function()
				Interfacer.Cleanup(function()
					rawCleanCount += 1
				end)
				return rawHidden()
			end)
			return base + h
		end)
		expect(rawComp() == 11 and rawCleanCount == 0)
		rawHidden:Set(20)
		expect(rawComp() == 11 and rawCompRuns == 1, "raw(fn) inside computed does not subscribe to hidden reads")
		rawTrig:Set(2)
		expect(
			rawComp() == 22 and rawCompRuns == 2 and rawCleanCount == 1,
			"raw(fn) cleanup attaches to computed and fires on recompute"
		)
		rawComp:Destroy()
		expect(rawCleanCount == 2, "raw(fn) cleanup fires on computed Destroy")

		-- live computed calling Interfacer.Raw(throwing) during stabilize(): pEval == nil -> rawFn sets evalNode = active
		const rawErrSig = Interfacer.Signal(1)
		local rawErrCleaned = 0
		const rawErrComp = Interfacer.Computed(function()
			const v = rawErrSig()
			Interfacer.Cleanup(function()
				rawErrCleaned += 1
			end)
			if v == 2 then
				Interfacer.Raw(function()
					error("raw stab boom", 0)
				end)
			end
			return v * 10
		end)
		local rawErrSeen = 0
		const rawErrEff = Interfacer.Effect(function()
			const ok, val = pcall(rawErrComp)
			if ok then
				rawErrSeen = val
			end
		end)
		flush()
		expect(rawErrSeen == 10, "live rawErrComp initial value")
		rawErrSig:Set(2)
		const rawErrWarns = env.warnings(flush)
		const okRawErr = pcall(rawErrComp.Peek, rawErrComp)
		expect(
			#rawErrWarns == 0 and not okRawErr and rawErrCleaned == 2,
			`raw(fn) throw during stabilize marks active computed ERRORED (warns={#rawErrWarns}, ok={okRawErr}, cleaned={rawErrCleaned})`
		)
		rawErrSig:Set(3)
		flush()
		expect(rawErrSeen == 30, "rawErrComp heals on recovery")
		rawErrEff:Destroy()
		rawErrComp:Destroy()
		rawErrSig:Destroy()

		-- withOwner inside computed with raw(fn): pSet == true preserves explicit owner
		local extClean = 0
		const extScope = Interfacer.Scope(function() end)
		const ownerPreserved = Interfacer.Computed(function()
			return Interfacer.WithOwner(extScope, function()
				return Interfacer.Raw(function()
					Interfacer.Cleanup(function()
						extClean += 1
					end)
					return 5
				end)
			end)
		end)
		expect(ownerPreserved() == 5 and extClean == 0)
		ownerPreserved:Destroy()
		expect(extClean == 0, "pSet == true inside raw(fn) kept external owner instead of attaching to computed")
		extScope:Destroy()
		expect(extClean == 1, "external owner cleanup fires on its Destroy")

		const suspTrig = Interfacer.Signal(1)
		local suspRawClean = 0
		local suspEffRuns = 0
		const suspEff = Interfacer.Effect(function()
			suspEffRuns += 1
			const _ = suspTrig()
			Interfacer.Untrack(function()
				Interfacer.Raw(function()
					Interfacer.Cleanup(function()
						suspRawClean += 1
					end)
					return rawHidden()
				end)
			end)
		end)
		flush()
		rawHidden:Set(30)
		flush()
		expect(suspEffRuns == 1 and suspRawClean == 0, "raw(fn) inside untrack(fn) skips subscription to hidden signal")
		suspTrig:Set(2)
		flush()
		expect(suspEffRuns == 2 and suspRawClean == 1, "raw(fn) inside untrack(fn) attaches cleanup to effect")
		suspEff:Destroy()
		expect(suspRawClean == 2, "raw(fn) untrack cleanup runs on Destroy")

		-- live computed calling Interfacer.Untrack(throwing) during stabilize(): pEval == nil -> sets evalNode = active
		const untrackErrSig = Interfacer.Signal(1)
		const untrackErrComp = Interfacer.Computed(function()
			const v = untrackErrSig()
			if v == 2 then
				Interfacer.Untrack(function()
					error("untrack stab boom", 0)
				end)
			end
			return v * 10
		end)
		local untrackErrSeen = 0
		const untrackErrEff = Interfacer.Effect(function()
			const ok, val = pcall(untrackErrComp)
			if ok then
				untrackErrSeen = val
			end
		end)
		flush()
		untrackErrSig:Set(2)
		const untrackErrWarns = env.warnings(flush)
		const okUntrackErr = pcall(untrackErrComp.Peek, untrackErrComp)
		expect(
			#untrackErrWarns == 0 and not okUntrackErr,
			`untrack(fn) throw during stabilize marks active computed ERRORED (warns={#untrackErrWarns}, ok={okUntrackErr})`
		)
		untrackErrSig:Set(3)
		flush()
		expect(untrackErrSeen == 30, "untrackErrComp heals on recovery")
		untrackErrEff:Destroy()
		untrackErrComp:Destroy()
		untrackErrSig:Destroy()

		-- Direct signal :set() on 1-observer and N-observer (outside effect & inside running effect)
		const dBase = Interfacer.Signal(1)
		local singleSeen = 0
		const singleObs = Interfacer.Effect(function()
			singleSeen = dBase()
		end)
		flush()
		dBase:Set(77)
		flush()
		expect(singleSeen == 77, "1-observer signal :set() notifies observer outside effect")

		const multiSig = Interfacer.Signal(3)
		local obsAVal, obsBVal = 0, 0
		const obsA = Interfacer.Effect(function()
			obsAVal = multiSig()
		end)
		const obsB = Interfacer.Effect(function()
			obsBVal = multiSig()
		end)
		flush()
		multiSig:Set(99)
		flush()
		expect(obsAVal == 99 and obsBVal == 99, "multi-observer signal :set() outside effect notifies all observers")

		local selfWriteRuns = 0
		const obsC = Interfacer.Effect(function()
			selfWriteRuns += 1
			const v = multiSig()
			if v == 99 then
				multiSig:Set(200)
			end
		end)
		flush()
		expect(
			obsAVal == 200 and obsBVal == 200 and selfWriteRuns == 2,
			"multi-observer signal :set() inside observing effect defers self and notifies siblings"
		)
		obsC:Destroy()
		obsB:Destroy()
		obsA:Destroy()
		multiSig:Destroy()
		singleObs:Destroy()
		dBase:Destroy()
		rawHidden:Destroy()
		rawTrig:Destroy()
		suspTrig:Destroy()

		-- 8. Additional targeted mutation killers: getMemo dirty slot hit, writeComputed on dirty computed,
		--    setSignal slow return value, runEffectNow self-requeue via :peek(), and trackSlow diverged dedup / nested divergence
		const mGate2 = Interfacer.Signal(1)
		const mSig2 = Interfacer.Signal(10)
		const mComp2 = Interfacer.Computed(function()
			return mSig2() * 2
		end)
		local mSeen2 = 0
		const mEff2 = Interfacer.Effect(function()
			if mGate2() == 2 then
				mSig2:Set(20)
			end
			mSeen2 = Interfacer.Read(mComp2)
		end)
		flush()
		expect(mSeen2 == 20, "Interfacer.Read(comp) initial read")
		mGate2:Set(2)
		flush()
		expect(mSeen2 == 40, "getMemo r[i]==node slot hit pulls dirty computed mid-run")
		mEff2:Destroy()

		-- Signal set slow path return value & read-only computed guard inside effect
		const wBase = Interfacer.Signal(1)
		const wComp: any = Interfacer.Computed(function()
			return math.abs(wBase()) * 2
		end)
		local wCallerRuns = 0
		const wTrig = Interfacer.Signal(0)
		const wCaller = Interfacer.Effect(function()
			wCallerRuns += 1
			if wTrig() > 0 then
				wBase:Set(9)
				expect(wBase:Set(9) == 9, "setSignal slow path returns written value")
				expect(wComp.Set == nil, "computed does not expose :set")
			end
		end)
		flush()
		wTrig:Set(1)
		flush()
		wBase:Set(10)
		flush()
		expect(wCallerRuns == 2, "signal write inside effect does not subscribe caller")
		wCaller:Destroy()
		wComp:Destroy()
		wTrig:Destroy()
		wBase:Destroy()
		mComp2:Destroy()
		mSig2:Destroy()
		mGate2:Destroy()

		-- runEffectNow self-requeue via e:peek()
		const rSig = Interfacer.Signal(1)
		local rRuns = 0
		local rEff: any
		rEff = Interfacer.Effect(function()
			rRuns += 1
			const v = rSig()
			if v == 1 then
				rSig:Set(2)
			end
		end)
		rEff:Peek()
		flush()
		expect(rRuns == 2, "runEffectNow synchronous :peek() self-requeues on write-after-read")
		rEff:Destroy()
		rSig:Destroy()

		-- trackSlow diverged dedup & nested divergence (freeNew == nil)
		const divGate = Interfacer.Signal(false)
		const divA = Interfacer.Signal(1)
		const divB = Interfacer.Signal(2)
		const divC = Interfacer.Signal(3)
		const innerDiv = Interfacer.Computed(function()
			if not divGate() then
				return divA()
			end
			return divC() + divC()
		end)
		const outerDiv = Interfacer.Computed(function()
			if not divGate() then
				return divA()
			end
			const _ = divB() + divB()
			return Interfacer.Raw(innerDiv)
		end)
		const outerDivTap = Interfacer.Effect(function()
			const _ = outerDiv()
		end)
		const innerDivTap = Interfacer.Effect(function()
			const _ = innerDiv()
		end)
		flush()
		divGate:Set(true)
		flush()
		divC:Set(10)
		flush()
		expect(
			(divB :: any)[1][4] == 1 and (divC :: any)[1][4] == 1 and innerDiv:Peek() == 20 and outerDiv:Peek() == 6,
			"trackSlow dedupes post-divergence reads and handles nested divergence when freeNew is nil"
		)
		innerDivTap:Destroy()
		outerDivTap:Destroy()
		outerDiv:Destroy()
		innerDiv:Destroy()
		divC:Destroy()
		divB:Destroy()
		divA:Destroy()
		divGate:Destroy()

		-- 9. updateNode (:update()), wrapComputedEquals stabilize error attribution, and runEffectNow (:peek()) edge paths
		const uTbl = { Count = 1 }
		const uSig = Interfacer.Signal(uTbl)
		local uCompReads = 0
		const uDead = Interfacer.Computed(function()
			uCompReads += 1
			return uSig().Count
		end)
		local uDeadDownRuns = 0
		const uDeadDown = Interfacer.Computed(function()
			uDeadDownRuns += 1
			return uDead() * 10
		end)
		expect(uDeadDown() == 10 and uCompReads == 1 and uDeadDownRuns == 1, "baseline dead computed chain")

		-- Signal :update() inside running effect and inside computed that already read uSig
		local uSelfEffRuns = 0
		const uSelfEff = Interfacer.Effect(function()
			uSelfEffRuns += 1
			const _ = uSig()
			if uSelfEffRuns == 1 then
				uTbl.Count = 2
				uSig:Update()
			end
		end)
		flush()
		expect(uSelfEffRuns == 2, "signal :update() inside running effect requeues via markSelf")
		uSelfEff:Destroy()

		const uNoopEff = Interfacer.Effect(function() end)
		const uNoopScope = Interfacer.Scope(function() end)
		uNoopEff:Update()
		uNoopScope:Update()
		uNoopEff:Destroy()
		uNoopScope:Destroy()
		uDeadDown:Destroy()
		uDead:Destroy()
		uSig:Destroy()

		-- wrapComputedEquals throwing error during stabilize() marks computed ERRORED cleanly
		const eqErrSig = Interfacer.Signal(1)
		const eqErrComp = Interfacer.Computed(function()
			return eqErrSig() * 10
		end, function(prev, nxt)
			if nxt == 20 then
				error("stab-eq-boom", 0)
			end
			return prev == nxt
		end)
		local eqErrOk, eqErrSeen = true, 0
		const eqErrEff = Interfacer.Effect(function()
			eqErrOk, eqErrSeen = pcall(eqErrComp)
		end)
		sert.defer(function()
			eqErrEff:Destroy()
			eqErrComp:Destroy()
			eqErrSig:Destroy()
		end)
		flush()
		expect(eqErrOk and eqErrSeen == 10, "baseline eqErrComp")
		eqErrSig:Set(2)
		env.warnings(flush)
		const peekOk = pcall(eqErrComp.Peek, eqErrComp)
		expect(not peekOk and not eqErrOk, "wrapComputedEquals error during stabilize marks computed ERRORED")
		eqErrSig:Set(3)
		flush()
		expect(eqErrOk and eqErrSeen == 30, "eqErrComp heals cleanly on recovery")
		eqErrEff:Destroy()
		eqErrComp:Destroy()
		eqErrSig:Destroy()

		-- runEffectNow (:peek()) refreshes dirty computed dep and handles self-destruction mid-run
		const rnSrc = Interfacer.Signal(1)
		const rnComp = Interfacer.Computed(function()
			return rnSrc() * 3
		end)
		local rnVal = 0
		local rnClean = 0
		local rnEff: any
		rnEff = Interfacer.Effect(function()
			Interfacer.Cleanup(function()
				rnClean += 1
			end)
			rnVal = rnComp()
			if rnVal == 9 then
				rnEff:Destroy()
			end
		end)
		flush()
		rnSrc:Set(3) -- rnComp is dirty before rnEff:peek()
		rnEff:Peek() -- runEffectNow refreshes rnComp -> 9 and rnEff destroys itself mid-run!
		expect(
			rnVal == 9 and rnClean == 2 and not Graph._internal.IsObserved(rnSrc),
			"runEffectNow refreshes dep and self-disposes"
		)
		rnComp:Destroy()
		rnSrc:Destroy()

		inEffMark:Destroy()
		mObs1Tap:Destroy()
		mObsEff:Destroy()
		mObs1:Destroy()
		mMulti:Destroy()
		cycYTapped:Destroy()
		cycY:Destroy()
		tailComp:Destroy()
		mHead:Destroy()
		mGate:Destroy()
		s0:Destroy()
		s1:Destroy()
		s2:Destroy()
		s3:Destroy()
		s4:Destroy()
		s5:Destroy()
		s6:Destroy()
	end
)

test("runEffectNow · clean skip, ownership, cleanup order, nested outerFrame & dep reconciliation", function()
	const nodes: { any } = {}
	const function trackNode<T>(x: T): T
		table.insert(nodes, x)
		return x
	end
	sert.defer(function()
		for i = #nodes, 1, -1 do
			(nodes[i] :: any):Destroy()
		end
	end)

	-- 1. Clean e:peek() while unrelated computed is dirty before flush must NOT run e
	const unSig = trackNode(Interfacer.Signal(1))
	const unComp = trackNode(Interfacer.Computed(function()
		return unSig() * 2
	end))
	const unObs = trackNode(Interfacer.Effect(function()
		const _ = unComp()
	end))
	const cSig = trackNode(Interfacer.Signal(10))
	local cRuns = 0
	const cEff = trackNode(Interfacer.Effect(function()
		cRuns += 1
		const _ = cSig()
	end))
	flush()
	expect(cRuns == 1, "baseline clean effect run count")
	unSig:Set(2) -- leaves heapMin ~= INF while entering peek() -> pullValue calls runEffectNow(cEff)
	cEff:Peek()
	expect(cRuns == 1 and unComp() == 4, "clean effect peek() during batch with unrelated dirty computed skips re-run")
	flush()
	unObs:Destroy()

	-- 2. e:peek() inside Interfacer.WithOwner(extOwner): prior cleanup fires BEFORE body, child owned by e, post-peek child by extOwner
	const ownSig = trackNode(Interfacer.Signal(1))
	const phaseLog = {}
	local ownChildClean = 0
	local extChildClean = 0
	const ownEff = trackNode(Interfacer.Effect(function()
		const v = ownSig()
		Interfacer.Cleanup(function()
			table.insert(phaseLog, "cleanup:" .. v)
		end)
		const innerC = Interfacer.Computed(function()
			Interfacer.Cleanup(function()
				ownChildClean += 1
			end)
			return v * 3
		end)
		const _ = innerC()
		table.insert(phaseLog, "body:" .. v)
	end))
	flush()
	expect(#phaseLog == 1 and phaseLog[1] == "body:1", "initial run logged body")
	table.clear(phaseLog)
	ownSig:Set(2)
	const extOwner = trackNode(Interfacer.Scope(function() end))
	Interfacer.WithOwner(extOwner, function()
		ownEff:Peek()
		const postC = Interfacer.Computed(function()
			Interfacer.Cleanup(function()
				extChildClean += 1
			end)
			return 99
		end)
		const _ = postC()
		Interfacer.Cleanup(function()
			extChildClean += 1
		end)
	end)
	expect(
		#phaseLog == 2 and phaseLog[1] == "cleanup:1" and phaseLog[2] == "body:2",
		"runEffectNow disposes prior children/cleanups before running new body"
	)
	expect(ownChildClean == 1 and extChildClean == 0, "prior e-owned child disposed; new extOwner items alive")
	extOwner:Destroy()
	expect(ownChildClean == 1 and extChildClean == 2, "extOwner disposed post-peek child/cleanup, NOT e's owned child")
	ownEff:Destroy()
	expect(ownChildClean == 2, "e:Destroy() disposed e's own child")

	-- 3a. Nested e2:peek() inside running e1 preserves selfWritten when inner effect doesn't write
	const s1 = trackNode(Interfacer.Signal(0))
	const s2 = trackNode(Interfacer.Signal(10))
	local e2Runs = 0
	local e2Seen = 0
	const e2 = trackNode(Interfacer.Effect(function()
		e2Runs += 1
		e2Seen = s2()
	end))
	local e1Runs = 0
	local e1Seen = 0
	const e1 = trackNode(Interfacer.Effect(function()
		e1Runs += 1
		const v = s1()
		e1Seen = v
		if v == 2 then
			s1:Set(3)
			s2:Set(20)
			e2:Peek()
		end
	end))
	flush()
	expect(e1Runs == 1 and e2Runs == 1 and e2Seen == 10, "nested test baseline")
	s1:Set(2)
	flush()
	expect(e1Runs == 3 and e1Seen == 3 and e2Runs == 2 and e2Seen == 20, "outer selfWritten survived nested e2:peek()")

	-- 3b. Nested e2b:peek() writes e1b's source -> outerFrame.written requeues e1b; subsequent top-level e3:peek() still works
	const b1 = trackNode(Interfacer.Signal(1))
	const b2 = trackNode(Interfacer.Signal(1))
	const e2b = trackNode(Interfacer.Effect(function()
		const x = b2()
		if x == 10 then
			b1:Set(3)
		end
	end))
	local b1Runs, b1Seen = 0, 0
	const e1b = trackNode(Interfacer.Effect(function()
		b1Runs += 1
		b1Seen = b1()
		if b1Seen == 2 then
			b2:Set(10)
			e2b:Peek()
		end
	end))
	flush()
	b1:Set(2)
	flush()
	expect(b1Runs == 3 and b1Seen == 3, "outerFrame.written requeued outer effect after nested e2b:peek()")

	const s3 = trackNode(Interfacer.Signal(0))
	local s3Runs, s3Seen = 0, 0
	const e3 = trackNode(Interfacer.Effect(function()
		s3Runs += 1
		s3Seen = s3()
		if s3Seen == 1 then
			s3:Set(2)
		end
	end))
	flush()
	s3:Set(1)
	e3:Peek()
	flush()
	expect(s3Runs == 3 and s3Seen == 2, "top-level e3:peek() after nested frame unwinds noEffect cleanly")

	e1b:Destroy()
	e2b:Destroy()
	e3:Destroy()
	e1:Destroy()
	e2:Destroy()
	cEff:Destroy()
end)

test("updateNode · signal update, self-marking and downstream invalidation", function()
	const nodes: { any } = {}
	const function trackNode<T>(x: T): T
		table.insert(nodes, x)
		return x
	end
	sert.defer(function()
		for i = #nodes, 1, -1 do
			(nodes[i] :: any):Destroy()
		end
	end)

	const src = trackNode(Interfacer.Signal({ v = 1 }))
	local obsRuns = 0
	const comp = trackNode(Interfacer.Computed(function()
		return src().v * 10
	end))
	local keepCompSeen = 0
	const keepEff = trackNode(Interfacer.Effect(function()
		obsRuns += 1
		keepCompSeen = comp()
	end))
	flush()
	expect(keepCompSeen == 10 and obsRuns == 1, "baseline signal update")

	src:Peek().v = 2
	src:Update()
	flush()
	expect(keepCompSeen == 20 and obsRuns == 2, "signal:update() invalidates downstream observers")

	const sGate = trackNode(Interfacer.Signal(false))
	const sBox = trackNode(Interfacer.Signal({ n = 1 }))
	local selfRuns = 0
	const selfComp = trackNode(Interfacer.Computed(function()
		selfRuns += 1
		const v = sBox().n
		if sGate() then
			sGate:Set(false)
			sBox:Peek().n = 2
			sBox:Update()
		end
		return v
	end))
	const selfEff = trackNode(Interfacer.Effect(function()
		const _ = selfComp()
	end))
	flush()
	expect(selfRuns == 1, "baseline selfComp")
	sGate:Set(true)
	flush()
	expect(selfRuns == 3 and selfComp:Peek() == 2, "signal:update() inside computed marks self")

	keepEff:Destroy()
	selfEff:Destroy()
end)

test("stabilize DEFERRED · single/multi-observer defer, clean/effect no-defer, and pull reset", function()
	const nodes: { any } = {}
	const function trackNode<T>(x: T): T
		table.insert(nodes, x)
		return x
	end
	sert.defer(function()
		for i = #nodes, 1, -1 do
			(nodes[i] :: any):Destroy()
		end
	end)

	const cond = trackNode(Interfacer.Signal(true))
	const x = trackNode(Interfacer.Signal(1))
	local midRuns = 0
	const mid = trackNode(Interfacer.Computed(function()
		midRuns += 1
		return x() * 10
	end))

	-- Drop mid once & re-subscribe so mid[CHILDREN] == nil
	const obs1 = trackNode(Interfacer.Computed(function()
		return if cond() then mid() else 0
	end))
	const obs2 = trackNode(Interfacer.Computed(function()
		return if cond() then mid() + 1 else 1
	end))
	const obsClean = trackNode(Interfacer.Computed(function()
		return mid() * 2
	end))
	const enableClean = trackNode(Interfacer.Signal(false))
	const e1 = trackNode(Interfacer.Effect(function()
		const _ = obs1()
	end))
	const e2 = trackNode(Interfacer.Effect(function()
		const _ = obs2()
	end))
	local cleanSeen = 0
	const eClean = trackNode(Interfacer.Effect(function()
		if enableClean() then
			cleanSeen = obsClean()
		end
	end))
	flush()
	expect(midRuns == 1, "initial midRuns")

	cond:Set(false)
	flush() -- obs1 & obs2 drop mid -> mid[CHILDREN] = nil
	cond:Set(true)
	flush() -- re-subscribe obs1 & obs2 (x unchanged so mid stayed cached); mid[CHILDREN] == nil
	expect(midRuns == 1, "re-subscribed mid after drop")

	-- Case A: multi-observer (obs1, obs2) both dirty computeds, neither reads mid when cond == false -> mid defers!
	cond:Set(false)
	x:Set(2)
	flush()
	expect(midRuns == 1, "Case A: 2 dirty computed observers allow mid to DEFER cleanly")

	-- Re-subscribe for Case B (obs1 dirty, obsClean clean computed)
	cond:Set(true)
	enableClean:Set(true)
	flush()
	expect(midRuns == 2 and cleanSeen == 40, "Case B baseline")

	cond:Set(false)
	x:Set(3)
	flush()
	expect(midRuns == 3 and cleanSeen == 60, "Case B: clean computed observer prevents DEFER")

	-- Case C1: 2 observers where obs[OBS1] is computed (dirty) and obs[OBS1+1] is dirty effect reading cond + mid:peek()
	enableClean:Set(false)
	cond:Set(false)
	e2:Destroy()
	flush() -- mid is now dead, mid[CHILDREN] == nil
	cond:Set(true)
	flush() -- obs1 is sole observer (obs[OBS1])
	local cEffSeen = 0
	const obsEff = trackNode(Interfacer.Effect(function()
		const c = cond()
		if c then
			cEffSeen = mid()
		else
			cEffSeen = mid:Peek()
		end
	end))
	flush()
	expect(midRuns == 3 and cEffSeen == 30, "Case C1 baseline")

	cond:Set(false)
	x:Set(4)
	flush()
	expect(
		midRuns == 4 and cEffSeen == 40,
		"Case C1: dirty effect as 2nd observer prevents DEFER so mid computes before effect runs"
	)

	-- Case C2: single observer is dirty effect (o1[HEIGHT] == INF) -> must NOT defer
	obsEff:Destroy()
	const s2Cond = trackNode(Interfacer.Signal(true))
	const s2x = trackNode(Interfacer.Signal(1))
	local s2MidRuns = 0
	const s2Mid = trackNode(Interfacer.Computed(function()
		s2MidRuns += 1
		return s2x() * 10
	end))
	local sEffSeen = 0
	const sDropEff = trackNode(Interfacer.Effect(function()
		if s2Cond() then
			const _ = s2Mid()
		end
	end))
	flush()
	s2Cond:Set(false)
	flush() -- drop s2Mid -> s2Mid[CHILDREN] = nil
	sDropEff:Destroy()
	s2Cond:Set(true)
	const singleEff = trackNode(Interfacer.Effect(function()
		if s2Cond() then
			sEffSeen = s2Mid()
		else
			sEffSeen = s2Mid:Peek()
		end
	end))
	flush()
	expect(s2MidRuns == 1 and sEffSeen == 10, "Case C2 baseline")
	s2Cond:Set(false)
	s2x:Set(5)
	flush()
	expect(s2MidRuns == 2 and sEffSeen == 50, "Case C2: single dirty effect observer prevents DEFER")
	singleEff:Destroy()

	-- Case D: pull(DEFERRED) resets mid[CHILDREN] = false so subsequent batch evaluates eagerly
	const pCond = trackNode(Interfacer.Signal(true))
	const px = trackNode(Interfacer.Signal(1))
	local pMidRuns = 0
	const pMid = trackNode(Interfacer.Computed(function()
		pMidRuns += 1
		return px() * 10
	end))
	local pObsSeen = 0
	const pObs = trackNode(Interfacer.Computed(function()
		return if pCond() then pMid() else -1
	end))
	const pEff = trackNode(Interfacer.Effect(function()
		pObsSeen = pObs()
	end))
	flush()
	pCond:Set(false)
	flush() -- drop -> pMid[CHILDREN] = nil
	pCond:Set(true)
	flush() -- pMidRuns == 1
	expect(pMidRuns == 1 and pObsSeen == 10, "Case D baseline")

	-- Batch 1: dirties pObs + px while pCond stays true -> pMid defers, pObs pulls pMid resetting CHILDREN = false
	const trigPull = trackNode(Interfacer.Signal(0))
	const pObs2 = trackNode(Interfacer.Computed(function()
		const _ = trigPull()
		return if pCond() then pMid() else -1
	end))
	e1:Destroy()
	pEff:Destroy()
	const pEff2 = trackNode(Interfacer.Effect(function()
		pObsSeen = pObs2()
	end))
	flush()
	trigPull:Set(1)
	px:Set(2)
	flush()
	expect(pMidRuns == 2 and pObsSeen == 20, "Case D Batch 1 pulled deferred pMid")
	-- Batch 2: pCond false + px changed -> because Batch 1's pull reset CHILDREN = false, pMid now runs eagerly!
	pCond:Set(false)
	px:Set(3)
	flush()
	expect(pMidRuns == 3 and pObsSeen == -1, "Case D Batch 2 ran pMid eagerly after pull cleared nil predictor")

	pEff2:Destroy()
	eClean:Destroy()
end)

test("stabilize self-dispose · cleanup of curNew, curNode, VALUE and reap", function()
	const hookLog = {}
	local reactiveInHook = false
	const s1 = Interfacer.Signal(1)
	const s2 = Interfacer.Signal(10)
	const sibSig = Interfacer.Signal(1)
	local c: any = nil
	local cEff: any = nil
	local sibVal = 0
	local sibEff: any = nil
	sert.defer(function()
		if sibEff then
			sibEff:Destroy()
		end
		if cEff then
			cEff:Destroy()
		end
		if c then
			c:Destroy()
		end
		sibSig:Destroy()
		s1:Destroy()
		s2:Destroy()
	end)

	s1:OnUnobserved(function()
		reactiveInHook = Interfacer.IsTracking()
		table.insert(hookLog, "off")
	end)
	c = Interfacer.Computed(function()
		const v = s1()
		if v == 2 then
			const _ = s2() -- diverges curNew ~= nil
			c:Destroy()
			return "never"
		end
		return "secret"
	end)
	const sib = Interfacer.Computed(function()
		return sibSig() * 7
	end)
	cEff = Interfacer.Effect(function()
		pcall(c)
	end)
	sibEff = Interfacer.Effect(function()
		sibVal = sib()
	end)
	flush()
	expect(c:Peek() == "secret" and sibVal == 7 and Graph._internal.IsObserved(s1), "self-dispose baseline")

	s1:Set(2)
	sibSig:Set(2)
	flush()
	expect(c:Peek() == nil, "self-disposed computed cleared VALUE to nil")
	expect(not Graph._internal.IsObserved(s1) and #hookLog == 1, "self-disposed computed reaped source subscriptions")
	expect(not reactiveInHook, "unobserved hook ran with curNode cleared")
	expect(sibVal == 14, "sibling computed ran cleanly after c self-disposed")

	-- Confirm curNew did not leak into subsequent computed evaluation
	sibSig:Set(3)
	flush()
	expect(sibVal == 21 and Graph._internal.IsObserved(sibSig), "curNew was cleared after self-dispose")
	sib:Destroy()
end)

test("error healing · finishErrored, unfail, healed, stabilizeSameSlow and runComputed", function()
	const nodes: { any } = {}
	const function trackNode<T>(x: T): T
		table.insert(nodes, x)
		return x
	end
	sert.defer(function()
		for i = #nodes, 1, -1 do
			(nodes[i] :: any):Destroy()
		end
	end)

	-- 1. Live computed: value 10 -> throws on 0 -> throws again on -1 -> heals to SAME value 10 on 1
	const s = trackNode(Interfacer.Signal(1))
	const c = trackNode(Interfacer.Computed(function()
		const v = s()
		if v <= 0 then
			error("boom-" .. v, 0)
		end
		return 10
	end))
	local dRuns, dVal, dOk = 0, 0, true
	const d = trackNode(Interfacer.Computed(function()
		dRuns += 1
		return c() + 1
	end))
	const e = trackNode(Interfacer.Effect(function()
		dOk, dVal = pcall(d)
	end))
	flush()
	expect(dOk and dVal == 11 and dRuns == 1, "live heal baseline")

	s:Set(0)
	env.warnings(flush)
	expect(not dOk, "first error propagated")

	s:Set(-1) -- throws a second time while already in failed[]
	env.warnings(flush)
	expect(not dOk, "second error updated failed[node] epoch without double-counting nFailed")

	s:Set(1) -- returns 10 (identical to pre-error cached VALUE!) -> unfail() + healed()
	flush()
	expect(dOk and dVal == 11 and dRuns == 4, "live computed healed downstream back to 11 with same value")

	-- 2. Dead computed fails twice then heals to same value 10
	const ds = trackNode(Interfacer.Signal(1))
	const dc = trackNode(Interfacer.Computed(function()
		if ds() <= 0 then
			error("dead-boom", 0)
		end
		return 10
	end))
	local ddRuns = 0
	const dd = trackNode(Interfacer.Computed(function()
		ddRuns += 1
		return dc() + 5
	end))
	expect(dd() == 15 and ddRuns == 1, "dead heal baseline")
	ds:Set(0)
	expectError(function()
		dd()
	end, "dead-boom")
	ds:Set(-1)
	expectError(function()
		dd()
	end, "dead-boom")
	ds:Set(1)
	expect(dd() == 15 and ddRuns == 4, "dead computed healed dead downstream back to 15")

	-- 3. Recover to DIFFERENT value leaves failed entry stale; next same-value run must NOT spuriously heal
	-- Keep another errored computed live so nFailed > 0 during the check!
	const otherS = trackNode(Interfacer.Signal(0))
	const otherErr = trackNode(Interfacer.Computed(function()
		if otherS() == 0 then
			error("other-err", 0)
		end
		return 99
	end))
	local otherOk, otherVal = true, 0
	const otherEff = trackNode(Interfacer.Effect(function()
		otherOk, otherVal = pcall(otherErr)
	end))
	env.warnings(flush)
	expect(not otherOk, "otherErr active so nFailed > 0")

	const s2 = trackNode(Interfacer.Signal(1))
	const c2 = trackNode(Interfacer.Computed(function()
		const v = s2()
		if v == 0 then
			error("c2-boom", 0)
		end
		return if v == 1 then 10 else 20
	end))
	local c2DownRuns, c2Seen, c2Ok = 0, 0, true
	const c2Down = trackNode(Interfacer.Computed(function()
		c2DownRuns += 1
		return c2() + 100
	end))
	const c2Eff = trackNode(Interfacer.Effect(function()
		c2Ok, c2Seen = pcall(c2Down)
	end))
	flush()
	expect(c2Ok and c2Seen == 110 and c2DownRuns == 1, "c2 baseline")
	s2:Set(0)
	env.warnings(flush)
	expect(not c2Ok, "c2 errored")
	s2:Set(2) -- recovers to DIFFERENT value 20
	flush()
	expect(c2Ok and c2Seen == 120 and c2DownRuns == 3, "c2 recovered to different value")
	s2:Set(3) -- recomputes to 20 again while nFailed > 0 -> unfail returns false (at ~= CHANGED)
	flush()
	expect(c2DownRuns == 3 and c2Seen == 120, "stale failed[c2] did not spuriously re-trigger c2Down")

	-- otherErr heals afterwards -> verifies nFailed wasn't corrupted when c2 unfailed
	otherS:Set(1)
	flush()
	expect(otherOk and otherVal == 99, "otherErr healed cleanly with slowCommit preserved")

	-- 4. FORCE_COMMIT computed (equals = allowSame) fails then heals to same value 42 via stabilizeSameSlow -> unfail
	const fs = trackNode(Interfacer.Signal(1))
	local allowSame = false
	const fc = trackNode(Interfacer.Computed(function()
		if fs() == 0 then
			error("fc-boom", 0)
		end
		return 42
	end, function()
		return allowSame
	end))
	local fcDownRuns, fcOk, fcVal = 0, true, 0
	const fcDown = trackNode(Interfacer.Computed(function()
		fcDownRuns += 1
		return fc() + 1
	end))
	const fcEff = trackNode(Interfacer.Effect(function()
		fcOk, fcVal = pcall(fcDown)
	end))
	flush()
	expect(fcOk and fcVal == 43 and fcDownRuns == 1, "fc baseline")
	fs:Set(0)
	env.warnings(flush)
	expect(not fcOk, "fc errored")
	fs:Set(1) -- recovers to 42 with allowSame = false -> FORCE_COMMIT path calls unfail() & clears failed[fc]
	flush()
	expect(fcOk and fcVal == 43 and fcDownRuns == 3, "fc healed via FORCE_COMMIT")
	const prevDown = fcDownRuns
	allowSame = true
	fs:Set(2) -- equals=true returns 42 -> must NOT spuriously heal again
	flush()
	expect(fcDownRuns == prevDown, "FORCE_COMMIT unfail removed failed[fc] cleanly")

	-- 5. NaN SAME_VALUE computed fails then recovers to NaN -> stabilizes via stabilizeSameSlow & heals
	const ns = trackNode(Interfacer.Signal(1))
	const nc = trackNode(Interfacer.Computed(function()
		if ns() == 0 then
			error("nan-boom", 0)
		end
		return 0 / 0
	end, function(a, b)
		return (a ~= a and b ~= b) or a == b
	end))
	local ncOk, ncIsNaN, ncRuns = true, false, 0
	const ncEff = trackNode(Interfacer.Effect(function()
		ncRuns += 1
		const ok, v = pcall(nc)
		ncOk = ok
		ncIsNaN = ok and v ~= v
	end))
	flush()
	expect(ncOk and ncIsNaN and ncRuns == 1, "NaN heal baseline")
	ns:Set(0)
	env.warnings(flush)
	expect(not ncOk, "NaN computed errored")
	ns:Set(1)
	flush()
	expect(ncOk and ncIsNaN and ncRuns == 3, "NaN computed healed through stabilizeSameSlow")

	e:Destroy()
	otherEff:Destroy()
	c2Eff:Destroy()
	fcEff:Destroy()
	ncEff:Destroy()
end)

test("notifyObservers · single and multi-observer with and without runningEffect", function()
	const nodes: { any } = {}
	const function trackNode<T>(x: T): T
		table.insert(nodes, x)
		return x
	end
	sert.defer(function()
		for i = #nodes, 1, -1 do
			(nodes[i] :: any):Destroy()
		end
	end)

	-- 1. Single observer effect: untrack-peek dirty computed mid-effect BEFORE reading it -> deferSelf skips
	const s = trackNode(Interfacer.Signal(1))
	const c = trackNode(Interfacer.Computed(function()
		return s() * 2
	end))
	const t1 = trackNode(Interfacer.Signal(0))
	local eRuns, eSeen = 0, 0
	const e = trackNode(Interfacer.Effect(function()
		eRuns += 1
		if t1() == 1 then
			untrack(function()
				s:Set(2)
				const _ = c:Peek() -- notifyObservers(e, c) with x == e, readThisRun == false
			end)
			eSeen = 100
			return
		end
		eSeen = c()
	end))
	flush()
	expect(eRuns == 1 and eSeen == 2, "single observer baseline subscribed to c")
	t1:Set(1)
	flush()
	expect(
		eRuns == 2 and eSeen == 100 and c:Peek() == 4,
		"single observer untrack-peek before read did not self-requeue"
	)

	-- 2. Two observers o1, o2 with runningEffect == nil: pulling c inside o1 notifies o2 WITHOUT marking o1
	const s2 = trackNode(Interfacer.Signal(1))
	const c2 = trackNode(Interfacer.Computed(function()
		return s2() * 10
	end))
	const trig = trackNode(Interfacer.Signal(0))
	local o1Runs, o2Runs, o2Seen = 0, 0, 0
	const o1 = trackNode(Interfacer.Computed(function()
		o1Runs += 1
		const t = trig()
		if t == 1 then
			s2:Set(2)
			return c2:Peek()
		elseif t == 2 then
			return Interfacer.Raw(function()
				s2:Set(3)
				return c2:Peek()
			end)
		end
		return c2()
	end))
	const o2 = trackNode(Interfacer.Computed(function()
		o2Runs += 1
		return c2() + 1
	end))
	const eo1 = trackNode(Interfacer.Effect(function()
		const _ = o1()
	end))
	const eo2 = trackNode(Interfacer.Effect(function()
		o2Seen = o2()
	end))
	flush()
	expect(o1Runs == 1 and o2Runs == 1 and o2Seen == 11, "multi-observer no-effect baseline")

	trig:Set(1) -- inside o1 during stabilize(): curNode == o1, evalNode == o1, runningEffect == nil
	flush()
	expect(o1Runs == 2 and o2Runs == 2 and o2Seen == 21, "notifyObservers marked o2 but did not re-dirty curNode o1")

	trig:Set(2) -- inside Interfacer.Raw in o1: curNode == nil, evalNode == o1, runningEffect == nil
	flush()
	expect(o1Runs == 3 and o2Runs == 3 and o2Seen == 31, "notifyObservers marked o2 but did not re-dirty evalNode o1")

	-- 3. Two observers (eff, obsB) with runningEffect ~= nil: untrack-peek inside eff notifies obsB without self-requeue
	const ms = trackNode(Interfacer.Signal(1))
	const mc = trackNode(Interfacer.Computed(function()
		return ms() * 5
	end))
	const mt = trackNode(Interfacer.Signal(0))
	local obsBSeen = 0
	const obsB = trackNode(Interfacer.Effect(function()
		obsBSeen = mc()
	end))
	local effRuns = 0
	const eff = trackNode(Interfacer.Effect(function()
		effRuns += 1
		if mt() == 1 then
			untrack(function()
				ms:Set(2)
				const _ = mc:Peek()
			end)
			return
		end
		const _ = mc()
	end))
	flush()
	expect(effRuns == 1 and obsBSeen == 5, "multi-observer baseline subscribed both obsB and eff")
	mt:Set(1)
	flush()
	expect(effRuns == 2 and obsBSeen == 10, "multi-observer with runningEffect marked obsB without self-requeue")

	e:Destroy()
	eo1:Destroy()
	eo2:Destroy()
	obsB:Destroy()
	eff:Destroy()
end)

test("ownSlow, reconcileEffect, rawFn & wrapComputedEquals evalNode", function()
	const nodes: { any } = {}
	const function trackNode<T>(x: T): T
		table.insert(nodes, x)
		return x
	end
	sert.defer(function()
		for i = #nodes, 1, -1 do
			(nodes[i] :: any):Destroy()
		end
	end)

	const ctx = Interfacer.Context("default")

	-- 1. ownSlow effect wrapper creates child under ctxA outside ctxA & preserves caller ctxB across e:peek() and c:peek()
	const effSig = trackNode(Interfacer.Signal(1))
	local effChildCtx = ""
	local ctxEff: any = nil
	local ctxComp: any = nil
	ctx:Provide("ctxA", function()
		-- Signal with 2 observers inside ctx (tests L2742 h and h ~= SCOPE)
		const s = trackNode(Interfacer.Signal(42))
		const c1 = trackNode(Interfacer.Computed(function()
			return s()
		end))
		expect(c1() == 42, "signal created inside ctx reads properly")

		ctxEff = trackNode(Interfacer.Effect(function()
			const _ = effSig()
			const child = trackNode(Interfacer.Computed(function()
				effChildCtx = ctx:Get()
				return 1
			end))
			child()
		end))
		ctxComp = trackNode(Interfacer.Computed(function()
			const _ = effSig()
			return ctx:Get()
		end))
	end)
	flush()
	expect(effChildCtx == "ctxA", "initial effect body saw ctxA")
	effSig:Set(2)
	flush()
	expect(effChildCtx == "ctxA", "re-run outside provide restored ctxA and ownExtra so child saw ctxA")

	ctx:Provide("ctxB", function()
		effSig:Set(3)
		ctxEff:Peek()
		expect(ctx:Get() == "ctxB", "after ctxEff:peek() outer ctxB was restored")
		const innerCheck = trackNode(Interfacer.Computed(function()
			return ctx:Get()
		end))
		expect(innerCheck() == "ctxB", "ownExtra after ctxEff:peek() remains true inside ctxB")

		effSig:Set(4)
		expect(ctxComp:Peek() == "ctxA" and ctx:Get() == "ctxB", "ctxComp:peek() ran in ctxA and restored ctxB")
	end)
	ctxEff:Destroy()

	-- 2. reconcileEffect paths: trailing drop, diverge-then-self-destroy, diverge-drop with sibling
	local rHookCalls = 0
	local rHookReactive = false
	const rs1 = trackNode(Interfacer.Signal(1))
	rs1:OnUnobserved(function()
		rHookCalls += 1
		rHookReactive = Interfacer.IsTracking()
	end)
	const rs2 = trackNode(Interfacer.Signal(2))
	const rGate = trackNode(Interfacer.Signal(0))
	local re: any = nil
	re = trackNode(Interfacer.Effect(function()
		const g = rGate()
		if g == 0 then
			const _ = rs1()
		elseif g == 1 then
			-- drops rs1 cleanly
		elseif g == 2 then
			const _ = rs2() -- diverges curNew ~= nil then self-disposes
			re:Destroy()
		end
	end))
	const sibSig = trackNode(Interfacer.Signal(1))
	local sibSaw = 0
	const sibEff = trackNode(Interfacer.Effect(function()
		sibSaw = sibSig()
	end))
	flush()
	expect(Graph._internal.IsObserved(rs1), "rs1 initially observed")

	rGate:Set(1)
	flush()
	expect(
		not Graph._internal.IsObserved(rs1) and rHookCalls == 1 and not rHookReactive,
		"reconcile cleared curNode across onUnobserved"
	)

	rGate:Set(0)
	flush()
	expect(Graph._internal.IsObserved(rs1), "rs1 re-subscribed")

	rGate:Set(2) -- re diverges onto rs2 then calls re:Destroy()
	sibSig:Set(10)
	flush()
	expect(
		not Graph._internal.IsObserved(rs1) and not Graph._internal.IsObserved(rs2) and sibSaw == 10,
		"diverge + self-destroy reaped"
	)
	sibSig:Set(11)
	flush()
	expect(sibSaw == 11, "curNew/evalNode clean after reconcileEffect self-dispose")

	-- Diverge drop onto rs2 with sibling in same flush
	const rdFlag = trackNode(Interfacer.Signal(true))
	const rda = trackNode(Interfacer.Signal(1))
	const rdb = trackNode(Interfacer.Signal(2))
	local rdaOff = false
	rda:OnUnobserved(function()
		rdaOff = true
	end)
	local rdSaw = 0
	const rdEff = trackNode(Interfacer.Effect(function()
		rdSaw = if rdFlag() then rda() else rdb()
	end))
	flush()
	rdFlag:Set(false)
	sibSig:Set(12)
	flush()
	expect(
		rdaOff
			and not Graph._internal.IsObserved(rda)
			and Graph._internal.IsObserved(rdb)
			and rdSaw == 2
			and sibSaw == 12
	)

	-- 3. rawFn active ~= runningEffect vs active == computed
	const rawSig = trackNode(Interfacer.Signal(1))
	const rawGate = trackNode(Interfacer.Signal(false))
	const rawMid = trackNode(Interfacer.Computed(function()
		return rawSig() * 10
	end))
	local rawEffRuns, rawEffSeen = 0, 0
	const rawEff = trackNode(Interfacer.Effect(function()
		rawEffRuns += 1
		const g = rawGate()
		rawEffSeen = rawMid()
		if g and rawEffSeen == 10 then
			Interfacer.Raw(function()
				rawSig:Set(2)
				rawMid:Peek()
			end)
		end
	end))
	flush()
	expect(rawEffRuns == 1 and rawEffSeen == 10, "raw() in effect baseline")
	rawGate:Set(true)
	flush()
	expect(rawEffRuns == 3 and rawEffSeen == 20, "raw() inside effect allows mid write to requeue runningEffect")

	const rcSig = trackNode(Interfacer.Signal(1))
	const rcGate = trackNode(Interfacer.Signal(false))
	const rcMid = trackNode(Interfacer.Computed(function()
		return rcSig() * 10
	end))
	local rcCompRuns = 0
	const rcComp = trackNode(Interfacer.Computed(function()
		rcCompRuns += 1
		const g = rcGate()
		const v = rcMid()
		if g and v == 10 then
			Interfacer.Raw(function()
				rcSig:Set(2)
				rcMid:Peek()
			end)
		end
		return v
	end))
	const rcKeep = trackNode(Interfacer.Effect(function()
		const _ = rcComp()
	end))
	flush()
	expect(rcCompRuns == 1 and rcComp:Peek() == 10, "raw() in computed baseline")
	rcGate:Set(true)
	flush()
	expect(rcCompRuns == 2 and rcComp:Peek() == 10 and rcMid:Peek() == 20, "raw() inside computed blocks self-dirtying")

	-- 4. wrapComputedEquals evalNode during stabilize() equals(prev, v)
	const eqSig = trackNode(Interfacer.Signal(1))
	const eqMid = trackNode(Interfacer.Computed(function()
		return eqSig() * 10
	end))
	local eqRuns = 0
	const eqComp = trackNode(Interfacer.Computed(function()
		eqRuns += 1
		return eqMid()
	end, function(prev, nxt)
		if nxt == 20 then
			eqSig:Set(3)
			const _ = eqMid:Peek()
		end
		return prev == nxt
	end))
	const eqKeep = trackNode(Interfacer.Effect(function()
		const _ = eqComp()
	end))
	flush()
	eqSig:Set(2)
	flush()
	expect(eqRuns == 2 and eqComp:Peek() == 20 and eqMid:Peek() == 30, "equals() in stabilize sets evalNode = node")

	eqKeep:Destroy()
	rcKeep:Destroy()
	rawEff:Destroy()
	rdEff:Destroy()
	sibEff:Destroy()
end)

test("finishGoDead · live higher-height node going dead during active lower-height batch", function()
	const nodes: { any } = {}
	const function trackNode<T>(x: T): T
		table.insert(nodes, x)
		return x
	end
	sert.defer(function()
		for i = #nodes, 1, -1 do
			(nodes[i] :: any):Destroy()
		end
	end)

	const s = trackNode(Interfacer.Signal(1))
	const u = trackNode(Interfacer.Signal(1))
	const lo = trackNode(Interfacer.Computed(function()
		return s() * 10
	end))
	local hiRuns = 0
	const hi = trackNode(Interfacer.Computed(function()
		hiRuns += 1
		return lo() + 1
	end))
	const other = trackNode(Interfacer.Computed(function()
		return math.abs(u()) * 2
	end))
	const hiEff = trackNode(Interfacer.Effect(function()
		const _ = hi()
	end))
	const otherEff = trackNode(Interfacer.Effect(function()
		const _ = other()
	end))
	flush()
	expect(hiRuns == 1 and hi:Peek() == 11, "finishGoDead baseline")

	-- Case A: hi goes dead AFTER u:set(-1) (heapMin = 1 < hi HEIGHT 2) while hi was pulled before flush (STAMP == epoch)
	u:Set(-1) -- other (height 1) is dirty -> heapMin = 1
	s:Set(2)
	expect(lo:Peek() == 20 and hi:Peek() == 21 and hiRuns == 2, "pulled hi inside active height-1 batch")
	hiEff:Destroy()
	flush()
	s:Set(3)
	expect(hi() == 31 and hiRuns == 3, "Case A: dead hi recomputed cleanly after upstream write")

	-- Case B1: st <= LIVE_MAX_IDLE (hi is LIVE CLEAN, height 2) goes dead during active height-1 batch; verify `epoch += 1` (L980)
	const hiEff2 = trackNode(Interfacer.Effect(function()
		const _ = hi()
	end))
	flush() -- hi[HEIGHT] == 2, hi[STAMP] == 2 + LIVE_BASE
	const deadSrc = trackNode(Interfacer.Signal(1))
	local deadXRuns = 0
	const deadX = trackNode(Interfacer.Computed(function()
		deadXRuns += 1
		return deadSrc() * 100
	end))
	u:Set(1) -- other dirty at height 1 (`math.abs(1)*2 == 2` so batch flush won't bump epoch)
	expect(deadX() == 100 and deadXRuns == 1, "deadX stamped at current epoch inside batch")
	hiEff2:Destroy() -- finishGoDead(hi) sees 2 + LIVE_BASE > 1 + LIVE_BASE -> bumps epoch += 1, hi[STAMP] = epoch - 1
	flush()
	deadSrc:Set(2)
	expect(deadX() == 200 and deadXRuns == 2, "Case B1: finishGoDead epoch increment prevented stale epoch match")

	-- Case B2: verify `node[STAMP] = epoch - 1` (L981) vs `epoch + 1` or deleted stamp assignment
	const hiEff3 = trackNode(Interfacer.Effect(function()
		const _ = hi()
	end))
	flush()
	expect(hiRuns == 3, "hi re-observed without recomputing")
	u:Set(-1) -- heapMin = 1, other still evaluates to same value 2
	hiEff3:Destroy() -- finishGoDead(hi) bumps epoch and sets hi[STAMP] = epoch - 1
	flush()
	s:Set(4) -- bumps epoch by 1: if hi[STAMP] had been `epoch + 1`, hi[STAMP] == epoch would skip pull!
	expect(
		hi() == 41 and hiRuns == 4,
		"Case B2: finishGoDead stamped hi at epoch - 1 so next upstream write invalidates"
	)

	-- Case C: DEFERRED computed dropped cleanly during stabilize() evaluates fresh afterwards
	const dCond = trackNode(Interfacer.Signal(true))
	const dx = trackNode(Interfacer.Signal(1))
	const dMid = trackNode(Interfacer.Computed(function()
		return dx() * 10
	end))
	const dObs = trackNode(Interfacer.Computed(function()
		return if dCond() then dMid() else 0
	end))
	const dKeep = trackNode(Interfacer.Effect(function()
		const _ = dObs()
	end))
	flush()
	dCond:Set(false)
	flush() -- drop dMid once -> dMid[CHILDREN] = nil
	dCond:Set(true)
	flush()
	dCond:Set(false)
	dx:Set(2)
	flush()
	expect(dMid() == 20, "Case C: dead computed after DEFERRED drop evaluates updated upstream")

	hiEff:Destroy()
	hiEff2:Destroy()
	hiEff3:Destroy()
	dKeep:Destroy()
	otherEff:Destroy()
end)

test("flushRecoverFast, recover, runComputed & pull edge cases", function()
	const nodes: { any } = {}
	const function trackNode<T>(x: T): T
		table.insert(nodes, x)
		return x
	end
	sert.defer(function()
		for i = #nodes, 1, -1 do
			(nodes[i] :: any):Destroy()
		end
	end)

	-- 1. flushRecoverFast clears anyReruns / passes when an effect runs > GUARD_PASSES (32) passes and then throws
	local frCount = 0
	local frMode = 0
	const frSig = trackNode(Interfacer.Signal(0))
	const frEff = trackNode(Interfacer.Effect(function()
		const v = frSig()
		if frMode == 1 then
			if v < 35 then
				frSig:Set(v + 1)
			elseif v == 35 then
				error("fr-boom", 0)
			end
		elseif frMode == 2 then
			frCount += 1
			if v < 75 then
				frSig:Set(v + 1)
			end
		end
	end))
	flush()
	frMode = 1
	frSig:Set(1)
	env.warnings(flush) -- enters flushRecoverFast after passes > 32 set anyReruns = true and cycles[frEff] = 3

	-- If flushRecoverFast did not reset passes = 0 / clearRerunState(), running 75 more passes hits GUARD_PASSES / RERUN_LIMIT sooner or carries stale cycles[frEff]
	frMode = 2
	frSig:Set(0)
	const warnings = env.warnings(flush)
	expect(#warnings == 0 and frCount == 76, "flushRecoverFast reset anyReruns/cycles and passes")
	frEff:Destroy()

	-- 2. recover: untrack(fn) throw, diverge-throw with sibling, live computed self-disposing sole obs then throw, ctx throw
	const us = trackNode(Interfacer.Signal(0))
	const uEff = trackNode(Interfacer.Effect(function()
		if us() == 1 then
			untrack(function()
				error("untrack-throw", 0)
			end)
		end
	end))
	flush()
	us:Set(1)
	const uWarns = env.warnings(flush)
	expect(#uWarns == 1, "recover captured error thrown inside untrack(fn)")
	uEff:Destroy()

	-- Diverge then throw alongside sibling effect
	const ds1 = trackNode(Interfacer.Signal(1))
	const ds2 = trackNode(Interfacer.Signal(2))
	const dFlip = trackNode(Interfacer.Signal(false))
	const sibS = trackNode(Interfacer.Signal(1))
	local sibSeen = 0
	const dErrEff = trackNode(Interfacer.Effect(function()
		if dFlip() then
			const _ = ds2()
			error("div-throw", 0)
		end
		const _ = ds1()
	end))
	const dSibEff = trackNode(Interfacer.Effect(function()
		sibSeen = sibS()
	end))
	flush()
	dFlip:Set(true)
	sibS:Set(9)
	const divWarns = env.warnings(flush)
	expect(
		#divWarns == 1 and sibSeen == 9 and Graph._internal.IsObserved(ds2) and not Graph._internal.IsObserved(ds1),
		"recover reconciled deps up to throw, cleared curNew & ran sibling"
	)
	dErrEff:Destroy()
	sibS:Set(10)
	flush()
	expect(sibSeen == 10 and Graph._internal.IsObserved(sibS), "curNew/state clean after recover")
	dSibEff:Destroy()

	-- Live computed destroys its own sole observer then throws during stabilize() -> warns as unhandled
	const soTrig = trackNode(Interfacer.Signal(false))
	local soEff: any = nil
	const soComp = trackNode(Interfacer.Computed(function()
		if soTrig() then
			if soEff then
				soEff:Destroy()
			end
			error("orphan-boom", 0)
		end
		return 1
	end))
	soEff = trackNode(Interfacer.Effect(function()
		pcall(soComp)
	end))
	flush()
	soTrig:Set(true)
	const orphanWarns = env.warnings(flush)
	expect(#orphanWarns >= 1, "recover warned when throwing computed had lost its observers")

	-- Recover inside nested flush with Context preserves pCtx/pExtra for sibling effect
	const ctx = Interfacer.Context("def")
	const innerFail = trackNode(Interfacer.Signal(false))
	const innerEff = trackNode(Interfacer.Effect(function()
		if innerFail() then
			error("inner-ctx-boom", 0)
		end
	end))
	local sibCtxSaw = ""
	const sibTrig = trackNode(Interfacer.Signal(0))
	const sibCtxEff = trackNode(Interfacer.Effect(function()
		if sibTrig() == 1 then
			sibCtxSaw = ctx:Get()
		end
	end))
	flush()
	ctx:Provide("outer", function()
		innerFail:Set(true)
		sibTrig:Set(1)
		const cw = env.warnings(flush)
		expect(#cw == 1, "nested flush error suppressed cleanly")
		expect(ctx:Get() == "outer", "nested flush preserved outer context")
	end)
	expect(sibCtxSaw == "def", "root sibling effect in flush after recover sees root default")
	innerEff:Destroy()
	sibCtxEff:Destroy()

	-- 3. runComputed dead pull inside withOwner & bare untrack, plus ERRORED live computed inside bare untrack
	const ext = trackNode(Interfacer.Scope(function() end))
	const rcDeadTrig = trackNode(Interfacer.Signal(1))
	local rcChildClean, rcPostClean = 0, 0
	const rcDead = trackNode(Interfacer.Computed(function()
		const v = rcDeadTrig()
		const rcChild = Interfacer.Computed(function()
			Interfacer.Cleanup(function()
				rcChildClean += 1
			end)
			return v
		end)
		const _ = rcChild()
		return v * 2
	end))
	Interfacer.WithOwner(ext, function()
		expect(rcDead() == 2, "pulled dead computed inside withOwner")
		Interfacer.Cleanup(function()
			rcPostClean += 1
		end)
	end)
	expect(rcChildClean == 0 and rcPostClean == 0, "children alive initially")
	ext:Destroy()
	expect(rcPostClean == 1 and rcChildClean == 0, "withOwner cleanup belonged to ext, rcDead's child owned by rcDead")
	rcDead:Destroy()
	expect(rcChildClean == 1, "rcDead:Destroy() disposed rcDead's child")

	-- Live ERRORED computed read inside untrack(fn) & raw() of effect must rethrow cached error without re-running
	const leTrig = trackNode(Interfacer.Signal(false))
	local leRuns = 0
	const leErrComp = trackNode(Interfacer.Computed(function()
		leRuns += 1
		if leTrig() then
			error("cached-err", 0)
		end
		return 7
	end))
	const leKeep = trackNode(Interfacer.Effect(function()
		pcall(leErrComp)
	end))
	flush() -- leErrComp is now live & observed by leKeep
	leTrig:Set(true)
	env.warnings(flush) -- stabilize() marks live leErrComp ERRORED
	const leRunsAfterErr = leRuns
	local caughtMsg, caughtRawMsg = "", ""
	const leReader = trackNode(Interfacer.Effect(function()
		Interfacer.Raw(function()
			const ok, err = pcall(leErrComp)
			if not ok then
				caughtRawMsg = tostring(err)
			end
		end)
		untrack(function()
			const ok, err = pcall(leErrComp)
			if not ok then
				caughtMsg = tostring(err)
			end
		end)
	end))
	flush()
	expect(
		string.find(caughtRawMsg, "cached-err", 1, true) ~= nil
			and string.find(caughtMsg, "cached-err", 1, true) ~= nil
			and leRuns == leRunsAfterErr,
		"reading live ERRORED computed inside flush raw/untrack rethrew cached error without re-running"
	)
	leKeep:Destroy()
	leReader:Destroy()
end)

test("deep iterative traversals · pullDeadIter, settleIter, raiseVisit/raiseIter & goLiveIter", function()
	const nodes: { any } = {}
	const function trackNode<T>(x: T): T
		table.insert(nodes, x)
		return x
	end
	sert.defer(function()
		for i = #nodes, 1, -1 do
			(nodes[i] :: any):Destroy()
		end
	end)

	-- 1. pullDeadIter (depth 138): math.abs head + extra trailing source s2 on top node
	const s0 = trackNode(Interfacer.Signal(1))
	const s2 = trackNode(Interfacer.Signal(10))
	local headRuns = 0
	local cur: any = trackNode(Interfacer.Computed(function()
		headRuns += 1
		return math.abs(s0())
	end))
	for _ = 2, 137 do
		const prev = cur
		cur = trackNode(Interfacer.Computed(function()
			return prev() + 1
		end))
	end
	local topDeadRuns = 0
	const topPrev = cur
	const topDead = trackNode(Interfacer.Computed(function()
		topDeadRuns += 1
		return topPrev() + s2()
	end))

	-- Reader checks r1(), topDead(), r2() to verify pNode restoration (L1876)
	const r1 = trackNode(Interfacer.Signal(1))
	const r2 = trackNode(Interfacer.Signal(100))
	local rCompRuns = 0
	const rComp = trackNode(Interfacer.Computed(function()
		rCompRuns += 1
		return r1() + topDead() + r2()
	end))
	local rEffSeen = 0
	const rEff = trackNode(Interfacer.Effect(function()
		rEffSeen = rComp()
	end))
	flush()
	expect(rEffSeen == (1 + 136 + 10) + 101 and topDeadRuns == 1 and rCompRuns == 1, "pullDeadIter baseline")

	-- Unchanged head (s0: 1 -> -1) + changed source 2 (s2: 10 -> 20)
	s0:Set(-1)
	s2:Set(20)
	expect(topDead() == (1 + 136 + 20) and topDeadRuns == 2, "pullDeadIter skipped unchanged chain and checked s2")
	expect(topDead() == (1 + 136 + 20) and topDeadRuns == 2, "pullDeadIter stamped topDead at epoch cleanly")

	-- Changed head (s0: -1 -> 5) propagates through stWaiting
	s0:Set(5)
	expect(topDead() == (5 + 136 + 20) and topDeadRuns == 3, "pullDeadIter updated via stWaiting")

	-- Reader still tracks r2 after pullDeadIter (L1876 curNode = pNode)
	r2:Set(200)
	flush()
	expect(rCompRuns == 2 and rEffSeen == 1 + (5 + 136 + 20) + 200, "rComp still tracked r2 after pullDeadIter")

	-- Deep dead chain reading a LIVE dirty computed mid-batch (L1849 s[OBSERVERS])
	const lmSig = trackNode(Interfacer.Signal(1))
	const lmLive = trackNode(Interfacer.Computed(function()
		return lmSig() * 10
	end))
	const lmKeep = trackNode(Interfacer.Effect(function()
		const _ = lmLive()
	end))
	local lmChain: any = lmLive
	for _ = 1, 136 do
		const prev = lmChain
		lmChain = trackNode(Interfacer.Computed(function()
			return prev() + 1
		end))
	end
	expect(lmChain() == 10 + 136, "live-mid deep dead chain baseline")
	lmSig:Set(3)
	expect(lmChain() == 30 + 136, "pullDeadIter refreshed dirty live dependency inside batch")
	flush()
	rEff:Destroy()
	lmKeep:Destroy()

	-- 2. settleIter (depth 138 live chain): pNode restore & error propagation (st == ERRORED)
	const ls = trackNode(Interfacer.Signal(1))
	const throwAt5 = trackNode(Interfacer.Signal(false))
	local lcur: any = trackNode(Interfacer.Computed(function()
		const v = ls()
		if throwAt5() and v == 5 then
			error("deep-live-err", 0)
		end
		return v
	end))
	for _ = 2, 138 do
		const prev = lcur
		lcur = trackNode(Interfacer.Computed(function()
			return prev() + 1
		end))
	end
	const sr1 = trackNode(Interfacer.Signal(1))
	const sr2 = trackNode(Interfacer.Signal(10))
	local lKeepOk, lKeepVal = true, 0
	const lKeep = trackNode(Interfacer.Effect(function()
		lKeepOk, lKeepVal = pcall(lcur)
	end))
	local srCompRuns = 0
	const srComp = trackNode(Interfacer.Computed(function()
		srCompRuns += 1
		return sr1() + lcur() + sr2()
	end))
	local srSeen = 0
	const srKeep = trackNode(Interfacer.Effect(function()
		const ok, v = pcall(srComp)
		if ok then
			srSeen = v
		end
	end))
	flush()
	expect(lKeepOk and lKeepVal == 138 and srSeen == 1 + 138 + 10, "settleIter baseline")

	ls:Set(2)
	sr1:Set(2)
	expect(srComp() == 2 + 139 + 10, "settleIter computed deep live chain inside batch")
	flush()
	sr2:Set(20)
	flush()
	expect(srSeen == 2 + 139 + 20, "srComp preserved trailing sr2 dep after settleIter")

	-- settleIter hitting ERRORED intermediate node inside batch
	throwAt5:Set(true)
	ls:Set(5)
	env.warnings(flush)
	expect(not lKeepOk, "deep live chain errored")
	sr1:Set(3) -- dirty srComp; reading srComp pulls lcur which is ERRORED
	const okErr = pcall(srComp)
	expect(not okErr, "settleIter preserved ERRORED error cleanly")
	flush()
	throwAt5:Set(false)
	ls:Set(1)
	flush()
	expect(lKeepOk and lKeepVal == 138, "deep live chain healed")
	lKeep:Destroy()
	srKeep:Destroy()

	-- 3. raiseVisit & raiseIter: single & multi-observer cycle cleanup + valid subsequent height raise + mid-batch stamp reset
	const function testRaiseCase(deep: boolean)
		const label = if deep then "deep" else "shallow"
		const cycGate = trackNode(Interfacer.Signal(0))
		const base = trackNode(Interfacer.Signal(1))
		-- Build bottom chain of height `chainLen` so when cycHead subscribes to tail, tail triggers raiseVisit / raiseIter
		local tail: any = trackNode(Interfacer.Computed(function()
			return base()
		end))
		const chainLen = if deep then 135 else 2
		for _ = 2, chainLen do
			const prev = tail
			tail = trackNode(Interfacer.Computed(function()
				return prev() + 1
			end))
		end

		local cycA: any = nil
		local cycB: any = nil
		cycA = trackNode(Interfacer.Computed(function()
			const g = cycGate()
			if g == 1 then
				return cycB() + 1
			elseif g == 2 then
				return tail() + 100
			end
			return 1
		end))
		local upChain: any = cycA
		const upLen = if deep then 132 else 0
		for _ = 1, upLen do
			const prev = upChain
			upChain = trackNode(Interfacer.Computed(function()
				return prev() + 1
			end))
		end
		-- Give upChain BOTH a multi-observer branch (cycB, extraObs)
		cycB = trackNode(Interfacer.Computed(function()
			return upChain() + 1
		end))
		const extraObs = trackNode(Interfacer.Computed(function()
			return upChain() + 2
		end))
		const topA = trackNode(Interfacer.Computed(function()
			return cycB() + extraObs()
		end))
		local topOk, topErr: any = true, nil
		const eTop = trackNode(Interfacer.Effect(function()
			topOk, topErr = pcall(topA)
		end))
		flush()
		expect(topOk, `{label} cycle test baseline`)

		-- Multi-observer cycle (cycB + extraObs on upChain) -> must detect cycle and clean raiseActive
		cycGate:Set(1)
		env.warnings(flush)
		expect(
			not topOk and string.find(tostring(topErr), "circular dependency", 1, true) ~= nil,
			`{label} multi-observer cycle caught`
		)

		-- Immediately perform valid height raise on the same nodes (g == 2 -> reads tall chain tail) -> must succeed!
		cycGate:Set(2)
		const okWarns = env.warnings(flush)
		const expectedUp = 1 + (chainLen - 1) + 100 + upLen
		expect(
			#okWarns == 0 and topOk and topA() == (expectedUp + 1) + (expectedUp + 2),
			`{label} raise succeeded after cycle cleanup`
		)

		-- Mid-batch height raise of a clean node (L518 / L580 node[STAMP] = h + LIVE_BASE):
		-- Create fresh clean chain `x` (initially height 1 -> gate reads tall after raise) during a batch
		eTop:Destroy()
		const rSig = trackNode(Interfacer.Signal(1))
		local tall: any = trackNode(Interfacer.Computed(function()
			return rSig() * 10
		end))
		for _ = 2, (if deep then 136 else 4) do
			const prev = tall
			tall = trackNode(Interfacer.Computed(function()
				return prev() + 1
			end))
		end
		const xGate = trackNode(Interfacer.Signal(false))
		const xMid = trackNode(Interfacer.Computed(function()
			return if xGate() then tall() else rSig()
		end))
		const xTop = trackNode(Interfacer.Computed(function()
			return xMid() + 1000
		end))
		const xKeep = trackNode(Interfacer.Effect(function()
			const _ = xTop()
		end))
		const tKeep = trackNode(Interfacer.Effect(function()
			const _ = tall()
		end))
		flush()

		-- Step A: trigger raise in a batch (xGate -> true raises xMid & xTop height to >136), then BEFORE flush dirty tall and read xTop()!
		xGate:Set(true)
		flush()
		rSig:Set(2)
		const val = xTop()
		expect(val == 20 + ((if deep then 136 else 4) - 1) + 1000, `{label} xTop settled cleanly after height raise`)
		flush()
		xKeep:Destroy()
		tKeep:Destroy()
	end
	testRaiseCase(false)
	testRaiseCase(true)

	-- 4. goLiveIter (depth 138): signal hook firing + multi-source at depth 135 + height raise + goDead cleanup
	const glSig = trackNode(Interfacer.Signal(7))
	const glSig2 = trackNode(Interfacer.Signal(3))
	const glHookLog = {}
	glSig:OnObserved(function()
		table.insert(glHookLog, "on")
	end)
	glSig:OnUnobserved(function()
		table.insert(glHookLog, "off")
	end)

	-- Build two chains so combining them triggers subscribe + raise inside goLiveIter
	local aChain: any = trackNode(Interfacer.Computed(function()
		return glSig()
	end))
	for _ = 2, 134 do
		const prev = aChain
		aChain = trackNode(Interfacer.Computed(function()
			return prev() + 1
		end))
	end
	local bChain: any = trackNode(Interfacer.Computed(function()
		return glSig2()
	end))
	for _ = 2, 10 do
		const prev = bChain
		bChain = trackNode(Interfacer.Computed(function()
			return prev() + 1
		end))
	end
	-- Multi-source dead computed combining bChain (low) then aChain (tall -> triggers sh >= p[HEIGHT] height raise!)
	const combo = trackNode(Interfacer.Computed(function()
		return bChain() + aChain()
	end))
	local glCur: any = combo
	for _ = 1, 5 do
		const prev = glCur
		glCur = trackNode(Interfacer.Computed(function()
			return prev() + 1
		end))
	end
	expect(not Graph._internal.IsObserved(glSig) and #glHookLog == 0, "goLiveIter initially dead")
	local glSeen = 0
	const glEff = trackNode(Interfacer.Effect(function()
		glSeen = glCur()
	end))
	flush()
	expect(
		Graph._internal.IsObserved(glSig)
			and #glHookLog == 1
			and glHookLog[1] == "on"
			and glSeen == (3 + 9) + (7 + 133) + 5,
		"goLiveIter subscribed deep DAG, fired hook, and raised height"
	)
	glEff:Destroy()
	expect(
		not Graph._internal.IsObserved(glSig) and #glHookLog == 2 and glHookLog[2] == "off",
		"goDeadIter unsubscribed deep DAG and fired unobserved hook"
	)
end)

test(
	"graph 0.6 · unfail reset, selfDirty RERUN_LIMIT, multi-return provide, debug.info, here, and offDestroy",
	function()
		-- 1. unfail resets on new ~= prevVal + re-fail/same-val recovery + disposeOne on failed computed
		const gate = Interfacer.Signal("ok1")
		const comp = Interfacer.Computed(function()
			const g = gate()
			if g == "boom" then
				error("comp-boom", 0)
			end
			return if g == "ok2" then 200 else 100
		end)
		local downRuns, downOk, downVal = 0, true, 0
		const down = Interfacer.Computed(function()
			downRuns += 1
			return comp() + 1
		end)
		const keep = Interfacer.Effect(function()
			downOk, downVal = pcall(down)
		end)
		flush()
		expect(downOk and downVal == 101 and downRuns == 1, "unfail reset baseline")

		gate:Set("boom")
		env.warnings(flush)
		expect(not downOk, "first error observed")

		gate:Set("ok2") -- recovers with new (200) ~= prevVal (100): clears failed entry and propagates 201
		flush()
		expect(downOk and downVal == 201 and downRuns == 3, "recovered with new ~= prevVal cleanly")

		gate:Set("boom") -- fails again from 200
		env.warnings(flush)
		expect(not downOk, "second failure observed")

		gate:Set("ok2") -- recovers with new (200) == prevVal (200): must still unfail & heal downstream
		flush()
		expect(downOk and downVal == 201 and downRuns == 5, "recovered with same value after prior new~=prevVal reset")

		-- disposeOne on a failed computed cleans nFailed / slowCommit without breaking subsequent same-value runs
		const dispGate = Interfacer.Signal(true)
		const dispFail = Interfacer.Computed(function()
			if dispGate() then
				error("dispose-fail", 0)
			end
			return 1
		end)
		const dispKeep = Interfacer.Effect(function()
			pcall(dispFail)
		end)
		env.warnings(flush)
		dispFail:Destroy()
		dispKeep:Destroy()
		gate:Set("ok1")
		flush()
		expect(downOk and downVal == 101, "downstream unaffected after disposing an errored sibling computed")
		keep:Destroy()
		comp:Destroy()
		down:Destroy()
		gate:Destroy()
		dispGate:Destroy()

		-- 2. selfDirty pulled computed enforces RERUN_LIMIT
		const loopSig = Interfacer.Signal(0)
		const loopComp = Interfacer.Computed(function()
			const v = loopSig()
			loopSig:Set(v + 1)
			return v
		end)
		expectError(function()
			loopComp()
		end, "cyclic or unstable computed")
		loopComp:Destroy()
		loopSig:Destroy()

		-- 3. Context:provide preserves multi-return values (including intermediate nil)
		const ctx = Interfacer.Context("default")
		const r1, r2, r3, r4 = ctx:Provide("custom", function()
			expect(ctx:Get() == "custom", "context active during multi-return provide")
			return 10, nil, ctx:Get(), true
		end)
		expect(r1 == 10 and r2 == nil and r3 == "custom" and r4 == true, "Context:provide preserved 4 return values")
		expect(ctx:Get() == "default", "Context:provide restored previous context")

		-- 4. debug.info on context-captured effect points to user function (no ownSlow closure wrapper)
		const thisSource = debug.info(1, "s")
		local capturedEff: any = nil
		ctx:Provide("eff-ctx", function()
			local seenCtx
			capturedEff = Interfacer.Effect(function()
				seenCtx = ctx:Get()
			end)
			flush()
			expect(seenCtx == "eff-ctx", "context-captured effect still sees provided context")
		end)
		const innerEff = rawget(capturedEff :: any, 1)
		expect(
			debug.info(innerEff[1], "s") == thisSource,
			"context-captured effect keeps user fn identity for debug.info"
		)
		capturedEff:Destroy()

		-- 5. Interfacer.Here() runs inside captured owner while alive and becomes a no-op after owner Destroy()
		local hereRan, cleanedCount = 0, 0
		local ownerFn: any = nil
		const sHere = Interfacer.Scope(function()
			ownerFn = Interfacer.Here()
		end)
		ownerFn(function()
			hereRan += 1
			Interfacer.Cleanup(function()
				cleanedCount += 1
			end)
		end)
		expect(hereRan == 1 and cleanedCount == 0, "here() attached cleanup to live owner")
		sHere:Destroy()
		expect(cleanedCount == 1, "owner Destroy ran here()-attached cleanup")
		ownerFn(function()
			hereRan += 1
		end)
		expect(hereRan == 1, "here() is a no-op after owner is destroyed")

		-- 6. Graph._internal.offDestroy detaches single callback while leaving siblings intact
		const log = {}
		const n1 = Interfacer.Signal(1)
		const fnA = function(oldVal)
			table.insert(log, `A:{oldVal}`)
		end
		const fnB = function(oldVal)
			table.insert(log, `B:{oldVal}`)
		end
		n1:OnDestroy(fnA)
		n1:OnDestroy(fnB)
		Graph._internal.OffDestroy(n1, fnA)
		n1:Destroy()
		expect(#log == 1 and log[1] == "B:1", "offDestroy removed fnA from signal while running fnB")

		const cLog = {}
		const cNode = Interfacer.Computed(function()
			return 7
		end)
		const _ = cNode()
		const cA = function()
			table.insert(cLog, "A")
		end
		const cB = function()
			table.insert(cLog, "B")
		end
		cNode:OnDestroy(cA)
		cNode:OnDestroy(cB)
		Graph._internal.OffDestroy(cNode, cA)
		cNode:Destroy()
		expect(#cLog == 1 and cLog[1] == "B", "offDestroy removed cA from computed while running cB")
	end
)

test(
	"graph · re-entrant signal disposal, nested throwing effect selfWritten, Clean proxies, and root bindContext",
	function()
		-- 1. Re-entrant signal disposal inside owned cleanup and onDestroy does not underflow liveHooks/liveSigEquals or double-run onDestroy
		local eqRuns = 0
		const sig = Interfacer.Signal(1, function(a, b)
			eqRuns += 1
			return a == b
		end)
		local destroyRuns = 0
		sig:OnObserved(function() end)
		sig:OnUnobserved(function() end)
		Interfacer.WithOwner(sig, function()
			Interfacer.Cleanup(function()
				sig:Destroy()
			end)
		end)
		sig:OnDestroy(function()
			destroyRuns += 1
			sig:Destroy()
		end)
		sig:Destroy()
		sig:Destroy()
		expect(destroyRuns == 1, "re-entrant signal disposal runs onDestroy exactly once")

		-- Verify liveSigEquals and liveHooks remain balanced (subsequent equals and hooks still fire)
		local eqAfter = 0
		const sig2 = Interfacer.Signal(1, function(a, b)
			eqAfter += 1
			return a == b
		end)
		local obs2 = 0
		sig2:OnObserved(function()
			obs2 += 1
		end)
		const watcher = Interfacer.Effect(function()
			sig2()
		end)
		flush()
		sig2(1)
		expect(
			obs2 == 1 and eqAfter >= 1,
			`hooks and custom equals stay active after signal disposal (obs2={obs2}, eqAfter={eqAfter})`
		)
		watcher:Destroy()
		sig2:Destroy()

		-- 2. Nested throwing effect via pcall(inner:get()) preserves outer selfWritten state
		const depA = Interfacer.Signal(0)
		const depB = Interfacer.Signal(0)
		local innerRuns = 0
		const innerThrow = Interfacer.Effect(function()
			innerRuns += 1
			const b = depB()
			if b < 10 then
				depB(b + 1)
				error("inner effect boom", 0)
			end
		end)
		local outerRuns = 0
		const outer = Interfacer.Effect(function()
			outerRuns += 1
			const a = depA()
			if a == 0 then
				depA(1)
			end
			pcall(function()
				innerThrow:Get()
			end)
		end)
		const warned = env.warnings(flush)
		expect(#warned >= 0, "flush completes cleanly after caught inner effect error")
		expect(outerRuns == 2, `outer selfWritten requeue preserved after nested throwing effect (got {outerRuns})`)
		expect(depA:Peek() == 1, "outer ran second pass with depA == 1")
		outer:Destroy()
		innerThrow:Destroy()

		-- Also verify when outer did NOT self-write, a throwing inner that self-wrote does NOT spuriously requeue outer
		const depC = Interfacer.Signal(0)
		const depD = Interfacer.Signal(0)
		const innerSelfThrow = Interfacer.Effect(function()
			const d = depD()
			depD(d + 1)
			error("inner self boom", 0)
		end)
		local outerCleanRuns = 0
		const outerClean = Interfacer.Effect(function()
			outerCleanRuns += 1
			depC()
			pcall(function()
				innerSelfThrow:Get()
			end)
		end)
		env.warnings(flush)
		expect(
			outerCleanRuns == 1,
			`throwing inner selfWritten does not spuriously requeue outer (got {outerCleanRuns})`
		)
		outerClean:Destroy()
		innerSelfThrow:Destroy()
		depA:Destroy()
		depB:Destroy()
		depC:Destroy()
		depD:Destroy()

		-- 3. Clean.isCleanable on throwing-__index proxies and Clean.clean on throwing RBXScriptConnection
		const throwingMT = {
			__index = function(_self, key)
				error(`missing key {tostring(key)}`, 0)
			end,
		}
		const strictProxy = setmetatable({}, throwingMT)
		local arrayRan = 0
		const arrayProxy = setmetatable({
			function()
				arrayRan += 1
			end,
		}, throwingMT)
		local destroyRan = 0
		const destroyProxy = setmetatable({
			Destroy = function()
				destroyRan += 1
			end,
		}, throwingMT)
		expect(
			not Graph._internal.IsCleanable(strictProxy),
			"strict throwing-__index proxy is not cleanable and does not throw"
		)
		expect(Graph._internal.IsCleanable(arrayProxy), "array-backed strict proxy is cleanable")
		expect(Graph._internal.IsCleanable(destroyProxy), "destroy-method strict proxy is cleanable")
		Interfacer.Dispose(arrayProxy)
		Interfacer.Dispose(destroyProxy)
		expect(arrayRan == 1 and destroyRan == 1, "arrayProxy and destroyProxy dispose cleanly")

		if not env.IS_ROBLOX then
			const badConn = setmetatable({
				Connected = true,
				Disconnect = function()
					error("disconnect boom", 0)
				end,
			}, { __type = "RBXScriptConnection" })
			const connWarned = env.warnings(function()
				Interfacer.Dispose(badConn)
			end)
			expect(
				#connWarned == 1 and string.find(connWarned[1], "disconnect boom", 1, true) ~= nil,
				"throwing RBXScriptConnection:Disconnect is warned cleanly"
			)
		end

		-- 4. bindContext at root (curCtx == nil) preserves root defaults against later caller provide
		const ctx = Interfacer.Context("root-default")
		const rootBound = Interfacer.BindContext(function()
			return ctx:Get()
		end)
		expect(rootBound() == "root-default", "root-bound fn sees default when no provide is active")
		const isolated = ctx:Provide("later", rootBound)
		expect(isolated == "root-default", "root-bound fn preserves root defaults inside caller provide")
	end
)

test("Interfacer.IsTracking and Interfacer.IsReactive distinguish execution tracking from reactive sources", function()
	const sig = Interfacer.Signal(1)
	const comp = Interfacer.Computed(function()
		return sig() * 2
	end)
	const getter = function()
		return sig()
	end
	expect(not Interfacer.IsTracking(), "isTracking is false outside tracked computation")
	expect(Interfacer.IsReactive(sig), "isReactive is true for Signal")
	expect(Interfacer.IsReactive(comp), "isReactive is true for computed Node")
	expect(Interfacer.IsReactive(getter), "isReactive is true for getter function")
	expect(not Interfacer.IsReactive(123), "isReactive is false for numbers")
	expect(not Interfacer.IsReactive("hello"), "isReactive is false for strings")
	expect(not Interfacer.IsReactive({}), "isReactive is false for plain tables")
	expect(not Interfacer.IsReactive(nil), "isReactive is false for nil")

	local insideComp = false
	local insideUntrack = true
	const checkNode = Interfacer.Computed(function()
		insideComp = Interfacer.IsTracking()
		insideUntrack = Interfacer.Untrack(function()
			return Interfacer.IsTracking()
		end)
		return sig()
	end)
	expect(checkNode() == 1, "checkNode reads sig")
	expect(insideComp == true and insideUntrack == false, "isTracking tracks computed body and pauses inside untrack")

	checkNode:Destroy()
	comp:Destroy()
	sig:Destroy()
end)

test("getter · signal and computed slot hits, dedup and dead/dirty pulls", function()
	const nodes: { any } = {}
	const function trackNode<T>(x: T): T
		table.insert(nodes, x)
		return x
	end
	sert.defer(function()
		for i = #nodes, 1, -1 do
			(nodes[i] :: any):Destroy()
		end
	end)

	-- 1. Signal getter advances curIdx on matching slot so dropping a trailing dep triggers reconcile properly
	const s1 = trackNode(Interfacer.Signal(1))
	const s2 = trackNode(Interfacer.Signal(10))
	const drop2 = trackNode(Interfacer.Signal(false))
	const g1 = Interfacer.Getter(s1)
	const g2 = Interfacer.Getter(s2)
	local sgRuns, sgVal = 0, 0
	const sgEff = trackNode(Interfacer.Effect(function()
		sgRuns += 1
		sgVal = g1() + if drop2() then 0 else g2()
	end))
	flush()
	expect(sgRuns == 1 and sgVal == 11, "signal getter initial")
	drop2:Set(true)
	flush()
	expect(
		sgRuns == 2 and sgVal == 1 and not Graph._internal.IsObserved(s2),
		"signal getter slot hit allowed trailing dep drop"
	)
	s1:Set(5)
	flush()
	expect(sgRuns == 3 and sgVal == 5, "kept s1 getter triggers effect")

	-- 2. Computed getter slot advance, dedup, dead clean skip, and dead dirty pull
	const cBase = trackNode(Interfacer.Signal(2))
	local cRuns = 0
	const comp = trackNode(Interfacer.Computed(function()
		cRuns += 1
		return cBase() * 10
	end))
	const gc = Interfacer.Getter(comp)
	const cDrop = trackNode(Interfacer.Signal(false))
	local cgRuns, cgVal = 0, 0
	const cgEff = trackNode(Interfacer.Effect(function()
		cgRuns += 1
		cgVal = gc() + gc() + if cDrop() then 0 else g2()
	end))
	flush()
	expect(cgRuns == 1 and cgVal == 50 and cRuns == 1, "computed getter live dedup initial")
	cDrop:Set(true)
	flush()
	expect(
		cgRuns == 2 and cgVal == 40 and not Graph._internal.IsObserved(s2),
		"computed getter slot hit allowed trailing dep drop"
	)
	cBase:Set(3)
	flush()
	expect(cgRuns == 3 and cgVal == 60 and cRuns == 2, "computed getter tracked upstream changes")
	cgEff:Destroy()
	sgEff:Destroy()

	const dSrc = trackNode(Interfacer.Signal(4))
	local dCompRuns = 0
	const dComp = trackNode(Interfacer.Computed(function()
		dCompRuns += 1
		return dSrc() * 3
	end))
	const gd = Interfacer.Getter(dComp)
	expect(gd() == 12 and dCompRuns == 1, "dead dirty getter evaluated dComp")
	expect(gd() == 12 and dCompRuns == 1, "dead clean getter skipped memoSlow at current epoch")
	dSrc:Set(5)
	expect(gd() == 15 and dCompRuns == 2, "dead dirty getter pulled updated dComp")

	const slotGate = trackNode(Interfacer.Signal(true))
	local slotRuns, slotVal = 0, 0
	const slotEff = trackNode(Interfacer.Effect(function()
		slotRuns += 1
		slotVal = gd()
		if slotGate() then
			const _ = g1()
		end
	end))
	flush()
	expect(slotRuns == 1 and slotVal == 15, "slotEff baseline")
	slotGate:Set(false)
	flush()
	expect(slotRuns == 2 and not Graph._internal.IsObserved(s1), "computed getter curIdx += 2 on matching slot")
	dSrc:Set(6)
	expect(gd() == 18, "live computed getter reads fresh value")
	flush()
	expect(slotRuns == 3 and slotVal == 18, "slotEff ran on dComp update")
	slotEff:Destroy()
end)

test("hooks & wake · onUnobserved fires on signal/nested-computed teardown and requeue triggers wakeHook", function()
	local sigObs, sigUnobs = 0, 0
	const s = Interfacer.Signal(1)
	s:OnObserved(function()
		sigObs += 1
	end)
	s:OnUnobserved(function()
		sigUnobs += 1
	end)
	const e1 = Interfacer.Effect(function()
		const _ = s()
	end)
	flush()
	expect(sigObs == 1 and sigUnobs == 0, "signal observed once")
	s:Destroy()
	expect(sigUnobs == 1, "direct signal Destroy fires onUnobserved")
	e1:Destroy()

	local compObs, compUnobs = 0, 0
	const base = Interfacer.Signal(10)
	local nestedComp: any = nil
	const outerEff = Interfacer.Effect(function()
		nestedComp = Interfacer.Computed(function()
			return base() * 2
		end)
		nestedComp:OnObserved(function()
			compObs += 1
		end)
		nestedComp:OnUnobserved(function()
			compUnobs += 1
		end)
		const _ = nestedComp()
	end)
	flush()
	expect(compObs == 1 and compUnobs == 0, "nested computed observed once")
	outerEff:Destroy()
	expect(compUnobs == 1, "nested computed teardown under hookDepth > 0 still fires onUnobserved")
	base:Destroy()

	const sWake = Interfacer.Signal(0)
	local wakeCalls = 0
	const prevWake = Graph._internal.SetWake(function()
		wakeCalls += 1
	end)
	const okWake, errWake = pcall(function()
		local wakeRuns = 0
		const wakeEff = Interfacer.Effect(function()
			wakeRuns += 1
			if sWake() == 0 then
				sWake:Set(1)
			end
		end)
		wakeCalls = 0
		wakeEff:Peek()
		expect(wakeRuns == 1 and Graph._internal.HasPending(), "peek ran self-writing effect and requeued it")
		expect(wakeCalls >= 1, "requeue outside flush invokes wakeHook when work remains pending")
		wakeEff:Destroy()
	end)
	Graph._internal.SetWake(prevWake)
	sWake:Destroy()
	if not okWake then
		error(errWake, 0)
	end
end)

test(
	"graph · -O2 fast-path regressions: track first-read, target-pointer cycles, stabilize chain/gap, drain & teardown",
	function()
		-- 1. track() first-read fast path (idx == E_SRC1 / SRC1 skipping runId/SEEN):
		--    (a) duplicate read on 2nd access catches read #1 cleanly
		const getA, setA = Interfacer.CreateSignal(1)
		const getB, _setB = Interfacer.CreateSignal(10)
		local dupCompRuns = 0
		const dupComp = Interfacer.CreateMemo(function()
			dupCompRuns += 1
			return getA() + getA()
		end)
		local dupObserved = 0
		const s1 = Interfacer.Scope(function()
			Interfacer.CreateEffect(function()
				dupObserved = dupComp() + getA() + getA()
			end)
		end)
		flush()
		expect(dupCompRuns == 1 and dupObserved == 4, "first-read duplicate dedupes on computed and effect")
		setA(2)
		flush()
		expect(dupCompRuns == 2 and dupObserved == 8, "subsequent update runs deduplicated computed once")
		s1:Destroy()

		--    (b) self-write readThisRun immediately after 1st read (while curRun == -1)
		const getSelf, setSelf = Interfacer.CreateSignal(0)
		local selfEffRuns = 0
		const s2 = Interfacer.Scope(function()
			Interfacer.CreateEffect(function()
				selfEffRuns += 1
				const v = getSelf()
				if v < 2 then
					setSelf(v + 1)
				end
			end)
		end)
		flush()
		expect(selfEffRuns == 3 and getSelf() == 2, "readThisRun catches self-write after single first-read")
		s2:Destroy()

		--    (c) divergence right after 1st read + post-divergence sequential appends (new and stampedRun == run)
		const getMode, setMode = Interfacer.CreateSignal(true)
		const getC, setC = Interfacer.CreateSignal(100)
		const getD, setD = Interfacer.CreateSignal(1000)
		local divVal = 0
		const divMemo = Interfacer.CreateMemo(function()
			if getMode() then
				return getA() + getB()
			end
			return getC() + getD() + getB()
		end)
		const s3 = Interfacer.Scope(function()
			Interfacer.CreateEffect(function()
				divVal = divMemo()
			end)
		end)
		flush()
		expect(divVal == 12, "initial branch matches")
		setMode(false)
		flush()
		expect(divVal == 1110, "post-divergence multi-append matches")
		setC(200)
		setD(2000)
		flush()
		expect(divVal == 2210, "subscribed post-divergence sources propagate")
		s3:Destroy()

		-- 2. Target-pointer cycle detection in raiseVisit / raiseIter (2-node, 3-node, inverted dead heights, >128 depth)
		local toggle = Interfacer.Signal(false)
		local cycA: any = nil
		local cycB: any = nil
		local cycC: any = nil
		-- Pre-build inverted heights on dead nodes: h(cycA) > h(cycB) > h(cycC)
		const ladderBase = Interfacer.Signal(1)
		local ladder: any = ladderBase
		for _ = 1, 6 do
			const prev = ladder
			ladder = Interfacer.Computed(function()
				return prev() + 1
			end)
		end
		cycA = Interfacer.Computed(function()
			if toggle() then
				return cycB() + 1
			end
			return ladder()
		end)
		cycB = Interfacer.Computed(function()
			if toggle() then
				return cycC() + 1
			end
			return ladderBase() + 1
		end)
		cycC = Interfacer.Computed(function()
			if toggle() then
				return cycA() + 1
			end
			return 1
		end)
		-- Establish live heights so cycA has higher height than cycB and cycC, then go dead
		const initEff = Interfacer.Effect(function()
			const _ = cycA()
			const _2 = cycB()
			const _3 = cycC()
		end)
		flush()
		initEff:Destroy()
		-- Now toggle to form a 3-node dead cycle with inverted initial heights, then promote via goLive
		toggle(true)
		local cycErr = false
		const cycEff = Interfacer.Effect(function()
			const _ = cycA()
		end)
		const cycWarns = env.warnings(flush)
		cycErr = #cycWarns > 0
		expect(cycErr, "3-node dead cycle with inverted initial heights detected on goLive")
		cycEff:Destroy()
		-- Recover cleanly after rollback
		toggle(false)
		const okEff = Interfacer.Effect(function()
			const _ = cycA()
		end)
		flush()
		expect(cycA:Peek() == 7, "graph recovers cleanly after cycle rollback")
		okEff:Destroy()

		-- Deep cycle (>128 depth hitting raiseIter)
		local deepCycleOn = Interfacer.Signal(false)
		local deepHead: any = nil
		local deepTail: any = nil
		deepHead = Interfacer.Computed(function()
			if deepCycleOn() and deepTail ~= nil then
				return deepTail() + 1
			end
			return ladderBase()
		end)
		local curDeep: any = deepHead
		for _ = 1, 140 do
			const prev = curDeep
			curDeep = Interfacer.Computed(function()
				return prev() + 1
			end)
		end
		deepTail = curDeep
		const deepEff = Interfacer.Effect(function()
			const _ = deepTail()
		end)
		flush()
		expect(deepTail:Peek() == 141, "deep chain >128 stabilizes cleanly")
		deepCycleOn(true)
		const deepWarns = env.warnings(flush)
		expect(#deepWarns > 0, "deep cycle (>128) detected via raiseIter target-pointer check")
		deepEff:Destroy()

		-- 3. stabilize() chain continuation with children vs false vs observer disposal + sparse height gap
		const gapSrc = Interfacer.Signal(1)
		local childCleanups = 0
		const withChild = Interfacer.Computed(function()
			const v = gapSrc()
			Interfacer.Cleanup(function()
				childCleanups += 1
			end)
			return v * 2
		end)
		const afterChild = Interfacer.Computed(function()
			return withChild() + 1
		end)
		-- Build a 200-node ladder to create a sparse height jump from h=1 to h=202
		local tall: any = gapSrc
		for _ = 1, 200 do
			const prev = tall
			tall = Interfacer.Computed(function()
				return prev() + 1
			end)
		end
		local gapOut = 0
		const gapEff = Interfacer.Effect(function()
			gapOut = afterChild() + tall()
		end)
		flush()
		expect(gapOut == 204 and childCleanups == 0, "initial chain + tall ladder values match")
		gapSrc(2)
		flush()
		expect(
			gapOut == 207 and childCleanups == 1,
			"chain node with children disposes cleanups and sparse gap stabilizes"
		)
		gapEff:Destroy()

		-- 4. drain() hoisted hasEffContext toggling mid-flush + multi-source signal-only subscription & LIFO/non-LIFO teardown
		const ctxMid = Interfacer.Context("default")
		const ctxTrig = Interfacer.Signal(0)
		local innerSeen = ""
		const sCtx = Interfacer.Scope(function()
			Interfacer.CreateEffect(function()
				if ctxTrig() == 1 then
					ctxMid:Provide("mid-flush", function()
						Interfacer.CreateEffect(function()
							innerSeen = ctxMid:Get()
						end)
					end)
				end
			end)
		end)
		flush()
		ctxTrig(1)
		flush()
		expect(
			innerSeen == "mid-flush",
			"effect created with Context:provide mid-flush reads provided context in drainCtx"
		)
		sCtx:Destroy()

		-- 5. createSignal default (setSignalFast) vs custom equals (setSignal) + nil writes + force=true
		const gFast, sFast = Interfacer.CreateSignal(1 :: number?)
		local fastRuns = 0
		const sFastScope = Interfacer.Scope(function()
			Interfacer.CreateEffect(function()
				const _ = gFast()
				fastRuns += 1
			end)
		end)
		flush()
		sFast(1)
		flush()
		expect(fastRuns == 1, "setSignalFast skips equal write")
		sFast(1, true)
		flush()
		expect(fastRuns == 2, "setSignalFast propagates force=true")
		sFast(nil)
		flush()
		expect(fastRuns == 3 and gFast() == nil, "setSignalFast propagates nil write")
		sFastScope:Destroy()

		const gEq, sEq = Interfacer.CreateSignal({ v = 1 }, function(a, b)
			return a.v == b.v
		end)
		local eqRuns = 0
		const sEqScope = Interfacer.Scope(function()
			Interfacer.CreateEffect(function()
				const _ = gEq()
				eqRuns += 1
			end)
		end)
		flush()
		sEq({ v = 1 })
		flush()
		expect(eqRuns == 1, "custom equals skips equivalent table")
		sEq({ v = 2 })
		flush()
		expect(eqRuns == 2 and gEq().v == 2, "custom equals propagates changed table")
		sEqScope:Destroy()

		-- 6. disposeChildList / disposeMultiEffect fast obs==j unlinking with non-LIFO middle disposal
		const m1, setM1 = Interfacer.CreateSignal(1)
		const m2, setM2 = Interfacer.CreateSignal(2)
		const m3, setM3 = Interfacer.CreateSignal(3)
		local midRuns = 0
		local keepRuns = 0
		const sMulti = Interfacer.Scope(function()
			Interfacer.CreateEffect(function()
				const _ = m1() + m2()
				keepRuns += 1
			end)
			const mid = Interfacer.Effect(function()
				const _ = m1() + m2() + m3()
				midRuns += 1
			end)
			Interfacer.CreateEffect(function()
				const _ = m1() + m3()
				keepRuns += 1
			end)
			flush()
			mid:Destroy()
		end)
		setM1(10)
		setM2(20)
		setM3(30)
		flush()
		expect(
			midRuns == 1 and keepRuns == 4,
			"middle effect unlinks cleanly while sibling multi-source effects keep firing"
		)
		sMulti:Destroy()
		setM1(100)
		flush()
		expect(keepRuns == 4, "disposeChildList/disposeMultiEffect cleanly unlinks all remaining effects")
	end
)

test(
	"graph · 0.6.0 kernel regressions: cycle height repair, curCtx hooks, dynamic dispose hooks, FORCE_COMMIT, safe, here, Clean, Frame",
	function()
		-- 1. Cycle rollback preserves sibling observer heights (both shallow rollbackSubRaise and deep >128 goLiveIter)
		do
			const flag = Interfacer.Signal(false)
			const b = Interfacer.Signal(1)
			local s: any
			const o = Interfacer.Computed(function()
				return if flag() then s() else 1
			end)
			const rootObs = Interfacer.Computed(function()
				return o() + b()
			end)
			const y = Interfacer.Computed(function()
				return rootObs()
			end)
			s = Interfacer.Computed(function()
				return y()
			end)
			const x = Interfacer.Computed(function()
				return rootObs() * 10
			end)
			local xSeen = 0
			const e1 = Interfacer.Effect(function()
				const _ = s()
			end)
			const e2 = Interfacer.Effect(function()
				xSeen = x()
			end)
			flush()
			expect(xSeen == 20, "baseline sibling observer")
			flag:Set(true)
			env.warnings(flush)
			flag:Set(false)
			b:Set(2)
			flush()
			expect(xSeen == 30, "sibling observer updates after cycle rollback (b=2)")
			b:Set(3)
			flush()
			expect(xSeen == 40, "sibling observer keeps updating (b=3)")
			e1:Destroy()
			e2:Destroy()
			x:Destroy()
			s:Destroy()
			y:Destroy()
			rootObs:Destroy()
			o:Destroy()
			b:Destroy()
			flag:Destroy()
		end

		-- 2. flushHooks & runUnobservedNow keep Graph.curCtx synced with Context._internal.current()
		do
			const Ctx = Interfacer.Context("default")
			const Other = Interfacer.Context("other-default")
			const sig = Interfacer.Signal(1)
			sig:OnUnobserved(function()
				Other:Provide("inner", function() end)
			end)
			const eff = Interfacer.Effect(function()
				const _ = sig()
			end)
			flush()
			local seenDirect = ""
			local capturedComp: any
			Ctx:Provide("provided", function()
				eff:Destroy()
				seenDirect = Ctx:Get()
				capturedComp = Interfacer.Computed(function()
					return Ctx:Get()
				end)
			end)
			expect(seenDirect == "provided" and capturedComp() == "provided", "flushHooks preserves outer curCtx")
			capturedComp:Destroy()
			sig:Destroy()

			-- Stale context must not leak into hook
			const sig2 = Interfacer.Signal(1)
			local hookDirect = ""
			local hookCompVal = ""
			sig2:OnUnobserved(function()
				hookDirect = Ctx:Get()
				const sc = Interfacer.Scope(function()
					const hc = Interfacer.Computed(function()
						return Ctx:Get()
					end)
					hookCompVal = hc()
				end)
				sc:Destroy()
			end)
			const eff2 = Interfacer.Effect(function()
				const _ = sig2()
			end)
			flush()
			Ctx:Provide("leaked", function()
				eff2:Destroy()
			end)
			expect(hookDirect == "default" and hookCompVal == "default", "hook sees root default without curCtx leak")
			sig2:Destroy()
		end

		-- 3. disposeChildList fast path honors dynamically registered onDestroy / onUnobserved
		do
			const dep = Interfacer.Signal(1)
			local siblingDestroyed = false
			local depUnobs = false
			const sc = Interfacer.Scope(function()
				const sib = Interfacer.Computed(function()
					return dep() + 1
				end)
				Interfacer.Effect(function()
					const _ = dep()
					Interfacer.Cleanup(function()
						sib:OnDestroy(function()
							siblingDestroyed = true
						end)
						dep:OnUnobserved(function()
							depUnobs = true
						end)
					end)
				end)
			end)
			flush()
			sc:Destroy()
			expect(
				siblingDestroyed and depUnobs,
				"disposeChildList switches to slow path when cleanup registers hooks/destroys"
			)
			dep:Destroy()
		end

		-- 4. runComputed / runComputedProtected do not revive VALUE after reconcile hook destroys node
		do
			const a = Interfacer.Signal(true)
			const b = Interfacer.Signal(10)
			local c: any
			c = Interfacer.Computed(function()
				if a() then
					return b()
				end
				return 999
			end)
			const eff = Interfacer.Effect(function()
				const _ = c()
			end)
			flush()
			b:OnUnobserved(function()
				c:Destroy()
			end)
			a:Set(false)
			expect(c() == nil and c:Peek() == nil, "destroyed computed stays nil after reconcile hook destroys it")
			eff:Destroy()
			a:Destroy()
			b:Destroy()
		end

		-- 5. Self-writing effect calling self:Destroy() does not requeue or crash runaway
		do
			const count = Interfacer.Signal(0)
			local eff: any
			eff = Interfacer.Effect(function()
				const v = count()
				count:Set(v + 1)
				eff:Destroy()
			end)
			flush()
			expect(not Graph._internal.IsStale(eff), "destroyed self-writing effect is not requeued stale")
			count:Destroy()
		end

		-- 6. wrapComputedEquals never leaks internal sentinel to onObserved hooks
		do
			const a = Interfacer.Signal(false)
			const b = Interfacer.Signal(1)
			local leaked: any = "unset"
			local c: any
			c = Interfacer.Computed(function()
				if a() then
					const _ = b()
				end
				return nil
			end, function()
				return false
			end)
			b:OnObserved(function()
				leaked = c:Peek()
			end)
			const eff = Interfacer.Effect(function()
				const _ = c()
			end)
			flush()
			a:Set(true)
			flush()
			expect(leaked == nil, "custom equals computed never leaks sentinel table to hooks")
			eff:Destroy()
			c:Destroy()
			a:Destroy()
			b:Destroy()
		end

		-- 7. Interfacer.Safe skips fallback when tryFn destroys owning scope before throwing
		do
			local fallbackRan = false
			local leakedEffRuns = 0
			const ping = Interfacer.Signal(0)
			local safeNode: any
			local sc: any
			sc = Interfacer.Scope(function()
				safeNode = Interfacer.Safe(function()
					sc:Destroy()
					error("boom", 0)
				end, function()
					fallbackRan = true
					Interfacer.Effect(function()
						const _ = ping()
						leakedEffRuns += 1
					end)
					return "fb"
				end)
			end)
			expect(
				safeNode() == nil and not fallbackRan and leakedEffRuns == 0,
				"safe skips fallback on disposed owner"
			)
			ping:Set(1)
			flush()
			expect(leakedEffRuns == 0, "no leaked effect from disposed safe")
			ping:Destroy()
		end

		-- 8. Interfacer.Here() errors outside an owner and freezes Context handles
		do
			expectError(function()
				Interfacer.Here()
			end, "must be called inside a reactive scope or effect")
			const Ctx: any = Interfacer.Context("frozen-default")
			expectError(function()
				Ctx.Default = "hacked"
			end)
		end

		-- 9. Clean rejects empty metatable proxies without teardown
		do
			const fakeProxy = setmetatable({}, { __index = { x = 1 } })
			expect(not Graph._internal.IsCleanable(fakeProxy), "metatable proxy with no teardown is not cleanable")
		end

		-- 10. Frame.luau lazy wakeup, disconnect, and manual-mode re-arm guard
		do
			const Frame = require("../../src/Frame")
			const Clock = Interfacer.Clock
			const prevManual = Clock.IsManual()
			local listeners: { (number) -> () } = {}
			const fakeSignal = {
				Connect = function(_self: any, fn: (number) -> ())
					table.insert(listeners, fn)
					return {
						Disconnect = function()
							const idx = table.find(listeners, fn)
							if idx then
								table.remove(listeners, idx)
							end
						end,
					}
				end,
			}
			Clock.Manual(false)
			Frame._internal.SetSignal(fakeSignal)
			expect(not Frame._internal.IsConnected(), "Frame stays disconnected while idle")

			const s = Interfacer.Signal(0)
			local seen = 0
			const e = Interfacer.Effect(function()
				seen = s()
				if seen == 2 then
					Clock.Manual(true)
				end
			end)
			expect(Frame._internal.IsConnected(), "pending effect wakes Frame connection")
			listeners[1](1 / 60)
			expect(seen == 0 and not Frame._internal.IsConnected(), "Frame disconnects once idle after flush")

			-- Manual-mode switch inside stepFrame must NOT re-arm wake hooks
			s:Set(2)
			expect(Frame._internal.IsConnected(), "signal write wakes Frame")
			listeners[1](1 / 60)
			expect(
				seen == 2 and Clock.IsManual() and not Frame._internal.IsConnected(),
				"manual switch inside stepFrame disconnects cleanly"
			)
			s:Set(3)
			expect(not Frame._internal.IsConnected(), "subsequent writes in manual mode do not reconnect Frame")

			-- Leaving manual mode with pending work wakes Frame immediately; leaving idle arms wake hooks
			Frame.Init()
			Clock.Manual(false)
			expect(Frame._internal.IsConnected(), "leaving manual mode with pending work connects Frame")
			listeners[1](1 / 60)
			expect(seen == 3 and not Frame._internal.IsConnected(), "drains pending work and disconnects")
			Clock.Manual(true)
			Clock.Manual(false)
			expect(not Frame._internal.IsConnected(), "leaving manual mode while idle arms wake without connecting")

			-- Binding a signal while pending work exists connects immediately
			Clock.Manual(true)
			s:Set(4)
			Clock.Manual(false)
			Frame._internal.SetSignal(fakeSignal)
			expect(Frame._internal.IsConnected(), "setSignal connects immediately when pending work exists")
			listeners[1](1 / 60)
			expect(seen == 4 and not Frame._internal.IsConnected(), "flushes pending work and disconnects")

			e:Destroy()
			s:Destroy()
			Frame._internal.SetSignal(nil)
			Clock.Manual(prevManual)
			flush()
		end
	end
)

test(
	"graph · 0.6.0 review fixes: forceCommitNode across reconcile, disposeChildList dynamic hooks, mt.__refresh",
	function()
		-- 1a. forceCommitNode survives reconcile onUnobserved reading another custom-equals computed (stabilize, runComputedProtected, runComputed)
		do
			const gate = Interfacer.Signal(true)
			const gateComp = Interfacer.Computed(function()
				return gate()
			end)
			const dropDep = Interfacer.Signal(0)
			const otherSig = Interfacer.Signal(0)
			const otherObj = { n = 0 }
			const otherComp = Interfacer.Computed(function()
				const _ = otherSig()
				return otherObj
			end, function()
				return false
			end)
			dropDep:OnUnobserved(function()
				otherSig:Set(otherSig:Peek() + 1)
				const _ = otherComp()
			end)

			-- Height 1 (exercises stabilize + runComputedProtected)
			const outerObj = { n = 0 }
			const outerComp = Interfacer.Computed(function()
				if gate() then
					const _ = dropDep()
				end
				return outerObj
			end, function()
				return false
			end)
			local effRuns = 0
			const eff = Interfacer.Effect(function()
				const _ = outerComp()
				effRuns += 1
			end)
			flush()
			expect(effRuns == 1, "baseline live custom-equals computed")

			-- Stabilize path: reconcile drops dropDep, hook pulls otherComp, outerComp must still force-commit
			gate:Set(false)
			flush()
			expect(effRuns == 2, "stabilize preserves forceCommitNode across reconcile onUnobserved")

			-- Pull (runComputedProtected, height == 1) path
			gate:Set(true)
			flush()
			expect(effRuns == 3, "re-subscribed dropDep")
			gate:Set(false)
			const _ = outerComp()
			flush()
			expect(effRuns == 4, "runComputedProtected preserves forceCommitNode across reconcile onUnobserved")

			eff:Destroy()
			outerComp:Destroy()

			-- Height 2 (exercises runComputed via guarded(settle))
			const outerDeepObj = { n = 0 }
			const outerDeep = Interfacer.Computed(function()
				if gateComp() then
					const _ = dropDep()
				end
				return outerDeepObj
			end, function()
				return false
			end)
			local deepRuns = 0
			const deepEff = Interfacer.Effect(function()
				const _ = outerDeep()
				deepRuns += 1
			end)
			gate:Set(true)
			flush()
			const baselineDeep = deepRuns
			gate:Set(false)
			const _ = outerDeep()
			flush()
			expect(deepRuns == baselineDeep + 1, "runComputed preserves forceCommitNode across reconcile onUnobserved")

			deepEff:Destroy()
			outerDeep:Destroy()
			otherComp:Destroy()
			dropDep:Destroy()
			otherSig:Destroy()
			gateComp:Destroy()
			gate:Destroy()
		end

		-- 1b. reconcile onUnobserved destroying outer custom-equals computed clears forceCommitNode without leaking node
		do
			const collect = if env.IS_ROBLOX then nil else (_G :: any).collectgarbage
			for _, mode in { "stabilize", "pullProtected", "pullSettle" } do
				const weak = setmetatable({}, { __mode = "v" })
				do
					const gate = Interfacer.Signal(true)
					const gateComp = Interfacer.Computed(function()
						return gate()
					end)
					const dropDep = Interfacer.Signal(0)
					const outerObj = { n = 0 }
					local outerComp: any
					dropDep:OnUnobserved(function()
						outerComp:Destroy()
					end)
					outerComp = Interfacer.Computed(function()
						if if mode == "pullSettle" then gateComp() else gate() then
							const _ = dropDep()
						end
						return outerObj
					end, function()
						return false
					end)
					weak.inner = rawget(outerComp, 1)
					local effRuns = 0
					const eff = Interfacer.Effect(function()
						const _ = outerComp()
						effRuns += 1
					end)
					flush()
					expect(effRuns == 1, `baseline before reconcile-destroy ({mode})`)
					gate:Set(false)
					if mode ~= "stabilize" then
						const _ = outerComp()
					end
					flush()
					expect(
						outerComp:Peek() == nil and effRuns == 1,
						`reconcile-destroy leaves outer disposed without error ({mode})`
					)
					eff:Destroy()
					dropDep:Destroy()
					gateComp:Destroy()
					gate:Destroy()
				end
				if collect ~= nil then
					pcall(collect, "collect")
					expect(weak.inner == nil, `forceCommitNode does not retain destroyed computed ({mode})`)
				end
			end
		end

		-- 2a. disposeChildList fast-path: nested scope cleanup registering sibling onDestroy + dep:onUnobserved
		do
			const dep = Interfacer.Signal(1)
			local effDestroyed = 0
			local compDestroyed = 0
			local depUnobserved = 0
			local eff: any
			local deadComp: any
			const sc = Interfacer.Scope(function()
				eff = Interfacer.Effect(function()
					const _ = dep()
				end)
				deadComp = Interfacer.Computed(function()
					return dep() + 1
				end)
				const _ = deadComp()
				Interfacer.Scope(function()
					Interfacer.Cleanup(function()
						eff:OnDestroy(function()
							effDestroyed += 1
						end)
						deadComp:OnDestroy(function()
							compDestroyed += 1
						end)
						dep:OnUnobserved(function()
							depUnobserved += 1
						end)
					end)
				end)
			end)
			flush()
			sc:Destroy()
			expect(
				effDestroyed == 1 and compDestroyed == 1 and depUnobserved == 1,
				"nested scope cleanup dynamic hooks/destroys fire for earlier siblings in disposeChildList fast path"
			)
			dep:Destroy()
		end

		-- 2a2. disposeChildList fast-path: computed-with-children cleanup registering sibling onDestroy + dep:onUnobserved
		do
			const dep = Interfacer.Signal(1)
			local effDestroyed = 0
			local depUnobserved = 0
			local eff: any
			const sc = Interfacer.Scope(function()
				eff = Interfacer.Effect(function()
					const _ = dep()
				end)
				const compWithChild = Interfacer.Computed(function()
					Interfacer.Cleanup(function()
						eff:OnDestroy(function()
							effDestroyed += 1
						end)
						dep:OnUnobserved(function()
							depUnobserved += 1
						end)
					end)
					return 1
				end)
				const _ = compWithChild()
			end)
			flush()
			sc:Destroy()
			expect(
				effDestroyed == 1 and depUnobserved == 1,
				"computed-with-children cleanup dynamic hooks/destroys fire for earlier siblings"
			)
			dep:Destroy()
		end

		-- 2b. disposeChildList fast-path: effect child cleanup registering eff:onDestroy + sibling hooks
		do
			const dep = Interfacer.Signal(1)
			local effDestroyed = 0
			local siblingDestroyed = 0
			local depUnobserved = 0
			local eff: any
			local siblingEff: any
			const sc = Interfacer.Scope(function()
				siblingEff = Interfacer.Effect(function()
					const _ = dep()
				end)
				eff = Interfacer.Effect(function()
					const _ = dep()
					Interfacer.Cleanup(function()
						eff:OnDestroy(function()
							effDestroyed += 1
						end)
						siblingEff:OnDestroy(function()
							siblingDestroyed += 1
						end)
						dep:OnUnobserved(function()
							depUnobserved += 1
						end)
					end)
				end)
			end)
			flush()
			sc:Destroy()
			expect(
				effDestroyed == 1 and siblingDestroyed == 1 and depUnobserved == 1,
				"effect child cleanup registering eff:onDestroy runs eff.destroys and drains earlier siblings"
			)
			dep:Destroy()
		end

		-- 3. mt.__refresh hook in Interfacer.Raw and Interfacer.Read on custom Node subclasses
		do
			const sig = Interfacer.Signal(0)
			local refreshes = 0
			const CustomMT = table.clone(Graph._internal.Node)
			CustomMT.__index = CustomMT
			CustomMT.__type = Graph._internal.Node
			CustomMT.__refresh = function(_obj: any)
				refreshes += 1
				sig:Set(refreshes)
			end
			const wrapper = setmetatable({ rawget(sig :: any, 1) }, CustomMT)

			expect(Interfacer.Raw(wrapper) == 1 and refreshes == 1, "Interfacer.Raw invokes mt.__refresh before peekData")
			local seen = 0
			const eff = Interfacer.Effect(function()
				seen = Interfacer.Read(wrapper)
			end)
			flush()
			expect(seen == 2 and refreshes == 2, "Interfacer.Read invokes mt.__refresh and subscribes to inner node")
			sig:Set(99)
			flush()
			expect(
				seen == 3 and refreshes == 3,
				"effect subscribed via Interfacer.Read re-runs and refreshes on signal write"
			)
			eff:Destroy()
			sig:Destroy()
		end

		-- 4. onDestroy on already-destroyed node invokes immediately (untracked, error-isolated) without leaking liveDestroys
		do
			const deadSig = Interfacer.Signal(1)
			deadSig:Destroy()
			local ran, tracked = 0, true
			const probe = Interfacer.Signal(0)
			const comp = Interfacer.Computed(function()
				deadSig:OnDestroy(function()
					ran += 1
					tracked = Interfacer.IsTracking()
					const _ = probe()
				end)
				return 1
			end)
			expect(comp() == 1 and ran == 1 and not tracked, "onDestroy on dead node runs immediately and untracked")
			probe(1)
			expect(comp() == 1 and ran == 1, "dead onDestroy read did not subscribe enclosing computed")
			const errs = env.warnings(function()
				deadSig:OnDestroy(function()
					error("late boom")
				end)
			end)
			expect(#errs == 1, "throwing onDestroy on dead node warns instead of propagating")
			comp:Destroy()
			probe:Destroy()
		end

		-- 5. getOwner() inside root-bound Interfacer.BindContext under provide preserves nil (root) context
		do
			const Theme = Interfacer.Context("default")
			const captureOwner = Interfacer.BindContext(function()
				return Interfacer.GetOwner()
			end)
			local captured: any = nil
			const s = Theme:Provide("dark", function()
				return Interfacer.Scope(function()
					captured = captureOwner()
				end)
			end)
			const readBack = Interfacer.WithOwner(captured, function()
				return Theme:Get()
			end)
			expect(readBack == "default", `getOwner in root-bound bindContext preserves root default, got {readBack}`)
			s:Destroy()
		end

		-- 6. Interfacer.Getter and Node metamethods invoke mt.__refresh on custom Node subclasses
		do
			const sig = Interfacer.Signal(0)
			local refreshes = 0
			const CustomMT = table.clone(Graph._internal.Node)
			CustomMT.__index = CustomMT
			CustomMT.__type = Graph._internal.Node
			CustomMT.__refresh = function(_obj: any)
				refreshes += 1
				sig:Set(refreshes)
			end
			const wrapper: any = setmetatable({ rawget(sig :: any, 1) }, CustomMT)
			const getWrapper = Interfacer.Getter(wrapper)
			expect(getWrapper() == 1 and refreshes == 1, "Interfacer.Getter invokes mt.__refresh")
			expect(wrapper + 10 == 12 and refreshes == 2, "Node.__add invokes mt.__refresh")
			expect(tostring(wrapper) == "3" and refreshes == 3, "Node.__tostring invokes mt.__refresh")
			expect(-wrapper == -4 and refreshes == 4, "Node.__unm invokes mt.__refresh")
			sig:Destroy()
		end
	end
)

test("cleanup · self-disposal in Interfacer.Cleanup stops re-evaluation across all 6 reaction paths", function()
	-- 1. runComputedProtected (direct pull of unobserved computed)
	do
		const sig = Interfacer.Signal(1)
		local runs = 0
		local comp: any = nil
		local sc: any = nil
		sc = Interfacer.Scope(function()
			comp = Interfacer.Computed(function()
				runs += 1
				Interfacer.Cleanup(function(_, destroyed)
					if not destroyed then
						sc:Destroy()
					end
				end)
				return sig()
			end)
		end)
		expect(comp() == 1 and runs == 1, "initial pull runs computed once")
		sig:Set(2)
		expect(comp() == nil and runs == 1, "runComputedProtected aborts when cleanup disposes computed")
		sig:Destroy()
	end

	-- 2. runComputed (live computed refreshed via runEffectNow -> refresh)
	do
		const sig = Interfacer.Signal(1)
		local compRuns = 0
		local effRuns = 0
		local comp: any = nil
		local sc: any = nil
		sc = Interfacer.Scope(function()
			comp = Interfacer.Computed(function()
				compRuns += 1
				Interfacer.Cleanup(function(_, destroyed)
					if not destroyed then
						sc:Destroy()
					end
				end)
				return sig()
			end)
		end)
		const eff = Interfacer.Effect(function()
			effRuns += 1
			const _ = comp()
		end)
		flush()
		expect(compRuns == 1 and effRuns == 1, "initial live computed and effect ran once")
		sig:Set(2)
		eff:Get()
		expect(compRuns == 1, "runComputed aborts when cleanup disposes computed during refresh")
		eff:Destroy()
		sig:Destroy()
	end

	-- 3. checkDeferOrDispose / stabilize (live computed stabilized during flush)
	do
		const sig = Interfacer.Signal(1)
		local compRuns = 0
		local comp: any = nil
		local sc: any = nil
		sc = Interfacer.Scope(function()
			comp = Interfacer.Computed(function()
				compRuns += 1
				Interfacer.Cleanup(function(_, destroyed)
					if not destroyed then
						sc:Destroy()
					end
				end)
				return sig()
			end)
		end)
		const eff = Interfacer.Effect(function()
			const _ = comp()
		end)
		flush()
		expect(compRuns == 1, "stabilize baseline run")
		sig:Set(2)
		flush()
		expect(compRuns == 1, "stabilize skips disposed computed after checkDeferOrDispose")
		eff:Destroy()
		sig:Destroy()
	end

	-- 4. runEffectNow (direct e:get() pull of effect)
	do
		const sig = Interfacer.Signal(1)
		local runs = 0
		local sc: any = nil
		local eff: any = nil
		sc = Interfacer.Scope(function()
			eff = Interfacer.Effect(function()
				runs += 1
				Interfacer.Cleanup(function(_, destroyed)
					if not destroyed then
						sc:Destroy()
					end
				end)
				const _ = sig()
			end)
		end)
		flush()
		expect(runs == 1, "runEffectNow baseline run")
		sig:Set(2)
		eff:Get()
		expect(runs == 1, "runEffectNow aborts when cleanup disposes effect")
		sig:Destroy()
	end

	-- 5. drain (standard flush effect path)
	do
		const sig = Interfacer.Signal(1)
		local runs = 0
		local sc: any = nil
		sc = Interfacer.Scope(function()
			Interfacer.Effect(function()
				runs += 1
				Interfacer.Cleanup(function(_, destroyed)
					if not destroyed then
						sc:Destroy()
					end
				end)
				const _ = sig()
			end)
		end)
		flush()
		expect(runs == 1, "drain baseline run")
		sig:Set(2)
		flush()
		expect(runs == 1, "drain skips disposed effect after cleanup")
		sig:Destroy()
	end

	-- 6. drainCtx (context-aware flush effect path)
	do
		const Ctx = Interfacer.Context("default")
		const sig = Interfacer.Signal(1)
		local runs = 0
		local sc: any = nil
		Ctx:Provide("active", function()
			sc = Interfacer.Scope(function()
				Interfacer.Effect(function()
					runs += 1
					Interfacer.Cleanup(function(_, destroyed)
						if not destroyed then
							sc:Destroy()
						end
					end)
					const _ = sig()
				end)
			end)
		end)
		flush()
		expect(runs == 1, "drainCtx baseline run")
		sig:Set(2)
		flush()
		expect(runs == 1, "drainCtx skips disposed effect after cleanup")
		sig:Destroy()
	end
end)

test("runEffectNow · upstream refresh disposing effect aborts loop without nil source crash", function()
	const sig = Interfacer.Signal(1)
	local eff: any = nil
	local effRuns = 0
	const c1 = Interfacer.Computed(function()
		const v = sig()
		if v == 2 and eff then
			eff:Destroy()
		end
		return v
	end)
	const c2 = Interfacer.Computed(function()
		return sig() * 10
	end)
	eff = Interfacer.Effect(function()
		effRuns += 1
		const _ = c1() + c2()
	end)
	flush()
	expect(effRuns == 1, "effect subscribed to both c1 and c2")

	sig:Set(2)
	eff:Get()
	expect(effRuns == 1, "disposing effect during refresh(c1) aborts before indexing cleared c2 slot")

	c1:Destroy()
	c2:Destroy()
	sig:Destroy()
end)

test("flush · synchronous flush inside e:get() preserves outer requeue without re-entrancy", function()
	-- 1. Write during stabilize() targeting e1 while e1 calls flush() inside e1:get()
	do
		const a = Interfacer.Signal(1)
		const b = Interfacer.Signal(1)
		const c = Interfacer.Computed(function()
			const bv = b()
			if bv == 2 then
				a:Set(2)
			end
			return bv
		end)
		const keepC = Interfacer.Effect(function()
			const _ = c()
		end)
		local seen = {}
		local depth = 0
		local maxDepth = 0
		local e1: any = nil
		e1 = Interfacer.Effect(function()
			depth += 1
			if depth > maxDepth then
				maxDepth = depth
			end
			const av = a()
			table.insert(seen, av)
			if av == 10 then
				b:Set(2)
				flush()
			end
			depth -= 1
		end)
		flush()
		expect(#seen == 1 and seen[1] == 1, "baseline e1 run")

		a:Set(10)
		e1:Get()
		expect(maxDepth == 1, "e1 did not re-enter synchronously during flush() inside e1:get()")
		flush()
		expect(
			#seen == 3 and seen[2] == 10 and seen[3] == 2,
			`e1 requeued and re-ran after stabilize() wrote its dep, got {#seen} runs`
		)

		e1:Destroy()
		keepC:Destroy()
		c:Destroy()
		a:Destroy()
		b:Destroy()
	end

	-- 2. Effect e2 running during flush() inside e1:get() writing e1's dep defers instead of re-entering e1
	do
		const a = Interfacer.Signal(1)
		const b = Interfacer.Signal(1)
		const e2 = Interfacer.Effect(function()
			const bv = b()
			if bv == 2 then
				a:Set(3)
			end
		end)
		local seen = {}
		local depth = 0
		local maxDepth = 0
		local e1: any = nil
		e1 = Interfacer.Effect(function()
			depth += 1
			if depth > maxDepth then
				maxDepth = depth
			end
			const av = a()
			table.insert(seen, av)
			if av == 10 then
				b:Set(2)
				flush()
			end
			depth -= 1
		end)
		flush()
		a:Set(10)
		e1:Get()
		expect(maxDepth == 1, "e1 did not re-enter when e2 wrote e1 dep during flush()")
		flush()
		expect(#seen == 3 and seen[3] == 3, "e1 re-ran after e2 wrote its dep during flush()")

		e1:Destroy()
		e2:Destroy()
		a:Destroy()
		b:Destroy()
	end

	-- 3. Computed c directly observed by e1 changing during stabilize() inside flush() does not re-enter e1
	do
		const b = Interfacer.Signal(1)
		const c = Interfacer.Computed(function()
			return b() * 10
		end)
		local seen = {}
		local depth = 0
		local maxDepth = 0
		local e1: any = nil
		e1 = Interfacer.Effect(function()
			depth += 1
			if depth > maxDepth then
				maxDepth = depth
			end
			const cv = c()
			table.insert(seen, cv)
			if cv == 20 then
				b:Set(3)
				flush()
			end
			depth -= 1
		end)
		flush()
		b:Set(2)
		e1:Get()
		expect(maxDepth == 1, "e1 did not re-enter when observed computed stabilized during flush()")
		flush()
		expect(#seen == 3 and seen[2] == 20 and seen[3] == 30, "e1 re-ran with stabilized computed value")

		e1:Destroy()
		c:Destroy()
		b:Destroy()
	end
end)

test("wake · ERRORED live computed recovering on direct read wakes frame hook", function()
	const sig = Interfacer.Signal(1)
	local shouldFail = false
	const comp = Interfacer.Computed(function()
		const v = sig()
		if shouldFail then
			error("transient boom")
		end
		return v * 10
	end)
	local seen = 0
	const eff = Interfacer.Effect(function()
		seen = comp()
	end)
	flush()
	expect(seen == 10, "baseline live computed value")

	shouldFail = true
	sig:Set(2)
	env.warnings(flush)
	expect(not Graph._internal.HasPending(), "queue is idle after errored flush")

	shouldFail = false
	local wakes = 0
	const prevWake = Graph._internal.SetWake(function()
		wakes += 1
	end)
	const ok, err = pcall(function()
		const recovered = comp()
		expect(recovered == 20, "direct read recovers ERRORED live computed")
		expect(Graph._internal.HasPending(), "recovering live computed queues observing effect")
		expect(wakes >= 1, `recovering live computed invokes wakeHook, got {wakes}`)
		flush()
		expect(seen == 20, "observing effect runs with recovered value")
	end)
	Graph._internal.SetWake(prevWake)
	eff:Destroy()
	comp:Destroy()
	sig:Destroy()
	if not ok then
		error(err, 0)
	end
end)

test("createSignal · custom equals enforces comparator semantics without leaking global state", function()
	local eqCalls = 0
	const get, set = Interfacer.CreateSignal(10, function(a: number, b: number)
		eqCalls += 1
		return math.floor(a) == math.floor(b)
	end)
	local runs = 0
	local last = 0
	const getAlways, setAlways = Interfacer.CreateSignal("same", function()
		return false
	end)
	local alwaysRuns = 0
	const getNil, setNil = Interfacer.CreateSignal("x" :: string?, function(a: string?, b: string?)
		return a == b
	end)
	local nilRuns = 0

	const sc = Interfacer.Scope(function()
		Interfacer.CreateEffect(function()
			runs += 1
			last = get()
		end)
		Interfacer.CreateEffect(function()
			alwaysRuns += 1
			const _ = getAlways()
		end)
		Interfacer.CreateEffect(function()
			nilRuns += 1
			const _ = getNil()
		end)
	end)
	flush()
	expect(runs == 1 and last == 10, "baseline createSignal effect run")

	set(10.7)
	flush()
	expect(runs == 1 and get() == 10 and eqCalls == 1, "equal write suppressed by custom comparator")

	set(11.2)
	flush()
	expect(runs == 2 and last == 11.2 and eqCalls == 2, "unequal write updates and notifies")

	set(11.9, true)
	flush()
	expect(runs == 3 and last == 11.9 and eqCalls == 2, "force=true skips custom comparator and notifies")

	-- Custom comparator returning false even when raw a == b still notifies
	setAlways("same")
	flush()
	expect(alwaysRuns == 2, "custom comparator returning false notifies even for identical raw value")

	-- Nullable custom comparator handles nil cleanly
	setNil(nil)
	flush()
	expect(nilRuns == 2 and getNil() == nil, "custom comparator handles nil transition")
	setNil(nil)
	flush()
	expect(nilRuns == 2, "custom comparator suppresses duplicate nil")

	sc:Destroy()
end)

test("dispose · mixed tables clean numeric items without destroying dictionary metadata keys", function()
	local fnCalls = 0
	local ownerDestroyed = 0
	const ownerScope = Interfacer.Scope(function()
		Interfacer.Cleanup(function()
			ownerDestroyed += 1
		end)
	end)
	local metaDestroyed = 0
	const metaHandle = {
		Destroy = function()
			metaDestroyed += 1
		end,
	}

	Interfacer.Dispose({
		function()
			fnCalls += 1
		end,
		Owner = ownerScope,
		Meta = metaHandle,
	} :: any)

	expect(fnCalls == 1, "numeric entry in mixed table is cleaned")
	expect(ownerDestroyed == 0 and metaDestroyed == 0, "string-keyed fields on mixed table are not destroyed")

	-- Also verify custom __iter mixed tables only clean numeric entries
	local customFnCalls = 0
	const customMixed = setmetatable({
		function()
			customFnCalls += 1
		end,
		Owner = ownerScope,
	}, {
		__iter = function(self)
			return next, self, nil
		end,
	})
	Interfacer.Dispose(customMixed :: any)
	expect(customFnCalls == 1 and ownerDestroyed == 0, "custom __iter mixed table cleans numeric entries only")

	ownerScope:Destroy()
	expect(ownerDestroyed == 1, "owner scope remained intact until explicitly destroyed")
end)

test(
	"safe · synchronous reset() inside fallback warns without recursing, while deferred/event reset() retries",
	function()
		local shouldFail = true
		local tries = 0
		local savedReset: (() -> ())? = nil
		local syncReset = true

		const guarded = Interfacer.Safe(function()
			tries += 1
			if shouldFail then
				error("transient boom", 0)
			end
			return `ok:{tries}`
		end, function(_err, reset)
			savedReset = reset
			if syncReset then
				reset()
			end
			return "fallback"
		end)

		const warned = env.warnings(function()
			expect(guarded:Get() == "fallback", "synchronous reset() inside fallback returns fallback value cleanly")
		end)
		expect(#warned == 1, `synchronous reset() emits one warning, got {#warned}`)
		expect(string.find(warned[1], "reset()", 1, true) ~= nil, `warning mentions reset(): {warned[1]}`)
		expect(tries == 1, "synchronous reset() does not recurse infinitely or re-run tryFn")

		-- Deferred reset() retries normally
		syncReset = false
		shouldFail = false
		env.Task.Defer(function()
			assert(savedReset ~= nil, "reset callback captured")
			savedReset()
		end)
		env.settle()
		expect(guarded:Get() == "ok:2", "deferred reset() retries tryFn and recovers")

		-- Event-style reset() retries after a subsequent failure
		shouldFail = true
		const gate = Interfacer.Signal(0)
		local eventTries = 0
		local eventReset: (() -> ())? = nil
		const guarded2 = Interfacer.Safe(function()
			const _ = gate()
			eventTries += 1
			if shouldFail then
				error("event boom", 0)
			end
			return `recovered:{eventTries}`
		end, function(_err, reset)
			eventReset = reset
			return "err-ui"
		end)
		expect(guarded2:Get() == "err-ui" and eventTries == 1, "initial failure renders fallback")
		shouldFail = false
		assert(eventReset ~= nil, "event reset captured")
		eventReset()
		expect(guarded2:Get() == "recovered:2", "calling reset() outside fallback retries and recovers")

		guarded:Destroy()
		guarded2:Destroy()
		gate:Destroy()
	end
)

test("computed · c:peek() and Interfacer.Raw(c) after upstream write inside effect preserve normal flush re-runs", function()
	-- 1. Run-1 direct c:peek() and Interfacer.Raw(c)
	for _, useRaw in { false, true } do
		const s = Interfacer.Signal(1)
		const c = Interfacer.Computed(function()
			return s() * 10
		end)
		local runs, seen = 0, 0
		const e = Interfacer.Effect(function()
			runs += 1
			seen = c()
			if seen == 10 then
				s:Set(2)
				const _ = if useRaw then Interfacer.Raw(c) else c:Peek()
			end
		end)
		flush()
		expect(
			runs == 2 and seen == 20 and c:Peek() == 20,
			`run-1 {if useRaw then "raw" else "peek"} re-ran effect: runs={runs}, seen={seen}`
		)
		e:Destroy()
		c:Destroy()
		s:Destroy()
	end

	-- 2. Run-2 c:peek() while already subscribed to c
	const s2 = Interfacer.Signal(1)
	const trig = Interfacer.Signal(0)
	const c2 = Interfacer.Computed(function()
		return s2() * 10
	end)
	local runs2, seen2 = 0, 0
	const e2 = Interfacer.Effect(function()
		runs2 += 1
		const t = trig()
		seen2 = c2()
		if t == 1 and seen2 == 10 then
			s2:Set(3)
			const _ = c2:Peek()
		end
	end)
	flush()
	expect(runs2 == 1 and seen2 == 10, "run-2 baseline")
	trig:Set(1)
	flush()
	expect(runs2 == 3 and seen2 == 30 and c2:Peek() == 30, `run-2 peek re-ran effect: runs={runs2}, seen={seen2}`)
	e2:Destroy()
	c2:Destroy()
	trig:Destroy()
	s2:Destroy()

	-- 3. Interfacer.Untrack c:peek() and Interfacer.Untrack(c) after reading c()
	for _, useCall in { false, true } do
		const s3 = Interfacer.Signal(1)
		const c3 = Interfacer.Computed(function()
			return s3() * 10
		end)
		local runs3, seen3 = 0, 0
		const e3 = Interfacer.Effect(function()
			runs3 += 1
			seen3 = c3()
			if seen3 == 10 then
				Interfacer.Untrack(function()
					s3:Set(2)
					if useCall then
						const _ = c3()
					else
						const _ = c3:Peek()
					end
				end)
			end
		end)
		flush()
		expect(
			runs3 == 2 and seen3 == 20 and c3:Peek() == 20,
			`untrack {if useCall then "call" else "peek"} re-ran effect: runs={runs3}, seen={seen3}`
		)
		e3:Destroy()
		c3:Destroy()
		s3:Destroy()
	end

	-- 4. Nested inner effect calling c:peek() or c() marks outer effect without looping inner
	for _, innerTracked in { false, true } do
		const s4 = Interfacer.Signal(1)
		const c4 = Interfacer.Computed(function()
			return s4() * 10
		end)
		local outerRuns, outerSeen, innerRuns, innerSeen = 0, 0, 0, 0
		local inner: any = nil
		const outer = Interfacer.Effect(function()
			outerRuns += 1
			outerSeen = c4()
			if outerSeen == 10 then
				s4:Set(2)
				inner:Peek()
			end
		end)
		inner = Interfacer.Effect(function()
			innerRuns += 1
			innerSeen = if innerTracked then c4() else c4:Peek()
		end)
		flush()
		expect(
			outerRuns == 2 and outerSeen == 20 and innerSeen == 20 and innerRuns == 1,
			`nested inner ({innerTracked}): outerRuns={outerRuns}, outerSeen={outerSeen}, innerRuns={innerRuns}, innerSeen={innerSeen}`
		)
		outer:Destroy()
		inner:Destroy()
		c4:Destroy()
		s4:Destroy()
	end

	-- 5. First read of c() AFTER writing upstream signal does not spuriously re-run
	const s5 = Interfacer.Signal(1)
	const c5 = Interfacer.Computed(function()
		return s5() * 10
	end)
	local runs5, seen5 = 0, 0
	const e5 = Interfacer.Effect(function()
		runs5 += 1
		if s5:Peek() == 1 then
			s5:Set(2)
		end
		seen5 = c5()
	end)
	flush()
	expect(runs5 == 1 and seen5 == 20, `first read after write runs once: runs={runs5}, seen={seen5}`)
	e5:Destroy()
	c5:Destroy()
	s5:Destroy()

	-- 6. Second tracked read of c() after upstream write still re-runs because first read saw stale value
	const s6 = Interfacer.Signal(1)
	const c6 = Interfacer.Computed(function()
		return s6() * 10
	end)
	local runs6, first6, second6 = 0, 0, 0
	const e6 = Interfacer.Effect(function()
		runs6 += 1
		first6 = c6()
		if first6 == 10 then
			s6:Set(2)
		end
		second6 = c6()
	end)
	flush()
	expect(
		runs6 == 2 and first6 == 20 and second6 == 20,
		`second read after stale first read re-ran: runs={runs6}, first={first6}, second={second6}`
	)
	e6:Destroy()
	c6:Destroy()
	s6:Destroy()

	-- 7. Downstream computed c pulling upstream u already read by active effect e (c(), c:peek(), and u:peek())
	for _, mode in { "tracked", "peekC", "peekU", "throwAfterPull" } do
		const su = Interfacer.Signal(1)
		const u = Interfacer.Computed(function()
			return su() * 10
		end)
		const cd = Interfacer.Computed(function()
			const uv = if mode == "peekU" then u:Peek() else u()
			if mode == "throwAfterPull" and uv == 20 then
				error("downstream boom", 0)
			end
			return uv + 1
		end)
		local dRuns, seenU, seenC = 0, 0, 0
		const ed = Interfacer.Effect(function()
			dRuns += 1
			seenU = u()
			if seenU == 10 then
				su:Set(2)
			end
			if mode == "peekC" then
				seenC = cd:Peek()
			elseif mode == "throwAfterPull" then
				const ok, val = pcall(function()
					return cd()
				end)
				if ok then
					seenC = val
				end
			else
				seenC = cd()
			end
		end)
		flush()
		const expectedC = if mode == "throwAfterPull" then 0 else 21
		expect(
			dRuns == 2 and seenU == 20 and seenC == expectedC and u:Peek() == 20,
			`downstream computed ({mode}) re-ran effect: runs={dRuns}, seenU={seenU}, seenC={seenC}`
		)
		ed:Destroy()
		cd:Destroy()
		u:Destroy()
		su:Destroy()
	end

	-- 8. Downstream computed c pulling upstream u that e did NOT read earlier does not spuriously re-run e
	const su8 = Interfacer.Signal(1)
	const u8 = Interfacer.Computed(function()
		return su8() * 10
	end)
	const c8 = Interfacer.Computed(function()
		return u8() + 1
	end)
	local runs8, seen8 = 0, 0
	const e8 = Interfacer.Effect(function()
		runs8 += 1
		if su8:Peek() == 1 then
			su8:Set(2)
		end
		seen8 = c8()
	end)
	flush()
	expect(runs8 == 1 and seen8 == 21, `downstream first read after write runs once: runs={runs8}, seen={seen8}`)
	e8:Destroy()
	c8:Destroy()
	u8:Destroy()
	su8:Destroy()
end)

test(
	"stabilizeSameSlow & markChanged · nested flush marks outer effects on custom-equals force-commit and error heal",
	function()
		-- 1. Custom equals same-identity force-commit inside nested flush
		const s = Interfacer.Signal(1)
		const box = { v = 0 }
		const c = Interfacer.Computed(function()
			box.v = s()
			return box
		end, function()
			return false
		end)
		const keepLive = Interfacer.Effect(function()
			const _ = c()
		end)
		flush()

		local outerRuns, lastSeen = 0, 0
		const outer = Interfacer.Effect(function()
			outerRuns += 1
			const cur = c()
			lastSeen = cur.v
			if lastSeen == 1 then
				s:Set(2)
				flush()
			end
		end)
		outer:Peek()
		flush()
		expect(
			outerRuns == 2 and lastSeen == 2 and box.v == 2,
			`same-identity force-commit re-ran outer effect: outerRuns={outerRuns}, lastSeen={lastSeen}`
		)
		outer:Destroy()
		keepLive:Destroy()
		c:Destroy()
		s:Destroy()

		-- 2. Error healing (same value before/after error) inside nested flush via markChanged
		const bad = Interfacer.Signal(false)
		const healComp = Interfacer.Computed(function()
			if bad() then
				error("boom", 0)
			end
			return 42
		end)
		const liveObs = Interfacer.Effect(function()
			const _ = pcall(function()
				return healComp()
			end)
		end)
		flush()
		bad:Set(true)
		flush()

		local healOuterRuns = 0
		local healLastOk = false
		local healLastVal: any = nil
		const healOuter = Interfacer.Effect(function()
			healOuterRuns += 1
			const ok, val = pcall(function()
				return healComp()
			end)
			healLastOk, healLastVal = ok, val
			if not ok then
				bad:Set(false)
				flush()
			end
		end)
		healOuter:Peek()
		flush()
		expect(
			healOuterRuns == 2 and healLastOk and healLastVal == 42,
			`error heal inside nested flush re-ran outer effect: runs={healOuterRuns}, ok={healLastOk}, val={healLastVal}`
		)
		healOuter:Destroy()
		liveObs:Destroy()
		healComp:Destroy()
		bad:Destroy()
	end
)

test("signal · custom equals runs untracked and restores curNode on error", function()
	-- 1. Interfacer.Signal custom equals does not subscribe caller effect to signals read inside equals
	const hidden1 = Interfacer.Signal(10)
	const s1 = Interfacer.Signal(0, function(a, b)
		const _ = hidden1()
		return a == b
	end)
	local runs1 = 0
	const e1 = Interfacer.Effect(function()
		runs1 += 1
		s1:Set(1)
	end)
	flush()
	expect(runs1 == 1 and s1:Peek() == 1, "Interfacer.Signal equals baseline")
	hidden1:Set(20)
	flush()
	expect(runs1 == 1, `Interfacer.Signal equals ran untracked: runs={runs1}`)
	e1:Destroy()
	s1:Destroy()
	hidden1:Destroy()

	-- 2. Interfacer.CreateSignal custom equals does not subscribe caller effect
	const hidden2 = Interfacer.Signal(10)
	const get2, set2 = Interfacer.CreateSignal(0, function(a, b)
		const _ = hidden2()
		return a == b
	end)
	local runs2 = 0
	const e2 = Interfacer.Effect(function()
		runs2 += 1
		set2(1)
	end)
	flush()
	expect(runs2 == 1 and get2() == 1, "Interfacer.CreateSignal equals baseline")
	hidden2:Set(20)
	flush()
	expect(runs2 == 1, `Interfacer.CreateSignal equals ran untracked: runs={runs2}`)
	e2:Destroy()
	hidden2:Destroy()

	-- 3. Throwing equals propagates error and restores curNode cleanly for both signal and createSignal
	const after1 = Interfacer.Signal(1)
	const badSig = Interfacer.Signal(0, function()
		error("eq boom 1", 0)
	end)
	local err1Runs, err1Caught = 0, ""
	const errEff1 = Interfacer.Effect(function()
		err1Runs += 1
		const ok, err = pcall(function()
			badSig:Set(1)
		end)
		if not ok then
			err1Caught = tostring(err)
		end
		const _ = after1()
	end)
	flush()
	expect(err1Runs == 1 and string.find(err1Caught, "eq boom 1", 1, true) ~= nil, "signal equals error propagated")
	after1:Set(2)
	flush()
	expect(err1Runs == 2, "curNode restored after throwing Interfacer.Signal equals")
	errEff1:Destroy()
	badSig:Destroy()
	after1:Destroy()

	const after2 = Interfacer.Signal(1)
	const _, badSet2 = Interfacer.CreateSignal(0, function()
		error("eq boom 2", 0)
	end)
	local err2Runs, err2Caught = 0, ""
	const errEff2 = Interfacer.Effect(function()
		err2Runs += 1
		const ok, err = pcall(function()
			badSet2(1)
		end)
		if not ok then
			err2Caught = tostring(err)
		end
		const _ = after2()
	end)
	flush()
	expect(
		err2Runs == 1 and string.find(err2Caught, "eq boom 2", 1, true) ~= nil,
		"createSignal equals error propagated"
	)
	after2:Set(2)
	flush()
	expect(err2Runs == 2, "curNode restored after throwing Interfacer.CreateSignal equals")
	errEff2:Destroy()
	after2:Destroy()
end)

test("perf invariants · outerEpoch guard and readThisRunFrom short-circuit preserve outer re-runs", function()
	-- 1. Computed read inside effect writes a signal upstream of an earlier computed read -> outer effect must re-run
	do
		const src = Interfacer.Signal(1)
		const a = Interfacer.Computed(function()
			return src() * 10
		end)
		local wrote = false
		const b = Interfacer.Computed(function()
			if not wrote then
				wrote = true
				src:Set(2)
				return a() + 1
			end
			return a() + 1
		end)
		local seen: { number } = {}
		const eff = Interfacer.Effect(function()
			const va = a()
			const vb = b()
			table.insert(seen, va * 1000 + vb)
		end)
		flush()
		expect(
			#seen == 2 and seen[1] == 10021 and seen[2] == 20021,
			`outerEpoch must invalidate on write inside computed: got {#seen} runs ({seen[1]}, {seen[2]})`
		)
		eff:Destroy()
		b:Destroy()
		a:Destroy()
		src:Destroy()
	end

	-- 2. Effect writes before pulling a computed that re-evaluates an earlier read (effEpoch ~= epoch)
	do
		const gate = Interfacer.Signal(1)
		const a = Interfacer.Computed(function()
			return gate() * 3
		end)
		const b = Interfacer.Computed(function()
			return a() + 1
		end)
		local seenA: { number } = {}
		local bumped = false
		const eff = Interfacer.Effect(function()
			const va = a()
			table.insert(seenA, va)
			if not bumped then
				bumped = true
				gate:Set(2)
				const _ = b()
			end
		end)
		flush()
		expect(
			#seenA == 2 and seenA[1] == 3 and seenA[2] == 6,
			`pre-write effEpoch check: {#seenA} ({seenA[1]}, {seenA[2]})`
		)
		eff:Destroy()
		b:Destroy()
		a:Destroy()
		gate:Destroy()
	end

	-- 3. Depth-2 nested effects (outer -> inner -> computed -> write upstream of both outer and inner)
	do
		const s = Interfacer.Signal(1)
		const a = Interfacer.Computed(function()
			return s() * 5
		end)
		local tripped = false
		const c = Interfacer.Computed(function()
			if not tripped then
				tripped = true
				s:Set(2)
			end
			return a()
		end)
		local outerSeen: { number } = {}
		local innerSeen: { number } = {}
		local innerEff: any = nil
		const outerEff = Interfacer.Effect(function()
			const va = a()
			table.insert(outerSeen, va)
			if innerEff == nil then
				innerEff = Interfacer.Effect(function()
					const innerA = a()
					table.insert(innerSeen, innerA)
					const _ = c()
				end)
				innerEff:Get()
			end
		end)
		flush()
		expect(
			#outerSeen == 2 and outerSeen[1] == 5 and outerSeen[2] == 10,
			`depth-2 nested effect outerEpoch=-1 re-queues outer: {#outerSeen} ({outerSeen[1]}, {outerSeen[2]})`
		)
		expect(
			#innerSeen == 2 and innerSeen[1] == 5 and innerSeen[2] == 10,
			`depth-2 activeEffects re-queues inner: {#innerSeen} ({innerSeen[1]}, {innerSeen[2]})`
		)
		if innerEff then
			innerEff:Destroy()
		end
		outerEff:Destroy()
		c:Destroy()
		a:Destroy()
		s:Destroy()
	end

	-- 4. Diverged effect (curIdx == DIVERGED): untouched computed does NOT spuriously re-run, read computed DOES
	do
		const sw = Interfacer.Signal(true)
		const x = Interfacer.Signal(1)
		const y = Interfacer.Signal(10)
		const z = Interfacer.Signal(100)
		const cx = Interfacer.Computed(function()
			return x() + 1
		end)
		const cy = Interfacer.Computed(function()
			return y() + 1
		end)
		const cz = Interfacer.Computed(function()
			return z() + 1
		end)
		local touchedUntouched = false
		const untouchedWriter = Interfacer.Computed(function()
			if not sw() and not touchedUntouched then
				touchedUntouched = true
				z:Set(101)
				return cz()
			end
			return 0
		end)
		local runs = 0
		local lastX = 0
		const eff = Interfacer.Effect(function()
			runs += 1
			if sw() then
				const _ = cy()
				lastX = cx()
			else
				-- Read order diverges from previous run (curIdx -> DIVERGED); cz was never read by eff (seen < run)
				lastX = cx()
				const _ = untouchedWriter()
			end
		end)
		flush()
		expect(runs == 1 and lastX == 2, "diverged baseline")
		sw:Set(false)
		flush()
		expect(
			runs == 2 and lastX == 2,
			`diverged effect must not spuriously re-run on untouched computed: runs={runs}, lastX={lastX}`
		)

		-- Paired positive case: diverged effect reads cx, then a nested computed also reads cx
		-- (advancing cx[SEEN] > run) and writes x; readThisRunFrom must still report read (seen >= run).
		local wroteX = false
		const readWriter = Interfacer.Computed(function()
			if not sw() and not wroteX then
				wroteX = true
				const _ = cx()
				x:Set(2)
				return 1
			end
			return 0
		end)
		local posRuns = 0
		local posLastX = 0
		sw:Set(true)
		flush()
		const posEff = Interfacer.Effect(function()
			posRuns += 1
			if sw() then
				const _ = cy()
				posLastX = cx()
			else
				posLastX = cx()
				const _ = readWriter()
			end
		end)
		flush()
		expect(posRuns == 1 and posLastX == 2, "diverged positive baseline")
		sw:Set(false)
		flush()
		expect(
			posRuns == 3 and posLastX == 3,
			`diverged effect must re-run when read computed has seen > run: runs={posRuns}, lastX={posLastX}`
		)
		posEff:Destroy()
		readWriter:Destroy()
		eff:Destroy()
		untouchedWriter:Destroy()
		cz:Destroy()
		cy:Destroy()
		cx:Destroy()
		z:Destroy()
		y:Destroy()
		x:Destroy()
		sw:Destroy()
	end
end)

test("perf invariants · ACTIVATING bottom-up goLive/goLiveIter cycle rollback and deep DAG heights", function()
	-- 1. Deep (> ITER_DEPTH = 128) diamond DAG activates glitch-free with exact topological order
	do
		const s1 = Interfacer.Signal(1)
		const s2 = Interfacer.Signal(2)
		local a: any = Interfacer.Computed(function()
			return s1() + s2()
		end)
		local b: any = Interfacer.Computed(function()
			return s2() * 2
		end)
		local evals = 0
		for _ = 1, 150 do
			const pa, pb = a, b
			a = Interfacer.Computed(function()
				evals += 1
				return pa() + 1
			end)
			b = Interfacer.Computed(function()
				evals += 1
				return pa() - pb()
			end)
		end
		local lastSum = 0
		const eff = Interfacer.Effect(function()
			lastSum = a() + b()
		end)
		flush()
		expect(evals == 300, `deep DAG initial build evals={evals}`)
		evals = 0
		s1:Set(3)
		s2:Set(5)
		flush()
		expect(evals == 300, `deep DAG glitch-free single propagation evals={evals}`)
		const expectedA = 3 + 5 + 150
		expect(a:Peek() == expectedA and lastSum ~= 0, `deep DAG values preserved: a={a:Peek()}`)
		eff:Destroy()
		s1:Destroy()
		s2:Destroy()
	end

	-- 2. Cycle bridging already-live computed P -> dead A -> dead A2 -> live X (downstream of P) rolls back cleanly
	do
		const toggle = Interfacer.Signal(false)
		const base = Interfacer.Signal(1)
		local a: any
		local p: any
		local x: any
		p = Interfacer.Computed(function()
			if toggle() then
				return a()
			end
			return base()
		end)
		x = Interfacer.Computed(function()
			return p() + 10
		end)
		const a2 = Interfacer.Computed(function()
			return x() + 1
		end)
		a = Interfacer.Computed(function()
			return a2() + 1
		end)
		-- Populate dead subgraph a -> a2 -> x before forming cycle
		expect(a() == 13, "dead subgraph baseline before cycle")
		local observedX = 0
		const eff = Interfacer.Effect(function()
			observedX = x()
		end)
		flush()
		expect(observedX == 11, "live P -> X baseline")
		expect(
			not Graph._internal.IsObserved(a) and not Graph._internal.IsObserved(a2),
			"dead subgraph unobserved before cycle"
		)

		toggle:Set(true)
		const ok, err = pcall(function()
			return p()
		end)
		expect(not ok and string.find(tostring(err), "circular", 1, true) ~= nil, `expected cycle error, got: {err}`)
		-- Second read while toggle is still true must still report the circular error (finishErrored stamped ERRORED)
		const ok2, err2 = pcall(function()
			return p()
		end)
		expect(
			not ok2 and string.find(tostring(err2), "circular", 1, true) ~= nil,
			`repeated read during active cycle must still error, got: ok={ok2}, err={err2}`
		)
		expect(
			not Graph._internal.IsObserved(a) and not Graph._internal.IsObserved(a2),
			"rollback left dead subgraph cleanly unobserved (no leaked ACTIVATING)"
		)

		-- Graph recovers cleanly once cycle toggle is cleared
		toggle:Set(false)
		base:Set(5)
		flush()
		expect(observedX == 15, `live graph recovered after cycle rollback: observedX={observedX}`)
		eff:Destroy()
		a:Destroy()
		a2:Destroy()
		x:Destroy()
		p:Destroy()
		base:Destroy()
		toggle:Destroy()
	end

	-- 3. Deep (> ITER_DEPTH) dead cycle activates via goLiveIter, detects back-edge, and rolls back cleanly
	do
		const gate = Interfacer.Signal(false)
		local head: any
		local cur: any = Interfacer.Computed(function()
			if gate() then
				return head()
			end
			return 0
		end)
		const nodes: { any } = { cur }
		for _ = 1, 140 do
			const prev = cur
			cur = Interfacer.Computed(function()
				return prev() + 1
			end)
			table.insert(nodes, cur)
		end
		head = cur
		expect(head() == 140, "deep dead chain baseline")
		gate:Set(true)
		-- Populate dead cyclic edge cur -> head (dead pull returns cached value), then activate via goLiveIter (>128)
		const _ = head()
		const eff = Interfacer.Effect(function()
			const _ = head()
		end)
		const ok, err = pcall(function()
			eff:Get()
		end)
		expect(
			not ok and string.find(tostring(err), "circular", 1, true) ~= nil,
			`deep dead cycle activates via goLiveIter and reports circular dependency, got: {err}`
		)
		for _, n in nodes do
			expect(not Graph._internal.IsObserved(n), "deep rollback leaves no node stuck as observed/ACTIVATING")
		end
		eff:Destroy()
		for _, n in nodes do
			n:Destroy()
		end
		gate:Destroy()
	end

	-- 4. Deep (> ITER_DEPTH) dead cycle rollback with hasHooks == true (exercises goLiveIter raiseVisit/repairHeights rollback)
	do
		const gate = Interfacer.Signal(false)
		const tallSeed = Interfacer.Signal(1)
		local tall: any = tallSeed
		for _ = 1, 20 do
			const prevTall = tall
			tall = Interfacer.Computed(function()
				return prevTall() + 1
			end)
		end
		local head: any
		local cur: any = Interfacer.Computed(function()
			if gate() then
				return head()
			end
			return 0
		end)
		const nodes: { any } = { cur }
		for i = 1, 140 do
			const prev = cur
			if i == 70 then
				cur = Interfacer.Computed(function()
					return prev() + tall()
				end)
			else
				cur = Interfacer.Computed(function()
					return prev() + 1
				end)
			end
			table.insert(nodes, cur)
		end
		head = cur
		-- Keep hasHooks == true while activating the deep dead cycle
		head:OnObserved(function() end)
		expect(head() == 139 + 21, "deep hooked dead chain baseline")
		gate:Set(true)
		const _ = head()
		const eff = Interfacer.Effect(function()
			const _ = head()
		end)
		const ok, err = pcall(function()
			eff:Get()
		end)
		expect(
			not ok and string.find(tostring(err), "circular", 1, true) ~= nil,
			`deep hooked dead cycle must report circular error, got: {err}`
		)
		for _, n in nodes do
			expect(not Graph._internal.IsObserved(n), "deep hooked rollback leaves no node stuck observed")
		end
		head:OnObserved(nil)
		eff:Destroy()
		for _, n in nodes do
			n:Destroy()
		end
		gate:Destroy()
		tallSeed:Destroy()
	end

	-- 5. Dead cycle activated via flush() (exercises drain() inline goLive rollback path)
	do
		const gate = Interfacer.Signal(false)
		local head: any
		const c1 = Interfacer.Computed(function()
			if gate() then
				return head()
			end
			return 1
		end)
		const c2 = Interfacer.Computed(function()
			return c1() + 1
		end)
		head = c2
		expect(head() == 2, "flush cycle baseline")
		gate:Set(true)
		const _ = head()
		const eff = Interfacer.Effect(function()
			const _ = head()
		end)
		const warns = env.warnings(flush)
		expect(
			#warns == 1 and string.find(warns[1], "circular", 1, true) ~= nil,
			`drain() inline goLive rollback must report circular error via flush(), got {#warns} warns`
		)
		expect(
			not Graph._internal.IsObserved(c1) and not Graph._internal.IsObserved(c2),
			"drain() rollback leaves dead cycle nodes cleanly unobserved"
		)
		eff:Destroy()
		c2:Destroy()
		c1:Destroy()
		gate:Destroy()
	end
end)

test(
	"perf invariants · review regressions (runComputedProtected cycle, suspend flush, deferOuterEffect, stabilizeNested)",
	function()
		-- 1. runComputedProtected reconcile cycle inside pcall does not corrupt outer curIdx/curNew, leak livePull, or skip finishErrored
		do
			const keep = Interfacer.Signal(1)
			const trigger = Interfacer.Signal(false)
			local a: any
			local x: any
			local innerEff: any = nil
			a = Interfacer.Computed(function()
				if trigger() then
					if innerEff == nil then
						innerEff = Interfacer.Effect(function()
							const _ = x()
						end)
						innerEff:Get()
					end
					return x() + 1
				end
				return 10
			end)
			x = Interfacer.Computed(function()
				return a() + 100
			end)
			expect(a() == 10, "dormant baseline")
			local caught: any = nil
			local caughtSecond: any = nil
			local seenKeep = 0
			local outerRuns = 0
			const outer = Interfacer.Effect(function()
				outerRuns += 1
				seenKeep = keep()
				if trigger() then
					const ok1, err1 = pcall(function()
						return a()
					end)
					caught = if not ok1 then tostring(err1) else nil
					const ok2, err2 = pcall(function()
						return a()
					end)
					caughtSecond = if not ok2 then tostring(err2) else nil
				end
			end)
			flush()
			expect(outerRuns == 1 and seenKeep == 1, "outer baseline")
			trigger:Set(true)
			env.warnings(flush)
			expect(
				caught ~= nil and string.find(caught, "circular", 1, true) ~= nil,
				`expected cycle error on first pcall(a), got: {caught}`
			)
			expect(
				caughtSecond ~= nil and string.find(caughtSecond, "circular", 1, true) ~= nil,
				`expected cycle error on repeated pcall(a) in same epoch (finishErrored), got: {caughtSecond}`
			)
			-- Verify livePull did not leak: a dormant computed must see isLiveTracking() == false
			local dormantSawLive: boolean? = nil
			const probe = Interfacer.Computed(function()
				dormantSawLive = Graph._internal.IsLiveTracking()
				return 1
			end)
			expect(probe() == 1 and dormantSawLive == false, `livePull leaked after reconcile cycle: {dormantSawLive}`)
			-- Verify outer effect kept its subscription to keep (curIdx/curNew were not corrupted)
			trigger:Set(false)
			keep:Set(2)
			flush()
			expect(seenKeep == 2, `outer effect must stay subscribed to keep after caught cycle: seenKeep={seenKeep}`)
			if innerEff ~= nil then
				innerEff:Destroy()
			end
			outer:Destroy()
			probe:Destroy()
			x:Destroy()
			a:Destroy()
			trigger:Destroy()
			keep:Destroy()
		end

		-- 2. Re-entrant flush() from suspend sites (isolate, onObserved, dispose, custom equals) inside a non-effect computed pull
		do
			const s1 = Interfacer.Signal(1)
			const s2 = Interfacer.Signal(10)
			const side = Interfacer.Signal(0)
			local sideRuns = 0
			const sideEff = Interfacer.Effect(function()
				const _ = side()
				sideRuns += 1
			end)
			flush()
			expect(sideRuns == 1, "side effect baseline")

			const eqSig = Interfacer.Signal(0, function(a: number, b: number)
				side:Set(side:Peek() + 1)
				flush()
				return a == b
			end)
			const hookedSig = Interfacer.Signal(0)
			hookedSig:OnObserved(function()
				side:Set(side:Peek() + 1)
				flush()
			end)
			local hookedEff: any = nil
			local didWork = false
			const c = Interfacer.Computed(function()
				const v1 = s1()
				if not didWork then
					didWork = true
					-- (a) isolate calling flush()
					Graph._internal.Isolate(function()
						side:Set(side:Peek() + 1)
						flush()
					end)
					-- (b) dispose cleanup calling flush()
					Interfacer.Dispose(function()
						side:Set(side:Peek() + 1)
						flush()
					end)
					-- (c) custom signal equals calling flush()
					eqSig:Set(1)
					-- (d) onObserved hook calling flush()
					hookedEff = Interfacer.Effect(function()
						const _ = hookedSig()
					end)
					hookedEff:Get()
				end
				const v2 = s2()
				return v1 + v2
			end)
			expect(c() == 11, "computed survives suspend-site flush() calls")
			expect(sideRuns == 5, `all four suspend-site flushes drained sideEff: sideRuns={sideRuns}`)
			s1:Set(2)
			expect(c() == 12, "enclosing computed retained s1 after suspend-site flushes")
			s2:Set(20)
			expect(c() == 22, "enclosing computed retained s2 after suspend-site flushes")

			hookedSig:OnObserved(nil)
			if hookedEff ~= nil then
				hookedEff:Destroy()
			end
			sideEff:Destroy()
			c:Destroy()
			hookedSig:Destroy()
			eqSig:Destroy()
			side:Destroy()
			s2:Destroy()
			s1:Destroy()
		end

		-- 3. deferOuterEffect notifies activeEffects[e] when the same effect also occupies outerEff
		do
			const arm = Interfacer.Signal(false)
			const sigA = Interfacer.Signal(1)
			const sigB = Interfacer.Signal(10)
			const trig2 = Interfacer.Signal(0)
			const trig3 = Interfacer.Signal(0)
			local e1Runs = 0
			local lastB = 0
			local reentered = false
			local wroteB = false

			const e2 = Interfacer.Effect(function()
				const t = trig2()
				if t == 1 then
					sigA:Set(2)
				end
			end)
			const e3 = Interfacer.Effect(function()
				const t = trig3()
				if t == 1 and not wroteB then
					wroteB = true
					sigB:Set(20)
				end
			end)
			const c = Interfacer.Computed(function()
				const t = trig3()
				if t == 1 then
					e3:Get()
				end
				return t
			end)
			local e1: any
			e1 = Interfacer.Effect(function()
				e1Runs += 1
				const armed = arm()
				const a = sigA()
				if not armed then
					-- Baseline run so e1 observes both sigA and sigB
					lastB = sigB()
					return
				end
				if a == 1 and not reentered then
					reentered = true
					trig2:Set(1)
					e2:Get() -- writes sigA, requeuing outer e1 (STAMP = 0)
					trig3:Set(1)
					e1:Get() -- synchronous self-reentry: outer e1 in outerSlot (sigB not read), inner e1 runs
				else
					lastB = sigB()
					const _ = c() -- c runs e3:get() while inner e1 is in activeEffects[e1] with frame[4] == false
				end
			end)
			flush()
			expect(lastB == 10 and e1Runs == 1, "self-reentrant baseline")
			arm:Set(true)
			flush()
			expect(
				lastB == 20 and e1Runs >= 4,
				`self-reentrant effect must receive deferred sigB write via activeEffects[e1]: lastB={lastB}, runs={e1Runs}`
			)
			e1:Destroy()
			c:Destroy()
			e3:Destroy()
			e2:Destroy()
			trig3:Destroy()
			trig2:Destroy()
			sigB:Destroy()
			sigA:Destroy()
			arm:Destroy()
		end

		-- 4. stabilizeNested parity: multi-observer fan-out + forceCommitNode error recovery inside nested flush
		do
			const src = Interfacer.Signal(1)
			const failFlag = Interfacer.Signal(true)
			const mid = Interfacer.Computed(function()
				if failFlag() then
					error("mid-boom", 0)
				end
				return src() * 10
			end)
			const d1 = Interfacer.Computed(function()
				const ok, v = pcall(function()
					return mid()
				end)
				return if ok then v + 1 else -1
			end)
			const d2 = Interfacer.Computed(function()
				const ok, v = pcall(function()
					return mid()
				end)
				return if ok then v + 2 else -2
			end)
			local outD1, outD2, outMid, e3Runs = 0, 0, 0, 0
			const e3 = Interfacer.Effect(function()
				e3Runs += 1
				outD1 = d1()
				outD2 = d2()
				const ok, v = pcall(function()
					return mid()
				end)
				outMid = if ok then v else -99
			end)
			local outerRuns = 0
			local outerSeen = 0
			local flipped = false
			const e1 = Interfacer.Effect(function()
				outerRuns += 1
				const ok, v = pcall(function()
					return mid()
				end)
				outerSeen = if ok then v else -99
				if not flipped then
					flipped = true
					failFlag:Set(false)
					src:Set(2)
					flush() -- enters stabilizeNested with nestedRunning > 0 and multi-observer fan-out on mid
				end
			end)
			flush()
			expect(
				outMid == 20 and outD1 == 21 and outD2 == 22 and outerSeen == 20 and outerRuns == 2 and e3Runs >= 2,
				`stabilizeNested multi-observer fan-out + recovery mismatch: outMid={outMid}, outD1={outD1}, outD2={outD2}, outerSeen={outerSeen}, outerRuns={outerRuns}, e3Runs={e3Runs}`
			)
			e1:Destroy()
			e3:Destroy()
			d2:Destroy()
			d1:Destroy()
			mid:Destroy()
			failFlag:Destroy()
			src:Destroy()
		end
	end
)

test("pullGraph releases pooled stack and busy flag after a computed throws", function()
	const collect = if env.IS_ROBLOX then nil else (_G :: any).collectgarbage
	const weak: { [number]: any } = setmetatable({}, { __mode = "v" }) :: any
	const flag = Interfacer.Signal(true)
	do
		const src = Interfacer.Signal(1)
		const mid = Interfacer.Computed(function()
			if flag() then
				error("pull boom", 0)
			end
			return src() * 10
		end)
		const leaf = Interfacer.Computed(function()
			return mid() + 1
		end)
		weak[1] = rawget(mid :: any, 1)
		weak[2] = rawget(leaf :: any, 1)
		const ok = pcall(function()
			return leaf()
		end)
		expect(not ok, "pulling through throwing computed should error")
		leaf:Destroy()
		mid:Destroy()
		src:Destroy()
	end
	if type(collect) == "function" then
		collect("collect")
		collect("collect")
		expect(weak[1] == nil and weak[2] == nil, "pullGraph pool must not retain errored computed nodes")
	end
	flag:Set(false)
	const src2 = Interfacer.Signal(5)
	const c2 = Interfacer.Computed(function()
		return src2() * 2
	end)
	expect(c2() == 10, "subsequent pullGraph should succeed after prior error")
	c2:Destroy()
	src2:Destroy()
	flag:Destroy()
end)

test(
	"graph · setter after Destroy with custom equals is safe, unowned createEffect warns, untrack forwards args",
	function()
		const sig = Interfacer.Signal({ x = 1 }, function(a: { x: number }, b: { x: number })
			return a.x == b.x
		end)
		const setSig = Interfacer.Setter(sig)
		sig:Destroy()
		const ok, err = pcall(setSig, { x = 2 })
		expect(ok, `setter on destroyed signal with custom equals must not throw, got {err}`)

		-- Variadic untrack forwards args without allocating a closure
		const a = Interfacer.Signal(10)
		const out1, out2 = Interfacer.Untrack(function(x: number, y: string): (number, string)
			return a() + x, y .. "!"
		end, 5, "ok")
		expect(out1 == 15 and out2 == "ok!", "untrack forwards variadic args and multi-return values")
		a:Destroy()

		-- Unowned createEffect emits a warning
		const warnings = env.warnings(function()
			Interfacer.CreateEffect(function() end)
		end)
		expect(
			#warnings == 1
				and string.find(warnings[1], "Interfacer.CreateEffect called outside an owning scope", 1, true) ~= nil,
			`expected unowned createEffect warning, got {warnings[1]}`
		)
	end
)
