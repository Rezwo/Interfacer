--!strict
--[[
Property-based tests for Interfacer Conditional, For mappers, and Selector (Bugs B029-B041).
]]

const env: any = if game ~= nil
	then require(game:GetService("ReplicatedStorage"):WaitForChild("Interfacer.lib"):WaitForChild("env")) :: any
	else require("../lib/env") :: any
const Prop: any = if game ~= nil
	then require(game:GetService("ReplicatedStorage"):WaitForChild("Interfacer.lib"):WaitForChild("Prop")) :: any
	else require("../lib/Prop") :: any

const Interfacer = env.Interfacer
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

const function withCleanScope(fn: () -> ())
	const s = Interfacer.Scope(function() end)
	const ok, err = pcall(Interfacer.WithOwner, s, fn)
	s:Destroy()
	flush()
	if not ok then
		error(err, 0)
	end
end

-- B029, B030, B031: forValue handles false, NaN, nil holes, and duplicates without crashing
test("prop(conditional): forValue handles false, NaN, nil holes, and duplicates without crashing", function()
	const itemGen = Prop.oneOf({
		Prop.constant(false) :: any,
		Prop.constant(true) :: any,
		Prop.constant(0 / 0) :: any,
		Prop.int(-5, 5) :: any,
		Prop.elements({ "a", "b", "c" }) :: any,
	})
	const gen = Prop.array(Prop.sparseArray(itemGen, 8, 0.25), 2, 8)

	Prop.forAll("conditional-forValue-edge-items", gen, function(frames: { { n: number, Items: { [number]: any } } })
		withCleanScope(function()
			const src = Interfacer.Signal({} :: { any })
			local builds = 0
			local cleanups = 0
			const mapped = Interfacer.ForValue(src, function(_idx: any, v: any)
				builds += 1
				Interfacer.Cleanup(function()
					cleanups += 1
				end)
				return { Val = v, Id = builds }
			end)

			for _, frame in frames do
				src:Set(frame.Items)
				local out: { any } = {}
				env.warnings(function()
					out = mapped()
				end)
				-- Check that boolean `false` (when present) was NOT dropped as nil
				local hasFalse = false
				for _, v in frame.Items do
					if v == false then
						hasFalse = true
						break
					end
				end
				if hasFalse then
					local foundFalse = false
					for _, row in out do
						if row.Val == false then
							foundFalse = true
							break
						end
					end
					assert(foundFalse, "boolean false must be mapped, not skipped as nil")
				end
			end
			mapped:Destroy()
			assertEq(cleanups, builds, "every built row cleaned up exactly once")
		end)
	end, { trials = 40 })
end)

-- B032, B038: show / showKeyed / switch preserve branch identity, LIFO cleanup, and sync frame-0 mount
test(
	"prop(conditional): show/showKeyed/switch preserve branch identity, LIFO cleanup, and sync frame-0 mount",
	function()
		const gen = Prop.record({
			Keys = Prop.array(Prop.elements({ "a", "b", "c", "other" }), 2, 12),
			cleanupsPerBranch = Prop.int(2, 5),
		})

		Prop.forAll("conditional-switch-lifo-sync", gen, function(case: { [string]: any })
			withCleanScope(function()
				const keySig = Interfacer.Signal(case.Keys[1])
				const cleanupLog: { number } = {}
				local expectedLifo: { number } = {}

				const function makeBranch(tag: string)
					return function()
						expectedLifo = {}
						for i = 1, case.cleanupsPerBranch do
							table.insert(expectedLifo, 1, i) -- child scopes dispose in LIFO order
							Interfacer.Scope(function()
								Interfacer.Cleanup(function()
									table.insert(cleanupLog, i)
								end)
							end)
						end
						return `branch:{tag}`
					end
				end

				const sw = Interfacer.Switch(keySig)({
					a = makeBranch("a"),
					b = makeBranch("b"),
					[Interfacer.Otherwise] = makeBranch("otherwise"),
				})

				-- Frame 0 sync mount BEFORE flush()!
				const initTag = if case.Keys[1] == "a" or case.Keys[1] == "b" then case.Keys[1] else "otherwise"
				assertEq(sw:Peek(), `branch:{initTag}`, "switch mounts synchronously on frame 0")

				local prevTag = initTag
				for i = 2, #case.Keys do
					const nextKey = case.Keys[i]
					const nextTag = if nextKey == "a" or nextKey == "b" then nextKey else "otherwise"
					const prevLifo = table.clone(expectedLifo)
					table.clear(cleanupLog)
					keySig:Set(nextKey)
					flush()
					assertEq(sw(), `branch:{nextTag}`, "switched branch output matches")
					if nextTag ~= prevTag then
						assertEq(#cleanupLog, #prevLifo, "previous branch ran all cleanups")
						for j = 1, #prevLifo do
							assertEq(cleanupLog[j], prevLifo[j], `LIFO cleanup order at pos {j}`)
						end
					end
					prevTag = nextTag
				end
			end)
		end, { trials = 40 })
	end
)

-- B033: Mapper errors clean up partial row nodes, restore tracking, and recover
test("prop(conditional): mapper errors clean up partial row nodes, restore tracking, and recover", function()
	const gen = Prop.record({
		Items = Prop.array(Prop.int(1, 20), 2, 8),
		failAt = Prop.int(1, 8),
		failInKeyOf = Prop.bool(),
	})

	Prop.forAll("conditional-mapper-error-recovery", gen, function(case: { [string]: any })
		withCleanScope(function()
			-- Ensure even a duplicate value reaches the selected failing allocation.
			for index, value in case.Items do
				case.Items[index] = value * 10 + index
			end
			const src = Interfacer.Signal(case.Items)
			local shouldFail = true
			local allocs = 0
			local cleanups = 0

			const mapped = Interfacer.ForKey(src, function(item: number)
				if shouldFail and case.failInKeyOf and item == case.Items[math.min(case.failAt, #case.Items)] then
					error("keyOf_boom")
				end
				return `k{item}`
			end, function(_idx: any, itemSig: any)
				allocs += 1
				Interfacer.Cleanup(function()
					cleanups += 1
				end)
				if shouldFail and not case.failInKeyOf and allocs == math.min(case.failAt, #case.Items) then
					error("mapFn_boom")
				end
				return itemSig() * 10
			end)

			env.warnings(function()
				const ok1 = pcall(function()
					return mapped()
				end)
				assertEq(ok1, false, "throwing mapper propagates error")
			end)
			assertEq(Interfacer.IsTracking(), false, "tracking restored after mapper error")

			-- Now heal and re-trigger
			shouldFail = false
			src:Set(table.clone(case.Items))
			local res: any = nil
			env.warnings(function()
				res = mapped()
			end)
			assert(type(res) == "table", "recovered mapper returns table")
			mapped:Destroy()
			assertEq(cleanups, allocs, "all allocated rows (including failed row's cleanups) cleaned up")
		end)
	end, { trials = 40 })
end)

-- B034: Mid-build teardown across show/switch/presence/mappers leaks zero scopes
test("prop(conditional): mid-build teardown across show/switch/presence/mappers leaks zero scopes", function()
	const gen = Prop.record({
		Kind = Prop.elements({ "show", "switch", "presence", "forKey", "forIndex", "emptyFallback" }),
		throwAfterDestroy = Prop.bool(),
	})

	Prop.forAll("conditional-mid-build-teardown", gen, function(case: { [string]: any })
		withCleanScope(function()
			local cleaned = 0
			local handle: any = nil

			const function evilBody()
				Interfacer.Cleanup(function()
					cleaned += 1
				end)
				if handle ~= nil then
					handle:Destroy()
				end
				if case.throwAfterDestroy then
					error("mid_build_err")
				end
				return "leaked"
			end

			const trigger = Interfacer.Signal(false)
			if case.Kind == "show" then
				handle = Interfacer.Show(trigger, evilBody)
				trigger:Set(true)
			elseif case.Kind == "switch" then
				handle = Interfacer.Switch(trigger)({ [true] = evilBody })
				trigger:Set(true)
			elseif case.Kind == "presence" then
				handle = Interfacer.Presence(trigger, function()
					return evilBody()
				end)
				trigger:Set(true)
			elseif case.Kind == "forKey" then
				const list = Interfacer.Signal({} :: { number })
				handle = Interfacer.ForKey(list, function(x: number)
					return x
				end, function()
					return evilBody()
				end)
				list:Set({ 1, 2 })
				pcall(function()
					return handle()
				end)
			elseif case.Kind == "forIndex" then
				const list = Interfacer.Signal({} :: { number })
				handle = Interfacer.ForIndex(list, function()
					return evilBody()
				end)
				list:Set({ 1, 2 })
				pcall(function()
					return handle()
				end)
			else
				const list = Interfacer.Signal({ 1 } :: { number })
				handle = Interfacer.ForKey(list, function(x: number)
					return x
				end, function(v: any)
					return v()
				end, evilBody)
				const _ = handle()
				list:Set({})
				pcall(function()
					return handle()
				end)
			end
			env.warnings(function()
				flush()
			end)
			assertEq(Interfacer.IsTracking(), false, "no tracking leak after mid-build teardown")
			assert(cleaned >= 1, "half-built branch cleanup must run immediately on mid-build Destroy")
		end)
	end, { trials = 35 })
end)

-- B035, B039: Presence state machine resists rapid hide/show races and stale done callbacks
test("prop(conditional): presence state machine resists rapid hide/show races and stale done callbacks", function()
	const gen = Prop.record({
		initShow = Prop.bool(),
		Actions = Prop.Actions(
			Prop.record({
				Kind = Prop.elements({ "show", "hide", "doneLatest", "doneStale", "flush" }),
				Val = Prop.int(1, 50),
			}),
			4,
			20
		),
	})

	Prop.forAll("conditional-presence-fsm", gen, function(case: { [string]: any })
		withCleanScope(function()
			const src = Interfacer.Signal(if case.initShow then 1 else false :: any)
			const staleDones: { () -> () } = {}
			local liveBranches = 0
			local latestDone: (() -> ())? = nil
			local latestExiting: any = nil
			local latestValNode: any = nil
			local expectedMounted = case.initShow
			local expectedExiting = false
			local lastTruthy = if case.initShow then 1 else nil

			const pres = Interfacer.Presence(src, function(exiting: any, done: () -> (), value: any)
				liveBranches += 1
				latestExiting = exiting
				latestDone = done
				latestValNode = value
				table.insert(staleDones, done)
				Interfacer.Cleanup(function()
					liveBranches -= 1
				end)
				return { exiting = exiting, Value = value }
			end)

			-- Frame-0 sync check
			assertEq(pres:Peek() ~= nil, case.initShow, "presence frame-0 sync mount")

			for _, act in case.Actions do
				if act.Kind == "show" then
					src:Set(act.Val)
					lastTruthy = act.Val
					flush()
					expectedMounted = true
					expectedExiting = false
				elseif act.Kind == "hide" then
					src:Set(false)
					flush()
					if expectedMounted then
						expectedExiting = true
					end
				elseif act.Kind == "doneLatest" then
					if latestDone ~= nil then
						latestDone()
						flush()
						if expectedMounted and expectedExiting then
							expectedMounted = false
							expectedExiting = false
						end
					end
				elseif act.Kind == "doneStale" then
					-- Calling an older done() from an earlier mount must NEVER kill the current branch
					if #staleDones >= 2 then
						staleDones[1]()
						flush()
					end
				elseif act.Kind == "flush" then
					flush()
				end

				assertEq(liveBranches, if expectedMounted then 1 else 0, "exact live branch count")
				assertEq(pres() ~= nil, expectedMounted, "presence output presence matches model")
				if expectedMounted then
					assertEq(latestExiting:Peek(), expectedExiting, "exiting signal matches model")
					assertEq(Interfacer.Untrack(latestValNode), lastTruthy, "narrowed lastValid value matches model")
				end
			end
		end)
	end, { trials = 45 })
end)

-- B036: Selector handles nil/NaN/false/custom-equals keys and matches oracle
test("prop(conditional): selector handles nil/NaN/false/custom-equals keys and matches oracle", function()
	const keyPool = { nil :: any, 0 / 0, false, true, 0, 1, 2, "x", "y" }
	const gen = Prop.record({
		useCustomEq = Prop.bool(),
		sequence = Prop.array(Prop.int(1, #keyPool), 3, 15),
	})

	Prop.forAll("conditional-selector-oracle", gen, function(case: { [string]: any })
		withCleanScope(function()
			const src = Interfacer.Signal(keyPool[case.sequence[1]])
			const customEq = function(a: any, b: any): boolean
				return a == b or (a ~= a and b ~= b)
			end
			const sel = if case.useCustomEq then Interfacer.Selector(src, customEq) else Interfacer.Selector(src)

			const observed: { [number]: boolean } = {}
			for idx = 1, #keyPool do
				const k = keyPool[idx]
				const _e = Interfacer.Effect(function()
					observed[idx] = sel(k)
				end)
			end
			flush()

			for _, seqIdx in case.sequence do
				const cur = keyPool[seqIdx]
				src:Set(cur)
				flush()
				for idx = 1, #keyPool do
					const k = keyPool[idx]
					const expected = if case.useCustomEq then customEq(cur, k) else (cur == k)
					assertEq(sel(k), expected, `selector direct read for slot {idx}`)
					assertEq(observed[idx], expected, `selector reactive effect for slot {idx}`)
				end
			end

			-- Reading a destroyed selector must error cleanly
			sel:Destroy()
			const okAfter = pcall(function()
				return sel("x")
			end)
			assertEq(okAfter, false, "reading destroyed selector must error")
		end)
	end, { trials = 40 })
end)

-- B037, B040: forKey / forIndex match functional oracle across mutations, empty fallbacks, and NaN keys
test(
	"prop(conditional): forKey/forIndex match functional oracle across mutations, empty fallbacks, and NaN keys",
	function()
		const rowGen = Prop.record({
			Id = Prop.oneOf({ Prop.int(1, 6) :: any, Prop.constant(0 / 0) :: any }),
			Label = Prop.int(-20, 20),
		})
		const gen = Prop.array(Prop.array(rowGen, 0, 6), 2, 10)

		Prop.forAll("conditional-forKey-forIndex-oracle", gen, function(frames: { { { [string]: any } } })
			withCleanScope(function()
				const src = Interfacer.Signal(frames[1])
				local emptyActive = 0
				local rowBuilds = 0
				local rowCleanups = 0

				const keyed = Interfacer.ForKey(src, function(item: { [string]: any })
					return item.Id
				end, function(_idx: any, itemSig: any)
					rowBuilds += 1
					Interfacer.Cleanup(function()
						rowCleanups += 1
					end)
					return {
						Id = itemSig:Peek().Id,
						readLabel = function()
							return itemSig().Label
						end,
					}
				end, function()
					emptyActive += 1
					Interfacer.Cleanup(function()
						emptyActive -= 1
					end)
					return "EMPTY"
				end)

				const indexed = Interfacer.ForIndex(src, function(index: number, itemSig: any)
					return {
						Index = index,
						readLabel = function()
							return itemSig().Label
						end,
					}
				end)

				for _, frame in frames do
					src:Set(frame)
					local kOut: { any } = {}
					env.warnings(function()
						kOut = keyed()
					end)
					const iOut = indexed()
					if #frame == 0 then
						assertEq(emptyActive, 1, "empty fallback active when list empty")
						assertEq(#kOut, 1, "empty fallback returned")
						assertEq(kOut[1], "EMPTY", "empty fallback value")
					else
						assertEq(emptyActive, 0, "empty fallback inactive when list non-empty")
						assertEq(#iOut, #frame, "forIndex length matches")
						for i = 1, #frame do
							assertEq(iOut[i].readLabel(), frame[i].Label, `forIndex[{i}] label`)
						end
					end
				end

				keyed:Destroy()
				indexed:Destroy()
				assertEq(emptyActive, 0, "empty fallback cleaned up on Destroy")
				assertEq(rowCleanups, rowBuilds, "all keyed rows cleaned up on Destroy")
			end)
		end, { trials = 40 })
	end
)

-- B041: pick / fallback and NaN-keyed showKeyed / switch uphold exact value semantics
test("prop(conditional): pick/fallback and NaN-keyed showKeyed/switch uphold exact value semantics", function()
	const valGen = Prop.oneOf({
		Prop.constant(nil) :: any,
		Prop.constant(false) :: any,
		Prop.constant(true) :: any,
		Prop.constant(0) :: any,
		Prop.constant(0 / 0) :: any,
		Prop.int(-10, 10) :: any,
		Prop.string(4) :: any,
	})
	const gen = Prop.record({
		conds = Prop.array(valGen, 2, 10),
		whenTrue = Prop.int(1, 100),
		whenFalse = Prop.int(-100, -1),
		defaultVal = Prop.string(5),
	})

	Prop.forAll("conditional-pick-fallback-nan", gen, function(case: { [string]: any })
		withCleanScope(function()
			const src = Interfacer.Signal(case.conds[1])
			const picked = Interfacer.Pick(src, case.whenTrue, case.whenFalse)
			const fb = Interfacer.Fallback(src, case.defaultVal)
			local skBuilds = 0
			const sk = Interfacer.ShowKeyed(src, function(v: any)
				skBuilds += 1
				return { v = v(), build = skBuilds }
			end)

			for _, v in case.conds do
				src:Set(v)
				flush()
				assertEq(picked(), if v then case.whenTrue else case.whenFalse, "pick matches Lua truthiness")
				assertEq(fb(), if v == nil then case.defaultVal else v, "fallback replaces ONLY nil, not false")
				const skVal = sk()
				if v then
					assert(skVal ~= nil, "showKeyed mounts for truthy value (including NaN)")
				else
					assertEq(skVal, nil, "showKeyed unmounts for falsy value")
				end
			end
		end)
	end, { trials = 40 })
end)

-- INV-21: forIndex and forKey on sparse/dict tables never leak deleted keys past #prev
test("prop(conditional): forIndex and forKey on sparse/dict tables never leak deleted keys past #prev", function()
	const gen = Prop.record({
		prefixLen = Prop.int(1, 3),
		sparseIdx = Prop.int(5, 10),
		hasExtraA = Prop.bool(),
		hasExtraB = Prop.bool(),
		dropSparse = Prop.bool(),
		dropExtraA = Prop.bool(),
		dropExtraB = Prop.bool(),
	})

	Prop.forAll("conditional-inv21-sparse-dict-deletion", gen, function(case: { [string]: any })
		withCleanScope(function()
			const initIdx: { [any]: any } = {}
			const initKey: { [any]: any } = {}
			for i = 1, case.prefixLen do
				initIdx[i] = `p{i}`
				initKey[i] = { Id = `p{i}` }
			end
			initIdx[case.sparseIdx] = "sparse_val"
			initKey[case.sparseIdx] = { Id = "sparse_id" }
			if case.HasExtraA then
				initIdx.extraA = "a_val"
				initKey.extraA = { Id = "a_id" }
			end
			if case.HasExtraB then
				initIdx.extraB = "b_val"
				initKey.extraB = { Id = "b_id" }
			end

			const idxSrc = Interfacer.Signal(initIdx)
			const keySrc = Interfacer.Signal(initKey)
			const mappedIdx = Interfacer.ForIndex(idxSrc, function(i: any, v: any)
				return `{i}:{v()}`
			end)
			const mappedKey = Interfacer.ForKey(keySrc, function(v: any)
				return v.Id
			end, function(_i: any, v: any)
				return v().Id
			end)

			const r1: any = mappedIdx()
			const k1: any = mappedKey()
			assertEq(r1[case.sparseIdx], `{case.sparseIdx}:sparse_val`, "initial sparse index mapped")
			assertEq(k1[case.sparseIdx], "sparse_id", "initial sparse key mapped")

			-- Now keep prefix 1..prefixLen IDENTICAL while deleting selected sparse/dict keys beyond #prev!
			const nextIdx: { [any]: any } = {}
			const nextKey: { [any]: any } = {}
			for i = 1, case.prefixLen do
				nextIdx[i] = `p{i}`
				nextKey[i] = { Id = `p{i}` }
			end
			if not case.dropSparse then
				nextIdx[case.sparseIdx] = "sparse_val"
				nextKey[case.sparseIdx] = { Id = "sparse_id" }
			end
			if case.HasExtraA and not case.dropExtraA then
				nextIdx.extraA = "a_val"
				nextKey.extraA = { Id = "a_id" }
			end
			if case.HasExtraB and not case.dropExtraB then
				nextIdx.extraB = "b_val"
				nextKey.extraB = { Id = "b_id" }
			end

			idxSrc:Set(nextIdx)
			keySrc:Set(nextKey)
			const r2: any = mappedIdx()
			const k2: any = mappedKey()

			for key in r2 do
				assert(nextIdx[key] ~= nil, `forIndex leaked deleted key {tostring(key)}`)
			end
			for key in nextIdx do
				assertEq(r2[key], `{key}:{nextIdx[key]}`, `forIndex preserved live key {tostring(key)}`)
			end
			for key in k2 do
				assert(nextKey[key] ~= nil, `forKey leaked deleted key {tostring(key)}`)
			end
			for key in nextKey do
				assertEq(k2[key], nextKey[key].Id, `forKey preserved live key {tostring(key)}`)
			end
		end)
	end, { trials = 40 })
end)
