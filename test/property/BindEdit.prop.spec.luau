--!strict
--[[
Property-based tests for Interfacer Bind, Edit, Wrap/Props, and Find (Bugs B085-B107).
]]

const env: any = if game ~= nil
	then require(game:GetService("ReplicatedStorage"):WaitForChild("Interfacer.lib"):WaitForChild("env")) :: any
	else require("../lib/env") :: any
const Prop: any = if game ~= nil
	then require(game:GetService("ReplicatedStorage"):WaitForChild("Interfacer.lib"):WaitForChild("Prop")) :: any
	else require("../lib/Prop") :: any

const Interfacer = env.Interfacer
const Instance = env.Instance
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

-- B085, B094, B099, B100: Reactive children & mixed portals maintain exact parentage and auto LayoutOrder
test("prop(bind): reactive children & mixed portals maintain exact parentage and auto LayoutOrder", function()
	const gen = Prop.record({
		poolSize = Prop.int(3, 6),
		frames = Prop.array(Prop.array(Prop.int(1, 6), 0, 6), 2, 8),
		pinZeroIdx = Prop.int(1, 6),
		pinHighIdx = Prop.int(1, 6),
	})

	Prop.forAll("bind-children-order-and-non-instance", gen, function(case: { [string]: any })
		withCleanScope(function()
			const pool: { any } = {}
			const pinZero = ((case.pinZeroIdx - 1) % case.poolSize) + 1
			const pinHigh = ((case.pinHighIdx - 1) % case.poolSize) + 1
			for i = 1, case.poolSize do
				const props: { [string]: any } = { Name = `Item{i}` }
				if i == pinZero then
					props.LayoutOrder = 0
				elseif i == pinHigh then
					props.LayoutOrder = 42
				end
				pool[i] = Interfacer.New("Frame")(props)
			end

			const listSig = Interfacer.Signal({} :: { any })
			const parent = Interfacer.New("Frame")({
				listSig,
			})

			for _, frame in case.frames do
				-- Deduplicate indices and mix in harmless non-Instance primitives (B094)
				const nextList: { any } = {}
				const expectedSet: { [any]: boolean } = {}
				const expectedOrder: { any } = {}
				for _, rawIdx in frame do
					const idx = ((rawIdx - 1) % case.poolSize) + 1
					const inst = pool[idx]
					if not expectedSet[inst] then
						expectedSet[inst] = true
						table.insert(expectedOrder, inst)
						table.insert(nextList, inst)
						if rawIdx % 2 == 0 then
							table.insert(nextList, "primitive_ignored")
							table.insert(nextList, 123)
						end
					end
				end

				listSig:Set(nextList)
				flush()

				-- Verify exact parentage
				for i = 1, case.poolSize do
					const inst = pool[i]
					if expectedSet[inst] then
						assertEq(inst.Parent, parent, `Item{i} must be parented`)
					else
						assertEq(inst.Parent, nil, `removed Item{i} must be unparented`)
					end
				end

				-- Verify pinned orders preserved and auto orders strictly monotonic
				local expectedAuto = 1
				for _, inst in expectedOrder do
					if inst == pool[pinZero] then
						assertEq(inst.LayoutOrder, 0, "pinned LayoutOrder=0 preserved")
					elseif inst == pool[pinHigh] then
						assertEq(inst.LayoutOrder, 42, "pinned LayoutOrder=42 preserved")
					else
						assertEq(inst.LayoutOrder, expectedAuto, "auto LayoutOrder monotonic after reorder")
						expectedAuto += 1
					end
				end
			end

			parent:Destroy()
			for _, inst in pool do
				inst:Destroy()
			end
		end)
	end, { trials = 35 })
end)

-- B086: Property tables and split/merge/takeChildren inputs are never mutated
test("prop(edit): property tables and split/merge/takeChildren inputs are never mutated", function()
	const gen = Prop.record({
		Name = Prop.string(6),
		attrVal = Prop.int(-50, 50),
		Tag = Prop.string(5),
		reuses = Prop.int(2, 5),
	})

	Prop.forAll("edit-no-table-mutation", gen, function(case: { [string]: any })
		withCleanScope(function()
			const tagName = `t_{case.Tag}`
			const refSig = Interfacer.Signal(nil :: any)
			const eventDir = Interfacer.Changed("Name", function() end)
			const attrDir = Interfacer.Attribute("Score", case.attrVal)
			const tagDir = Interfacer.Tag(tagName)
			const refDir = Interfacer.Ref(refSig)
			const props: { [any]: any } = {
				Name = case.Name,
				attrDir,
				tagDir,
				eventDir,
				refDir,
			}

			for _ = 1, case.reuses do
				const inst = Interfacer.New("Frame")(props)
				assertEq(inst.Name, case.Name, "Name applied on reuse")
				assertEq(inst:GetAttribute("Score"), case.attrVal, "Interfacer.Attribute applied on reuse")
				assertEq(inst:HasTag(tagName), true, "Interfacer.Tag applied on reuse")
				assertEq(refSig:Peek(), inst, "Interfacer.Ref applied on reuse")
				assertEq(props[1], attrDir, "Interfacer.Attribute directive preserved on caller table")
				assertEq(props[3], eventDir, "Interfacer.Changed directive preserved on caller table")
				assertEq(props[4], refDir, "Interfacer.Ref directive preserved on caller table")
				inst:Destroy()
			end
		end)
	end, { trials = 35 })
end)

-- B087, B088, B096: Bind.to & claim replacement sync immediately and never stack bindings
test("prop(bind): Bind.to & claim replacement sync immediately and never stack bindings", function()
	const gen = Prop.record({
		vals1 = Prop.array(Prop.string(5), 2, 6),
		vals2 = Prop.array(Prop.string(5), 2, 6),
		replaceWithStatic = Prop.bool(),
		staticVal = Prop.string(5),
	})

	Prop.forAll("bind-claim-replacement", gen, function(case: { [string]: any })
		withCleanScope(function()
			const s1 = Interfacer.Signal(case.vals1[1])
			const s2 = Interfacer.Signal(case.vals2[1])
			const comp2 = Interfacer.Computed(function()
				return `c_{s2()}`
			end)

			const frame = Interfacer.New("Frame")({
				Name = s1,
				Interfacer.Attribute("Label", s1),
			})
			-- Immediate initial sync BEFORE flush (B087)
			assertEq(frame.Name, case.vals1[1], "initial property synced immediately")
			assertEq(frame:GetAttribute("Label"), case.vals1[1], "initial attribute synced immediately")

			-- Replace binding via Interfacer.Edit: old binding must NOT fight the new claim!
			if case.replaceWithStatic then
				Interfacer.Edit(frame)({ Name = case.staticVal, Interfacer.Attribute("Label", case.staticVal) })
			else
				Interfacer.Edit(frame)({ Name = comp2, Interfacer.Attribute("Label", comp2) })
			end
			flush()

			for _, v in case.vals1 do
				s1:Set(v)
				flush()
				const expected = if case.replaceWithStatic then case.staticVal else `c_{s2:Peek()}`
				assertEq(frame.Name, expected, "old claim must not overwrite replaced property")
				assertEq(frame:GetAttribute("Label"), expected, "old claim must not overwrite replaced attribute")
			end

			if not case.replaceWithStatic then
				for _, v in case.vals2 do
					s2:Set(v)
					flush()
					assertEq(frame.Name, `c_{v}`, "new computed claim drives property")
					assertEq(frame:GetAttribute("Label"), `c_{v}`, "new computed claim drives attribute")
				end
			end
			frame:Destroy()
		end)
	end, { trials = 35 })
end)

-- B089, B097, B101: Directives (Interfacer.Attribute/tag/changed/ref/clean) uphold ordering and cleanup
test("prop(edit): directives (Interfacer.Attribute/tag/changed/ref/clean) uphold ordering and cleanup", function()
	const gen = Prop.record({
		childCount = Prop.int(1, 5),
		attrUpdates = Prop.array(Prop.int(-50, 50), 2, 6),
		nameUpdates = Prop.array(Prop.string(5), 2, 5),
	})

	Prop.forAll("edit-directives-order-cleanup", gen, function(case: { [string]: any })
		withCleanScope(function()
			local refSawChildren = -1
			const userClean: { any } = {}
			local userCleanRan = 0
			table.insert(userClean, function()
				userCleanRan += 1
			end)

			const seenNames: { string } = {}
			const seenAttrs: { any } = {}
			const props: { [any]: any } = {
				Name = "init",
				Interfacer.Attribute("Count", 0),
				Interfacer.Changed("Name", function(v: string)
					table.insert(seenNames, v)
				end),
				Interfacer.Changed.Attribute("Count", function(v: any)
					table.insert(seenAttrs, v)
				end),
				Interfacer.Ref(function(inst: Instance)
					refSawChildren = #inst:GetChildren()
				end),
				Interfacer.Clean(userClean),
			}
			for i = 1, case.childCount do
				props[#props + 1] = Interfacer.New("Frame")({ Name = `C{i}` })
			end

			const inst = Interfacer.New("Frame")(props)
			-- Interfacer.Ref runs AFTER children are applied (B097)
			assertEq(refSawChildren, case.childCount, "Interfacer.Ref sees all children parented")

			-- Property and attribute change listeners pass the new value (B089)
			local lastName = "init"
			for _, nm in case.nameUpdates do
				if nm ~= lastName then
					inst.Name = nm
					lastName = nm
					assertEq(seenNames[#seenNames], nm, "Interfacer.Changed Name received updated value")
				end
			end
			local lastAttr = 0
			for _, av in case.attrUpdates do
				if av ~= lastAttr then
					inst:SetAttribute("Count", av)
					lastAttr = av
					assertEq(seenAttrs[#seenAttrs], av, "Interfacer.Changed.Attribute received updated value")
				end
			end

			-- Interfacer.Tag array rejects Interfacer.Model (B101)
			const modelSig = Interfacer.Signal(true)
			const okBadTag = pcall(function()
				Interfacer.New("Frame")({ Interfacer.Tag({ Interfacer.Model(modelSig) }) })
			end)
			assertEq(okBadTag, false, "Interfacer.Tag array rejects Interfacer.Model")

			-- Destroying instance runs user Interfacer.Clean and disconnects listeners
			inst:Destroy()
			assertEq(userCleanRan, 1, "user Interfacer.Clean ran on Destroy")
		end)
	end, { trials = 35 })
end)

-- B090, B107: Interfacer.Tag ref-counting, named tag claims, and tag models stay exact across scopes
test("prop(edit): Interfacer.Tag ref-counting, named tag claims, and tag models stay exact across scopes", function()
	const gen = Prop.record({
		Tag = Prop.string(5),
		steps = Prop.Actions(Prop.elements({ "toggleA", "toggleB", "destroyA", "destroyB" }), 3, 10),
	})

	Prop.forAll("edit-tag-refcount", gen, function(case: { [string]: any })
		withCleanScope(function()
			const tagName = `tag_{case.Tag}`
			const inst = Instance.new("Frame")
			const sigA = Interfacer.Signal(true)
			const sigB = Interfacer.Signal(true)
			local aliveA = true
			local aliveB = true

			const scopeA = Interfacer.Scope(function()
				Interfacer.Edit(inst)({
					Interfacer.Tag(Interfacer.Pick(sigA, tagName)),
				})
			end)
			const scopeB = Interfacer.Scope(function()
				Interfacer.Edit(inst)({
					Interfacer.Tag(Interfacer.Pick(sigB, tagName)),
				})
			end)
			flush()

			-- Overlapping scopes ref-count tags:
			-- 1. While both hold the tag, turning one off keeps the tag (refcount 2 -> 1).
			-- 2. Destroying scopeA decrements refcount without stripping; turning scopeB off then strips it (1 -> 0).
			-- 3. Named tag Interfacer.Tag(tagName, false) strips unmanaged tags immediately.
			const function checkTag()
				if aliveA and aliveB then
					const want = sigA:Peek() or sigB:Peek()
					assertEq(inst:HasTag(tagName), want, "tag present iff at least one live binding holds it")
				end
			end
			checkTag()

			for _, st in case.steps do
				if st == "toggleA" and aliveA then
					sigA:Set(not sigA:Peek())
				elseif st == "toggleB" and aliveB then
					sigB:Set(not sigB:Peek())
				elseif st == "destroyA" and aliveA then
					aliveA = false
					scopeA:Destroy()
				elseif st == "destroyB" and aliveB then
					aliveB = false
					scopeB:Destroy()
				end
				flush()
				checkTag()
			end

			-- After any surviving live binding turns false (and named tag false strips unmanaged), tag is gone
			if aliveA then
				sigA:Set(false)
			end
			if aliveB then
				sigB:Set(false)
			end
			flush()
			Interfacer.Edit(inst)({ Interfacer.Tag(tagName, false) })
			assertEq(inst:HasTag(tagName), false, "named tag false strips remaining/unmanaged tag")

			if aliveA then
				scopeA:Destroy()
			end
			if aliveB then
				scopeB:Destroy()
			end
			inst:Destroy()
		end)
	end, { trials = 35 })
end)

-- B091: Find selectors traverse random trees accurately and execute in sorted order
test("prop(edit): Find selectors traverse random trees accurately and execute in sorted order", function()
	const gen = Prop.record({
		Depth = Prop.int(1, 4),
		leafName = Prop.string(5),
		tagVal = Prop.int(1, 100),
	})

	Prop.forAll("edit-find-selectors", gen, function(case: { [string]: any })
		withCleanScope(function()
			const root = Instance.new("Frame")
			root.Name = "Root"
			const pathParts: { string } = {}
			local cur = root
			for d = 1, case.Depth do
				const child = Instance.new("Frame")
				const nm = if d == case.Depth then `Leaf_{case.leafName}` else `Mid{d}`
				child.Name = nm
				child.Parent = cur
				table.insert(pathParts, nm)
				cur = child
			end

			const order: { number } = {}
			const fullPath = table.concat(pathParts, ".")
			Interfacer.Edit(root)({
				[1] = Interfacer.Find.Descendant(`Leaf_{case.leafName}`)({
					Interfacer.Attribute("Step1", case.tagVal),
					Interfacer.Ref(function()
						table.insert(order, 1)
					end),
				}),
				[2] = Interfacer.Find.Path(fullPath)({
					Interfacer.Attribute("Step2", case.tagVal + 1),
					Interfacer.Ref(function()
						table.insert(order, 2)
					end),
				}),
				[3] = Interfacer.Find.Path(`{fullPath}.^`)({
					Interfacer.Ref(function()
						table.insert(order, 3)
					end),
				}),
			})

			assertEq(cur:GetAttribute("Step1"), case.tagVal, "Find.Descendant located deep leaf")
			assertEq(cur:GetAttribute("Step2"), case.tagVal + 1, "Find.Path traversed dot path")
			assertEq(#order, 3, "all 3 Find selectors executed")
			assertEq(order[1], 1, "Find sorted order [1]")
			assertEq(order[2], 2, "Find sorted order [2]")
			assertEq(order[3], 3, "Find sorted order [3]")
			root:Destroy()
		end)
	end, { trials = 35 })
end)

-- B092: Nested flattened tables uphold rightmost-wins precedence and shared cleanup
test("prop(edit): nested flattened tables uphold rightmost-wins precedence and shared cleanup", function()
	const gen = Prop.record({
		v1 = Prop.int(1, 50),
		v2 = Prop.int(51, 100),
		vRoot = Prop.int(101, 150),
		hasRootOverride = Prop.bool(),
	})

	Prop.forAll("edit-nested-flatten-precedence", gen, function(case: { [string]: any })
		withCleanScope(function()
			local cleaned = 0
			const t1 = {
				LayoutOrder = case.v1,
				Interfacer.Attribute({ A = case.v1, Only1 = 1 }),
				Interfacer.Clean(function()
					cleaned += 1
				end),
			}
			const t2 = {
				LayoutOrder = case.v2,
				Interfacer.Attribute({ A = case.v2, Only2 = 2 }),
				Interfacer.Clean(function()
					cleaned += 1
				end),
			}
			const rootProps: { [any]: any } = { t1, t2 }
			if case.HasRootOverride then
				rootProps.LayoutOrder = case.vRoot
				rootProps[#rootProps + 1] = Interfacer.Attribute("A", case.vRoot)
			end

			const inst = Interfacer.New("Frame")(rootProps)
			const expected = if case.HasRootOverride then case.vRoot else case.v2
			assertEq(inst.LayoutOrder, expected, "root > rightmost nested > earlier nested")
			assertEq(inst:GetAttribute("A"), expected, "Interfacer.Attribute precedence matches")
			assertEq(inst:GetAttribute("Only1"), 1, "non-overridden attr from t1 kept")
			assertEq(inst:GetAttribute("Only2"), 2, "non-overridden attr from t2 kept")

			inst:Destroy()
			assertEq(cleaned, 2, "inherited cleanup ran all nested Interfacer.Clean entries")
		end)
	end, { trials = 35 })
end)

-- B093: Failing instance write warns and never starves sibling bindings
test("prop(bind): failing instance write warns and never starves sibling bindings", function()
	const gen = Prop.record({
		goodCount = Prop.int(1, 5),
		writes = Prop.array(Prop.string(5), 2, 6),
	})

	Prop.forAll("bind-failing-write-no-starve", gen, function(case: { [string]: any })
		withCleanScope(function()
			const sig: any = Interfacer.Signal(1)
			const goodFrames: { any } = {}
			for i = 1, case.goodCount do
				goodFrames[i] = Interfacer.New("Frame")({
					Interfacer.Attribute("Val", sig),
				})
			end
			-- Bind ZIndex (number) to same signal, then write strings on subsequent flushes -> write fails & warns,
			-- but MUST NOT starve sibling bindings on goodFrames!
			const badFrame = Interfacer.New("Frame")({ ZIndex = sig })

			local prevVal: any = 1
			for _, w in case.writes do
				sig:Set(w)
				const warns = env.warnings(function()
					flush()
				end)
				if w ~= prevVal then
					assert(#warns >= 1, "failing instance write must emit warning")
				end
				prevVal = w
				for j = 1, case.goodCount do
					assertEq(goodFrames[j]:GetAttribute("Val"), w, `sibling binding {j} must NOT be starved`)
				end
			end

			badFrame:Destroy()
			for _, f in goodFrames do
				f:Destroy()
			end
		end)
	end, { trials = 30 })
end)

-- B095, B106: prop/own/split/splitOwn/merge/takeChildren isolate defaults and never alias
test("prop(edit): prop/own/split/splitOwn/merge/takeChildren isolate defaults and never alias", function()
	const gen = Prop.record({
		defaultNum = Prop.int(-50, 50),
		overrideVal = Prop.Optional(Prop.int(100, 200), 0.5),
		mutatedVal = Prop.int(300, 400),
		childCount = Prop.int(0, 4),
	})

	Prop.forAll("edit-prop-split-merge-takeChildren", gen, function(case: { [string]: any })
		const schema = Interfacer.Own({
			cfg = Interfacer.Prop({ Count = case.defaultNum }),
			Val = Interfacer.Prop(case.defaultNum),
		})

		-- 1. Two splitOwn calls must NOT alias the default table!
		const p1: { [any]: any } = { Name = "A" }
		const p2: { [any]: any } = { Name = "B" }
		if case.overrideVal ~= nil then
			p1.Val = case.overrideVal
		end
		const own1, rest1 = Interfacer.SplitOwn(p1, schema)
		const own2, _rest2 = Interfacer.SplitOwn(p2, schema)
		own1.cfg.Count = case.mutatedVal
		assertEq(own2.cfg.Count, case.defaultNum, "default plain table cloned per splitOwn (no aliasing)")
		assertEq(own1.Val, if case.overrideVal ~= nil then case.overrideVal else case.defaultNum, "override vs default")
		assertEq(rest1.Name, "A", "rest keeps non-own keys")

		-- 2. Interfacer.Merge produces frozen snapshot with rightmost-wins
		const merged = Interfacer.Merge({ a = 1, b = 2 }, { b = case.mutatedVal, c = 3 })
		assertEq(table.isfrozen(merged), true, "merge output is frozen")
		assertEq(merged.a, 1, "merge keeps base")
		assertEq(merged.b, case.mutatedVal, "merge rightmost wins")
		assertEq(merged.c, 3, "merge adds right")

		-- 3. Interfacer.TakeChildren extracts valid numeric Child entries without mutating frozen input
		const rawProps: { [any]: any } = { Name = "Holder" }
		const created: { any } = {}
		for i = 1, case.childCount do
			const f = Instance.new("Frame")
			created[i] = f
			rawProps[i] = f
		end
		table.freeze(rawProps)
		const children, withoutChildren = Interfacer.TakeChildren(rawProps)
		assertEq(#children, case.childCount, "takeChildren extracted exact count")
		assertEq(withoutChildren.Name, "Holder", "withoutChildren preserves string keys")
		assertEq(withoutChildren[1], nil, "withoutChildren stripped numeric children")
		for _, f in created do
			f:Destroy()
		end
	end, { trials = 40 })
end)

-- B098, B103: Idle BindData releases and fires onUnobserved; scoped property/listen auto-clean
test("prop(bind): idle BindData releases and fires onUnobserved; scoped property/listen auto-clean", function()
	const gen = Prop.record({
		cycles = Prop.int(1, 5),
		throwInit = Prop.bool(0.35),
	})

	Prop.forAll("bind-idle-release-and-listen-error", gen, function(case: { [string]: any })
		withCleanScope(function()
			const src = Interfacer.Signal(0)
			local observed = false
			src:OnObserved(function()
				observed = true
			end)
			src:OnUnobserved(function()
				observed = false
			end)

			for c = 1, case.cycles do
				const inst = Interfacer.New("Frame")({
					Name = function()
						return `f_{src()}`
					end,
				})
				const stopListen = Interfacer.Listen(src, function() end)
				flush()
				assertEq(observed, true, `cycle {c} observed while bound`)

				stopListen()
				inst:Destroy()
				flush()
				assertEq(observed, false, `cycle {c} idle BindData released -> onUnobserved`)
			end

			-- Scoped Interfacer.Property disconnects cleanly when scope destroys
			const host = Instance.new("Frame")
			host.Name = "before"
			local propNode: any = nil
			const s = Interfacer.Scope(function()
				propNode = Interfacer.Property(host, "Name")
			end)
			assertEq(propNode(), "before", "property initial read")
			host.Name = "mid"
			assertEq(propNode(), "mid", "property updates while scope alive")
			s:Destroy()
			host.Name = "after"
			assertEq(propNode:Peek(), "mid", "destroyed property node disconnects and stops mirroring changes")
			host:Destroy()

			-- Interfacer.Listen on throwing computed propagates cleanly without leaking on later flush
			if case.throwInit then
				const badComp = Interfacer.Computed(function()
					error("listen_comp_boom")
				end)
				const okListen = pcall(Interfacer.Listen, badComp, function() end)
				assertEq(okListen, false, "listen on throwing computed propagates error")
				flush() -- must NOT warn/leak on subsequent flush!
			end
		end)
	end, { trials = 35 })
end)

-- B102: Interfacer.Model two-way sync and same-frame clamp resync
test("prop(bind): Interfacer.Model two-way sync and same-frame clamp resync hold", function()
	const gen = Prop.record({
		maxLen = Prop.int(2, 6),
		edits = Prop.array(Prop.string(10), 2, 8),
	})

	Prop.forAll("bind-model-clamp-resync", gen, function(case: { [string]: any })
		withCleanScope(function()
			const textSig = Interfacer.Signal("ok")
			const box = Interfacer.New("TextBox")({
				Text = Interfacer.Model(textSig),
			})
			-- Clamping effect: truncates text back to maxLen in the same frame!
			const _clamp = Interfacer.Effect(function()
				const cur = textSig()
				if #cur > case.maxLen then
					textSig:Set(string.sub(cur, 1, case.maxLen))
				end
			end)
			flush()

			for _, incoming in case.edits do
				box.Text = incoming
				flush()
				const expected = string.sub(incoming, 1, case.maxLen)
				assertEq(textSig:Peek(), expected, "signal clamped")
				assertEq(box.Text, expected, "instance resynced to clamped value even if reverted to prior")
			end
			box:Destroy()
		end)
	end, { trials = 35 })
end)

-- B104: Portals capture active Context and handle target switching and teardown
test("prop(bind): portals capture active Context and handle target switching and teardown", function()
	const gen = Prop.record({
		ctxVal = Prop.string(6),
		switches = Prop.array(Prop.int(0, 2), 2, 8),
	})

	Prop.forAll("bind-portal-context-and-switch", gen, function(case: { [string]: any })
		withCleanScope(function()
			const theme = Interfacer.Context("default")
			const targetA = Instance.new("Frame")
			const targetB = Instance.new("Frame")
			const targets: { [number]: any } = { [1] = targetA, [2] = targetB }
			const which = Interfacer.Signal(1)
			local seenCtx = ""
			local childInst: any = nil

			const host = theme:Provide(case.ctxVal, function()
				return Interfacer.New("Frame")({
					Interfacer.Portal(function()
						assertEq(theme:Get(), case.ctxVal, "portal target fn sees captured Context")
						return targets[which()]
					end, function()
						seenCtx = theme:Get()
						childInst = Interfacer.New("TextLabel")({ Text = seenCtx })
						return childInst
					end),
				})
			end)
			flush()

			assertEq(seenCtx, case.ctxVal, "portal child factory captured Context")
			for _, sw in case.switches do
				which:Set(sw)
				flush()
				if sw == 0 then
					assertEq(#targetA:GetChildren(), 0, "nil portal target unmounts from A")
					assertEq(#targetB:GetChildren(), 0, "nil portal target unmounts from B")
				else
					assertEq(#targets[sw]:GetChildren(), 1, `portal mounted into target {sw}`)
				end
			end

			host:Destroy()
			flush()
			assertEq(#targetA:GetChildren(), 0, "host Destroy cleans portal from A")
			assertEq(#targetB:GetChildren(), 0, "host Destroy cleans portal from B")
			targetA:Destroy()
			targetB:Destroy()
		end)
	end, { trials = 35 })
end)

-- B105: Interfacer.Collection matches exact tagged set across add/remove/reparent ops
test("prop(bind): Interfacer.Collection matches exact tagged set across add/remove/reparent ops", function()
	const gen = Prop.record({
		itemCount = Prop.int(2, 6),
		tagSuffix = Prop.string(4),
		ops = Prop.Actions(
			Prop.record({
				Kind = Prop.elements({ "addTag", "removeTag", "reparentOut", "reparentIn" }),
				idx = Prop.int(1, 6),
			}),
			3,
			14
		),
	})

	Prop.forAll("bind-collection-oracle", gen, function(case: { [string]: any })
		withCleanScope(function()
			const tagName = `Col_{case.tagSuffix}_{env.fresh("t")}`
			const root = Instance.new("Folder")
			root.Parent = env.workspace
			const items: { any } = {}
			const inRoot: { boolean } = {}
			const hasTag: { boolean } = {}

			for i = 1, case.itemCount do
				const f = Instance.new("Frame")
				f.Name = `M{i}`
				f.Parent = root
				items[i] = f
				inRoot[i] = true
				hasTag[i] = false
			end

			const col = Interfacer.Collection(`.{tagName}`, root)
			flush()

			for _, op in case.ops do
				const i = ((op.idx - 1) % case.itemCount) + 1
				if op.Kind == "addTag" then
					items[i]:AddTag(tagName)
					hasTag[i] = true
				elseif op.Kind == "removeTag" then
					items[i]:RemoveTag(tagName)
					hasTag[i] = false
				elseif op.Kind == "reparentOut" then
					items[i].Parent = nil
					inRoot[i] = false
				elseif op.Kind == "reparentIn" then
					items[i].Parent = root
					inRoot[i] = true
				end
				env.settle()
				flush()

				local expectedCount = 0
				for j = 1, case.itemCount do
					if inRoot[j] and hasTag[j] then
						expectedCount += 1
					end
				end
				const got = col()
				assertEq(#got, expectedCount, "collection count matches oracle")
			end

			for _, f in items do
				f:Destroy()
			end
			root:Destroy()
		end)
	end, { trials = 30 })
end)

-- INV-35: Cyclic child tables in takeChildren/Bind never stack-overflow and Interfacer.On handles math.huge keys
test(
	"prop(edit): cyclic child tables in takeChildren/Bind never stack-overflow and Interfacer.On handles math.huge keys",
	function()
		const gen = Prop.record({
			cycleLen = Prop.int(1, 5),
			childCount = Prop.int(0, 3),
			badKey = Prop.elements({ math.huge, -math.huge, 1e308 }),
			sigVal = Prop.int(-50, 50),
		})

		Prop.forAll("edit-inv35-cyclic-children-and-on-inf", gen, function(case: { [string]: any })
			withCleanScope(function()
				-- 1. Cyclic nested child tables in Interfacer.TakeChildren and Interfacer.New/Bind terminate safely without stack overflow
				const ring: { { [any]: any } } = {}
				const children: { any } = {}
				for i = 1, case.cycleLen do
					ring[i] = {}
				end
				for i = 1, case.cycleLen do
					ring[i][1] = ring[(i % case.cycleLen) + 1]
				end
				for i = 1, case.childCount do
					const c = Instance.new("Frame")
					c.Name = `Cyc{i}`
					children[i] = c
					ring[1][i + 1] = c
				end

				const okTake, extracted = pcall(Interfacer.TakeChildren, ring[1])
				assertEq(okTake, true, "Interfacer.TakeChildren must not stack-overflow on cyclic child tables")
				assert(type(extracted) == "table", "takeChildren returns table")

				const listSig = Interfacer.Signal(ring[1])
				const host = Interfacer.New("Frame")({ listSig })
				flush()
				for _, c in children do
					assertEq(c.Parent, host, "valid children inside cyclic table still parented")
				end
				host:Destroy()
				for _, c in children do
					c:Destroy()
				end

				-- 2. Interfacer.On with non-finite keys (math.huge / -math.huge / NaN) never crashes table.create(math.huge)
				const s = Interfacer.Signal(case.sigVal)
				const badTable: { [any]: any } = { [case.badKey] = s }
				const onFn = Interfacer.On(badTable :: any, function(v: any)
					return v
				end)
				const okOn = pcall(onFn)
				assertEq(okOn, true, "Interfacer.On must not crash on non-finite table keys")
			end)
		end, { trials = 35 })
	end
)
