--!strict
--[[
Property-based tests for Interfacer Store (Bugs B042-B056).
]]

const env: any = if game ~= nil
	then require(game:GetService("ReplicatedStorage"):WaitForChild("Interfacer.lib"):WaitForChild("env")) :: any
	else require("../lib/env") :: any
const Prop: any = if game ~= nil
	then require(game:GetService("ReplicatedStorage"):WaitForChild("Interfacer.lib"):WaitForChild("Prop")) :: any
	else require("../lib/Prop") :: any

const Interfacer = env.Interfacer
const Store = Interfacer.Store
const sert = env.sert
const test = sert.test
const flush = Interfacer.Flush

const function assertEq(actual: any, expected: any, msg: string)
	if actual ~= expected then
		if actual == actual or expected == expected then
			error(`{msg}: expected {Prop.Format(expected)}, got {Prop.Format(actual)}`, 2)
		end
	end
end

const function deepClone(v: any): any
	if type(v) ~= "table" then
		return v
	end
	const out: { [any]: any } = {}
	for k, val in v do
		out[k] = deepClone(val)
	end
	return out
end

const function deepEqual(a: any, b: any): boolean
	if a == b then
		return true
	end
	if type(a) == "number" and type(b) == "number" and a ~= a and b ~= b then
		return true
	end
	if type(a) ~= "table" or type(b) ~= "table" then
		return false
	end
	for k, v in a do
		if not deepEqual(v, b[k]) then
			return false
		end
	end
	for k in b do
		if a[k] == nil then
			return false
		end
	end
	return true
end

const function withCleanScope(fn: () -> ())
	const s = Interfacer.Scope(function() end)
	const ok, err = pcall(Interfacer.WithOwner, s, fn)
	s:Destroy()
	flush()
	if not ok then
		error(err, 0)
	end
end

-- B042, B056: Random writes, array ops, and reconciles match plain-table oracle (+ reactive #store & __iter)
test("prop(store): random writes, array ops, and reconciles match plain-table oracle", function()
	const keyGen = Prop.elements({ "a", "b", "c", "nested", "list" })
	const valGen = Prop.oneOf({
		Prop.int(-50, 50) :: any,
		Prop.string(4) :: any,
		Prop.bool() :: any,
		Prop.constant(nil) :: any,
	})
	const opGen = Prop.record({
		Kind = Prop.elements({ "setScalar", "setTable", "delete", "listPush", "listPop", "reconcile" }),
		key = keyGen,
		Val = valGen,
		subVal = Prop.int(-20, 20),
	})
	const gen = Prop.Actions(opGen, 4, 20)

	Prop.forAll("store-plain-oracle", gen, function(ops: { { [string]: any } })
		withCleanScope(function()
			const init: { [string]: any } = { a = 1, b = 2, list = { 10, 20 } }
			const oracle: { [string]: any } = deepClone(init)
			const store: any = Interfacer.CreateStore(deepClone(init))

			local observedKeys = 0
			local observedListLen = 0
			const _iterEff = Interfacer.Effect(function()
				local n = 0
				for _ in store do
					n += 1
				end
				observedKeys = n
			end)
			const _lenEff = Interfacer.Effect(function()
				const l = store.list
				observedListLen = if type(l) == "table" then #l else -1
			end)
			flush()

			for _, op in ops do
				if op.Kind == "setScalar" then
					if op.key ~= "list" then
						store[op.key] = op.Val
						oracle[op.key] = op.Val
					end
				elseif op.Kind == "setTable" then
					if op.key ~= "list" then
						const tbl = { x = op.subVal, y = op.subVal + 1 }
						store[op.key] = deepClone(tbl)
						oracle[op.key] = tbl
					end
				elseif op.Kind == "delete" then
					if op.key ~= "list" then
						store[op.key] = nil
						oracle[op.key] = nil
					end
				elseif op.Kind == "listPush" then
					Store.Insert(store.list, op.subVal)
					table.insert(oracle.list, op.subVal)
				elseif op.Kind == "listPop" then
					if #oracle.list > 0 then
						const r1 = Store.Remove(store.list)
						const r2 = table.remove(oracle.list)
						assertEq(r1, r2, "Store.remove return matches table.remove")
					end
				elseif op.Kind == "reconcile" then
					const nextState: { [string]: any } = {
						a = op.subVal,
						c = op.subVal * 2,
						list = { op.subVal, op.subVal + 1, op.subVal + 2 },
					}
					Store.Reconcile(store, deepClone(nextState))
					table.clear(oracle)
					for k, v in nextState do
						oracle[k] = v
					end
				end

				flush()
				assert(
					deepEqual(Store.Unwrap(store), oracle),
					`snapshot diverged: got {Prop.Format(Store.Unwrap(store))}, expected {Prop.Format(oracle)}`
				)
				local expectedKeyCount = 0
				for _ in oracle do
					expectedKeyCount += 1
				end
				assertEq(observedKeys, expectedKeyCount, "__iter reactive key count matches")
				assertEq(observedListLen, #oracle.list, "#store.list reactive length matches")
			end
		end)
	end, { trials = 40 })
end)

-- B043, B054: Keyed and structural reconcile match target snapshot across grow/shrink/reorder
test("prop(store): keyed and structural reconcile match target snapshot across grow/shrink/reorder", function()
	const rowGen = Prop.record({
		id = Prop.Optional(Prop.int(1, 8), 0.15),
		v = Prop.int(-50, 50),
		Meta = Prop.record({ n = Prop.int(0, 10) }),
	})
	const gen = Prop.record({
		frames = Prop.array(Prop.array(rowGen, 0, 10), 2, 8),
		keyed = Prop.bool(),
	})

	Prop.forAll("store-reconcile-grow-shrink", gen, function(case: { [string]: any })
		withCleanScope(function()
			const frames = case.frames
			const store: any = Interfacer.CreateStore({ Rows = deepClone(frames[1]) })

			-- Track row-level values reactively
			local observedSum = 0
			const _eff = Interfacer.Effect(function()
				local acc = 0
				for i = 1, #store.Rows do
					const r = store.Rows[i]
					if type(r) == "table" then
						acc += (r.v or 0) + (if type(r.Meta) == "table" then (r.Meta.n or 0) else 0)
					end
				end
				observedSum = acc
			end)
			flush()

			for i = 2, #frames do
				-- Deduplicate non-nil ids within a frame for keyed reconcile (unique key contract),
				-- while still permitting unkeyed (nil id) rows to exercise mixed keyed/positional matching.
				const target: { { [string]: any } } = {}
				const usedIds: { [number]: boolean } = {}
				for _, row in frames[i] do
					if not case.keyed or row.id == nil or not usedIds[row.id] then
						if row.id ~= nil then
							usedIds[row.id] = true
						end
						table.insert(target, row)
					end
				end
				if case.keyed then
					Store.Reconcile(store.Rows, deepClone(target), "id")
				else
					Store.Reconcile(store.Rows, deepClone(target))
				end
				flush()
				const snap = Store.Unwrap(store.Rows)
				assert(
					deepEqual(snap, target),
					`reconcile frame {i} (keyed={case.keyed}) mismatch: got {Prop.Format(snap)}, expected {Prop.Format(
						target
					)}`
				)
				local expectedSum = 0
				for _, r in target do
					expectedSum += r.v + r.Meta.n
				end
				assertEq(observedSum, expectedSum, `reactive sum matches after frame {i}`)
			end
		end)
	end, { trials = 40 })
end)

-- B044, B048: Shared diamond references stay alive until all root paths are severed (+ Store.new(subProxy) root promotion)
test("prop(store): shared diamond references stay alive until all root paths are severed", function()
	const gen = Prop.record({
		Promote = Prop.bool(),
		writes = Prop.array(Prop.int(-50, 50), 3, 8),
		dropFirst = Prop.elements({ "left", "right" }),
	})

	Prop.forAll("store-diamond-shared-refs", gen, function(case: { [string]: any })
		withCleanScope(function()
			const sharedRaw = { count = case.writes[1] }
			const root: any = Interfacer.CreateStore({ left = sharedRaw, right = sharedRaw })

			-- Read both paths to link both parents
			const leftProxy = root.left
			const rightProxy = root.right
			assertEq(leftProxy, rightProxy, "shared raw table resolves to same proxy")

			local promoted: any = nil
			if case.Promote then
				promoted = Interfacer.CreateStore(leftProxy)
			end

			local observed = -999
			const _eff = Interfacer.Effect(function()
				observed = leftProxy.count
			end)
			flush()
			assertEq(observed, case.writes[1], "initial shared read")

			-- Sever one branch; shared proxy MUST remain alive & reactive via surviving branch
			root[case.dropFirst] = { count = 0 }
			const surviving = if case.dropFirst == "left" then "right" else "left"
			root[surviving].count = case.writes[2]
			flush()
			assertEq(observed, case.writes[2], "shared proxy stays reactive after severing one parent")

			-- Now sever the second branch too
			root[surviving] = nil
			if case.Promote then
				-- Promoted sub-proxy became a root, so it MUST still stay alive & reactive!
				promoted.count = case.writes[3]
				flush()
				assertEq(observed, case.writes[3], "promoted sub-proxy stays alive after original root detaches")
			end
		end)
	end, { trials = 40 })
end)

-- B045: Cyclic references and orphaned proxy cycles never loop or leak
test("prop(store): cyclic references and orphaned proxy cycles never loop or leak", function()
	const gen = Prop.record({
		cyclic = Prop.cyclicTable(5),
		newVal = Prop.int(-100, 100),
		doReconcile = Prop.bool(),
	})

	Prop.forAll("store-cyclic-tables", gen, function(case: { [string]: any })
		withCleanScope(function()
			const s: any = Interfacer.CreateStore({ Root = case.cyclic })
			local observed = 0
			const _eff = Interfacer.Effect(function()
				observed = s.Root.Next.Val
			end)
			flush()
			assertEq(observed, s.Root.Next.Val, "cyclic traversal reads cleanly")

			s.Root.Next.Val = case.newVal
			flush()
			assertEq(observed, case.newVal, "cyclic mutation propagates reactively")

			if case.doReconcile then
				-- Reconcile with another cyclic structure must terminate
				const nextCycle: { [string]: any } = { id = 1, Val = case.newVal + 1 }
				nextCycle.Next = nextCycle
				Store.Reconcile(s, { Root = nextCycle })
				flush()
				assertEq(s.Root.Val, case.newVal + 1, "cyclic reconcile succeeded")
			end

			-- Orphan the entire cycle by overwriting s.root; must terminate without stack overflow!
			s.Root = { id = 0, Val = 0, Next = { Val = 0 } }
			flush()
			assertEq(s.Root.Val, 0, "orphaned cycle torn down cleanly")
		end)
	end, { trials = 35 })
end)

-- B046, B047: Destroy data key and metatabled/frozen tables obey proxy boundaries
test("prop(store): Destroy data key and metatabled/frozen tables obey proxy boundaries", function()
	const gen = Prop.record({
		destroyVal1 = Prop.oneOf({ Prop.string(6) :: any, Prop.int(-20, 20) :: any }),
		destroyVal2 = Prop.oneOf({ Prop.string(6) :: any, Prop.int(-20, 20) :: any }),
		frozenNum = Prop.int(-50, 50),
		metaNum = Prop.int(-50, 50),
	})

	Prop.forAll("store-destroy-key-and-opaque", gen, function(case: { [string]: any })
		withCleanScope(function()
			const frozenObj = table.freeze({ x = case.frozenNum })
			const mtObj = setmetatable({ y = case.metaNum }, {
				__tostring = function()
					return "opaque"
				end,
			})

			const s: any = Interfacer.CreateStore({
				Destroy = case.destroyVal1,
				frozen = frozenObj,
				opaque = mtObj,
			})

			local seenDestroy: any = nil
			const _eff = Interfacer.Effect(function()
				seenDestroy = s.Destroy
			end)
			flush()

			assertEq(seenDestroy, case.destroyVal1, "Destroy data key readable & reactive")
			assertEq(s.frozen, frozenObj, "frozen table passes through unproxied")
			assertEq(s.opaque, mtObj, "metatabled table passes through unproxied")

			s.Destroy = case.destroyVal2
			flush()
			assertEq(seenDestroy, case.destroyVal2, "Destroy data key updates reactively")

			-- Disposing the store itself still works via Interfacer.Dispose(s)
			Interfacer.Dispose(s)
		end)
	end, { trials = 40 })
end)

-- B049, B050: insert/remove/move validate bounds and keep #store and index observers exact
test("prop(store): insert/remove/move validate bounds and keep #store and index observers exact", function()
	const gen = Prop.record({
		Init = Prop.array(Prop.int(-20, 20), 1, 6),
		badPos = Prop.elements({ 0, -1, -5, 1.5, 0 / 0, 999 }),
		ops = Prop.Actions(
			Prop.record({
				Kind = Prop.elements({ "insert", "remove", "move" }),
				pos = Prop.int(1, 8),
				pos2 = Prop.int(1, 8),
				Val = Prop.int(-30, 30),
			}),
			3,
			14
		),
	})

	Prop.forAll("store-array-ops-bounds", gen, function(case: { [string]: any })
		withCleanScope(function()
			const oracle = table.clone(case.Init)
			const arr: any = Interfacer.CreateStore(table.clone(case.Init))

			local obsLen = 0
			local obsFirst: any = nil
			const _e = Interfacer.Effect(function()
				obsLen = #arr
				obsFirst = arr[1]
			end)
			flush()

			-- Invalid positions must always error without mutating array
			const snapBefore = deepClone(Store.Unwrap(arr))
			const okBadIns = pcall(Store.Insert, arr, case.badPos, 42)
			assertEq(okBadIns, false, `Store.insert must reject bad pos {case.badPos}`)
			const okBadRem = pcall(Store.Remove, arr, case.badPos)
			assertEq(okBadRem, false, `Store.remove must reject bad pos {case.badPos}`)
			assert(deepEqual(Store.Unwrap(arr), snapBefore), "failed bounds op left store unchanged")

			for _, op in case.ops do
				const n = #oracle
				if op.Kind == "insert" then
					const pos = ((op.pos - 1) % (n + 1)) + 1
					Store.Insert(arr, pos, op.Val)
					table.insert(oracle, pos, op.Val)
				elseif op.Kind == "remove" and n > 0 then
					const pos = ((op.pos - 1) % n) + 1
					const a = Store.Remove(arr, pos)
					const b = table.remove(oracle, pos)
					assertEq(a, b, "remove return matches")
				elseif op.Kind == "move" and n > 0 then
					const from = ((op.pos - 1) % n) + 1
					const to = ((op.pos2 - 1) % n) + 1
					Store.Move(arr, from, to)
					const item = table.remove(oracle, from)
					table.insert(oracle, to, item)
				end
				flush()
				assert(deepEqual(Store.Unwrap(arr), oracle), "array matches oracle")
				assertEq(obsLen, #oracle, "#arr reactive length matches")
				assertEq(obsFirst, oracle[1], "arr[1] reactive observer matches")
			end
		end)
	end, { trials = 40 })
end)

-- B051, B055: Absent-key reads and delete/reassign cycles prune unobserved key nodes cleanly
test("prop(store): absent-key reads and delete/reassign cycles prune unobserved key nodes cleanly", function()
	const gen = Prop.record({
		Keys = Prop.array(Prop.string(5), 3, 10),
		cycles = Prop.int(2, 6),
	})

	Prop.forAll("store-prune-cycles", gen, function(case: { [string]: any })
		withCleanScope(function()
			const s: any = Interfacer.CreateStore({})

			-- 1. Absent-key reads inside lazy computeds and effects must still react when set while observed
			for idx, k in case.Keys do
				const key = `k_{idx}_{k}`
				const lazy = Interfacer.Computed(function()
					return s[key]
				end)
				assertEq(lazy(), nil, "lazy absent key reads nil")

				local seen: any = nil
				local runs = 0
				const eff = Interfacer.Effect(function()
					runs += 1
					seen = s[key]
				end)
				flush()
				assertEq(seen, nil, "observed absent key initial nil")

				for c = 1, case.cycles do
					s[key] = c
					flush()
					assertEq(seen, c, `cycle {c} observed write`)
					s[key] = nil
					flush()
					assertEq(seen, nil, `cycle {c} observed delete`)
				end

				eff:Destroy()
				lazy:Destroy()
				flush()

				-- Reassigning after observer detachment & re-observing must work cleanly
				s[key] = 777
				local reseen: any = nil
				const eff2 = Interfacer.Effect(function()
					reseen = s[key]
				end)
				flush()
				assertEq(reseen, 777, "re-observing after delete/prune/reassign stays live")
				s[key] = 888
				flush()
				assertEq(reseen, 888, "subsequent update propagates")
				eff2:Destroy()
			end
		end)
	end, { trials = 30 })
end)

-- B052, B053: nil and NaN key reads return nil safely; self-assignment s.a = s.a is a no-op
test("prop(store): nil and NaN key reads return nil safely; self-assignment s.a = s.a is a no-op", function()
	const gen = Prop.record({
		scalar = Prop.int(-50, 50),
		nestedVal = Prop.int(-50, 50),
		repeatCount = Prop.int(1, 5),
	})

	Prop.forAll("store-nil-nan-self-assign", gen, function(case: { [string]: any })
		withCleanScope(function()
			const s: any = Interfacer.CreateStore({ a = case.scalar, sub = { x = case.nestedVal } })

			-- Untracked nil / NaN reads
			assertEq(s[nil], nil, "untracked nil key")
			assertEq(s[0 / 0], nil, "untracked NaN key")

			-- Tracked nil / NaN reads
			const comp = Interfacer.Computed(function()
				const n1 = s[nil]
				const n2 = s[0 / 0]
				return if n1 == nil and n2 == nil then "ok" else "bad"
			end)
			assertEq(comp(), "ok", "tracked nil/NaN keys return nil")

			-- Self-assignment s.a = s.a and s.sub = s.sub must trigger ZERO re-runs and preserve proxy identity
			local aRuns = 0
			local subRuns = 0
			const subBefore = s.sub
			const _e1 = Interfacer.Effect(function()
				const _ = s.a
				aRuns += 1
			end)
			const _e2 = Interfacer.Effect(function()
				const _ = s.sub.x
				subRuns += 1
			end)
			flush()
			assertEq(aRuns, 1, "initial scalar effect")
			assertEq(subRuns, 1, "initial sub effect")

			for _ = 1, case.repeatCount do
				s.a = s.a
				s.sub = s.sub
				flush()
			end
			assertEq(aRuns, 1, "self-assign scalar is a no-op")
			assertEq(subRuns, 1, "self-assign nested proxy is a no-op")
			assertEq(s.sub, subBefore, "self-assign preserves sub-proxy identity")

			-- Sub-proxy must still be reactive afterwards!
			s.sub.x = case.nestedVal + 99
			flush()
			assertEq(subRuns, 2, "sub-proxy still reactive after self-assign")
		end)
	end, { trials = 40 })
end)

-- B051, B054: Reconcile must not spuriously re-run observers on untouched keys (including absent nil->nil & mixed array+dict tables)
test("prop(store): reconcile does not spuriously re-run observers on untouched keys", function()
	const gen = Prop.record({
		arrLen = Prop.int(0, 3),
		initA = Prop.Optional(Prop.int(1, 10), 0.5),
		nextA = Prop.Optional(Prop.int(11, 20), 0.5),
		initB = Prop.Optional(Prop.int(21, 30), 0.5),
		useEffect = Prop.bool(),
		reconcileArray = Prop.bool(),
	})

	Prop.forAll("store-reconcile-untouched-key-isolation", gen, function(case: { [string]: any })
		withCleanScope(function()
			const init: { [any]: any } = { a = case.initA, b = case.initB }
			for i = 1, case.arrLen do
				init[i] = i * 10
			end
			const s: any = Interfacer.CreateStore(init)

			local runs = 0
			local reader: any = nil
			if case.useEffect then
				reader = Interfacer.Effect(function()
					runs += 1
					const _ = s.b
				end)
				flush()
			else
				reader = Interfacer.Computed(function()
					runs += 1
					return s.b
				end)
				const _ = reader()
			end
			const runsAfterInit = runs

			-- Reconcile changing ONLY key `a` (and optionally array elements), leaving key `b` untouched!
			const after: { [any]: any } = { a = case.nextA, b = case.initB }
			for i = 1, case.arrLen do
				after[i] = if case.reconcileArray then i * 10 + 1 else i * 10
			end
			Store.Reconcile(s, after)
			flush()
			if not case.useEffect then
				const _ = reader()
			end
			assertEq(s.a, case.nextA, "changed key `a` updated accurately in mixed table reconcile")
			assertEq(s.b, case.initB, "untouched key `b` value preserved")
			assertEq(runs, runsAfterInit, "reconciling unrelated key `a` must not re-run observer on untouched key `b`")
		end)
	end, { trials = 50 })
end)
