--!nonstrict
const env = if game
	then require(game:GetService("ReplicatedStorage"):WaitForChild("Interfacer.lib"):WaitForChild("env")) :: any
	else require("../lib/env") :: any
const Model = if game
	then require(game:GetService("ReplicatedStorage"):WaitForChild("Interfacer.lib"):WaitForChild("Model")) :: any
	else require("../lib/Model") :: any

const Interfacer = env.Interfacer
const sert = env.sert
const test = sert.test
const expect = sert
const new = Interfacer
const flush = Interfacer.Flush

test("show · a throwing component is warned and does not strand tracking", function()
	const cond = Interfacer.Signal(false)
	const node = Interfacer.Show(cond, function()
		error("component boom")
	end)
	cond:Set(true)
	const warnings = env.warnings(flush)
	expect(#warnings == 1, `the build error was warned once, got {#warnings}`)
	const probe = Interfacer.Signal(1)
	local seen = 0
	const e = Interfacer.Effect(function()
		probe()
		seen += 1
	end)
	flush()
	probe:Set(2)
	flush()
	expect(seen == 2, "tracking restored after a throwing component")
	expect(node() == nil, "output is nil after the failed build")
	e:Destroy()
	node:Destroy()
end)

test("show · the value accessor tracks the live condition without remounting", function()
	const user = Interfacer.Signal({ Name = "Ada" })
	local builds, seen = 0, nil
	const node = Interfacer.Show(user, function(value)
		builds += 1
		Interfacer.Effect(function()
			seen = value().Name
		end)
		return "panel"
	end)
	flush()
	expect(builds == 1 and seen == "Ada", "mounted once; accessor effect saw the initial value")

	user:Set({ Name = "Grace" })
	flush()
	expect(builds == 1, "no rebuild across a truthy -> truthy change")
	expect(seen == "Grace", "accessor effect re-ran with the live value")
	node:Destroy()
end)

test("switch · the default branch value accessor tracks the live unmatched value", function()
	const route = Interfacer.Signal("home")
	local defaultBuilds, seen = 0, {}
	const node = Interfacer.Switch(route)({
		home = function(value)
			return "home:" .. value()
		end,
		[Interfacer.Otherwise] = function(value)
			defaultBuilds += 1
			Interfacer.Effect(function()
				seen[#seen + 1] = value()
			end)
			return "default"
		end,
	})
	flush()
	expect(node() == "home:home", "keyed branch value() returns the matched key")

	route:Set("about")
	flush()
	route:Set("contact")
	flush()
	expect(defaultBuilds == 1, "the one default mount is reused across unmatched values")
	expect(table.concat(seen, ",") == "about,contact", "default accessor tracked each live unmatched value")
	node:Destroy()
end)

test("show and switch · mount, swap and unmount real instances under a parent", function()
	const cond, key = Interfacer.Signal(true), Interfacer.Signal("red")
	const cases = {
		{
			"show",
			function()
				return Interfacer.Show(cond, function()
					return Interfacer.New("Frame")({ Name = "Branch" })
				end)
			end,
			{ "Branch" },
			function()
				cond:Set(false)
			end,
			{},
		},
		{
			"switch",
			function()
				return Interfacer.Switch(key)({
					red = function()
						return Interfacer.New("Frame")({ Name = "Red" })
					end,
					blue = function()
						return Interfacer.New("Frame")({ Name = "Blue" })
					end,
				})
			end,
			{ "Red" },
			function()
				key:Set("blue")
			end,
			{ "Blue" },
		},
	}
	const function names(parent)
		const list = {}
		for _, child in parent:GetChildren() do
			table.insert(list, child.Name)
		end
		return list
	end
	for _, case in cases do
		local root
		const s = Interfacer.Scope(function()
			root = Interfacer.New("Frame")({ Name = "Root", case[2]() })
		end)
		flush()
		expect.eq(names(root), case[3], `{case[1]}: mounted under the parent`)
		case[4]()
		flush()
		expect.eq(names(root), case[5], `{case[1]}: after the change`)
		expect.eq(
			env.warnings(function()
				s:Destroy()
			end),
			{},
			`{case[1]}: unmounts without a warning`
		)
	end
end)

test("presence · an exit keeps the branch mounted until done", function()
	const visible = Interfacer.Signal(true)
	local exitingNode, finish
	local builds, cleaned = 0, 0
	const node = Interfacer.Presence(visible, function(exiting, done)
		builds += 1
		exitingNode, finish = exiting, done
		Interfacer.Cleanup(function()
			cleaned += 1
		end)
		return { Tag = "P" }
	end)
	flush()
	expect(node().Tag == "P" and builds == 1 and exitingNode() == false, "mounted and not exiting")

	finish()
	flush()
	expect(node() ~= nil and cleaned == 0, "done() outside an exit is ignored")

	visible:Set(false)
	flush()
	expect(exitingNode() == true, "a falsy condition starts the exit")
	expect(node().Tag == "P" and cleaned == 0, "the branch stays mounted while exiting")

	finish()
	flush()
	expect(node() == nil and cleaned == 1, "done() unmounts the branch")

	visible:Set(true)
	flush()
	expect(builds == 2 and node().Tag == "P", "turning truthy again mounts a fresh branch")
	node:Destroy()
end)

test("presence · re-entering during an exit reverses it", function()
	const visible = Interfacer.Signal(true)
	local exitingNode, finish
	local builds = 0
	const node = Interfacer.Presence(visible, function(exiting, done)
		builds += 1
		exitingNode, finish = exiting, done
		return "P"
	end)
	flush()
	visible:Set(false)
	flush()

	finish()
	visible:Set(true)
	flush()
	expect(builds == 1 and node() == "P", "the same branch stays; the stale done() is dropped")
	expect(exitingNode() == false, "exiting flips back")

	visible:Set(false)
	flush()
	flush()
	expect(exitingNode() == true and node() == "P", "a new exit waits for its own done()")
	finish()
	flush()
	expect(node() == nil, "which unmounts")
	node:Destroy()
end)

test("presence · done() from a branch effect unmounts on the same flush", function()
	const visible = Interfacer.Signal(true)
	local cleaned = 0
	const node = Interfacer.Presence(visible, function(exiting, done)
		Interfacer.Effect(function()
			if exiting() then
				done()
			end
		end)
		Interfacer.Cleanup(function()
			cleaned += 1
		end)
		return "P"
	end)
	flush()
	visible:Set(false)
	flush()
	expect(node() == nil and cleaned == 1, "unmounted within one flush")
	node:Destroy()
end)

test("presence · keeps an exiting instance parented until done", function()
	const visible = Interfacer.Signal(true)
	local finish
	local root
	const s = Interfacer.Scope(function()
		const panel = Interfacer.Presence(visible, function(_, done)
			finish = done
			return Interfacer.New("Frame")({ Name = "Panel" })
		end)
		root = Interfacer.New("Frame")({ Name = "Root", panel })
	end)
	flush()
	expect(root:FindFirstChild("Panel") ~= nil, "mounted")
	visible:Set(false)
	flush()
	expect(root:FindFirstChild("Panel") ~= nil, "still parented while exiting")
	finish()
	flush()
	expect(root:FindFirstChild("Panel") == nil, "unparented after done")
	s:Destroy()
end)

test("presence · destroys exiting node on completion or Destroy, and throwing factory recovers", function()
	const visible = Interfacer.Signal(true)
	local exitDestroyed = 0
	local finishFn: (() -> ())?
	const out = Interfacer.Presence(visible, function(exiting, done)
		exiting:OnDestroy(function()
			exitDestroyed += 1
		end)
		finishFn = done
		return "mounted"
	end)
	flush()
	expect(out() == "mounted" and exitDestroyed == 0, "mounted with live exiting node")

	visible:Set(false)
	flush()
	expect(exitDestroyed == 0, "exiting node still alive while exit animation is in progress")
	assert(finishFn)()
	flush()
	expect(out() == nil and exitDestroyed == 1, "completing exit destroys the per-mount exiting node")

	visible:Set(true)
	flush()
	expect(out() == "mounted" and exitDestroyed == 1, "re-mounted with a fresh exiting node")
	out:Destroy()
	expect(exitDestroyed == 2, "destroying presence output destroys the active exiting node")

	const badCond = Interfacer.Signal(false)
	const bad = Interfacer.Presence(badCond, function()
		error("presence boom")
	end)
	badCond:Set(true)
	const warnings = env.warnings(flush)
	expect(#warnings == 1 and bad() == nil, "throwing presence factory warns once and leaves output nil")
	bad:Destroy()
	badCond:Destroy()
end)

test("show · presence · a branch is torn down before its owner's cleanups", function()
	for _, kind in { "show", "presence" } do
		const order = {}
		const s = Interfacer.Scope(function()
			const function branch()
				Interfacer.Cleanup(function()
					table.insert(order, "branch")
				end)
				return "B"
			end
			const node = if kind == "show" then Interfacer.Show(true, branch) else Interfacer.Presence(true, branch)
			Interfacer.Cleanup(function()
				table.insert(order, "owner")
			end)
			return node
		end)
		flush()
		s:Destroy()
		expect.eq(table.concat(order, ","), "branch,owner", kind)
	end
end)

test("show · an owner's re-run tears down the branch it built before", function()
	const source = Interfacer.Signal(1)
	local cleaned = 0
	const owner = Interfacer.Computed(function()
		source:Get()
		return Interfacer.Show(true, function()
			Interfacer.Cleanup(function()
				cleaned += 1
			end)
			return "B"
		end)
	end)
	owner:Get()
	flush()
	source:Set(2)
	owner:Get()
	flush()
	expect.eq(cleaned, 1, "the first run's branch went with the re-run")
	owner:Destroy()
	expect.eq(cleaned, 2)
end)

test("show · a branch can take back an instance before the owner's frames are destroyed", function()
	const lent = env.Instance.new("Frame")
	lent.Name = "Lent"
	const s = Interfacer.Scope(function()
		const branch = Interfacer.Show(true, function()
			Interfacer.Cleanup(function()
				lent.Parent = nil
			end)
			const holder = Interfacer.New("Frame")({ Name = "Holder" })
			lent.Parent = holder
			return holder
		end)
		Interfacer.New("Frame")({ Name = "Root", branch })
	end)
	flush()
	expect(lent.Parent ~= nil and lent.Parent.Name == "Holder", "mounted")
	expect.eq(
		env.warnings(function()
			s:Destroy()
		end),
		{},
		"the teardown warns nothing"
	)
	const folder = env.Instance.new("Folder")
	expect(
		pcall(function()
			lent.Parent = folder
		end),
		"the lent frame survived its owner's teardown"
	)
	folder:Destroy()
end)

-- Conditional models ----------------------------------------------------------------------------------------------

const TABLE_A, TABLE_B = { Id = "A" }, { Id = "B" }
const function showValue(value: any): string
	return if type(value) == "table" then `table {value.Id}` else tostring(value)
end

const BRANCH_DOMAIN: { any } = { nil, false, true, 1, TABLE_A, TABLE_B, "x", "y", "z" }
const OTHER_KEY = {}
const BRANCH_CASES = {
	{ Id = "show", Kind = "show", withFallback = false, useGetter = false, directDestroy = true },
	{ Id = "show+fb", Kind = "show", withFallback = true, useGetter = true, directDestroy = false },
	{ Id = "showKeyed", Kind = "showKeyed", withFallback = false, useGetter = true, directDestroy = true },
	{ Id = "showKeyed+fb", Kind = "showKeyed", withFallback = true, useGetter = false, directDestroy = false },
	{ Id = "switch", Kind = "switch", withFallback = false, useGetter = false, directDestroy = true },
	{ Id = "switch+other", Kind = "switch+otherwise", withFallback = false, useGetter = true, directDestroy = false },
}

const function selectCaseBranch(caseSpec: any, value: any): (any, string?)
	const kind = caseSpec.Kind
	if kind == "switch" or kind == "switch+otherwise" then
		if value == "x" or value == "y" then
			return value, value
		elseif kind == "switch+otherwise" then
			return OTHER_KEY, "otherwise"
		end
		return value, nil
	end
	const key = if kind == "showKeyed" then value else not not value
	return key, if value then "on" elseif caseSpec.withFallback then "off" else nil
end

const function syncBranchModel(state: any)
	if not state.Dirty then
		return
	end
	state.Dirty = false
	const value = state.Value
	for _, caseSpec in BRANCH_CASES do
		const cState = state.cases[caseSpec.Id]
		const key, name = selectCaseBranch(caseSpec, value)
		if not cState.mounted or key ~= cState.activeKey then
			cState.mounted, cState.activeKey = true, key
			if cState.Live then
				cState.Live.retired = true
			end
			cState.Live = nil
			if name then
				cState.Count += 1
				cState.Live = { Name = name, Value = value }
			end
		end
	end
end

local pendingBranchState: any = nil
sert.model("show/showKeyed/switch · the mounted branch follows the source's key", {
	init = function()
		const state: any = {
			Value = nil,
			Dirty = true,
			cases = {},
		}
		for _, caseSpec in BRANCH_CASES do
			state.cases[caseSpec.Id] = { mounted = false, activeKey = nil, Live = nil, Count = 0 }
		end
		syncBranchModel(state)
		pendingBranchState = state
		return state
	end,
	setup = function()
		const state = pendingBranchState
		pendingBranchState = nil
		const source = Interfacer.Signal(nil :: any)
		const sut: any = {
			State = state,
			source = source,
			cases = {},
		}
		for _, caseSpec in BRANCH_CASES do
			const mounts = {}
			const function factory(name: string)
				return function(value)
					const mount = { Branch = name, cleaned = 0, Value = value() }
					table.insert(mounts, mount)
					Interfacer.Cleanup(function()
						mount.cleaned += 1
					end)
					return mount
				end
			end
			const input: any = if caseSpec.useGetter
				then function()
					return source:Get()
				end
				else source
			local node
			const owner = Interfacer.Scope(function()
				if caseSpec.Kind == "switch" or caseSpec.Kind == "switch+otherwise" then
					const map: { [any]: any } = { x = factory("x"), y = factory("y") }
					if caseSpec.Kind == "switch+otherwise" then
						map[Interfacer.Otherwise] = factory("otherwise")
					end
					node = Interfacer.Switch(input)(map)
				elseif caseSpec.Kind == "show" then
					node = Interfacer.Show(input, factory("on"), if caseSpec.withFallback then factory("off") else nil)
				else
					node = Interfacer.ShowKeyed(input, factory("on"), if caseSpec.withFallback then factory("off") else nil)
				end
			end)
			sut.cases[caseSpec.Id] = { Spec = caseSpec, Owner = owner, Node = node, mounts = mounts }
		end
		Interfacer.Flush()
		return sut
	end,
	teardown = function(sut)
		const state = sut.State
		Interfacer.Flush()
		syncBranchModel(state)
		for _, caseSpec in BRANCH_CASES do
			const cSut = sut.cases[caseSpec.Id]
			if caseSpec.directDestroy then
				cSut.Node:Destroy()
			else
				cSut.Owner:Destroy()
			end
		end
		for _, caseSpec in BRANCH_CASES do
			const cSut = sut.cases[caseSpec.Id]
			for index, mount in cSut.mounts do
				sert.eq(mount.cleaned, 1, `{caseSpec.Id}: mount {index} ({mount.Branch}) cleaned up once in all`)
			end
			cSut.Owner:Destroy()
		end
		Interfacer.Flush()
	end,
	commands = {
		Set = {
			weight = 3,
			gen = function(_state, g)
				return BRANCH_DOMAIN[g:int(1, #BRANCH_DOMAIN)]
			end,
			run = function(sut, value)
				sut.source:Set(value)
			end,
			next = function(state, value)
				state.Value = value
				state.Dirty = true
			end,
		},
		flush = {
			weight = 2,
			run = function()
				Interfacer.Flush()
			end,
			next = function(state)
				syncBranchModel(state)
			end,
		},
	},
	invariants = {
		mountNeverCleanedTwice = function(_state, sut)
			for _, cSut in sut.cases do
				for _, mount in cSut.mounts do
					sert(mount.cleaned <= 1, "mount never cleaned more than once")
				end
			end
		end,
		activeMountNotCleanedWhileSynced = function(state, sut)
			if state.Dirty then
				return
			end
			for id, cState in state.cases do
				const mounts = sut.cases[id].mounts
				if cState.Live ~= nil and #mounts > 0 then
					sert.eq(mounts[#mounts].cleaned, 0, `{id}: active mount not cleaned while synced`)
				end
			end
		end,
		mountCountMatchesReference = function(state, sut)
			if state.Dirty then
				return
			end
			for _, caseSpec in BRANCH_CASES do
				const cState = state.cases[caseSpec.Id]
				const cSut = sut.cases[caseSpec.Id]
				sert.eq(#cSut.mounts, cState.Count, `{caseSpec.Id}: one factory call per key change`)
			end
		end,
		retiredMountsCleanedOnce = function(state, sut)
			if state.Dirty then
				return
			end
			for _, caseSpec in BRANCH_CASES do
				const cState = state.cases[caseSpec.Id]
				const cSut = sut.cases[caseSpec.Id]
				for index, mount in cSut.mounts do
					const alive = index == #cSut.mounts and cState.Live ~= nil
					sert.eq(
						mount.cleaned,
						if alive then 0 else 1,
						`{caseSpec.Id}: mount {index} ({mount.Branch}) cleaned up once when swapped out`
					)
				end
			end
		end,
		liveBranchMatchesReference = function(state, sut)
			if state.Dirty then
				return
			end
			for _, caseSpec in BRANCH_CASES do
				const cState = state.cases[caseSpec.Id]
				const cSut = sut.cases[caseSpec.Id]
				if cState.Live then
					const mount = cSut.mounts[#cSut.mounts]
					sert(cSut.Node:Peek() == mount, `{caseSpec.Id}: the output is the live mount`)
					sert.eq(
						mount.Branch,
						cState.Live.Name,
						`{caseSpec.Id}: {showValue(state.Value)} mounts {cState.Live.Name}`
					)
					sert(
						mount.Value == cState.Live.Value,
						`{caseSpec.Id}: value() in the factory is the value it mounted for`
					)
				else
					sert(cSut.Node:Peek() == nil, `{caseSpec.Id}: no branch for {showValue(state.Value)}`)
				end
			end
		end,
	},
}, {
	runs = 150,
	length = 14,
	exhaustive = { size = 2 },
})

const function syncPresenceState(state: any)
	if not state.Dirty then
		return
	end
	state.Dirty = false
	if state.Visible then
		if state.Mode == "unmounted" then
			state.Mode = "mounted"
			state.Count += 1
		elseif state.Mode == "exiting" then
			state.Mode = "mounted"
		end
		state.pendingDone = false
	else
		if state.pendingDone then
			if state.Mode == "exiting" then
				state.Mode = "unmounted"
			end
			state.pendingDone = false
		elseif state.Mode == "mounted" then
			state.Mode = "exiting"
		end
	end
end

local pendingPresenceState: any = nil
sert.model("presence · mounts on truthy, holds during exit, reverses on re-truthy, and unmounts on done", {
	init = function()
		const state = {
			Mode = "unmounted",
			Visible = false,
			Count = 0,
			pendingDone = false,
			Dirty = false,
		}
		pendingPresenceState = state
		return state
	end,
	setup = function()
		const state = pendingPresenceState
		pendingPresenceState = nil
		const visible = Interfacer.Signal(false)
		const mounts = {}
		local node
		const owner = Interfacer.Scope(function()
			node = Interfacer.Presence(visible, function(exiting, done)
				const mount = { exiting = exiting, done = done, cleaned = 0 }
				table.insert(mounts, mount)
				Interfacer.Cleanup(function()
					mount.cleaned += 1
				end)
				return mount
			end)
		end)
		Interfacer.Flush()
		return {
			State = state,
			Visible = visible,
			mounts = mounts,
			Node = node,
			Owner = owner,
		}
	end,
	teardown = function(sut)
		Interfacer.Flush()
		syncPresenceState(sut.State)
		sut.Node:Destroy()
		sut.Owner:Destroy()
		Interfacer.Flush()
		for i, mount in sut.mounts do
			sert.eq(mount.cleaned, 1, `mount {i} cleaned once after Destroy`)
		end
	end,
	commands = {
		Set = {
			weight = 4,
			gen = sert.gen.bool(),
			run = function(sut, v)
				sut.Visible:Set(v)
			end,
			next = function(state, v)
				state.Visible = v
				state.Dirty = true
			end,
		},
		done = {
			weight = 3,
			run = function(sut)
				if #sut.mounts > 0 then
					sut.mounts[#sut.mounts].done()
				end
			end,
			next = function(state, _, _)
				if state.Count > 0 and state.Mode == "exiting" and not state.Visible then
					state.pendingDone = true
					state.Dirty = true
				end
			end,
		},
		flush = {
			weight = 3,
			run = function()
				Interfacer.Flush()
			end,
			next = function(state)
				syncPresenceState(state)
			end,
		},
	},
	invariants = {
		neverCleanedMoreThanOnce = function(_state, sut)
			for _, mount in sut.mounts do
				sert(mount.cleaned <= 1, "presence mount never cleaned more than once")
			end
		end,
		mountCountMatches = function(state, sut)
			if state.Dirty then
				return
			end
			sert.eq(#sut.mounts, state.Count, "mount count matches reference")
		end,
		outputMatchesMode = function(state, sut)
			if state.Dirty then
				return
			end
			if state.Mode == "unmounted" then
				sert(sut.Node:Peek() == nil, "output is nil when unmounted")
			else
				const active = sut.mounts[#sut.mounts]
				sert(sut.Node:Peek() == active, "output is the active mount")
				sert.eq(active.exiting:Peek(), state.Mode == "exiting", "exiting node matches state")
				sert.eq(active.cleaned, 0, "active mount not yet cleaned")
			end
		end,
		retiredMountsCleanedOnce = function(state, sut)
			if state.Dirty then
				return
			end
			for i = 1, #sut.mounts - (if state.Mode == "unmounted" then 0 else 1) do
				sert.eq(sut.mounts[i].cleaned, 1, `retired mount {i} cleaned once`)
			end
		end,
	},
}, {
	runs = 150,
	length = 16,
	exhaustive = { size = 2 },
})

const PICK_DOMAIN: { any } = { nil, false, "A", "B" }
const function genPickValue(_state, g): any
	return PICK_DOMAIN[g:int(1, #PICK_DOMAIN)]
end

local pendingPickState: any = nil
sert.model("pick/fallback · the value matches and a reader re-runs only when it changes", {
	init = function()
		const state = {
			cond = true :: any,
			whenTrue = "A" :: any,
			whenFalse = "B" :: any,
			Val = nil :: any,
			def = "A" :: any,
			expectedPick3 = "A" :: any,
			expectedPick2 = "A" :: any,
			expectedFb = "A" :: any,
			expectedRuns = { pick3 = 1, pick2 = 1, fb = 1 },
			unusedEvaluated = false,
		}
		pendingPickState = state
		return state
	end,
	setup = function()
		const state = pendingPickState
		pendingPickState = nil
		const condSig = Interfacer.Signal(true :: any)
		const trueSig = Interfacer.Signal("A" :: any)
		const falseSig = Interfacer.Signal("B" :: any)
		const valSig = Interfacer.Signal(nil :: any)
		const defSig = Interfacer.Signal("A" :: any)

		const evals = { trueBranch = 0, falseBranch = 0, defBranch = 0 }
		const runs = { pick3 = 0, pick2 = 0, fb = 0 }
		local pick3, pick2, fb
		local rPick3, rPick2, rFb
		const scope = Interfacer.Scope(function()
			pick3 = Interfacer.Pick(condSig, function()
				evals.trueBranch += 1
				return trueSig:Get()
			end, function()
				evals.falseBranch += 1
				return falseSig:Get()
			end)
			pick2 = Interfacer.Pick(function()
				return condSig:Get()
			end, trueSig)
			fb = Interfacer.Fallback(valSig, function()
				evals.defBranch += 1
				return defSig:Get()
			end)
			rPick3 = Interfacer.Computed(function()
				runs.pick3 += 1
				return pick3()
			end)
			rPick2 = Interfacer.Computed(function()
				runs.pick2 += 1
				return pick2()
			end)
			rFb = Interfacer.Computed(function()
				runs.fb += 1
				return fb()
			end)
		end)
		sert(rPick3:Get() == "A" and runs.pick3 == 1, "pick starts at A")
		sert(rPick2:Get() == "A" and runs.pick2 == 1, "pick (omitFalse) starts at A")
		sert(rFb:Get() == "A" and runs.fb == 1, "fallback starts at A")

		return {
			State = state,
			Scope = scope,
			condSig = condSig,
			trueSig = trueSig,
			falseSig = falseSig,
			valSig = valSig,
			defSig = defSig,
			rPick3 = rPick3,
			rPick2 = rPick2,
			rFb = rFb,
			evals = evals,
			runs = runs,
		}
	end,
	teardown = function(sut)
		sut.Scope:Destroy()
		Interfacer.Flush()
	end,
	commands = {
		setCond = {
			weight = 3,
			gen = genPickValue,
			run = function(sut, value)
				sut.condSig:Set(value)
				sut.rPick3:Get()
				sut.rPick2:Get()
			end,
			next = function(state, value)
				state.cond = value
				const next3 = if state.cond then state.whenTrue else state.whenFalse
				const next2 = if state.cond then state.whenTrue else nil
				if next3 ~= state.expectedPick3 then
					state.expectedRuns.pick3 += 1
					state.expectedPick3 = next3
				end
				if next2 ~= state.expectedPick2 then
					state.expectedRuns.pick2 += 1
					state.expectedPick2 = next2
				end
			end,
		},
		setTrue = {
			weight = 3,
			gen = genPickValue,
			run = function(sut, value)
				const state = sut.State
				const beforeEvals = sut.evals.trueBranch
				sut.trueSig:Set(value)
				sut.rPick3:Get()
				sut.rPick2:Get()
				if not state.cond and sut.evals.trueBranch ~= beforeEvals then
					state.unusedEvaluated = true
				end
			end,
			next = function(state, value)
				state.whenTrue = value
				const next3 = if state.cond then state.whenTrue else state.whenFalse
				const next2 = if state.cond then state.whenTrue else nil
				if next3 ~= state.expectedPick3 then
					state.expectedRuns.pick3 += 1
					state.expectedPick3 = next3
				end
				if next2 ~= state.expectedPick2 then
					state.expectedRuns.pick2 += 1
					state.expectedPick2 = next2
				end
			end,
		},
		setFalse = {
			weight = 3,
			gen = genPickValue,
			run = function(sut, value)
				const state = sut.State
				const beforeEvals = sut.evals.falseBranch
				sut.falseSig:Set(value)
				sut.rPick3:Get()
				sut.rPick2:Get()
				if state.cond and sut.evals.falseBranch ~= beforeEvals then
					state.unusedEvaluated = true
				end
			end,
			next = function(state, value)
				state.whenFalse = value
				const next3 = if state.cond then state.whenTrue else state.whenFalse
				if next3 ~= state.expectedPick3 then
					state.expectedRuns.pick3 += 1
					state.expectedPick3 = next3
				end
			end,
		},
		setVal = {
			weight = 3,
			gen = genPickValue,
			run = function(sut, value)
				sut.valSig:Set(value)
				sut.rFb:Get()
			end,
			next = function(state, value)
				state.Val = value
				const nextFb = if state.Val == nil then state.def else state.Val
				if nextFb ~= state.expectedFb then
					state.expectedRuns.fb += 1
					state.expectedFb = nextFb
				end
			end,
		},
		setDefault = {
			weight = 3,
			gen = genPickValue,
			run = function(sut, value)
				const state = sut.State
				const beforeEvals = sut.evals.defBranch
				sut.defSig:Set(value)
				sut.rFb:Get()
				if state.Val ~= nil and sut.evals.defBranch ~= beforeEvals then
					state.unusedEvaluated = true
				end
			end,
			next = function(state, value)
				state.def = value
				const nextFb = if state.Val == nil then state.def else state.Val
				if nextFb ~= state.expectedFb then
					state.expectedRuns.fb += 1
					state.expectedFb = nextFb
				end
			end,
		},
	},
	invariants = {
		unusedBranchNeverEvaluated = function(state)
			sert(not state.unusedEvaluated, "unused branch is never evaluated")
		end,
		pickMatchesReference = function(state, sut)
			sert.eq(sut.rPick3:Get(), state.expectedPick3, "pick matches reference")
			sert.eq(sut.runs.pick3, state.expectedRuns.pick3, "pick reader re-runs only when value changes")
		end,
		pickOmitFalseMatchesReference = function(state, sut)
			sert.eq(sut.rPick2:Get(), state.expectedPick2, "pick (omitFalse) matches reference")
			sert.eq(sut.runs.pick2, state.expectedRuns.pick2, "pick (omitFalse) reader re-runs only when value changes")
		end,
		fallbackMatchesReference = function(state, sut)
			sert.eq(sut.rFb:Get(), state.expectedFb, "fallback matches reference")
			sert.eq(sut.runs.fb, state.expectedRuns.fb, "fallback reader re-runs only when value changes")
		end,
	},
}, {
	runs = 150,
	length = 16,
	exhaustive = { size = 1 },
})

-- For -----------------------------------------------------------------------------------------------------------------

const For = { Value = Interfacer.ForValue, Index = Interfacer.ForIndex }

test("forValue · duplicates share one mapped instance, with a warning", function()
	const list = new({ "x", "x", "y" })
	local mapRuns = 0
	const mapped = For.Value(list, function(indexNode, value)
		mapRuns += 1
		return { Value = value }
	end)
	local out
	const warnings = env.warnings(function()
		out = mapped:Get()
	end)
	expect(#warnings == 1 and string.find(warnings[1], "duplicate values", 1, true) ~= nil, "warned once")
	expect(out[1] == out[2] and out[1] ~= out[3], "shared mapped instance")
	expect(mapRuns == 2, "mapper runs once per unique value")
	mapped:Destroy()
end)

test("forIndex · node and function elements stay opaque", function()
	const userNode = new(5)
	const items = {}
	const list = new({ userNode })
	const mapped = For.Index(list, function(index, item)
		table.insert(items, item)
		return item
	end)
	mapped:Get()
	expect(items[1] ~= userNode and items[1]:Get() == userNode, "item node boxes the user node")
	list:Set({ 42 })
	mapped:Get()
	expect(userNode:Get() == 5, "reassignment leaves the user node intact")
	list:Set({})
	mapped:Get()
	expect(getmetatable(userNode) ~= nil, "eviction doesn't destroy the user node")
	mapped:Destroy()
	expect(getmetatable(userNode) ~= nil, "mapper destroy doesn't destroy the user node")

	local fnCalls = 0
	const fnEl = function()
		fnCalls += 1
	end
	const list2 = new({ fnEl })
	const mapped2 = For.Index(list2, function(index, item)
		return item:Get()
	end)
	expect(mapped2:Get()[1] == fnEl and fnCalls == 0, "fn element returned raw, never executed")
end)

test("for · non-table source returns empty array and recovers cleanly after mapFn throws", function()
	const src = new(nil :: any)
	local cleaned = 0
	local nodeDestroyed = 0
	const mapped = For.Value(src, function(indexNode, _value)
		indexNode:OnDestroy(function()
			nodeDestroyed += 1
		end)
		Interfacer.Cleanup(function()
			cleaned += 1
		end)
		return function()
			cleaned += 100
		end
	end)
	expect(#mapped:Get() == 0, "non-table source maps to empty table")
	src:Set({ "row1", "row2" })
	expect(#mapped:Get() == 2, "populates once source becomes a table")
	mapped:Destroy()
	expect(
		nodeDestroyed == 2 and cleaned == 2,
		"mapper Destroy tears down all row nodes and cleanups without invoking returned functions"
	)

	local shouldThrow = true
	const src2 = new({ "ok", "bad" })
	const mapped2 = For.Value(src2, function(_index, val)
		if shouldThrow and val == "bad" then
			error("row boom")
		end
		return string.upper(val)
	end)
	sert.throws(function()
		mapped2:Get()
	end, "row boom")

	shouldThrow = false
	src2:Set({ "ok", "fixed" })
	const res = mapped2:Get()
	expect(#res == 2 and res[1] == "OK" and res[2] == "FIXED", "subsequent evaluation succeeds cleanly")
	mapped2:Destroy()
end)

const function counters(): { maps: number, disposed: number, nodeDestroyed: number, cleaned: number }
	return { maps = 0, disposed = 0, nodeDestroyed = 0, cleaned = 0 }
end

const function makeMapperSpec(
	map: any,
	genList: (state: any, g: any) -> { any },
	keyOf: (list: { any }, i: number) -> any,
	check
)
	const function row(rows: { [any]: any }, key: any)
		local counts = rows[key]
		if counts == nil then
			counts = counters()
			rows[key] = counts
		end
		return counts
	end

	const function readAndCheck(state: any, sut: any)
		const result = sut.mapper:Get()
		if not state.Changed then
			sert(result == sut.lastResult, "no list change, no rebuild (mapper and teardown reads untracked)")
		end
		sert.eq(#result, #state.Current, "one result per element")
		const nextLive = {}
		for i = 1, #state.Current do
			const key = keyOf(state.Current, i)
			const counts = row(state.Rows, key)
			const before = state.Live[key]
			if before ~= nil then
				sert(result[i] == before, `the row for {key} keeps its result`)
				sert.eq(counts.maps, counts.cleaned + 1, `a surviving row ({key}) is not re-mapped`)
			else
				sert.eq(counts.maps, counts.cleaned + 1, `a new row ({key}) is mapped once`)
			end
			nextLive[key] = result[i]
		end
		check(result, state.Current)
		state.Live = nextLive
		state.Changed = false
		sut.lastResult = result
	end

	local pendingState: any = nil
	return {
		init = function()
			const state = {
				Current = {},
				Live = {} :: { [any]: any },
				Rows = {} :: { [any]: any },
				Changed = true,
			}
			pendingState = state
			return state
		end,
		setup = function()
			const state = pendingState
			pendingState = nil
			const rows = state.Rows
			const list = Interfacer.Signal({})
			const noise = Interfacer.Signal(0)
			local mapper
			const owner = Interfacer.Scope(function()
				mapper = map(list, function(a, b, key)
					const counts = row(rows, key)
					counts.maps += 1
					noise:Get()
					Interfacer.Cleanup(function()
						counts.cleaned += 1
						noise:Get()
					end)
					const node = if Interfacer.IsNode(a) then a else b
					node:OnDestroy(function()
						counts.nodeDestroyed += 1
					end)
					return {
						a = a,
						b = b,
						Destroy = function()
							counts.disposed += 1
							noise:Get()
						end,
					}
				end)
			end)
			const sut = {
				State = state,
				List = list,
				noise = noise,
				mapper = mapper,
				Owner = owner,
				lastResult = nil :: any,
			}
			readAndCheck(state, sut)
			return sut
		end,
		teardown = function(sut)
			const state = sut.State
			readAndCheck(state, sut)
			sut.mapper:Destroy()
			sut.Owner:Destroy()
			Interfacer.Flush()
			for key, counts in state.Rows do
				sert.eq(counts.disposed, 0, `{key}: plain returned tables are not auto-disposed by mapper`)
				sert.eq(counts.nodeDestroyed, counts.maps, `{key}: and destroys every node once`)
				sert.eq(counts.cleaned, counts.maps, `{key}: and runs every cleanup once`)
			end
		end,
		commands = {
			Set = {
				weight = 3,
				gen = genList,
				run = function(sut, nextList)
					sut.List:Set(table.clone(nextList))
				end,
				next = function(state, nextList)
					state.Current = table.clone(nextList)
					state.Changed = true
				end,
			},
			noise = {
				weight = 1,
				run = function(sut)
					sut.noise:Set(sut.noise:Peek() + 1)
				end,
			},
			Read = {
				weight = 2,
				run = function(sut)
					readAndCheck(sut.State, sut)
				end,
			},
		},
		invariants = {
			teardownCountNeverExceedsMaps = function(state)
				for _, counts in state.Rows do
					expect(
						counts.disposed <= counts.maps
							and counts.nodeDestroyed <= counts.maps
							and counts.cleaned <= counts.maps,
						"teardown counts never exceed map count"
					)
				end
			end,
			rowLifecyclesBalanced = function(state, sut)
				if state.Changed then
					return
				end
				sert.eq(#sut.lastResult, #state.Current, "one result per element")
				check(sut.lastResult, state.Current)
				for key, counts in state.Rows do
					const alive = if state.Live[key] ~= nil then 1 else 0
					sert.eq(counts.disposed, 0, `{key}: plain returned tables are not auto-disposed on removal`)
					sert.eq(counts.nodeDestroyed, counts.maps - alive, `{key}: and its node destroyed once`)
					sert.eq(counts.cleaned, counts.maps - alive, `{key}: and its cleanup run once`)
				end
			end,
		},
	}
end

const FOR_VALUE_POOL = { "a", "b", "c", "d" }
sert.model(
	"forValue · rows follow unique values: mapped once per new value, torn down once",
	makeMapperSpec(function(source, mapFn)
		return Interfacer.ForValue(source, function(indexNode, value)
			return mapFn(indexNode, value, value)
		end)
	end, function(_state, g)
		const pool, out = table.clone(FOR_VALUE_POOL), {}
		for _ = 1, g:int(0, math.min(#FOR_VALUE_POOL, g.size + 1)) do
			table.insert(out, table.remove(pool, g:int(1, #pool)))
		end
		return out
	end, function(list, i)
		return list[i]
	end, function(result, list)
		for i, value in list do
			sert(result[i].b == value and result[i].a:Peek() == i, `row {i} holds {value} with index {i}`)
		end
	end),
	{
		runs = 150,
		length = 12,
		exhaustive = { size = 2 },
	}
)

sert.model(
	"forIndex · rows follow positions: mapped once per new slot, torn down once",
	makeMapperSpec(function(source, mapFn)
		return Interfacer.ForIndex(source, function(index, itemNode)
			return mapFn(index, itemNode, index)
		end)
	end, function(_state, g)
		return g:list(function(g)
			return g:int(1, 3)
		end, 0, math.min(4, g.size + 1))
	end, function(_, i)
		return i
	end, function(result, list)
		for i, value in list do
			sert(result[i].a == i and result[i].b:Peek() == value, `slot {i} holds {value}`)
		end
	end),
	{
		runs = 150,
		length = 12,
		exhaustive = { size = 2 },
	}
)

-- Selector ------------------------------------------------------------------------------------------------------------

test("selector · a custom equals re-tests every key after an in-place update", function()
	const row = { Id = 1 }
	const source = new(row)
	const sel = Interfacer.Selector(source, function(value, key)
		return value.Id == key
	end)
	const reads, seen = {}, {}
	for k = 1, 2 do
		reads[k] = Interfacer.Effect(function()
			seen[k] = sel(k)
		end)
	end
	flush()
	expect(seen[1] == true and seen[2] == false, "seeded by the comparator")
	row.Id = 2
	source:Update()
	flush()
	expect(seen[1] == false and seen[2] == true, "the same value, mutated, is re-tested")
	for k = 1, 2 do
		reads[k]:Destroy()
	end
	sel:Destroy()
end)

const function selectorRef(custom: boolean, value: number?, key: number): boolean
	if custom then
		return value ~= nil and value % 3 == key % 3
	end
	return value == key
end

const function genSelectorValue(_state, g): number?
	const n = g:int(0, 5)
	return if n == 0 then nil else n
end

const function checkSelectorFlush(state: any, sut: any, where: string)
	Interfacer.Flush()
	const value = sut.source:Peek()
	for _, reader in sut.readers do
		const expected = selectorRef(reader.Custom, value, reader.Key)
		sert.eq(reader.Value, expected, `{where}: reader of key {reader.Key} (custom: {reader.Custom})`)
		if reader.checked ~= nil then
			const flipped = expected ~= reader.checked
			const reran = reader.runs - reader.checkedRuns
			if reran > state.maxReran then
				state.maxReran = reran
			end
			sert(reran <= 1, `{where}: key {reader.Key} re-ran at most once`)
			if not flipped and not state.earlyRun then
				if reran ~= 0 then
					state.spuriousRun = true
				end
				sert(reran == 0, `{where}: key {reader.Key} did not flip, so did not re-run`)
			end
		end
		reader.checked, reader.checkedRuns = expected, reader.runs
	end
	state.earlyRun = false
	state.Dirty = false
end

local pendingSelectorState: any = nil
sert.model("selector · per-key readers match the reference and only flipped keys re-run", {
	init = function()
		const state = {
			Value = 1 :: number?,
			Dirty = false,
			earlyRun = false,
			maxReran = 0,
			spuriousRun = false,
		}
		pendingSelectorState = state
		return state
	end,
	setup = function()
		const state = pendingSelectorState
		pendingSelectorState = nil
		const source = Interfacer.Signal(1 :: number?)
		const noise = Interfacer.Signal(0)
		const sut: any = {
			State = state,
			source = source,
			noise = noise,
			getterRuns = 0,
			selStd = nil,
			selCustom = nil,
			selScope = nil,
			readerScope = nil,
			readers = {},
		}
		sut.selScope = Interfacer.Scope(function()
			sut.selStd = Interfacer.Selector(source)
			sut.selCustom = Interfacer.Selector(function()
				sut.getterRuns += 1
				return source:Get()
			end, function(v, k)
				return selectorRef(true, v, k)
			end)
		end)
		Interfacer.Flush()
		sut.readerScope = Interfacer.Scope(function() end)
		return sut
	end,
	teardown = function(sut)
		const state = sut.State
		checkSelectorFlush(state, sut, "end")
		sut.selStd:Destroy()
		sut.selScope:Destroy()
		sut.source:Set((sut.source:Peek() or 0) + 1)
		Interfacer.Flush()
		for _, reader in sut.readers do
			sert.eq(reader.runs, reader.checkedRuns, `key {reader.Key}: a destroyed selector re-runs no reader`)
		end
		sert(not pcall(sut.selStd, 1), "a read after Destroy errors (std)")
		sert(not pcall(sut.selCustom, 1), "a read after Destroy errors (custom)")
		sut.readerScope:Destroy()
		sut.selCustom:Destroy()
		Interfacer.Flush()
	end,
	commands = {
		Set = {
			weight = 4,
			gen = genSelectorValue,
			run = function(sut, value)
				sut.source:Set(value)
			end,
			next = function(state, value)
				state.Value = value
				state.Dirty = true
			end,
		},
		noise = {
			weight = 1,
			run = function(sut)
				const state = sut.State
				checkSelectorFlush(state, sut, "before noise")
				sut.noise:Set(sut.noise:Peek() + 1)
				const before = sut.getterRuns
				checkSelectorFlush(state, sut, "noise")
				sert.eq(sut.getterRuns, before, "an unrelated write does not re-run the source getter")
			end,
		},
		Peek = {
			weight = 2,
			gen = function(_state, g)
				return { Key = g:int(1, 5), Tracked = g:bool(), Custom = g:bool() }
			end,
			run = function(sut, arg)
				const sel = if arg.Custom then sut.selCustom else sut.selStd
				const expected = selectorRef(arg.Custom, sut.source:Peek(), arg.Key)
				if arg.Tracked then
					const probe = Interfacer.Computed(function()
						return sel(arg.Key)
					end)
					sert.eq(probe:Get(), expected, `a fresh tracked read of key {arg.Key} is current before the flush`)
					probe:Destroy()
				else
					sert.eq(
						sel:Get(arg.Key),
						expected,
						`an untracked read of key {arg.Key} is current before the flush`
					)
				end
				sut.State.earlyRun = true
			end,
		},
		reader = {
			weight = 3,
			gen = function(_state, g)
				return { Key = g:int(1, 5), Custom = g:bool() }
			end,
			run = function(sut, arg)
				const sel = if arg.Custom then sut.selCustom else sut.selStd
				const reader = Model.reader(sut.readerScope, true, function()
					return sel(arg.Key)
				end)
				reader.Key = arg.Key
				reader.Custom = arg.Custom
				table.insert(sut.readers, reader)
			end,
			next = function(state)
				state.Dirty = true
			end,
		},
		drop = {
			weight = 1,
			gen = function(_state, g)
				return g:int(1, 8)
			end,
			run = function(sut, index)
				if #sut.readers > 0 then
					const i = math.clamp(index, 1, #sut.readers)
					table.remove(sut.readers, i).Node:Destroy()
				end
			end,
		},
		flush = {
			weight = 3,
			run = function(sut)
				checkSelectorFlush(sut.State, sut, "flush")
			end,
		},
	},
	invariants = {
		noOverrunOrSpuriousRun = function(state)
			expect(state.maxReran <= 1, "key reader re-ran at most once")
			expect(not state.spuriousRun, "unflipped key reader never re-ran")
		end,
		readersMatchReferenceWhenFlushed = function(state, sut)
			if state.Dirty then
				return
			end
			for _, reader in sut.readers do
				if reader.checked ~= nil then
					const expected = selectorRef(reader.Custom, state.Value, reader.Key)
					sert.eq(reader.Value, expected, `reader of key {reader.Key} matches reference`)
				end
			end
		end,
	},
}, {
	runs = 150,
	length = 16,
	exhaustive = { size = 2 },
})

const flickerTest = if env.IS_ROBLOX and game:GetService("Players").LocalPlayer == nil then sert.test.skip else test
flickerTest("conditional & list layout · transitions settle cleanly without visibility or rect flicker", function()
	const Layout = sert.roblox.Layout
	const Flicker = sert.roblox.Flicker
	const UDim2 = env.UDim2
	const rs = if env.IS_ROBLOX then game:GetService("RunService") else nil

	const showBanner = Interfacer.Signal(true)
	const items = Interfacer.Signal({ "Alpha", "Beta" })
	const idxItems = Interfacer.Signal({ 10, 20 })
	local bannerFrame: Frame? = nil
	const rowFrames: { [string]: Frame } = {}
	const slotFrames: { [number]: Frame } = {}
	local columnFrame: Frame

	const screenParent = if env.IS_ROBLOX
		then (if game:GetService("Players").LocalPlayer
			then game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")
			else env.workspace)
		else env.engine.LocalPlayer.PlayerGui
	local screen
	const scope = Interfacer.Scope(function()
		columnFrame = Interfacer.New("Frame")({
			Name = "Column",
			Position = UDim2.fromOffset(16, 16),
			Size = UDim2.fromOffset(240, 260),
			Interfacer.List({ Gap = 6 }),
			Interfacer.Show(showBanner, function()
				const f = Interfacer.New("Frame")({
					Name = "Banner",
					LayoutOrder = 0,
					Size = UDim2.fromOffset(240, 28),
				})
				bannerFrame = f
				return f
			end),
			Interfacer.ForValue(items, function(indexNode, label)
				const row = Interfacer.New("Frame")({
					Name = `Row_{label}`,
					LayoutOrder = indexNode,
					Size = UDim2.fromOffset(240, 24),
				})
				rowFrames[label] = row
				return row
			end),
			Interfacer.ForIndex(idxItems, function(idx, _valNode)
				const slot = Interfacer.New("Frame")({
					Name = `Slot_{idx}`,
					LayoutOrder = 10 + idx,
					Size = UDim2.fromOffset(240, 24),
				})
				slotFrames[idx] = slot
				return slot
			end),
		})
		screen = Interfacer.New("ScreenGui")({
			Parent = screenParent,
			Enabled = true,
			columnFrame,
		})
	end)
	sert.defer(function()
		scope:Destroy()
		screen:Destroy()
		Interfacer.Flush()
	end)

	env.Frame()
	const settleOpts = { stableFrames = 2, runService = rs }
	expect(Layout.settle(screen, settleOpts) <= 30, "initial conditional/list layout settled")
	expect(bannerFrame ~= nil and Layout.geometry.visible(bannerFrame :: any), "banner is visible")
	expect(rowFrames.Alpha ~= nil and Layout.geometry.visible(rowFrames.Alpha), "Row_Alpha is visible")
	Layout.fitsParent(columnFrame)

	-- Insertion across forValue and forIndex
	items:Set({ "Alpha", "Beta", "Gamma" })
	idxItems:Set({ 10, 20, 30 })
	flush()
	Flicker.steady(rowFrames.Gamma, { Step = env.Frame, stableFrames = 2, Label = "Row_Gamma enter" })
	Layout.fitsParent(columnFrame)

	-- Permutation across forValue and forIndex
	items:Set({ "Gamma", "Alpha", "Beta" })
	idxItems:Set({ 30, 10, 20 })
	flush()
	Flicker.steady(rowFrames.Gamma, { Step = env.Frame, stableFrames = 2, Label = "Row_Gamma permutation" })
	Layout.fitsParent(columnFrame)

	-- Removal across forValue, forIndex, and conditional banner hide
	showBanner:Set(false)
	items:Set({ "Gamma", "Beta" })
	idxItems:Set({ 30, 20 })
	flush()
	Flicker.steady(rowFrames.Beta, {
		Step = env.Frame,
		stableFrames = 2,
		Label = "Row_Beta shift on removal and banner hide",
	})
	Layout.fitsParent(columnFrame)

	expect(Layout.settle(screen, settleOpts) <= 30, "post-transition layout settled")
end)

local pendingSweepState: any = nil
sert.model("selector · subscription lifecycle and cache sweeping evicts unobserved keys and preserves active keys", {
	init = function()
		const state = {
			Active = "k1",
			subscribed = { k1 = false, k2 = false, k3 = false, k4 = false } :: { [string]: boolean },
			sweptSinceUnsub = false,
		}
		pendingSweepState = state
		return state
	end,
	setup = function()
		const state = pendingSweepState
		pendingSweepState = nil
		const active = Interfacer.Signal("k1")
		const sel = Interfacer.Selector(active)
		const lazyComputeds: { [string]: any } = {}
		const subs: { [string]: any } = {}
		const seen: { [string]: boolean } = {}
		const scope = Interfacer.Scope(function()
			for i = 1, 4 do
				const k = `k{i}`
				lazyComputeds[k] = Interfacer.Computed(function()
					return sel(k)
				end)
			end
		end)
		return {
			State = state,
			Scope = scope,
			Active = active,
			sel = sel,
			lazyComputeds = lazyComputeds,
			subs = subs,
			seen = seen,
			probeCounter = 0,
		}
	end,
	teardown = function(sut)
		for _, eff in sut.subs do
			eff:Destroy()
		end
		sut.Scope:Destroy()
		sut.sel:Destroy()
		flush()
	end,
	commands = {
		SelectKey = {
			weight = 3,
			gen = function(_state, g)
				return `k{g:int(1, 4)}`
			end,
			run = function(sut, key)
				sut.Active:Set(key)
				flush()
			end,
			next = function(state, key)
				state.Active = key
			end,
		},
		SubscribeKey = {
			weight = 3,
			gen = function(_state, g)
				return `k{g:int(1, 4)}`
			end,
			run = function(sut, key)
				if sut.subs[key] ~= nil then
					return
				end
				sut.subs[key] = Interfacer.Effect(function()
					sut.seen[key] = sut.sel(key)
				end)
				flush()
			end,
			next = function(state, key)
				state.subscribed[key] = true
			end,
		},
		UnsubscribeKey = {
			weight = 2,
			gen = function(_state, g)
				return `k{g:int(1, 4)}`
			end,
			run = function(sut, key)
				const eff = sut.subs[key]
				if eff ~= nil then
					sut.subs[key] = nil
					sut.seen[key] = nil
					eff:Destroy()
				end
			end,
			next = function(state, key)
				state.subscribed[key] = false
				state.sweptSinceUnsub = false
			end,
		},
		ReadLazyComputed = {
			weight = 2,
			gen = function(_state, g)
				return `k{g:int(1, 4)}`
			end,
			run = function(sut, key)
				sert.eq(sut.lazyComputeds[key](), sut.State.Active == key, `lazy computed for {key}`)
			end,
			next = function(state)
				state.sweptSinceUnsub = false
			end,
		},
		TriggerSweep = {
			weight = 2,
			run = function(sut)
				sut.probeCounter += 1
				const probeKey = `probe_{sut.probeCounter}`
				(sut.sel :: any)._sweepAt = 0
				const c = Interfacer.Computed(function()
					return sut.sel(probeKey)
				end)
				c()
				c:Destroy()
				flush()
			end,
			next = function(state)
				state.sweptSinceUnsub = true
			end,
		},
	},
	invariants = {
		unobservedKeysEvictedAfterSweep = function(state, sut)
			if not state.sweptSinceUnsub then
				return
			end
			for k, isSub in state.subscribed do
				expect(isSub or (sut.sel :: any)._nodes[k] == nil, `unobserved key {k} evicted after sweep`)
			end
		end,
		activeSubscribersAndLazyComputedsMatchSelection = function(state, sut)
			local activeCount = 0
			for k, isSub in state.subscribed do
				const want = state.Active == k
				if isSub then
					activeCount += 1
					sert.eq(sut.seen[k], want, `subscribed effect for {k}`)
					expect((sut.sel :: any)._nodes[k] ~= nil, `subscribed key {k} retained in _nodes`)
				end
				sert.eq(sut.sel:Get(k), want, `untracked sel:get({k})`)
			end
			if state.sweptSinceUnsub then
				sert.eq((sut.sel :: any)._count, activeCount, "swept _count matches active subscriber count")
			end
		end,
	},
}, {
	runs = 120,
	length = 16,
	exhaustive = { size = 2 },
})

local lastDynamicControls: {
	showAlert: any,
	tab: any,
	valueItems: any,
	indexItems: any,
} = nil :: any

sert.roblox.Layout.matrix(
	"conditional · dynamic forValue, forIndex, show, and switch UI reconciliation",
	function(parent, preset)
		const viewport = preset.size
		const UDim2 = env.UDim2
		const hostParent, cleanHost = env.mountUi(parent, viewport)
		const showAlert = Interfacer.Signal(true)
		const tab = Interfacer.Signal("value")
		const valueItems = Interfacer.Signal({ "Sword", "Shield", "Potion" })
		const indexItems = Interfacer.Signal({ 10, 20, 30 })

		local root: Frame
		const scope = Interfacer.Scope(function()
			const w = math.min(viewport.X - 24, 420)
			const h = math.min(viewport.Y - 24, 360)
			root = Interfacer.New("Frame")({
				Name = "DynamicPanel",
				Parent = hostParent,
				Position = UDim2.fromOffset(12, 12),
				Size = UDim2.fromOffset(w, h),
				Interfacer.Padding(10),
				Interfacer.List({ Direction = "y", Gap = 6 }),
				Interfacer.Show(showAlert, function()
					return Interfacer.New("Frame")({
						Name = "AlertBanner",
						LayoutOrder = 1,
						Size = UDim2.new(1, 0, 0, 28),
						Interfacer.New("TextLabel")({
							Name = "AlertText",
							Size = UDim2.fromScale(1, 1),
							Text = "System Online",
							TextSize = 12,
							TextScaled = true,
						}),
					})
				end),
				Interfacer.Switch(tab)({
					value = function()
						return Interfacer.New("Frame")({
							Name = "ValueList",
							LayoutOrder = 2,
							Size = UDim2.new(1, 0, 0, 140),
							Interfacer.List({ Direction = "y", Gap = 4 }),
							Interfacer.ForValue(valueItems, function(idx, item)
								return Interfacer.New("Frame")({
									Name = `Val_{item}`,
									LayoutOrder = idx,
									Size = UDim2.new(1, 0, 0, 24),
									Interfacer.New("TextLabel")({
										Size = UDim2.fromScale(1, 1),
										Text = function()
											return `#{idx()} {item}`
										end,
										TextSize = 12,
										TextScaled = true,
									}),
								})
							end),
						})
					end,
					index = function()
						return Interfacer.New("Frame")({
							Name = "IndexList",
							LayoutOrder = 2,
							Size = UDim2.new(1, 0, 0, 140),
							Interfacer.List({ Direction = "y", Gap = 4 }),
							Interfacer.ForIndex(indexItems, function(idx, valNode)
								return Interfacer.New("Frame")({
									Name = `Idx_{idx}`,
									LayoutOrder = idx,
									Size = UDim2.new(1, 0, 0, 24),
									Interfacer.New("TextLabel")({
										Size = UDim2.fromScale(1, 1),
										Text = function()
											return `Slot {idx}: {valNode()}`
										end,
										TextSize = 12,
										TextScaled = true,
									}),
								})
							end),
						})
					end,
				}),
			})
		end)
		flush()
		lastDynamicControls = {
			showAlert = showAlert,
			tab = tab,
			valueItems = valueItems,
			indexItems = indexItems,
		}
		return {
			root = root,
			cleanup = function()
				scope:Destroy()
				root:Destroy()
				cleanHost()
				flush()
			end,
		}
	end,
	{
		audit = { textOverflow = not env.IS_ROBLOX },
		check = function(root, vp)
			const RobloxLayout = sert.roblox.Layout
			const controls = lastDynamicControls
			const checkText = not env.IS_ROBLOX
			RobloxLayout.fitsParent(root :: GuiObject)
			RobloxLayout.audit(root, { viewport = vp.size, textOverflow = checkText })

			const valList = root:FindFirstChild("ValueList") :: Frame
			expect(valList ~= nil, "ValueList initially mounted")
			const sword = valList:FindFirstChild("Val_Sword") :: Frame
			const shield = valList:FindFirstChild("Val_Shield") :: Frame
			const potion = valList:FindFirstChild("Val_Potion") :: Frame
			env.expectSpacing({ sword, shield, potion }, "Y", 4)
			RobloxLayout.aligned({ sword, shield, potion }, "left")

			-- Reorder + insert + hide banner
			controls.showAlert:Set(false)
			controls.valueItems:Set({ "Potion", "Bow", "Sword" })
			flush()
			RobloxLayout.fitsParent(root :: GuiObject)
			RobloxLayout.audit(root, { viewport = vp.size, textOverflow = checkText })
			expect(root:FindFirstChild("AlertBanner") == nil, "AlertBanner unmounted when showAlert is false")
			const bow = valList:FindFirstChild("Val_Bow") :: Frame
			expect(valList:FindFirstChild("Val_Shield") == nil, "Val_Shield unmounted")
			env.expectSpacing({ potion, bow, sword }, "Y", 4)

			-- Switch to forIndex tab and mutate
			controls.tab:Set("index")
			controls.indexItems:Set({ 100, 200, 300, 400 })
			flush()
			RobloxLayout.fitsParent(root :: GuiObject)
			RobloxLayout.audit(root, { viewport = vp.size, textOverflow = checkText })
			const idxList = root:FindFirstChild("IndexList") :: Frame
			expect(idxList ~= nil, "IndexList mounted on switch")
			const i1 = idxList:FindFirstChild("Idx_1") :: Frame
			const i2 = idxList:FindFirstChild("Idx_2") :: Frame
			const i3 = idxList:FindFirstChild("Idx_3") :: Frame
			const i4 = idxList:FindFirstChild("Idx_4") :: Frame
			env.expectSpacing({ i1, i2, i3, i4 }, "Y", 4)
			RobloxLayout.aligned({ i1, i2, i3, i4 }, "left")
		end,
	}
)

sert.laws.differential("conditional · forValue and forIndex reconciliation matches functional oracle", {
	gen = sert.gen.list(sert.gen.list(sert.gen.pick({ "A", "B", "C", "D", "E", "F" }), 0, 5), 1, 8),
	oracle = function(steps: { { string } })
		const final = steps[#steps]
		const byVal: { string } = {}
		const seen: { [string]: boolean } = {}
		local rank = 0
		for _, item in final do
			if not seen[item] then
				seen[item] = true
				rank += 1
				table.insert(byVal, `{rank}:{item}`)
			end
		end
		const byIdx: { string } = {}
		for i, item in final do
			table.insert(byIdx, `{i}={item}`)
		end
		return `{table.concat(byVal, ",")}|{table.concat(byIdx, ",")}`
	end,
	sut = function(steps: { { string } })
		const valSig = Interfacer.Signal({} :: { string })
		const idxSig = Interfacer.Signal({} :: { string })
		local valContainer: Frame
		local idxContainer: Frame
		const scope = Interfacer.Scope(function()
			valContainer = Interfacer.New("Frame")({
				Interfacer.ForValue(valSig, function(idxNode, val)
					return Interfacer.New("TextLabel")({
						Name = val,
						LayoutOrder = idxNode,
						Text = function()
							return `{idxNode()}:{val}`
						end,
					})
				end),
			})
			idxContainer = Interfacer.New("Frame")({
				Interfacer.ForIndex(idxSig, function(idx, valNode)
					return Interfacer.New("TextLabel")({
						Name = `Slot_{idx}`,
						LayoutOrder = idx,
						Text = function()
							return `{idx}={valNode()}`
						end,
					})
				end),
			})
		end)
		for _, step in steps do
			const uniq: { string } = {}
			const seen: { [string]: boolean } = {}
			for _, v in step do
				if not seen[v] then
					seen[v] = true
					table.insert(uniq, v)
				end
			end
			valSig:Set(uniq)
			idxSig:Set(step)
			flush()
		end
		const valChildren = valContainer:GetChildren()
		table.sort(valChildren, function(a: any, b: any)
			return a.LayoutOrder < b.LayoutOrder
		end)
		const gotVal: { string } = {}
		for _, c in valChildren do
			table.insert(gotVal, (c :: TextLabel).Text)
		end

		const idxChildren = idxContainer:GetChildren()
		table.sort(idxChildren, function(a: any, b: any)
			return a.LayoutOrder < b.LayoutOrder
		end)
		const gotIdx: { string } = {}
		for _, c in idxChildren do
			table.insert(gotIdx, (c :: TextLabel).Text)
		end

		scope:Destroy()
		valContainer:Destroy()
		idxContainer:Destroy()
		flush()
		return `{table.concat(gotVal, ",")}|{table.concat(gotIdx, ",")}`
	end,
}, { runs = 60 })

test(
	"forKey · maps by key once per item, keeps untouched rows asleep, warns on duplicate keys, and cleans up scopes",
	function()
		type Entry = { Id: string?, Label: string }
		const rowA: Entry = { Id = "a", Label = "Alpha" }
		const rowB: Entry = { Id = "b", Label = "Beta" }
		const list = Interfacer.Signal({ rowA, rowB })
		local builds = 0
		local keyCalls = 0
		const evalsByKey: { [string]: number } = { a = 0, b = 0 }
		local unmounted = 0

		const scope, mapped = Interfacer.Scope(function()
			return Interfacer.ForKey(list, function(entry: Entry)
				keyCalls += 1
				return entry.Id
			end, function(index, item)
				builds += 1
				Interfacer.Cleanup(function()
					unmounted += 1
				end)
				const labelComp = Interfacer.Computed(function()
					const cur = item()
					if cur.Id then
						evalsByKey[cur.Id] = (evalsByKey[cur.Id] or 0) + 1
					end
					return cur.Label
				end)
				return Interfacer.Computed(function()
					return `{index()}:{labelComp()}`
				end)
			end)
		end)

		flush()
		expect(mapped()[1]() == "1:Alpha" and mapped()[2]() == "2:Beta", "initial mapped rows")
		expect(builds == 2, "two unique keys built initially")
		expect(keyCalls == 2, "keyOf called exactly once per item on initial pass")
		expect(evalsByKey.a == 1 and evalsByKey.b == 1, "each row evaluated once")

		-- Update only rowB (keeping rowA identical reference) -> rowA's item signal stays asleep!
		keyCalls = 0
		const uniqueWarnings = env.warnings(function()
			list:Set({ rowA, { Id = "b", Label = "Beta2" } })
			expect(mapped()[1]() == "1:Alpha" and mapped()[2]() == "2:Beta2", "updated rowB label")
		end)
		expect(#uniqueWarnings == 0, "unique keys emit zero warnings")
		expect(keyCalls == 2, "keyOf called once per item on update")
		expect(builds == 2, "no rows rebuilt")
		expect(evalsByKey.a == 1 and evalsByKey.b == 2, "unchanged sibling rowA stays asleep in O(1)")

		-- Reorder and rebuild both tables
		list:Set({
			{ Id = "b", Label = "Beta3" },
			{ Id = "a", Label = "Alpha2" },
		})
		flush()
		expect(builds == 2, "rebuilt item tables with existing keys update in place without rebuilding rows")
		expect(mapped()[1]() == "1:Beta3" and mapped()[2]() == "2:Alpha2", "updated labels and reordered indices")

		-- Replacing one of two unique keys with a duplicate of the other still sweeps the evicted key ('b') even though #list == 2
		const dupSweepWarnings = env.warnings(function()
			list:Set({
				{ Id = "a", Label = "Alpha3" },
				{ Id = "a", Label = "AlphaDup" },
			})
			mapped()
			flush()
		end)
		expect(
			#dupSweepWarnings == 1 and unmounted == 1,
			"evicted key 'b' unmounts even when duplicate keeps #list == 2"
		)

		-- Duplicate keys warn with Interfacer.ForKey prefix
		const warned = env.warnings(function()
			list:Set({
				{ Id = "dup", Label = "First" },
				{ Id = "dup", Label = "Second" },
			})
			mapped()
			flush()
		end)
		expect(#warned == 1 and string.find(warned[1], "Interfacer.ForKey", 1, true) ~= nil, "duplicate keys warn accurately")
		expect(unmounted == 2, "leaving key 'a' unmounts and runs row cleanups")

		-- Item with nil key falls back to item identity, and itemNode destroys on eviction and mapper Destroy
		const rawItem: Entry = { Id = nil, Label = "NilKey" }
		local itemDestroyed = 0
		const itemScope, mappedItems = Interfacer.Scope(function()
			return Interfacer.ForKey(list, function(e: Entry)
				return e.Id
			end, function(_idx, itemNode)
				itemNode:OnDestroy(function()
					itemDestroyed += 1
				end)
				return "row"
			end)
		end)
		list:Set({ rawItem, { Id = "keep", Label = "Keep" } })
		mapped()
		mappedItems()
		flush()
		expect(mapped()[1]() == "1:NilKey" and builds == 5 and unmounted == 3, "nil key falls back to item identity")
		list:Set({ { Id = "keep", Label = "Keep" } })
		mapped()
		mappedItems()
		flush()
		expect(itemDestroyed == 1, "evicting a keyed row destroys its item signal")
		itemScope:Destroy()
		expect(itemDestroyed == 2, "destroying forKey destroys remaining item signals")

		scope:Destroy()
		expect(unmounted == 5, "destroying outer scope tears down remaining mapped row")
	end
)

test("conditional · show/presence error recovery, stale exit done guard, and selector sweep/Destroy", function()
	-- show: factory reads are untracked; throwing directly from a mounted branch resets output from non-nil to nil and resets activeKey
	const cond = Interfacer.Signal(0 :: any)
	const innerUntracked = Interfacer.Signal("a")
	local showBuilds = 0
	const showScope, shown = Interfacer.Scope(function()
		return Interfacer.ShowKeyed(cond, function(val)
			showBuilds += 1
			innerUntracked() -- must be untracked by driver
			const v = val()
			if v == 1 then
				error("branch boom")
			end
			return `ok:{tostring(v)}`
		end)
	end)
	flush()
	expect(shown() == "ok:0" and showBuilds == 1, "initial showKeyed value")
	innerUntracked:Set("b")
	flush()
	expect(showBuilds == 1, "reads inside show factory do not re-trigger driver")
	cond:Set(1) -- transition directly from mounted "ok:0" to throwing branch so set(output, nil) is exercised
	const warned = env.warnings(flush)
	expect(#warned == 1 and shown() == nil, "throwing branch warns and resets non-nil output to nil")
	-- Also verify non-keyed show resets activeKey so a subsequent truthy value re-mounts
	const boolCond = Interfacer.Signal(false :: any)
	const boolShow = Interfacer.Show(boolCond, function(val)
		const v = val()
		if v == 1 then
			error("bool boom")
		end
		return `ok:{tostring(v)}`
	end)
	boolCond:Set(1)
	env.warnings(flush)
	boolCond:Set(2)
	flush()
	expect(boolShow() == "ok:2", "healing on next truthy value re-mounts cleanly")
	boolShow:Destroy()
	boolCond:Destroy()
	showScope:Destroy()

	-- presence: throwing mount destroys exit node and resets output; factory reads are untracked; premature done() is ignored
	local badExitDestroyed = 0
	const badPresCond = Interfacer.Signal(false)
	const badPres = Interfacer.Presence(badPresCond, function(exiting)
		exiting:OnDestroy(function()
			badExitDestroyed += 1
		end)
		error("presence boom")
	end)
	flush()
	badPresCond:Set(true)
	const presWarned = env.warnings(flush)
	expect(
		#presWarned == 1 and badPres() == nil and badExitDestroyed == 1,
		"throwing presence destroys exit node and leaves output nil"
	)
	badPres:Destroy()

	const presCond = Interfacer.Signal(true)
	const presUntracked = Interfacer.Signal(1)
	local presMounts = 0
	local capturedDone: (() -> ())? = nil
	local capturedExiting: any = nil
	local exitNodeDestroyed = 0
	const presScope, pres = Interfacer.Scope(function()
		return Interfacer.Presence(presCond, function(exiting, done)
			presMounts += 1
			presUntracked()
			capturedExiting = exiting
			capturedDone = done
			exiting:OnDestroy(function()
				exitNodeDestroyed += 1
			end)
			return "mounted"
		end)
	end)
	flush()
	presUntracked:Set(2)
	flush()
	expect(pres() == "mounted" and presMounts == 1 and capturedExiting() == false, "presence mounted untracked");
	(capturedDone :: () -> ())() -- premature done while present: must be ignored
	flush()
	expect(pres() == "mounted", "premature done() while not exiting is ignored")

	presCond:Set(false)
	flush()
	expect(capturedExiting() == true and pres() == "mounted", "first exit started")
	presCond:Set(true)
	flush()
	expect(capturedExiting() == false and pres() == "mounted", "re-entry cancels first exit")
	presCond:Set(false)
	flush()
	expect(capturedExiting() == true, "second exit started");
	(capturedDone :: () -> ())()
	flush()
	expect(pres() == nil and exitNodeDestroyed == 1, "completing second exit unmounts and destroys exiting node")
	presScope:Destroy()

	-- selector: >40 unobserved keys sweep cleanly while keeping 20 observed keys, and Destroy tears down per-key nodes
	const selSrc = Interfacer.Signal(1)
	const sel = Interfacer.Selector(selSrc)
	const obsScopes = {}
	local destroyedKeys = 0
	for i = 1, 20 do
		const k = i
		obsScopes[i] = Interfacer.Scope(function()
			Interfacer.Effect(function()
				sel(k)
			end)
		end)
	end
	for i = 21, 70 do
		const k = i
		const tempScope = Interfacer.Scope(function()
			Interfacer.Effect(function()
				sel(k)
			end)
		end)
		flush()
		tempScope:Destroy() -- drops observer so _nodes[k] becomes eligible for sweep
	end
	selSrc:Set(2)
	flush()
	expect(sel(2) == true and sel(1) == false, "observed keys stay accurate across >SWEEP_MIN sweep");
	(sel :: any)._nodes[2]:OnDestroy(function()
		destroyedKeys += 1
	end)
	sel:Destroy()
	expect(destroyedKeys == 1, "selector:Destroy destroys internal per-key nodes")
	for _, pair in obsScopes do
		pair:Destroy()
	end
end)

test("show · value accessor keeps lastValid during branch switch and onDestroy", function()
	const user = Interfacer.Signal({ Name = "Ada" } :: { Name: string }?)
	local onDestroyVal: any = nil
	local seenName: string? = nil

	const node = Interfacer.Show(user, function(value)
		const upper = Interfacer.Computed(function()
			return string.upper(value().Name)
		end)
		Interfacer.Effect(function()
			seenName = upper()
		end)
		Interfacer.Cleanup(function()
			onDestroyVal = value()
		end)
		return upper
	end)

	flush()
	expect(seenName == "ADA", "initial mounted branch computes name")

	user:Set({ Name = "Grace" })
	flush()
	expect(seenName == "GRACE", "truthy update keeps branch alive and updates derived value")

	const warnings = env.warnings(function()
		user:Set(nil)
		flush()
	end)
	expect(#warnings == 0, `switching away from branch should not error on inner computed, got {#warnings}`)
	expect(onDestroyVal ~= nil and onDestroyVal.Name == "Grace", "onDestroy reads last valid branch value")
	expect(node() == nil, "show output clears to nil after branch unmounts")

	node:Destroy()
end)

test("forIndex / forValue / forKey · non-table transitions clean up rows and recover from aborted builds", function()
	local destroyed = 0
	const list = Interfacer.Signal({ "a", "b" } :: any)
	const mapped = Interfacer.ForIndex(list, function(_, item)
		Interfacer.Cleanup(function()
			destroyed += 1
		end)
		return item
	end)

	const first = mapped()
	expect(#first == 2, "forIndex maps initial rows")
	list:Set(nil :: any)
	const cleared = mapped()
	expect(#cleared == 0, "forIndex returns empty array on nil source")
	expect(destroyed == 2, `forIndex destroys previous rows on non-table transition, got {destroyed}`)

	list:Set({ "c" })
	expect(#mapped() == 1 and mapped()[1]() == "c", "forIndex rebuilds cleanly after nil source")
	mapped:Destroy()

	-- Aborted rebuild + non-table transition resets cache and recovers
	local shouldThrow = true
	const keyedSource = Interfacer.Signal({ { Id = 1 }, { Id = 2 } } :: any)
	local partialCleaned = 0
	const keyed = Interfacer.ForKey(keyedSource, function(item)
		return item.Id
	end, function(_, item)
		if shouldThrow and item:Peek().Id == 2 then
			error("row 2 boom")
		end
		Interfacer.Cleanup(function()
			partialCleaned += 1
		end)
		return item
	end)

	const ok = pcall(function()
		return keyed()
	end)
	expect(not ok, "aborted row build raises on read")

	shouldThrow = false
	keyedSource:Set("not-a-table" :: any)
	expect(#keyed() == 0, "non-table transition after aborted rebuild returns empty table")
	expect(partialCleaned == 1, `non-table transition cleans up surviving partial row, got {partialCleaned}`)

	keyedSource:Set({ { Id = 3 } })
	const recovered = keyed()
	expect(#recovered == 1 and recovered[1]().Id == 3, "forKey recovers cleanly after non-table reset")
	keyed:Destroy()
end)

test("forIndex / forValue / forKey · rejects non-function callbacks eagerly", function()
	expect(not pcall(Interfacer.ForIndex, {}, 123 :: any), "forIndex rejects non-function mapFn")
	expect(not pcall(Interfacer.ForValue, {}, "bad" :: any), "forValue rejects non-function mapFn")
	expect(not pcall(Interfacer.ForKey, {}, "bad" :: any, function()
		return 1
	end), "forKey rejects non-function keyOf")
	expect(not pcall(Interfacer.ForKey, {}, function(v: any)
		return v
	end, "bad" :: any), "forKey rejects non-function mapFn")
end)

test("forValue / forKey / selector · handles NaN safely without table index errors", function()
	const nan = 0 / 0

	const valWarnings = env.warnings(function()
		const mapped = Interfacer.ForValue({ nan, nan }, function(idx)
			return idx
		end)
		expect(#mapped() == 2, "forValue maps array containing duplicate NaN without crashing")
		mapped:Destroy()
	end)
	expect(#valWarnings == 1, `forValue warns once on duplicate NaN items, got {#valWarnings}`)

	const keyWarnings = env.warnings(function()
		const mapped = Interfacer.ForKey({ nan }, function(item)
			return item
		end, function(_, item)
			return item
		end)
		const rows = mapped()
		expect(#rows == 1 and rows[1]() ~= rows[1](), "forKey maps NaN entry with identity fallback")
		mapped:Destroy()
	end)
	expect(#keyWarnings == 1, `forKey warns once on NaN key fallback, got {#keyWarnings}`)

	const src = Interfacer.Signal(nan :: any)
	const defaultSel = Interfacer.Selector(src)
	local defaultSeen: boolean? = nil
	const e1 = Interfacer.Effect(function()
		defaultSeen = defaultSel(nan)
	end)
	flush()
	expect(defaultSeen == false, "default selector treats NaN == NaN as false without table index error")
	src:Set(1)
	flush()
	expect(defaultSeen == false and defaultSel(1) == true, "default selector still matches non-NaN keys")

	const nanSel = Interfacer.Selector(src, function(a, b)
		return (a ~= a and b ~= b) or a == b
	end)
	local nanSeen: boolean? = nil
	const e2 = Interfacer.Effect(function()
		nanSeen = nanSel(nan)
	end)
	flush()
	expect(nanSeen == false, "custom selector reads initial non-NaN state for NaN key")
	src:Set(nan)
	flush()
	expect(nanSeen == true, "custom selector flips observed NaN slot to true when source becomes NaN")
	src:Set(2)
	flush()
	expect(nanSeen == false, "custom selector flips observed NaN slot back to false when leaving NaN")

	e1:Destroy()
	e2:Destroy()
	defaultSel:Destroy()
	nanSel:Destroy()
end)

test(
	"forIndex / forValue / forKey · empty-list fallback caches scope while empty and disposes on fill, non-table, or destroy",
	function()
		local emptyRuns, emptyCleanups = 0, 0
		const list = Interfacer.Signal({} :: { any })

		for _, entry in
			{
				{
					Name = "forIndex",
					Make = function(src: any, fb: any)
						return Interfacer.ForIndex(src, function(_i, item)
							return Interfacer.New("Frame")({ Name = tostring(item()) })
						end, fb)
					end,
				},
				{
					Name = "forValue",
					Make = function(src: any, fb: any)
						return Interfacer.ForValue(src, function(_i, value)
							return Interfacer.New("Frame")({ Name = tostring(value) })
						end, fb)
					end,
				},
				{
					Name = "forKey",
					Make = function(src: any, fb: any)
						return Interfacer.ForKey(src, function(item)
							return item.Id
						end, function(_i, item)
							return Interfacer.New("Frame")({ Name = item().Name })
						end, fb)
					end,
				},
			}
		do
			emptyRuns, emptyCleanups = 0, 0
			list:Set({})
			const tick = Interfacer.Signal(0)
			local tickEffects = 0
			const mapped = entry.Make(list, function()
				emptyRuns += 1
				Interfacer.Effect(function()
					tick()
					tickEffects += 1
				end)
				Interfacer.Cleanup(function()
					emptyCleanups += 1
				end)
				return Interfacer.New("TextLabel")({ Name = `Empty_{emptyRuns}` })
			end)
			const host = Interfacer.New("Frame")({
				mapped,
			})
			flush()
			const firstOut = host:FindFirstChild("Empty_1")
			expect(emptyRuns == 1 and firstOut ~= nil, `{entry.Name}: initial empty list mounts fallback`)
			expect(tickEffects == 1, `{entry.Name}: fallback scoped effect ran`)

			list:Set({})
			flush()
			expect(
				emptyRuns == 1 and host:FindFirstChild("Empty_1") == firstOut and emptyCleanups == 0,
				`{entry.Name}: staying empty reuses cached fallback without remounting`
			)

			list:Set({ if entry.Name == "forKey" then { Id = 1, Name = "Row1" } else "Row1" })
			flush()
			expect(
				emptyCleanups == 1 and host:FindFirstChild("Empty_1") == nil and host:FindFirstChild("Row1") ~= nil,
				`{entry.Name}: filling list disposes fallback scope and swaps to mapped row`
			)

			tick:Set(1)
			flush()
			expect(tickEffects == 1, `{entry.Name}: disposed fallback effect no longer reacts`)

			list:Set({})
			flush()
			expect(
				emptyRuns == 2 and host:FindFirstChild("Empty_2") ~= nil and host:FindFirstChild("Row1") == nil,
				`{entry.Name}: emptying list again mounts fresh fallback`
			)

			list:Set(nil :: any)
			flush()
			expect(
				emptyRuns == 2 and emptyCleanups == 1 and host:FindFirstChild("Empty_2") ~= nil,
				`{entry.Name}: nil list preserves active fallback`
			)

			list:Set({})
			flush()
			expect(
				emptyRuns == 2 and host:FindFirstChild("Empty_2") ~= nil,
				`{entry.Name}: returning to empty table keeps fallback mounted`
			)
			host:Destroy()
			flush()
			expect(
				#host:GetChildren() == 0 and emptyCleanups == 1,
				`{entry.Name}: destroying host unparents fallback child while keeping unowned mapper alive`
			)
			mapped:Destroy()
			flush()
			expect(emptyCleanups == 2, `{entry.Name}: destroying mapper disposes active fallback`)
		end

		-- Edge cases: nil-returning fallback, throwing fallback, and non-function fallback
		const emptySrc = Interfacer.Signal({} :: { string })
		local nilRuns = 0
		const nilNode = Interfacer.ForValue(emptySrc, function(_i, v)
			return v
		end, function()
			nilRuns += 1
			return nil
		end)
		expect(#nilNode() == 0 and nilRuns == 1, "nil-returning fallback produces empty array and caches")
		emptySrc:Set({})
		expect(#nilNode() == 0 and nilRuns == 1, "cached nil-returning fallback does not rerun")
		nilNode:Destroy()

		const boomNode = Interfacer.ForIndex({}, function()
			return 1
		end, function()
			error("empty boom")
		end)
		sert.throws(function()
			boomNode()
		end, "empty boom")
		boomNode:Destroy()

		sert.throws(function()
			Interfacer.ForIndex({}, function()
				return 1
			end, "not a function" :: any)
		end, "fallback must be a function")

		-- Unowned Instance returned by fallback is destroyed when items mount, while plain tables are left untouched
		local plainDestroyed = 0
		const fbInst = env.Instance.new("Frame")
		const unownedSrc = Interfacer.Signal({} :: { string })
		const unownedNode = Interfacer.ForValue(unownedSrc, function(_i, v)
			return v
		end, function()
			return fbInst
		end)
		expect(#unownedNode() == 1 and unownedNode()[1] == fbInst, "unowned fallback Instance stays alive while empty")
		unownedSrc:Set({ "x" })
		expect(unownedNode()[1] == "x", "filling list swaps out unowned fallback Instance")
		unownedNode:Destroy()

		const plainSrc = Interfacer.Signal({} :: { string })
		const plainNode = Interfacer.ForValue(plainSrc, function(_i, v)
			return v
		end, function()
			return {
				Destroy = function()
					plainDestroyed += 1
				end,
			}
		end)
		expect(#plainNode() == 1 and plainDestroyed == 0, "plain fallback table stays alive while empty")
		plainSrc:Set({ "x" })
		expect(plainNode()[1] == "x" and plainDestroyed == 0, "plain fallback table is not auto-destroyed")
		plainNode:Destroy()

		-- Mapper row sweep accounting: replacing 2 rows with 1 new row (seen == cacheN - added) still sweeps old rows
		const sweepCleaned: { [string]: number } = {}
		const sweepSrc = Interfacer.Signal({ "a", "b" })
		const sweepNode = Interfacer.ForValue(sweepSrc, function(_i, v)
			Interfacer.Cleanup(function()
				sweepCleaned[v] = (sweepCleaned[v] or 0) + 1
			end)
			return v
		end)
		expect(#sweepNode() == 2, "initial 2-item list builds both rows")
		sweepSrc:Set({ "c" })
		expect(
			#sweepNode() == 1 and sweepCleaned.a == 1 and sweepCleaned.b == 1 and sweepCleaned.c == nil,
			"shrinking to 1 disjoint item sweeps both removed rows"
		)
		sweepSrc:Set({})
		expect(#sweepNode() == 0 and sweepCleaned.c == 1, "emptying list sweeps final row")
		sweepNode:Destroy()

		-- forKey NaN key falls back to item identity and preserves mapped row across moves
		const nanRow = { Name = "nan" }
		const okRow = { Id = "ok", Name = "ok" }
		const nanSrc = Interfacer.Signal({ nanRow } :: { any })
		local nanBuilds, nanCleanups = 0, 0
		local nanLastIdx: any = nil
		local nanNode: any
		const nanWarns = env.warnings(function()
			nanNode = Interfacer.ForKey(nanSrc, function(item)
				return if item == nanRow then 0 / 0 else item.Id
			end, function(idx, item)
				if item() == nanRow then
					nanBuilds += 1
					nanLastIdx = idx
					Interfacer.Cleanup(function()
						nanCleanups += 1
					end)
				end
				return item().Name
			end)
			expect(nanNode()[1] == "nan" and nanBuilds == 1 and nanLastIdx() == 1, "forKey builds NaN-key row")
			nanSrc:Set({ okRow, nanRow })
			expect(
				nanNode()[1] == "ok"
					and nanNode()[2] == "nan"
					and nanBuilds == 1
					and nanCleanups == 0
					and nanLastIdx() == 2,
				"forKey reuses NaN-key row by item identity when moved"
			)
		end)
		expect(#nanWarns == 2, "forKey warns on each NaN key evaluation")
		nanNode:Destroy()

		-- Aborted mapper rebuild -> non-table reset cleans partial rows and preserves outer tracking
		local shouldThrow = true
		const abortSrc = Interfacer.Signal({ "first", "boom" } :: { string }?)
		const afterSrc = Interfacer.Signal(0)
		local firstCleaned = 0
		const abortNode = Interfacer.ForValue(abortSrc, function(_i, v)
			if v == "boom" and shouldThrow then
				error("row boom")
			end
			if v == "first" then
				Interfacer.Cleanup(function()
					firstCleaned += 1
				end)
			end
			return v
		end)
		sert.throws(function()
			abortNode()
		end, "row boom")
		expect(firstCleaned == 0, "aborted rebuild leaves already-created row alive until reset")

		local outerRuns = 0
		const outer = Interfacer.Computed(function()
			outerRuns += 1
			pcall(function()
				return abortNode()
			end)
			return afterSrc()
		end)
		abortSrc:Set(nil)
		expect(outer() == 0 and firstCleaned == 1, "non-table transition after aborted rebuild cleans partial rows")
		afterSrc:Set(1)
		expect(outer() == 1 and outerRuns == 2, "retrack after non-table cleanup keeps downstream reads tracked")
		shouldThrow = false
		abortSrc:Set({ "recovered" })
		expect(abortNode()[1] == "recovered", "mapper recovers cleanly after non-table reset")
		outer:Destroy()
		abortNode:Destroy()

		-- Throwing empty fallback preserves outer reactive tracking via retrack
		const errSrc = Interfacer.Signal({} :: { string })
		const errAfter = Interfacer.Signal(10)
		const errNode = Interfacer.ForIndex(errSrc, function(_i, v)
			return v
		end, function()
			error("empty retrack boom")
		end)
		local errOuterRuns = 0
		const errOuter = Interfacer.Computed(function()
			errOuterRuns += 1
			pcall(function()
				return errNode()
			end)
			return errAfter()
		end)
		expect(errOuter() == 10 and errOuterRuns == 1, "outer computed captures fallback throw")
		errAfter:Set(20)
		expect(
			errOuter() == 20 and errOuterRuns == 2,
			"retrack after throwing empty fallback keeps downstream reads tracked"
		)
		errOuter:Destroy()
		errNode:Destroy()
	end
)

test(
	"forIndex, forValue, forKey · throwing mapFn or keyOf cleans up row state and preserves outer tracking",
	function()
		const function verifyThrowingMapper(
			label: string,
			makeMapped: (src: any, onRow: (failNow: boolean) -> ()) -> any
		)
			const src = Interfacer.Signal({ { Id = 1 }, { Id = 2 } })
			const ping = Interfacer.Signal(0)
			const outerDep = Interfacer.Signal("a")
			local cleanups = 0
			local leakedRuns = 0
			local outerRuns = 0

			const mapped = makeMapped(src, function(failNow: boolean)
				if failNow then
					Interfacer.Cleanup(function()
						cleanups += 1
					end)
					Interfacer.Effect(function()
						ping()
						leakedRuns += 1
					end)
					error(`{label} boom`, 0)
				end
			end)

			const outer = Interfacer.Computed(function()
				outerRuns += 1
				const ok = pcall(mapped)
				return { ok = ok, dep = outerDep() }
			end)

			const res1 = outer()
			expect(not res1.ok and res1.dep == "a" and outerRuns == 1, `{label}: throwing mapper error caught cleanly`)
			expect(cleanups == 1, `{label}: row cleanup runs when mapper throws (got {cleanups})`)

			const baselineLeaked = leakedRuns
			ping:Set(1)
			flush()
			expect(leakedRuns == baselineLeaked, `{label}: leaked row effects do not survive throw`)

			outerDep:Set("b")
			const res2 = outer()
			expect(
				not res2.ok and res2.dep == "b" and outerRuns == 2,
				`{label}: outer computed retains downstream tracking after throw`
			)

			outer:Destroy()
			mapped:Destroy()
			src:Destroy()
			ping:Destroy()
			outerDep:Destroy()
		end

		verifyThrowingMapper("forIndex", function(src, onRow)
			return Interfacer.ForIndex(src, function(idx)
				onRow(idx == 2)
				return idx
			end)
		end)

		verifyThrowingMapper("forValue", function(src, onRow)
			return Interfacer.ForValue(src, function(_idx, val)
				onRow(val.Id == 2)
				return val.Id
			end)
		end)

		verifyThrowingMapper("forKey mapFn", function(src, onRow)
			return Interfacer.ForKey(src, function(item)
				return item.Id
			end, function(idx)
				onRow(idx:Peek() == 2)
				return idx:Peek()
			end)
		end)

		-- Throwing keyOf in forKey cleans up built rows on recovery sweep and restores outer tracking
		const src = Interfacer.Signal({ { Id = 1 }, { Id = 2 } })
		const outerDep = Interfacer.Signal(1)
		local keyOuterRuns = 0
		local rowCleanups = 0
		local throwKey = true
		const mappedKey = Interfacer.ForKey(src, function(item)
			if throwKey and item.Id == 2 then
				error("keyOf boom", 0)
			end
			return item.Id
		end, function(_idx, item)
			Interfacer.Cleanup(function()
				rowCleanups += 1
			end)
			return item:Peek().Id
		end)
		const outer = Interfacer.Computed(function()
			keyOuterRuns += 1
			const ok = pcall(mappedKey)
			return { ok = ok, dep = outerDep() }
		end)
		const r1 = outer()
		expect(not r1.ok and r1.dep == 1 and keyOuterRuns == 1, "forKey keyOf error propagates cleanly")
		outerDep:Set(2)
		const r2 = outer()
		expect(
			not r2.ok and r2.dep == 2 and keyOuterRuns == 2,
			"forKey keyOf throw preserves outer downstream tracking"
		)
		throwKey = false
		src:Set({ { Id = 3 } })
		const r3 = outer()
		expect(r3.ok and rowCleanups == 1, "forKey sweep cleans up rows cached before aborted keyOf throw")
		outer:Destroy()
		mappedKey:Destroy()
		src:Destroy()
		outerDep:Destroy()
	end
)

test("presence · rapid hide/show race keeps remounted branch alive and ignores stale done", function()
	const cond = Interfacer.Signal(true)
	local staleDone: (() -> ())? = nil
	local activeExit: any = nil
	local mounts = 0
	local unmounts = 0

	const p = Interfacer.Presence(cond, function(exiting, done)
		mounts += 1
		const id = mounts
		staleDone = done
		activeExit = exiting
		Interfacer.Cleanup(function()
			unmounts += 1
		end)
		return `branch-{id}`
	end)
	flush()
	expect(p() == "branch-1" and mounts == 1 and unmounts == 0, "initially mounted")

	-- Hide and finish exiting
	cond:Set(false)
	flush()
	expect(activeExit:Get() == true, "entering exit state")
	const done1 = staleDone :: () -> ()
	done1()
	flush()
	expect(p() == nil and unmounts == 1, "done unmounts first branch")

	-- Remount new branch; calling stale done1 from branch-1 must not close branch-2
	cond:Set(true)
	flush()
	expect(p() == "branch-2" and mounts == 2 and activeExit:Get() == false, "remounted second branch")
	const done2 = staleDone :: () -> ()
	done1()
	flush()
	expect(p() == "branch-2" and unmounts == 1, "stale done ignored on active branch-2")

	-- Rapid hide -> stale done1 must not finish branch-2's exit, then show cancels exit, then hide -> done2 closes it
	cond:Set(false)
	flush()
	done1()
	flush()
	expect(
		p() == "branch-2" and activeExit:Get() == true and unmounts == 1,
		"stale done ignored during exit of branch-2"
	)

	cond:Set(true)
	flush()
	expect(p() == "branch-2" and activeExit:Get() == false, "re-showing before done cancels exit")
	done2() -- done2 while not exiting is a no-op
	flush()
	expect(p() == "branch-2" and unmounts == 1, "done while not exiting is ignored")

	cond:Set(false)
	flush()
	done2()
	flush()
	expect(p() == nil and unmounts == 2, "matching done unmounts branch-2")
	p:Destroy()
	cond:Destroy()
end)

test("conditional & mapper · mid-build destruction and selector NaN/destroy edge cases", function()
	-- 1. show: destroy output inside previous branch cleanup during switch (hits L107-108)
	const s1 = Interfacer.Signal(1)
	local out1: any = nil
	out1 = Interfacer.ShowKeyed(s1, function(v)
		const cur = v()
		if cur == 1 then
			Interfacer.Cleanup(function()
				out1:Destroy()
			end)
		end
		return `v-{cur}`
	end)
	flush()
	s1:Set(2)
	flush()
	expect(out1() == nil, "destroying show during previous branch cleanup cleanly aborts")
	s1:Destroy()

	-- 2. show & presence: destroy output synchronously inside factory
	const s2 = Interfacer.Signal(false)
	local out2: any = nil
	out2 = Interfacer.Show(s2, function()
		Interfacer.Cleanup(function() end)
		out2:Destroy()
		return "unreachable"
	end)
	s2:Set(true)
	flush()
	expect(out2() == nil, "destroying show inside factory cleans up mounted branch")
	s2:Destroy()

	const pCond = Interfacer.Signal(false)
	local pOut: any = nil
	pOut = Interfacer.Presence(pCond, function()
		Interfacer.Cleanup(function() end)
		pOut:Destroy()
		return "unreachable"
	end)
	pCond:Set(true)
	flush()
	expect(pOut() == nil, "destroying presence inside component cleans up mounted branch")
	pCond:Destroy()

	-- 3. forValue / forKey: destroy mapper output mid-iteration and inside empty fallback (hits L420-421, L479-488, L521-528)
	const listSig = Interfacer.Signal({ "first", "second" })
	local mapOut: any = nil
	local rowCleanups = 0
	mapOut = Interfacer.ForKey(listSig, function(v)
		return v
	end, function(_idx, item)
		const cur = item:Peek()
		Interfacer.Cleanup(function()
			rowCleanups += 1
		end)
		if cur == "first" then
			mapOut:Destroy()
		end
		return cur
	end)
	mapOut()
	expect(rowCleanups == 1, "row cleanup runs when forKey destroyed mid-loop")
	listSig:Destroy()

	const emptySig = Interfacer.Signal({})
	local emptyOut: any = nil
	local emptyCleanups = 0
	emptyOut = Interfacer.ForIndex(emptySig, function(_idx, v)
		return v
	end, function()
		Interfacer.Cleanup(function()
			emptyCleanups += 1
		end)
		emptyOut:Destroy()
		return "empty"
	end)
	emptyOut()
	expect(emptyCleanups == 1, "empty fallback cleanup runs when mapper destroyed in fallback")
	emptySig:Destroy()

	-- 4. forValue nil yielded by custom iterator warns and skips cleanly (hits L439-440)
	const customIter = setmetatable({}, {
		__iter = function()
			local i = 0
			return function()
				i += 1
				if i == 1 then
					return 1, nil
				elseif i == 2 then
					return 2, "ok"
				end
				return nil
			end
		end,
	})
	const nilIterSig = Interfacer.Signal(customIter)
	local nilMapped: any = nil
	const warned = env.warnings(function()
		nilMapped = Interfacer.ForValue(nilIterSig, function(_idx, val)
			return val
		end)
		nilMapped()
	end)
	const resNil = nilMapped()
	expect(#warned == 1 and resNil[1] == nil and resNil[2] == "ok", "forValue skips yielded nil items")
	nilMapped:Destroy()
	nilIterSig:Destroy()

	-- 5. selector with NaN under default vs custom equals, plus destroyed selector error
	const nanSig = Interfacer.Signal(0 / 0)
	const selDefault = Interfacer.Selector(nanSig)
	const selNanEq = Interfacer.Selector(nanSig, function(a, b)
		return (a ~= a and b ~= b) or a == b
	end)
	const defMatch = Interfacer.Computed(function()
		return selDefault:Get(0 / 0)
	end)
	const eqMatch = Interfacer.Computed(function()
		return selNanEq:Get(0 / 0)
	end)
	flush()
	expect(defMatch() == false, "default selector does not match NaN")
	expect(eqMatch() == true, "custom equals selector can match NaN")
	nanSig:Set(1)
	flush()
	expect(eqMatch() == false, "leaving NaN clears match")
	nanSig:Set(0 / 0)
	flush()
	expect(defMatch() == false and eqMatch() == true, "returning to NaN updates selectors cleanly")
	selDefault:Destroy()
	const okErr = pcall(function()
		selDefault:Get(1)
	end)
	expect(not okErr, "reading destroyed selector errors")
	defMatch:Destroy()
	eqMatch:Destroy()
	selNanEq:Destroy()
	nanSig:Destroy()
end)

test(
	"conditional · presence/mapper error recovery, tracking restoration, and late destroyed presence done()",
	function()
		-- 1. Throwing presence branch cleans up exit node and restores outer effect tracking via untrack(fn)
		const visible = Interfacer.Signal(false)
		const trackedAfter = Interfacer.Signal(1)
		local afterCount = 0
		const presNode = Interfacer.Presence(visible, function()
			error("presence mount failure")
		end)
		visible:Set(true)
		const warns = env.warnings(flush)
		expect(#warns == 1, "throwing presence branch warns once")

		-- Also test late done() after destroying presence while exiting
		const vis2 = Interfacer.Signal(true)
		local savedDone: (() -> ())? = nil
		const pres2 = Interfacer.Presence(vis2, function(_exiting, done)
			savedDone = done
			return "alive"
		end)
		flush()
		expect(pres2() == "alive")
		vis2:Set(false)
		flush()
		pres2:Destroy()
		if savedDone ~= nil then
			savedDone() -- late done() after destroy is a safe no-op
		end
		expect(presNode:Peek() == nil, "destroyed/errored presence stays nil")
		const probeEff = Interfacer.Effect(function()
			const _ = trackedAfter()
			afterCount += 1
		end)
		flush()
		trackedAfter:Set(2)
		flush()
		expect(afterCount == 2, "tracking state restored cleanly after throwing presence")
		probeEff:Destroy()
		trackedAfter:Destroy()
		presNode:Destroy()
		visible:Destroy()
		vis2:Destroy()

		-- 2. Throwing mapper callback in forValue / forIndex / forKey cleans partial rows & recovers tracking
		const items = Interfacer.Signal({ "ok", "boom" })
		local cleanups = 0
		for idx, makeMapper in
			{
				function()
					return Interfacer.ForValue(items, function(_i, v)
						Interfacer.Cleanup(function()
							cleanups += 1
						end)
						if v == "boom" then
							error("forValue fail")
						end
						return v
					end)
				end,
				function()
					return Interfacer.ForIndex(items, function(_i, v)
						Interfacer.Cleanup(function()
							cleanups += 1
						end)
						if Interfacer.Read(v) == "boom" then
							error("forIndex fail")
						end
						return v
					end)
				end,
				function()
					return Interfacer.ForKey(items, function(v)
						return v
					end, function(_i, v)
						Interfacer.Cleanup(function()
							cleanups += 1
						end)
						if Interfacer.Read(v) == "boom" then
							error("forKey fail")
						end
						return v
					end)
				end,
			}
		do
			const prevCleanups = cleanups
			const out: any = makeMapper()
			const okRun = pcall(function()
				out()
			end)
			expect(
				not okRun and cleanups > prevCleanups,
				`mapper #{idx} failure propagates error and disposes partial rows`
			)
			out:Destroy()
		end
		const afterMap = Interfacer.Signal(1)
		local afterSeen = 0
		const afterEff = Interfacer.Effect(function()
			afterSeen = afterMap()
		end)
		flush()
		afterMap:Set(9)
		flush()
		expect(afterSeen == 9, "tracking remains intact after throwing mappers")
		afterEff:Destroy()
		afterMap:Destroy()
		items:Destroy()
	end
)

test("show / showKeyed / switch / presence · mount synchronously on frame 0 without flush()", function()
	const showCond = Interfacer.Signal(true)
	const keyedVal = Interfacer.Signal("alpha")
	const switchKey = Interfacer.Signal("one")
	const presVis = Interfacer.Signal(true)

	const s = Interfacer.Scope(function()
		const nShow = Interfacer.Show(showCond, function()
			return Interfacer.New("Frame")({ Name = "Frame0Show" })
		end)
		const nKeyed = Interfacer.ShowKeyed(keyedVal, function(v)
			return Interfacer.New("Frame")({ Name = `Frame0Key_{v()}` })
		end)
		const nSwitch = Interfacer.Switch(switchKey)({
			one = function()
				return Interfacer.New("Frame")({ Name = "Frame0Switch" })
			end,
		})
		const nPres = Interfacer.Presence(presVis, function()
			return Interfacer.New("Frame")({ Name = "Frame0Pres" })
		end)

		expect(nShow() ~= nil and nShow().Name == "Frame0Show", "show mounts synchronously on frame 0")
		expect(nKeyed() ~= nil and nKeyed().Name == "Frame0Key_alpha", "showKeyed mounts synchronously on frame 0")
		expect(nSwitch() ~= nil and nSwitch().Name == "Frame0Switch", "switch mounts synchronously on frame 0")
		expect(nPres() ~= nil and nPres().Name == "Frame0Pres", "presence mounts synchronously on frame 0")

		const host = Interfacer.New("Frame")({ nShow, nKeyed, nSwitch, nPres })
		expect(host:FindFirstChild("Frame0Show") ~= nil, "show child mounted in parent on frame 0")
		expect(host:FindFirstChild("Frame0Key_alpha") ~= nil, "showKeyed child mounted in parent on frame 0")
		expect(host:FindFirstChild("Frame0Switch") ~= nil, "switch child mounted in parent on frame 0")
		expect(host:FindFirstChild("Frame0Pres") ~= nil, "presence child mounted in parent on frame 0")
	end)
	s:Destroy()

	-- Throwing on frame 0 warns once and leaves no stale output
	local badNode: any = nil
	const warned = env.warnings(function()
		badNode = Interfacer.Show(true, function()
			Interfacer.Cleanup(function() end)
			error("frame0 boom")
		end)
	end)
	expect(#warned == 1 and badNode() == nil, "frame-0 throw warns once and resets output to nil")
	badNode:Destroy()
	showCond:Destroy()
	keyedVal:Destroy()
	switchKey:Destroy()
	presVis:Destroy()
end)

test("conditional · 0.6.0 regressions: presence narrowed value arg and forKey nil item skip", function()
	const user = Interfacer.Signal({ Name = "Alice" } :: { Name: string }?)
	local lastSeen = ""
	local finishExit: (() -> ())? = nil
	const p = Interfacer.Presence(user, function(exiting, done, value)
		finishExit = done
		Interfacer.Effect(function()
			const u = value()
			if exiting() then
				lastSeen = `exiting:{u.Name}`
			else
				lastSeen = `live:{u.Name}`
			end
		end)
		return value().Name
	end)
	flush()
	expect(p:Peek() == "Alice" and lastSeen == "live:Alice", "presence passes narrowed truthy value getter")
	user:Set({ Name = "Bob" })
	flush()
	expect(lastSeen == "live:Bob", "presence value() reacts to updated truthy payload")
	user:Set(nil)
	flush()
	expect(lastSeen == "exiting:Bob" and p:Peek() == "Alice", "presence value() holds last truthy value during exit")
	assert(finishExit ~= nil)
	finishExit()
	flush()
	expect(p:Peek() == nil, "presence unmounts after done()")
	p:Destroy()
	user:Destroy()

	-- presence clears lastValid on exit completion and onDestroy so exiting payloads can be collected
	const collect = if env.IS_ROBLOX then nil else (_G :: any).collectgarbage
	if type(collect) == "function" then
		const weakPayload = setmetatable({}, { __mode = "v" }) :: { [number]: any }
		local exitDone: (() -> ())? = nil
		const payloadSig: any = Interfacer.Signal({ Tag = "retained-check" })
		weakPayload[1] = payloadSig:Peek()
		const pGc = Interfacer.Presence(payloadSig, function(_exiting, done, value)
			exitDone = done
			return value().Tag
		end)
		flush()
		payloadSig:Set(nil)
		flush()
		assert(exitDone ~= nil)
		exitDone()
		flush()
		for _ = 1, 4 do
			collect("collect")
		end
		expect(weakPayload[1] == nil, "presence releases lastValid payload after exit completes")
		pGc:Destroy()
		payloadSig:Destroy()

		const weakDestroyed = setmetatable({}, { __mode = "v" }) :: { [number]: any }
		const destroySig: any = Interfacer.Signal({ Tag = "destroy-check" })
		weakDestroyed[1] = destroySig:Peek()
		const pDestroy = Interfacer.Presence(destroySig, function(_exiting, _done, value)
			return value().Tag
		end)
		flush()
		pDestroy:Destroy()
		destroySig:Set(nil)
		destroySig:Destroy()
		for _ = 1, 4 do
			collect("collect")
		end
		expect(weakDestroyed[1] == nil, "presence releases lastValid payload on Destroy")
	end

	-- forKey skips nil items cleanly without crashing keyOf
	const sparse = Interfacer.Signal({ [1] = { Id = "a" }, [3] = { Id = "c" } } :: any)
	const fk = Interfacer.ForKey(sparse, function(item)
		return item.Id
	end, function(_idx, item)
		return item().Id
	end)
	const out = fk:Get()
	expect(out[1] == "a" and out[3] == "c", "forKey maps sparse entries cleanly")
	fk:Destroy()
	sparse:Destroy()
end)

test(
	"forKey / forValue / forIndex · disposes unowned Instances on removal, non-table, fallback swap, destroy, and mid-build abort",
	function()
		const host = env.Instance.new("Frame")
		const function makeUnowned(name: string): any
			const f = env.Instance.new("Frame")
			f.Name = name
			f.Parent = host
			return f
		end

		-- 1. forKey: unowned Instance disposal on row removal, non-table reset, and Destroy
		const keyList = Interfacer.Signal({ { Id = 1 }, { Id = 2 } } :: any)
		const keyFrames: { [number]: any } = {}
		const fk = Interfacer.ForKey(keyList, function(item: any)
			return item.Id
		end, function(_idx, item)
			const id = item:Peek().Id
			const f = makeUnowned(`Key_{id}`)
			keyFrames[id] = f
			return f
		end)
		fk:Get()
		expect(keyFrames[1].Parent == host and keyFrames[2].Parent == host, "unowned key frames mounted")

		keyList:Set({ { Id = 1 } })
		fk:Get()
		expect(keyFrames[2].Parent == nil, "removing a key disposes its unowned Instance")
		expect(keyFrames[1].Parent == host, "surviving key retains its unowned Instance")

		keyList:Set(nil)
		fk:Get()
		expect(keyFrames[1].Parent == nil, "non-table list disposes remaining unowned Instances")

		keyList:Set({ { Id = 3 } })
		fk:Get()
		expect(keyFrames[3].Parent == host, "re-populated key mounts unowned Instance")
		fk:Destroy()
		expect(keyFrames[3].Parent == nil, "Destroy disposes unowned Instances in forKey")
		keyList:Destroy()

		-- 2. forValue & forIndex: unowned Instance disposal on removal and Destroy
		const valList = Interfacer.Signal({ "a", "b" })
		const valFrames: { [string]: any } = {}
		const fv = Interfacer.ForValue(valList, function(_idx, v)
			const f = makeUnowned(`Val_{v}`)
			valFrames[v] = f
			return f
		end)
		fv:Get()
		valList:Set({ "a" })
		fv:Get()
		expect(valFrames.b.Parent == nil and valFrames.a.Parent == host, "forValue disposes removed unowned Instance")
		fv:Destroy()
		expect(valFrames.a.Parent == nil, "forValue Destroy disposes remaining unowned Instance")
		valList:Destroy()

		const idxList = Interfacer.Signal({ 10, 20 })
		const idxFrames: { [number]: any } = {}
		const fi = Interfacer.ForIndex(idxList, function(i, _item)
			const f = makeUnowned(`Idx_{i}`)
			idxFrames[i] = f
			return f
		end)
		fi:Get()
		idxList:Set({ 10 })
		fi:Get()
		expect(idxFrames[2].Parent == nil and idxFrames[1].Parent == host, "forIndex disposes removed unowned Instance")
		fi:Destroy()
		expect(idxFrames[1].Parent == nil, "forIndex Destroy disposes remaining unowned Instance")
		idxList:Destroy()

		-- 3. Fallback unowned Instance disposal on non-empty transition, Destroy, and mid-fallback Destroy
		const fbList = Interfacer.Signal({} :: { string })
		local lastFbFrame: any = nil
		const fbMap = Interfacer.ForValue(fbList, function(_idx, v)
			return v
		end, function()
			const f = makeUnowned("EmptyFB")
			lastFbFrame = f
			return f
		end)
		fbMap:Get()
		expect(lastFbFrame ~= nil and lastFbFrame.Parent == host, "fallback unowned Instance mounts while empty")
		const firstFb = lastFbFrame
		fbList:Set({ "x" })
		fbMap:Get()
		expect(firstFb.Parent == nil, "leaving empty list disposes fallback unowned Instance")
		fbList:Set({})
		fbMap:Get()
		const secondFb = lastFbFrame
		expect(secondFb ~= firstFb and secondFb.Parent == host, "re-entering empty list mounts fresh fallback")
		fbMap:Destroy()
		expect(secondFb.Parent == nil, "Destroy disposes active fallback unowned Instance")
		fbList:Destroy()

		const midFbList = Interfacer.Signal({} :: { string })
		local midFbFrame: any = nil
		local midFbMap: any = nil
		midFbMap = Interfacer.ForValue(midFbList, function(_idx, v)
			return v
		end, function()
			midFbMap:Destroy()
			const f = makeUnowned("MidDestroyFB")
			midFbFrame = f
			return f
		end)
		const midFbRes = midFbMap:Get()
		expect(
			midFbFrame ~= nil and midFbFrame.Parent == nil,
			"mid-fallback Destroy disposes returned unowned Instance"
		)
		expect(midFbRes == nil, "mid-fallback Destroy does not commit destroyed fallback")
		midFbList:Destroy()

		-- 4. Mid-build Destroy in forKey cleans itemNode, disposes unowned Instance, and does not commit aborted frame
		const abortList = Interfacer.Signal({ { Id = "keep" } })
		local abortItemDestroyed = 0
		local abortFrame: any = nil
		local abortMap: any = nil
		abortMap = Interfacer.ForKey(abortList, function(item)
			return item.Id
		end, function(_idx, item)
			const id = item:Peek().Id
			if id == "keep" then
				return "K"
			end
			item:OnDestroy(function()
				abortItemDestroyed += 1
			end)
			abortMap:Destroy()
			const f = makeUnowned("MidBuildAbort")
			abortFrame = f
			return f
		end)
		const beforeAbort = abortMap:Get()
		expect(beforeAbort[1] == "K", "cached row builds normally before mid-build Destroy")
		abortList:Set({ { Id = "keep" }, { Id = "abort" } })
		const afterAbort = abortMap:Get()
		expect(abortItemDestroyed == 1, "mid-build Destroy disposes in-flight forKey itemNode")
		expect(abortFrame ~= nil and abortFrame.Parent == nil, "mid-build Destroy disposes returned unowned Instance")
		expect(afterAbort == nil, "mid-build Destroy leaves destroyed mapper output cleared")
		abortList:Destroy()

		-- 5. Throwing forKey callback disposes its per-row itemNode
		const errList = Interfacer.Signal({ { Id = "boom" } })
		local errItemDestroyed = 0
		const errMap = Interfacer.ForKey(errList, function(item)
			return item.Id
		end, function(_idx, item)
			item:OnDestroy(function()
				errItemDestroyed += 1
			end)
			error("row build failed")
		end)
		const okErr = pcall(function()
			errMap:Get()
		end)
		expect(not okErr and errItemDestroyed == 1, "throwing forKey callback cleans up its itemNode")
		errMap:Destroy()
		errList:Destroy()

		host:Destroy()
	end
)

test(
	"forKey / forValue · preserves output identity, resets lastOut across fallback/non-table, and sweeps duplicates",
	function()
		-- 1. Reusing identical mapped references preserves lastOut table identity
		const keyed = Interfacer.Signal({ { Id = 1, v = "a" }, { Id = 2, v = "b" } })
		const mapped = Interfacer.ForKey(keyed, function(item)
			return item.Id
		end, function(_idx, _item)
			return "row"
		end)
		const out1 = mapped:Get()
		keyed:Set({ { Id = 1, v = "a2" }, { Id = 2, v = "b2" } })
		const out2 = mapped:Get()
		expect(out2 == out1, "identical mapped output array reuses lastOut table identity")
		mapped:Destroy()
		keyed:Destroy()

		-- 2. Sparse updates beyond #out do not return stale lastOut
		const sparse = Interfacer.Signal({ [1] = "a", [3] = "c" } :: any)
		const sparseMap = Interfacer.ForValue(sparse, function(_idx, v)
			return v
		end)
		const s1 = sparseMap:Get()
		sparse:Set({ [1] = "a", [3] = "d" } :: any)
		const s2 = sparseMap:Get()
		expect(s2 ~= s1 and s2[1] == "a" and s2[3] == "d", "sparse change beyond #out returns a fresh table")
		sparseMap:Destroy()
		sparse:Destroy()

		-- 3. Fallback and non-table transitions clear cached lastOut
		const list = Interfacer.Signal({ "a" } :: any)
		const withFb = Interfacer.ForValue(list, function(_idx, v)
			return v
		end, function()
			return "empty"
		end)
		const r1 = withFb:Get()
		list:Set({})
		const fbOut = withFb:Get()
		expect(fbOut[1] == "empty", "empty list renders fallback")
		list:Set({ "a" })
		const r2 = withFb:Get()
		expect(r2 ~= r1 and r2[1] == "a", "returning from fallback produces a fresh output table")

		list:Set(nil)
		withFb:Get()
		list:Set({ "a" })
		const r3 = withFb:Get()
		expect(r3 ~= r2 and r3[1] == "a", "returning from non-table produces a fresh output table")
		withFb:Destroy()
		list:Destroy()

		-- 4. Duplicate keys shrinking unique key count still sweep removed rows
		const dupList = Interfacer.Signal({ "a", "b", "c" })
		const swept: { [string]: boolean } = {}
		const dupMap = Interfacer.ForValue(dupList, function(_idx, v)
			Interfacer.Cleanup(function()
				swept[v] = true
			end)
			return v
		end)
		dupMap:Get()
		dupList:Set({ "a", "a" })
		const dupWarns = env.warnings(function()
			dupMap:Get()
		end)
		expect(#dupWarns == 1, "duplicate values warn once")
		expect(swept.b == true and swept.c == true and not swept.a, "removed keys are swept despite duplicate entry")
		dupMap:Destroy()
		dupList:Destroy()
	end
)

test("show / showKeyed / switch · NaN keys, lastValid updates, and mid-build Destroy with ok and throw", function()
	-- 1. showKeyed NaN <-> finite key transitions in driver and value()
	const k = Interfacer.Signal(0 / 0 :: number)
	local builds = 0
	local savedVal: (() -> number)? = nil
	const keyed = Interfacer.ShowKeyed(k, function(v)
		builds += 1
		savedVal = v
		return builds
	end)
	flush()
	expect(builds == 1 and savedVal ~= nil, "showKeyed mounts initial NaN branch")

	k:Set(42)
	const heldNan = (savedVal :: () -> number)()
	expect(heldNan ~= heldNan, "value() holds NaN while activeKey is NaN and source changed to finite")
	flush()
	expect(builds == 2, "showKeyed remounts when leaving NaN for a finite key")

	k:Set(0 / 0)
	const heldFinite = (savedVal :: () -> number)()
	expect(heldFinite == 42, "value() holds finite value while activeKey is finite and source changed to NaN")
	flush()
	expect(builds == 3, "showKeyed remounts when moving from a finite key to NaN")

	k:Set(0 / 0, true)
	flush()
	expect(builds == 3, "showKeyed stays mounted across NaN -> NaN")
	keyed:Destroy()
	k:Destroy()

	-- 2. show records lastValid on initial mount, same-branch value() read, and same-branch driver flush
	const s0 = Interfacer.Signal("init" :: string?)
	local v0: (() -> string)? = nil
	const n0 = Interfacer.Show(s0, function(v)
		v0 = v
		return "ok"
	end)
	s0:Set(nil)
	expect((v0 :: () -> string)() == "init", "initial mount records lastValid before unmount")
	n0:Destroy()
	s0:Destroy()

	const s1 = Interfacer.Signal("a" :: string?)
	local v1: (() -> string)? = nil
	const n1 = Interfacer.Show(s1, function(v)
		v1 = v
		return "ok"
	end)
	flush()
	s1:Set("b")
	expect((v1 :: () -> string)() == "b", "value() reads live same-branch update before flush")
	s1:Set(nil)
	expect((v1 :: () -> string)() == "b", "value() updated lastValid before condition turned falsy")
	n1:Destroy()
	s1:Destroy()

	const s2 = Interfacer.Signal("a" :: string?)
	local v2: (() -> string)? = nil
	const n2 = Interfacer.Show(s2, function(v)
		v2 = v
		return "ok"
	end)
	flush()
	s2:Set("b")
	flush()
	s2:Set(nil)
	expect((v2 :: () -> string)() == "b", "driver updated lastValid on same-branch flush")
	n2:Destroy()
	s2:Destroy()

	-- 3. Mid-build Destroy in show and switch cleans branch when ok and does not crash when factory also throws
	const cOk = Interfacer.Signal(false)
	local okCleaned = 0
	local nOk: any = nil
	nOk = Interfacer.Show(cOk, function()
		Interfacer.Cleanup(function()
			okCleaned += 1
		end)
		nOk:Destroy()
		return "built"
	end)
	cOk:Set(true)
	flush()
	expect(okCleaned == 1 and nOk:Peek() == nil, "show mid-build Destroy cleans mounted branch and drops output")
	cOk:Destroy()

	const cErr = Interfacer.Signal(false)
	local nErr: any = nil
	nErr = Interfacer.Show(cErr, function()
		nErr:Destroy()
		error("mid-build boom")
	end)
	cErr:Set(true)
	const errWarns = env.warnings(flush)
	expect(#errWarns == 0 and nErr:Peek() == nil, "show mid-build Destroy + throw exits cleanly without warning")
	cErr:Destroy()

	const swKey = Interfacer.Signal("off")
	local swCleaned = 0
	local swOk: any = nil
	swOk = Interfacer.Switch(swKey)({
		on = function()
			Interfacer.Cleanup(function()
				swCleaned += 1
			end)
			swOk:Destroy()
			return "on"
		end,
	})
	swKey:Set("on")
	flush()
	expect(swCleaned == 1 and swOk:Peek() == nil, "switch mid-build Destroy cleans branch scope")
	swKey:Destroy()
end)

test("presence · lastValid lifecycle, stale done() isolation, mid-build Destroy, and frame-0 warnings", function()
	-- 1. lastValid updated by value() before flush, by driver on flush, and cleared on Destroy
	const u1 = Interfacer.Signal("a" :: string?)
	local pv1: (() -> string)? = nil
	const p1 = Interfacer.Presence(u1, function(_ex, _done, v)
		pv1 = v
		return "ok"
	end)
	flush()
	u1:Set("b")
	expect((pv1 :: () -> string)() == "b", "presence value() returns live truthy value before flush")
	u1:Set(nil)
	expect((pv1 :: () -> string)() == "b", "presence value() updated lastValid before falsy transition")
	p1:Destroy()
	u1:Destroy()

	const u2 = Interfacer.Signal("a" :: string?)
	local pv2: (() -> string)? = nil
	const p2 = Interfacer.Presence(u2, function(_ex, _done, v)
		pv2 = v
		return "ok"
	end)
	flush()
	u2:Set("b")
	flush()
	u2:Set(nil)
	expect((pv2 :: () -> string)() == "b", "presence driver updated lastValid on truthy flush")
	p2:Destroy()
	expect((pv2 :: () -> string)() == nil, "presence Destroy clears lastValid")
	u2:Destroy()

	-- 2. Stale done() from an earlier mount cannot unmount a newer exiting mount
	const vis = Interfacer.Signal(true)
	local mountNum = 0
	local done1: (() -> ())? = nil
	local done2: (() -> ())? = nil
	const pStale = Interfacer.Presence(vis, function(_ex, done)
		mountNum += 1
		if mountNum == 1 then
			done1 = done
		else
			done2 = done
		end
		return `mount{mountNum}`
	end)
	flush()
	vis:Set(false)
	flush()
	assert(done1 ~= nil, "expected first presence done callback")
	done1()
	flush()
	expect(pStale() == nil, "first mount unmounts on its own done()")

	vis:Set(true)
	flush()
	expect(pStale() == "mount2", "second mount active")
	vis:Set(false)
	flush()
	done1()
	flush()
	expect(pStale() == "mount2", "stale done() from prior mount is ignored while second mount exits")
	assert(done2 ~= nil, "expected second presence done callback")
	done2()
	flush()
	expect(pStale() == nil, "second mount unmounts on its own done()")
	pStale:Destroy()
	vis:Destroy()

	-- 3. Mid-build Destroy cleans exit node & branch on ok, and does not crash on throw
	const visOk = Interfacer.Signal(false)
	local exitCleaned = 0
	local branchCleaned = 0
	local pOk: any = nil
	pOk = Interfacer.Presence(visOk, function(exiting)
		exiting:OnDestroy(function()
			exitCleaned += 1
		end)
		Interfacer.Cleanup(function()
			branchCleaned += 1
		end)
		pOk:Destroy()
		return "built"
	end)
	visOk:Set(true)
	flush()
	expect(
		exitCleaned == 1 and branchCleaned == 1 and pOk:Peek() == nil,
		"presence mid-build Destroy cleans exit and branch"
	)
	visOk:Destroy()

	const visErr = Interfacer.Signal(false)
	local pErr: any = nil
	pErr = Interfacer.Presence(visErr, function()
		pErr:Destroy()
		error("presence mid-destroy boom")
	end)
	visErr:Set(true)
	const errWarns = env.warnings(flush)
	expect(#errWarns == 0 and pErr:Peek() == nil, "presence mid-build Destroy + throw exits cleanly without warning")
	visErr:Destroy()

	-- 4. Frame-0 mount warns only when initial mount throws
	local pGood: any = nil
	const goodWarns = env.warnings(function()
		pGood = Interfacer.Presence(true, function()
			return "ok"
		end)
	end)
	expect(#goodWarns == 0 and pGood() == "ok", "healthy frame-0 presence mount emits no warning")
	pGood:Destroy()

	local pBad: any = nil
	const badWarns = env.warnings(function()
		pBad = Interfacer.Presence(true, function()
			error("presence frame0 boom")
		end)
	end)
	expect(#badWarns == 1 and pBad() == nil, "throwing frame-0 presence mount warns once and yields nil")
	pBad:Destroy()
end)

test(
	"selector · NaN transitions, force-write short-circuit, destroyed message, and sweep threshold scaling",
	function()
		-- 1. Default selector handles 1 -> NaN -> 1 and ignores equal force-write
		const src = Interfacer.Signal(1 :: number)
		const sel = Interfacer.Selector(src)
		local runs = 0
		local matched = false
		const eff = Interfacer.Effect(function()
			runs += 1
			matched = sel:Get(1)
		end)
		flush()
		expect(matched and runs == 1, "initial selector match")

		src:Set(1, true)
		flush()
		expect(matched and runs == 1, "force-writing the same selected value does not notify key observers")

		src:Set(0 / 0)
		flush()
		expect(not matched, "transitioning from finite key to NaN deselects finite key")

		src:Set(1)
		flush()
		expect(matched, "transitioning from NaN to finite key selects finite key")

		eff:Destroy()
		sel:Destroy()
		const okRead, errRead = pcall(function()
			sel:Get(1)
		end)
		expect(
			not okRead and string.find(tostring(errRead), "Cannot read a destroyed selector", 1, true) ~= nil,
			"reading a destroyed selector raises the explicit destroyed-selector error"
		)
		src:Destroy()

		-- 2. Sweep removes unobserved key nodes and scales next threshold to math.max(32, 2 * liveCount)
		const src2 = Interfacer.Signal(0)
		local eqCalls = 0
		const sel2 = Interfacer.Selector(src2, function(a, b)
			eqCalls += 1
			return a == b
		end)
		const liveEffects: { any } = {}
		const tempEffects: { any } = {}
		for i = 1, 20 do
			table.insert(
				liveEffects,
				Interfacer.Effect(function()
					const _ = sel2:Get(i)
				end)
			)
		end
		for i = 21, 32 do
			table.insert(
				tempEffects,
				Interfacer.Effect(function()
					const _ = sel2:Get(i)
				end)
			)
		end
		flush()
		for _, e in tempEffects do
			e:Destroy()
		end
		table.clear(tempEffects)

		-- 33rd key sees _count == SWEEP_MIN (32) and triggers sweep #1 leaving 21 live keys -> _sweepAt = max(32, 42) = 42
		table.insert(
			liveEffects,
			Interfacer.Effect(function()
				const _ = sel2:Get(33)
			end)
		)
		flush()
		eqCalls = 0
		src2:Set(1)
		flush()
		expect(eqCalls == 21, `sweep #1 removed unobserved entries, expected 21 equals calls, got {eqCalls}`)

		-- Add 15 temp keys (total count 36 >= 32, < 42), dispose them, add 1 live key (count 37 < 42): must NOT sweep yet
		for i = 101, 115 do
			table.insert(
				tempEffects,
				Interfacer.Effect(function()
					const _ = sel2:Get(i)
				end)
			)
		end
		flush()
		for _, e in tempEffects do
			e:Destroy()
		end
		table.clear(tempEffects)
		table.insert(
			liveEffects,
			Interfacer.Effect(function()
				const _ = sel2:Get(116)
			end)
		)
		flush()
		eqCalls = 0
		src2:Set(2)
		flush()
		expect(eqCalls == 37, `sweep threshold scales to 2 * liveCount (42), expected 37 equals calls, got {eqCalls}`)

		-- Add 5 more temp keys (reaches 42), dispose them, add 1 live key (sees 42 >= 42) -> sweep #2 leaves 23 live keys
		for i = 121, 125 do
			table.insert(
				tempEffects,
				Interfacer.Effect(function()
					const _ = sel2:Get(i)
				end)
			)
		end
		flush()
		for _, e in tempEffects do
			e:Destroy()
		end
		table.clear(tempEffects)
		table.insert(
			liveEffects,
			Interfacer.Effect(function()
				const _ = sel2:Get(126)
			end)
		)
		flush()
		eqCalls = 0
		src2:Set(3)
		flush()
		expect(eqCalls == 23, `sweep #2 triggers at scaled threshold, expected 23 equals calls, got {eqCalls}`)

		for _, e in liveEffects do
			e:Destroy()
		end
		sel2:Destroy()
		src2:Destroy()
	end
)

test(
	"conditional & list · branches, rows, fallbacks, and Interfacer.Here inherit creation-site context and isolate root",
	function()
		const Theme = Interfacer.Context("default")
		const cond = Interfacer.Signal(true)
		const keySig = Interfacer.Signal("a")
		const presSig = Interfacer.Signal(true)
		const rowsSig = Interfacer.Signal({ { Id = 1 } })

		local showCtx, showHereCtx = "", ""
		local keyedCtx = ""
		local switchCtx = ""
		local presCtx = ""
		local rowCtx, rowHereCtx, fallbackCtx = "", "", ""

		const rootScope = Interfacer.Scope(function()
			Theme:Provide("light", function()
				Interfacer.Show(cond, function()
					showCtx = Theme:Get()
					const runHere = Interfacer.Here()
					runHere(function()
						showHereCtx = Theme:Get()
					end)
					return showCtx
				end, function()
					showCtx = Theme:Get() .. ":falsy"
					return showCtx
				end)

				Interfacer.ShowKeyed(keySig, function()
					keyedCtx = Theme:Get()
					return keyedCtx
				end)

				Interfacer.Switch(keySig)({
					a = function()
						switchCtx = Theme:Get()
						return switchCtx
					end,
					[Interfacer.Otherwise] = function()
						switchCtx = Theme:Get() .. ":other"
						return switchCtx
					end,
				})

				Interfacer.Presence(presSig, function(_exiting, done)
					presCtx = Theme:Get()
					Interfacer.Cleanup(done)
					return presCtx
				end)

				const mapped = Interfacer.ForKey(rowsSig, function(r)
					return r.Id
				end, function(_idx, _item)
					rowCtx = Theme:Get()
					const runHere = Interfacer.Here()
					runHere(function()
						rowHereCtx = Theme:Get()
					end)
					return rowCtx
				end, function()
					fallbackCtx = Theme:Get()
					return fallbackCtx
				end)
				mapped:Peek()
			end)
		end)

		expect(
			showCtx == "light"
				and showHereCtx == "light"
				and keyedCtx == "light"
				and switchCtx == "light"
				and presCtx == "light",
			"initial branches inherit provided creation-site context"
		)
		expect(
			rowCtx == "light" and rowHereCtx == "light",
			"initial forKey row and Interfacer.Here() inherit creation-site context"
		)

		-- Updates outside provide still restore creation-site context
		cond:Set(false)
		keySig:Set("b")
		rowsSig:Set({})
		flush()
		expect(
			showCtx == "light:falsy" and keyedCtx == "light" and switchCtx == "light:other",
			"re-mounted branches outside provide retain creation-site context"
		)

		-- Re-evaluate mapped for empty fallback and new row outside provide
		const rootForSig = Interfacer.Signal({ { Id = 1 } })
		local rootShowCtx, rootRowCtx = "", ""
		const rootShowCond = Interfacer.Signal(true)
		const rootShow = Interfacer.Show(rootShowCond, function()
			rootShowCtx = Theme:Get()
			return rootShowCtx
		end)
		const rootRows = Interfacer.ForKey(rootForSig, function(r)
			return r.Id
		end, function()
			rootRowCtx = Theme:Get()
			return rootRowCtx
		end)
		Theme:Provide("leak", function()
			rootShowCond:Set(false)
			flush()
			rootShowCond:Set(true)
			flush()
			rootForSig:Set({ { Id = 2 } })
			rootRows:Peek()
		end)
		expect(
			rootShowCtx == "default" and rootRowCtx == "default",
			"root-created conditionals and for* stay isolated from unrelated outer provide"
		)

		-- Verify empty fallback of provided forKey inherited "light"
		const provRows = Interfacer.Signal({} :: { { Id: number } })
		local provFallbackCtx = ""
		const provList = Theme:Provide("solar", function()
			return Interfacer.ForKey(provRows, function(r)
				return r.Id
			end, function()
				return "row"
			end, function()
				provFallbackCtx = Theme:Get()
				return provFallbackCtx
			end)
		end)
		provList:Peek()
		expect(provFallbackCtx == "solar", "forKey empty fallback inherits creation-site context")

		provList:Destroy()
		rootShow:Destroy()
		rootRows:Destroy()
		rootScope:Destroy()
	end
)

test(
	"forKey / forValue / forIndex · react to Store.move, in-place replacement, same-length reconcile, and dict stores",
	function()
		const Store = Interfacer.Store

		-- 1. forKey on a store array: move, in-place replacement, same-length reconcile, untracked keyOf/mapFn
		const keyStore = Interfacer.CreateStore({
			Items = {
				{ Id = "a", Label = "A" },
				{ Id = "b", Label = "B" },
				{ Id = "c", Label = "C" },
			},
		})
		const noise = Interfacer.Signal(0)
		local keyBuilds = 0
		const keyMapped = Interfacer.ForKey(keyStore.Items, function(item)
			const _ = noise()
			return item.Id
		end, function(idx, item)
			const _ = noise()
			keyBuilds += 1
			return { idx = idx, Item = item }
		end)

		const r0 = keyMapped()
		expect(
			#r0 == 3 and r0[1].Item().Id == "a" and r0[2].Item().Id == "b" and r0[3].Item().Id == "c" and keyBuilds == 3,
			"forKey initial seed from store array"
		)

		-- Store.move reorders same-length array without recreating rows
		Store.Move(keyStore.Items, 1, 3)
		const r1 = keyMapped()
		expect(
			#r1 == 3 and r1[1].Item().Id == "b" and r1[2].Item().Id == "c" and r1[3].Item().Id == "a",
			"forKey reacts to Store.move"
		)
		expect(
			r1[1].idx() == 1 and r1[3].idx() == 3 and keyBuilds == 3,
			"forKey updates indices in place on Store.move"
		)

		-- In-place array index replacement (same length)
		keyStore.Items[2] = { Id = "d", Label = "D" }
		const r2 = keyMapped()
		expect(
			#r2 == 3 and r2[1].Item().Id == "b" and r2[2].Item().Id == "d" and r2[3].Item().Id == "a" and keyBuilds == 4,
			"forKey reacts to in-place s.items[i] = newItem"
		)

		-- Same-length Store.reconcile
		Store.Reconcile(keyStore.Items, {
			{ Id = "a", Label = "A2" },
			{ Id = "b", Label = "B2" },
			{ Id = "e", Label = "E2" },
		}, "Id")
		const r3 = keyMapped()
		expect(
			#r3 == 3 and r3[1].Item().Id == "a" and r3[2].Item().Id == "b" and r3[3].Item().Id == "e" and keyBuilds == 5,
			"forKey reacts to same-length Store.reconcile"
		)

		-- keyOf / mapFn remain untracked
		local outerRuns = 0
		const watchEff = Interfacer.Effect(function()
			keyMapped()
			outerRuns += 1
		end)
		flush()
		noise:Set(1)
		flush()
		expect(outerRuns == 1, "keyOf and mapFn remain untracked during store rebuild")
		watchEff:Destroy()
		keyMapped:Destroy()
		noise:Destroy()
		Store.Destroy(keyStore)

		-- 2. forValue on a store array: move, in-place replacement, same-length reconcile
		const valStore = Interfacer.CreateStore({
			Items = { "x", "y", "z" },
		})
		local valBuilds = 0
		const valMapped = Interfacer.ForValue(valStore.Items, function(idx, val)
			valBuilds += 1
			return { idx = idx, Val = val }
		end)
		const v0 = valMapped()
		expect(#v0 == 3 and v0[1].Val == "x" and v0[3].Val == "z" and valBuilds == 3, "forValue initial seed")

		Store.Move(valStore.Items, 3, 1)
		const v1 = valMapped()
		expect(
			v1[1].Val == "z" and v1[2].Val == "x" and v1[3].Val == "y" and v1[1].idx() == 1 and valBuilds == 3,
			"forValue reacts to Store.move without rebuilding rows"
		)

		valStore.Items[2] = "w"
		const v2 = valMapped()
		expect(
			v2[1].Val == "z" and v2[2].Val == "w" and v2[3].Val == "y" and valBuilds == 4,
			"forValue reacts to in-place replacement"
		)

		Store.Reconcile(valStore.Items, { "y", "z", "q" })
		const v3 = valMapped()
		expect(
			v3[1].Val == "y" and v3[2].Val == "z" and v3[3].Val == "q" and valBuilds == 5,
			"forValue reacts to same-length Store.reconcile"
		)
		valMapped:Destroy()
		Store.Destroy(valStore)

		-- 3. forIndex on a store array: move, in-place replacement, same-length reconcile
		const idxStore = Interfacer.CreateStore({
			Items = { 10, 20, 30 },
		})
		local idxBuilds = 0
		const idxMapped = Interfacer.ForIndex(idxStore.Items, function(i, item)
			idxBuilds += 1
			return { Index = i, Item = item }
		end)
		const i0 = idxMapped()
		expect(
			i0[1].Item() == 10 and i0[2].Item() == 20 and i0[3].Item() == 30 and idxBuilds == 3,
			"forIndex initial seed"
		)

		Store.Move(idxStore.Items, 1, 3)
		const i1 = idxMapped()
		expect(
			i1[1].Item() == 20 and i1[2].Item() == 30 and i1[3].Item() == 10 and idxBuilds == 3,
			"forIndex reacts to Store.move"
		)

		idxStore.Items[2] = 99
		const i2 = idxMapped()
		expect(i2[2].Item() == 99 and idxBuilds == 3, "forIndex reacts to in-place replacement")

		Store.Reconcile(idxStore.Items, { 100, 200, 300 })
		const i3 = idxMapped()
		expect(
			i3[1].Item() == 100 and i3[2].Item() == 200 and i3[3].Item() == 300,
			"forIndex reacts to same-length Store.reconcile"
		)
		idxMapped:Destroy()
		Store.Destroy(idxStore)

		-- 4. Dictionary-store mutations across forKey, forValue, and forIndex
		const dictStore = Interfacer.CreateStore({ a = "alpha", b = "beta" } :: { [string]: string })
		const dictKey = Interfacer.ForKey(dictStore, function(v)
			return v
		end, function(k, v)
			return { k = k, v = v }
		end)
		const dictVal = Interfacer.ForValue(dictStore, function(k, v)
			return { k = k, v = v }
		end)
		const dictIdx = Interfacer.ForIndex(dictStore, function(k, v)
			return { k = k, v = v }
		end)

		expect(
			dictKey().a.v() == "alpha" and dictVal().b.v == "beta" and dictIdx().a.v() == "alpha",
			"dict store initial map"
		)

		dictStore.c = "gamma"
		expect(
			dictKey().c.v() == "gamma" and dictVal().c.v == "gamma" and dictIdx().c.v() == "gamma",
			"dict store addition propagates to forKey, forValue, and forIndex"
		)

		dictStore.a = "ALPHA"
		expect(
			dictKey().a.v() == "ALPHA" and dictVal().a.v == "ALPHA" and dictIdx().a.v() == "ALPHA",
			"dict store update propagates to forKey, forValue, and forIndex"
		)

		dictStore.b = nil :: any
		expect(
			dictKey().b == nil and dictVal().b == nil and dictIdx().b == nil,
			"dict store deletion propagates to forKey, forValue, and forIndex"
		)

		dictKey:Destroy()
		dictVal:Destroy()
		dictIdx:Destroy()
		Store.Destroy(dictStore)

		-- 5. Custom __iter is invoked once per rebuild (not duplicated)
		local iterCalls = 0
		const iterTick = Interfacer.Signal(0)
		const customIter = setmetatable({ "one", "two" }, {
			__iter = function(self)
				iterTick()
				iterCalls += 1
				return next, self, nil
			end,
		})
		const customMapped = Interfacer.ForIndex(customIter, function(_, v)
			return v
		end)
		expect(#customMapped() == 2 and iterCalls == 1, "custom __iter runs exactly once on initial build")
		iterTick:Set(1)
		expect(#customMapped() == 2 and iterCalls == 2, "custom __iter runs exactly once on reactive rebuild")
		customMapped:Destroy()
		iterTick:Destroy()
	end
)

test("selector · custom equals never receives internal UNSET sentinel after errored source", function()
	const boom = Interfacer.Signal(true)
	const src = Interfacer.Computed(function(): number
		if boom() then
			error("boom", 0)
		end
		return 42
	end)
	local sawTable = false
	const sel = Interfacer.Selector(src, function(a: number, b: number): boolean
		if type(a) == "table" then
			sawTable = true
		end
		return a == b
	end)
	local res = true
	env.warnings(function()
		Interfacer.Flush()
		res = sel(42)
	end)
	expect(not sawTable and res == false, "custom equals must not receive internal UNSET table")
	sel:Destroy()
	src:Destroy()
	boom:Destroy()
end)
