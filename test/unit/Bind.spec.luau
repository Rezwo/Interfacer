--!nonstrict
const env = if game ~= nil
	then require(game:GetService("ReplicatedStorage"):WaitForChild("Interfacer.lib"):WaitForChild("env")) :: any
	else require("../lib/env") :: any
const Interfacer, sert, IS_ROBLOX = env.Interfacer, env.sert, env.IS_ROBLOX

const test = sert.test
const expect = sert
const settle = env.settle
const Instance = env.Instance
const workspace = env.workspace
const Bind = if IS_ROBLOX
	then require((game :: any).ReplicatedStorage.Interfacer.Bind) :: any
	else require("../../src/Bind") :: any
const expectError = sert.throws
const flush = Interfacer.Flush

test("property, attr, tag · follow a property, attribute, and tag, and stop when destroyed", function()
	const box = Instance.new("TextBox")
	box.Text = "a"
	box:SetAttribute("Health", 10)
	const text = Interfacer.Property(box, "Text")
	const health = Interfacer.Attribute(box, "Health")
	const terse = Interfacer(box, "Text")
	expect(text:Get() == "a" and terse:Get() == "a" and health:Get() == 10, "seeded from the instance")
	box.Text = "b"
	box:SetAttribute("Health", 5)
	settle()
	expect(text:Get() == "b" and terse:Get() == "b" and health:Get() == 5, "follows changes")
	text:Destroy()
	health:Destroy()
	box.Text = "c"
	box:SetAttribute("Health", 1)
	settle()
	expect(text:Peek() ~= "c" and health:Peek() ~= 1 and terse:Get() == "c", "a destroyed node stops following")
	terse:Destroy()
	box:Destroy()
end)

test("tag · follows an instance tag reactively via Interfacer.Tag(instance, tag)", function()
	const frame = Instance.new("Frame")
	const other = Instance.new("Frame")
	frame:AddTag("PreExisting")
	frame.Parent = workspace
	other.Parent = workspace

	const hasEnemy = Interfacer.Tag(frame, "Enemy")
	const hasEnemy2 = Interfacer.Tag(frame, "Enemy")
	const hasPre = Interfacer.Tag(frame, "PreExisting")
	expect(hasEnemy:Get() == false and hasEnemy2:Get() == false, "seeded with false when tag is absent")
	expect(hasPre:Get() == true, "seeded with true when tag is already present")

	other:AddTag("Enemy")
	settle()
	expect(hasEnemy:Get() == false and hasEnemy2:Get() == false, "tag added to another instance is ignored")

	frame:AddTag("Enemy")
	settle()
	expect(hasEnemy:Get() == true and hasEnemy2:Get() == true, "updates to true when tag is added")

	frame.Parent = nil
	settle()
	expect(hasEnemy:Get() == true, "unparenting an instance does not falsely clear its Interfacer.Tag node")
	frame.Parent = workspace

	frame:RemoveTag("Enemy")
	settle()
	expect(hasEnemy:Get() == false and hasEnemy2:Get() == false, "updates to false when tag is removed")

	hasEnemy:Destroy()
	frame:AddTag("Enemy")
	settle()
	expect(hasEnemy:Get() == nil and hasEnemy2:Get() == true, "destroyed tag node stops following")

	hasEnemy2:Destroy()
	hasPre:Destroy()
	other:Destroy()
	frame:Destroy()

	const doomed = Instance.new("Frame")
	doomed.Parent = workspace
	const doomedTag = Interfacer.Tag(doomed, "Enemy")
	expect(doomedTag:Get() == false, "seeded before instance destroy")
	const cs = env.Compat.services.CollectionService
	const addedBefore = cs:GetInstanceAddedSignal("Enemy"):connections()
	doomed:Destroy()
	expect(
		cs:GetInstanceAddedSignal("Enemy"):connections() < addedBefore,
		"destroying instance disconnects CollectionService tag listeners"
	)
	doomedTag:Destroy()
end)

test("property, attr, tag & call · reject non-Instance, missing property, non-string or empty names", function()
	expectError(function()
		Interfacer.Property({} :: any, "Text")
	end, "expects an Instance")
	expectError(function()
		Interfacer(123, "Name")
	end, "only an Instance takes a property name")

	const box = Instance.new("TextBox")
	expectError(function()
		Interfacer(box)
	end, "expects a property")
	expectError(function()
		Interfacer(box, true)
	end, "expects a property")
	expectError(function()
		Interfacer.Property(box, 5 :: any)
	end, "expects a property")
	expectError(function()
		Interfacer.Attribute(box, "")
	end, "attribute name cannot be empty")
	expectError(function()
		Interfacer.Attribute(box, 5 :: any)
	end, "expects an attribute name string")
	expectError(function()
		Interfacer.Tag(box, "")
	end, "tag name cannot be empty")
	expectError(function()
		Interfacer.Tag(box, 5 :: any)
	end, "expects a tag name string")
	box:Destroy()
end)

test("bind.to · a failing write is warned and the remaining bindings still apply", function()
	const holder = Instance.new("ObjectValue")
	holder.Name = "Holder"
	const label = Instance.new("TextLabel")
	const v = Interfacer(nil :: any)
	Bind.To(v, holder, "Value")
	Bind.To(v, label, "Tint", true)

	const red = env.Color3.new(1, 0, 0)
	const warned = env.warnings(function()
		v:Set(red)
		flush()
	end)
	expect(#warned >= 1, "the failing write warned")
	expect(
		string.find(warned[1], 'failed to set property "Value" of Holder', 1, true) ~= nil,
		`with the instance and key: {warned[1]}`
	)
	expect(label:GetAttribute("Tint") == red, "the other write applied")

	const target = Instance.new("Folder")
	v:Set(target)
	flush()
	expect(holder.Value == target, "binding keeps working after a failed write")

	holder:Destroy()
	label:Destroy()
	target:Destroy()
end)

test("bind.children · a stale disconnect doesn't sever the live binding, to another parent or the same one", function()
	for _, same in { false, true } do
		const screen = Instance.new("ScreenGui")
		const parentA = Instance.new("Frame")
		parentA.Parent = screen
		const parentB = if same then parentA else Instance.new("Frame")
		parentB.Parent = screen

		const c1 = Instance.new("Frame")
		const node = Interfacer.Signal(c1)
		const discA = Bind.Children(node, parentA)
		const discB = Bind.Children(node, parentB)
		expect(c1.Parent == parentB, "rebound")

		discA()
		const c2 = Instance.new("Frame")
		node:Set(c2)
		flush()
		expect(c2.Parent == parentB, `the live binding survives the stale unbind (same parent: {same})`)

		discB()
		const c3 = Instance.new("Frame")
		node:Set(c3)
		flush()
		expect(c3.Parent == nil and c2.Parent == nil, `the current unbind still works (same parent: {same})`)
		screen:Destroy()
	end
end)

test("bind.to · a shared node keeps writing after the first binding's scope dies", function()
	const node = Interfacer.Signal("one")
	const first, second = Instance.new("StringValue"), Instance.new("StringValue")
	const scopeA = Interfacer.Scope(function()
		Bind.To(node, first, "Value")
	end)
	Bind.To(node, second, "Value")

	node:Set("two")
	flush()
	expect(second.Value == "two", "binding written while scopeA is alive")

	scopeA:Destroy()
	node:Set("three")
	flush()
	expect(second.Value == "three", "surviving binding still written after scopeA dies")
	first:Destroy()
	second:Destroy()
end)

test("bind.children · re-parenting before a change flushes doesn't leak old children", function()
	const screen = Instance.new("ScreenGui")
	const A = Instance.new("Frame")
	A.Name = "A"
	A.Parent = screen
	const B = Instance.new("Frame")
	B.Name = "B"
	B.Parent = screen

	const c1 = Instance.new("Frame")
	const c2 = Instance.new("Frame")
	const node = Interfacer.Signal(c1)

	Bind.Children(node, A)
	expect(c1.Parent == A, "c1 parented under A")

	node:Set(c2)
	Bind.Children(node, B)

	expect(c2.Parent == B, "c2 parented under B")
	expect(c1.Parent == nil, "stale c1 is not left behind under A")
	flush()
	screen:Destroy()
end)

test("bind.children · mounting a nested node doesn't subscribe the code that built the parent", function()
	const first, second = Instance.new("Frame"), Instance.new("Frame")
	const inner = Interfacer.Signal(first)
	const children = Interfacer.Signal({ inner })
	local builds, frame = 0, nil
	const s = Interfacer.Scope(function()
		Interfacer.Effect(function()
			builds += 1
			frame = Interfacer.New("Frame")({ children })
		end)
	end)
	flush()
	expect(builds == 1 and first.Parent == frame, "built once, with the nested node's child mounted")
	inner:Set(second)
	flush()
	expect(builds == 1, `the effect that built the frame didn't re-run: {builds} builds`)
	expect(second.Parent == frame and first.Parent == nil, "the binding itself still follows the nested node")
	s:Destroy()
	first:Destroy()
	second:Destroy()
end)

test("bind · a property that fills a cache it read shows what it filled", function()
	const key = Interfacer.Signal("a")
	const function lookup(): () -> string
		const cache = Interfacer.Signal({})
		return function(): string
			const k = key:Get()
			const hit = cache:Get()[k]
			if hit then
				return hit
			end
			env.Task.Spawn(function()
				const current = cache:Peek()
				const filled = table.clone(current)
				filled[k] = string.upper(k)
				cache:Set(filled)
			end)
			return "..."
		end
	end
	local byFunction, byComputed
	const scope = Interfacer.Scope(function()
		byFunction = Interfacer.New("TextLabel")({ Text = lookup() })
		byComputed = Interfacer.New("TextLabel")({ Text = Interfacer.Computed(lookup()) })
	end)
	flush()
	expect(byFunction.Text == "A", `a bound function shows the first answer, not {byFunction.Text}`)
	expect(byComputed.Text == "A", `a bound computed shows the first answer, not {byComputed.Text}`)
	key:Set("b")
	flush()
	expect(byFunction.Text == "B" and byComputed.Text == "B", `and the next: {byFunction.Text}, {byComputed.Text}`)
	scope:Destroy()
end)

test("model · isModel and modelNode recognise a model; Interfacer.Model rejects a non-node", function()
	const node = Interfacer("text")
	const model = Interfacer.Model(node)
	expect(Interfacer.IsModel(model) and Interfacer.ModelNode(model) == node, "a model and its node")
	expect(not Interfacer.IsModel(node) and Interfacer.ModelNode(node) == nil, "a node is not a model")
	expect(not Interfacer.IsModel("text") and Interfacer.ModelNode(nil) == nil, "nor is a plain value")
	expectError(function()
		Interfacer.Model("not a node")
	end, "expects a reactive node")
end)

test("bind · late Bind.children attachment, model destroy pruning, and untracked initial Bind.to write", function()
	const inner = Interfacer.Signal(Interfacer.New("Frame")({ Name = "First" }))
	const outer = Interfacer.Signal({ inner })
	const p1 = Interfacer.New("Folder")({})
	const p2 = Interfacer.New("Folder")({})

	const scope1 = Interfacer.Scope(function()
		Interfacer.Edit(p1)({ outer })
	end)
	flush()
	expect(p1:FindFirstChild("First") ~= nil, "p1 received initial nested child")

	const scope2 = Interfacer.Scope(function()
		Interfacer.Edit(p2)({ outer })
	end)
	flush()

	const second = Interfacer.New("Frame")({ Name = "Second" })
	inner:Set(second)
	flush()
	expect(p2:FindFirstChild("Second") ~= nil, "p2 tracks inner child node even when attached after outer flushed")
	scope1:Destroy()
	scope2:Destroy()
	p1:Destroy()
	p2:Destroy()

	const shared = Interfacer.Signal("hello")
	const sharedTag = Interfacer.Signal(true)
	const boxA = Interfacer.New("TextBox")({ Text = Interfacer.Model(shared), Interfacer.Tag("Active", Interfacer.Model(sharedTag)) })
	const boxB = Interfacer.New("TextBox")({ Text = Interfacer.Model(shared), Interfacer.Tag("Active", Interfacer.Model(sharedTag)) })
	boxA:Destroy()
	boxB:Destroy()
	const afterCount = if (shared :: any)[1].Destroys then #(shared :: any)[1].Destroys else 0
	const afterTagCount = if (sharedTag :: any)[1].Destroys then #(sharedTag :: any)[1].Destroys else 0
	expect(
		afterCount == 0 and afterTagCount == 0,
		`destroying model-bound instances prunes node destroys: {afterCount}/{afterTagCount}`
	)
	shared:Destroy()
	sharedTag:Destroy()

	const source = Interfacer.Signal("init")
	const outerTrigger = Interfacer.Signal(0)
	local outerRuns = 0
	const frame = Interfacer.New("Frame")({})
	const listenerScope = Interfacer.Scope(function()
		const propNode = Interfacer.Property(frame, "Name")
		Interfacer.Effect(function()
			propNode()
		end)
	end)
	flush()
	const ownerScope = Interfacer.Scope(function()
		Interfacer.Effect(function()
			outerRuns += 1
			outerTrigger()
			Interfacer.Edit(frame)({ Name = source })
		end)
	end)
	flush()
	expect(
		outerRuns == 1 and frame.Name == "init",
		"initial synchronous Bind.to write does not re-trigger enclosing effect"
	)
	ownerScope:Destroy()
	listenerScope:Destroy()
	frame:Destroy()
end)

const function syncMountedChildren(sut: any, mountedIds: { number })
	for _, c in sut.pool do
		c.Parent = nil
		c.LayoutOrder = 0
	end
	const list = {}
	for _, id in mountedIds do
		table.insert(list, sut.pool[id])
	end
	sut.childrenSig:Set(list)
	flush()
end

local pendingBindState: any = nil
sert.model("bind · dynamic DOM hierarchy and two-way Interfacer.Property/Interfacer.Model binding reconciliation", {
	init = function()
		const state = {
			mounted = {} :: { number },
			Text = "t0",
			score = 10,
			Active = false,
		}
		pendingBindState = state
		return state
	end,
	setup = function()
		const state = pendingBindState
		pendingBindState = nil
		const textSig = Interfacer.Signal("t0")
		const attrSig = Interfacer.Signal(10)
		const tagSig = Interfacer.Signal(false)
		const childrenSig = Interfacer.Signal({} :: { any })

		const pool = {
			Interfacer.New("Frame")({ Name = "Child1" }),
			Interfacer.New("Frame")({ Name = "Child2" }),
			Interfacer.New("Frame")({ Name = "Child3" }),
			Interfacer.New("Frame")({ Name = "Child4" }),
		}

		local host, propText, propAttr, propTag
		const scope = Interfacer.Scope(function()
			host = Interfacer.New("TextBox")({
				Name = "BindHost",
				Parent = workspace,
				Text = Interfacer.Model(textSig),
				Interfacer.Attribute("Score", Interfacer.Model(attrSig)),
				Interfacer.Tag("Active", Interfacer.Model(tagSig)),
				childrenSig,
			})
			propText = Interfacer.Property(host, "Text")
			propAttr = Interfacer.Attribute(host, "Score")
			propTag = Interfacer.Tag(host, "Active")
		end)
		flush()
		settle()

		return {
			State = state,
			Scope = scope,
			host = host,
			pool = pool,
			childrenSig = childrenSig,
			textSig = textSig,
			attrSig = attrSig,
			tagSig = tagSig,
			propText = propText,
			propAttr = propAttr,
			propTag = propTag,
		}
	end,
	teardown = function(sut)
		sut.Scope:Destroy()
		for _, c in sut.pool do
			c:Destroy()
		end
		sut.host:Destroy()
		flush()
		sert.eq(env.idle(Interfacer), nil, "zero-leak reactive state on teardown")
		sert.eq(env.drained(Interfacer), nil, "zero pending effects on teardown")
	end,
	commands = {
		MountChild = {
			weight = 3,
			gen = function(_state, g)
				return g:int(1, 4)
			end,
			run = function(sut, id)
				const state = sut.State
				if table.find(state.mounted, id) ~= nil then
					return
				end
				const nextIds = table.clone(state.mounted)
				table.insert(nextIds, id)
				syncMountedChildren(sut, nextIds)
			end,
			next = function(state, id)
				if table.find(state.mounted, id) == nil then
					table.insert(state.mounted, id)
				end
			end,
		},
		UnmountChild = {
			weight = 2,
			gen = function(_state, g)
				return g:int(1, 4)
			end,
			run = function(sut, id)
				const state = sut.State
				const idx = table.find(state.mounted, id)
				if idx == nil then
					return
				end
				const nextIds = table.clone(state.mounted)
				table.remove(nextIds, idx)
				syncMountedChildren(sut, nextIds)
			end,
			next = function(state, id)
				const idx = table.find(state.mounted, id)
				if idx ~= nil then
					table.remove(state.mounted, idx)
				end
			end,
		},
		ReorderChildren = {
			weight = 2,
			run = function(sut)
				const state = sut.State
				if #state.mounted < 2 then
					return
				end
				const nextIds = {}
				for i = #state.mounted, 1, -1 do
					table.insert(nextIds, state.mounted[i])
				end
				syncMountedChildren(sut, nextIds)
			end,
			next = function(state)
				if #state.mounted < 2 then
					return
				end
				const rev = {}
				for i = #state.mounted, 1, -1 do
					table.insert(rev, state.mounted[i])
				end
				state.mounted = rev
			end,
		},
		WriteSignalProp = {
			weight = 2,
			gen = function(_state, g)
				return `sig_{g:int(1, 20)}`
			end,
			run = function(sut, val)
				sut.textSig:Set(val)
				flush()
			end,
			next = function(state, val)
				state.Text = val
			end,
		},
		MutateInstanceProp = {
			weight = 2,
			gen = function(_state, g)
				return `inst_{g:int(1, 20)}`
			end,
			run = function(sut, val)
				sut.host.Text = val
				settle()
				flush()
			end,
			next = function(state, val)
				state.Text = val
			end,
		},
		MutateAttribute = {
			weight = 2,
			gen = function(_state, g)
				return { score = g:int(1, 50), viaInstance = g:bool() }
			end,
			run = function(sut, arg)
				if arg.viaInstance then
					sut.host:SetAttribute("Score", arg.score)
					settle()
				else
					sut.attrSig:Set(arg.score)
				end
				flush()
			end,
			next = function(state, arg)
				state.score = arg.score
			end,
		},
		ToggleTag = {
			weight = 2,
			gen = function(_state, g)
				return { Active = g:bool(), viaInstance = g:bool() }
			end,
			run = function(sut, arg)
				if arg.viaInstance then
					if arg.Active then
						sut.host:AddTag("Active")
					else
						sut.host:RemoveTag("Active")
					end
				else
					sut.tagSig:Set(arg.Active)
					flush()
				end
				settle()
				flush()
			end,
			next = function(state, arg)
				state.Active = arg.Active
			end,
		},
	},
	invariants = {
		unmountedChildNeverRetainedInHost = function(state, sut)
			for id, inst in sut.pool do
				expect(
					table.find(state.mounted, id) ~= nil or inst.Parent == nil,
					`unmounted child #{id} has nil Parent`
				)
			end
		end,
		childrenOrderMatchesState = function(state, sut)
			const children = sut.host:GetChildren()
			sert.eq(#children, #state.mounted, "mounted child count")
			for idx, id in state.mounted do
				const expected = sut.pool[id]
				sert.eq(children[idx], expected, `GetChildren()[{idx}] identity`)
				sert.eq((children[idx] :: Frame).LayoutOrder, idx, `GetChildren()[{idx}] LayoutOrder`)
			end
		end,
		twoWayPropertyAndModelParity = function(state, sut)
			sert.eq(sut.host.Text, state.Text, "host.Text")
			sert.eq(sut.textSig:Peek(), state.Text, "textSig")
			sert.eq(sut.propText:Peek(), state.Text, "Interfacer.Property Text")

			sert.eq(sut.host:GetAttribute("Score"), state.score, "host Score attribute")
			sert.eq(sut.attrSig:Peek(), state.score, "attrSig")
			sert.eq(sut.propAttr:Peek(), state.score, "Interfacer.Property $Score")

			sert.eq(sut.host:HasTag("Active"), state.Active, "host Active tag")
			sert.eq(sut.tagSig:Peek(), state.Active, "tagSig")
			sert.eq(sut.propTag:Peek(), state.Active, "Interfacer.Property #Active")
		end,
	},
}, {
	runs = 120,
	length = 16,
	exhaustive = { size = 2 },
})

test("listen · fires only on updates after subscribing and stops when disconnected or destroyed", function()
	const v = Interfacer(1)
	const received = {}
	const disconnect = Interfacer.Listen(v, function(val)
		table.insert(received, val)
	end)
	expect(type(disconnect) == "function", "listen returns a disconnect function")
	flush()
	expect(#received == 0, "listen does not fire on initial flush when value has not changed")

	v(2)
	flush()
	expect(#received == 1 and received[1] == 2, "listener receives first update")

	v(3)
	flush()
	expect(#received == 2 and received[2] == 3, "listener receives subsequent updates")

	disconnect()
	disconnect()
	v(4)
	flush()
	expect(#received == 2, "listener stops firing after disconnect")

	const received2 = {}
	Interfacer.Listen(v, function(val)
		table.insert(received2, val)
	end)
	v:Destroy()
	v(5)
	flush()
	expect(#received2 == 0, "destroyed node clears listeners")
end)

test("listen · hears immediate mutation before first flush and survives scope teardown on shared node", function()
	const v = Interfacer("a")
	const seen = {}
	Interfacer.Listen(v, function(val)
		table.insert(seen, val)
	end)
	v("b")
	flush()
	expect(#seen == 1 and seen[1] == "b", "mutation immediately after listen before first flush is observed")

	const shared = Interfacer.Signal("one")
	const out = {}
	const scopeA = Interfacer.Scope(function()
		Interfacer.Listen(shared, function() end)
	end)
	Interfacer.Listen(shared, function(val)
		table.insert(out, val)
	end)
	shared:Set("two")
	flush()
	expect(out[#out] == "two", "listener notified while scopeA is alive")

	scopeA:Destroy()
	shared:Set("three")
	flush()
	expect(out[#out] == "three", "surviving listener still notified after first listener's scope dies")
end)

test("listen · callbacks run untracked, ownerless, and safe across mid-flush add/remove and Bind.children", function()
	const src = Interfacer(10)
	const unrelated = Interfacer(100)
	local ownerSeen: any = "unset"
	local reactiveSeen: any = "unset"
	local innerDisposed = 0
	local runs = 0

	Interfacer.Listen(src, function(_val)
		runs += 1
		ownerSeen = Interfacer.GetOwner()
		reactiveSeen = Interfacer.IsTracking()
		const _ = unrelated()
		const c = Interfacer.Computed(function()
			return 1
		end)
		c:OnDestroy(function()
			innerDisposed += 1
		end)
	end)

	src(20)
	flush()
	expect(
		runs == 1 and ownerSeen == nil and reactiveSeen == false,
		"listener ran untracked and ownerless on src update"
	)

	unrelated(200)
	flush()
	expect(runs == 1, "reading unrelated signal inside listener does not subscribe src's bind effect")

	src(30)
	flush()
	expect(runs == 2 and innerDisposed == 0, "listener runs ownerless without bind effect adopting created nodes")

	-- Multi-listener mid-flush add and disconnect safety
	const multi = Interfacer(0)
	const log = {}
	local discA: () -> ()
	local discB: () -> ()
	const function addC()
		Interfacer.Listen(multi, function(v2)
			table.insert(log, `C:{v2}`)
		end)
	end
	discA = Interfacer.Listen(multi, function(val)
		table.insert(log, `A:{val}`)
		discB()
		addC()
	end)
	discB = Interfacer.Listen(multi, function(val)
		table.insert(log, `B:{val}`)
		discA()
		addC()
	end)

	multi(1)
	flush()
	expect(#log == 1, "disconnecting sibling listener mid-flush prevents it from firing, and newly added C waits")
	multi(2)
	flush()
	expect(table.find(log, "C:2") ~= nil, "listener added mid-flush fires on subsequent update")

	-- Re-attaching Bind.children on a listened node does not falsely trigger listeners
	const childA = Instance.new("Frame")
	const childB = Instance.new("Frame")
	const parent1 = Instance.new("Frame")
	const parent2 = Instance.new("Frame")
	const childNode = Interfacer.Signal(childA)
	local childEvents = 0
	Interfacer.Listen(childNode, function()
		childEvents += 1
	end)
	const unbind1 = Bind.Children(childNode, parent1)
	flush()
	const unbind2 = Bind.Children(childNode, parent2)
	flush()
	expect(
		childEvents == 0,
		"attaching or re-parenting Bind.children does not fire listen when node value is unchanged"
	)
	childNode:Set(childB)
	flush()
	expect(childEvents == 1, "listener still fires when childNode updates after Bind.children restart")
	unbind1()
	unbind2()
	childA:Destroy()
	childB:Destroy()
	parent1:Destroy()
	parent2:Destroy()

	expectError(function()
		Interfacer.Listen("not a node" :: any, function() end)
	end, "expects a reactive node")
	expectError(function()
		Interfacer.Listen(src, "not a function" :: any)
	end, "expects a function")
end)

test("property & Bind.from · owning scope teardown disconnects property, attribute, and tag listeners", function()
	const frame = Instance.new("Frame")
	frame.Name = "Initial"
	frame:SetAttribute("Score", 1)
	frame.Parent = workspace

	local propNode: any
	local attrNode: any
	local tagNode: any
	const scope = Interfacer.Scope(function()
		propNode = Interfacer.Property(frame, "Name")
		attrNode = Interfacer.Attribute(frame, "Score")
		tagNode = Interfacer.Tag(frame, "Highlighted")
	end)

	frame.Name = "Updated"
	frame:SetAttribute("Score", 2)
	frame:AddTag("Highlighted")
	settle()
	expect(propNode:Peek() == "Updated" and attrNode:Peek() == 2 and tagNode:Peek() == true, "active bindings follow")

	scope:Destroy()
	frame.Name = "AfterDestroy"
	frame:SetAttribute("Score", 3)
	frame:RemoveTag("Highlighted")
	settle()
	expect(
		propNode:Peek() == "Updated" and attrNode:Peek() == 2 and tagNode:Peek() == true,
		"scope teardown disconnects property, attribute, and tag listeners"
	)

	-- Child-scoped Bind.from on an outer signal disconnects without destroying the outer signal
	const outer = Interfacer.Signal("")
	const childScope = Interfacer.Scope(function()
		Bind.From(outer, frame, "Name")
	end)
	expect(outer:Peek() == "AfterDestroy", "Bind.from syncs initial value")
	childScope:Destroy()
	frame.Name = "PostChildDestroy"
	settle()
	expect(outer:Peek() == "AfterDestroy", "child scope teardown disconnects Bind.from listener")
	outer:Set("StillWritable")
	expect(outer:Peek() == "StillWritable", "outer signal stays alive after child scope teardown")

	-- Stale release closure on the SAME signal after replacement does not evict newer claim, and dual attr+prop buckets stay independent
	const sig1 = Interfacer.Signal("One")
	const rel1 = Bind.To(sig1, frame, "Name", false)
	Bind.Attach(frame, "Name", false, rel1)
	Bind.Release(frame, "Name", false)
	sig1:Set("Two")
	const rel2 = Bind.To(sig1, frame, "Name", false)
	Bind.Attach(frame, "Name", false, rel2)
	rel1() -- stale release from first binding on the SAME signal must not drop second claim
	sig1:Set("Three")
	flush()
	expect(frame.Name == "Three", "second claim on same signal survived stale release")
	Bind.Release(frame, "Name", false)
	sig1:Set("IgnoredAfterRelease")
	flush()
	expect(frame.Name == "Three", "cleanly released by Bind.release")

	const dualSig = Interfacer.Signal("InitDual")
	const relProp = Bind.To(dualSig, frame, "Name", false)
	const relAttr = Bind.To(dualSig, frame, "DualAttr", true)
	relAttr() -- release attr bucket while prop bucket remains active
	dualSig:Set("PropOnly")
	flush()
	expect(
		frame.Name == "PropOnly" and frame:GetAttribute("DualAttr") == "InitDual",
		"releasing attr keeps prop bucket live"
	)
	const relAttr2 = Bind.To(dualSig, frame, "DualAttr", true)
	relProp() -- release prop bucket while attr bucket remains active
	dualSig:Set("AttrOnly")
	flush()
	expect(
		frame.Name == "PropOnly" and frame:GetAttribute("DualAttr") == "AttrOnly",
		"releasing prop keeps attr bucket live"
	)
	relAttr2()
	dualSig:Set("NoneActive")
	flush()
	expect(frame:GetAttribute("DualAttr") == "AttrOnly", "both buckets released")

	-- Interfacer.On with defer = true preserves initial prevInput and returns initial prevResult
	const onDep = Interfacer.Signal("a")
	const deferredStep = Interfacer.On(onDep, function(inp, prevInp, prevRes)
		return `{inp}:{tostring(prevInp)}:{tostring(prevRes)}`
	end, true)
	expect(deferredStep("seed") == "seed", "deferred Interfacer.On returns prevResult on initial call")
	onDep:Set("b")
	expect(
		deferredStep("seed2") == "b:a:seed2",
		"second call receives initial input as prevInput and latest prevResult"
	)

	-- Bind.to inside an effect or scope isolatesChanged side-effects from outer tracking and ownership
	const sideSig = Interfacer.Signal(1)
	local innerLeak = 0
	const sideInst = Instance.new("Frame")
	sideInst:GetPropertyChangedSignal("Name"):Connect(function()
		sideSig()
		Interfacer.Effect(function()
			innerLeak += 1
		end)
	end)
	local outerRuns = 0
	const effNode = Interfacer.Effect(function()
		outerRuns += 1
		const r = Bind.To(Interfacer.Signal("InEffect"), sideInst, "Name", false)
		r()
	end)
	flush()
	expect(outerRuns == 1, "outer effect ran once")
	sideSig:Set(2)
	flush()
	expect(outerRuns == 1, "Bind.to inside effect did not subscribe outer effect to Changed reads")
	effNode:Destroy()
	const ownerScope = Interfacer.Scope(function()
		const r = Bind.To(Interfacer.Signal("InScope"), sideInst, "Name", false)
		r()
	end)
	ownerScope:Destroy()
	sideInst:Destroy()

	const host = Instance.new("Frame")
	host.Parent = workspace
	const kid1 = Instance.new("Frame")
	const kid2 = Instance.new("Frame")
	const kid3 = Instance.new("Frame")
	const kidsSig = Interfacer.Signal(kid1 :: any)
	local heardKids = 0
	const unlistenKids = Interfacer.Listen(kidsSig, function()
		heardKids += 1
	end)
	const reactiveMountScope = Interfacer.Scope(function()
		return Interfacer.Effect(function()
			Bind.Children(kidsSig, host, 5)
		end)
	end)
	flush()
	reactiveMountScope:Destroy()
	Bind.Children(kidsSig, host, 5)
	expect(kid1.Parent == host and kid1.LayoutOrder == 5, "single-Instance Bind.children applies layoutOrder offset")
	kidsSig:Set({ kid2, kid3 })
	flush()
	expect(
		heardKids >= 1 and kid1.Parent == nil and kid2.LayoutOrder == 5 and kid3.LayoutOrder == 6,
		"Bind.children keeps pre-existing Interfacer.Listen alive and applies sequential layoutOrder"
	)
	unlistenKids()
	host:Destroy()
	kidsSig:Set(Instance.new("Frame"))
	flush()

	frame:Destroy()
end)

sert.test("bind.from · cleans up destroys entries on instance destroy and preserves computed onDestroy", function()
	const sharedSig = Interfacer.Signal("")
	for i = 1, 5 do
		const frame = Instance.new("Frame")
		frame.Name = `Item{i}`
		Bind.From(sharedSig, frame, "Name")
		frame:Destroy()
	end
	const destroys = (sharedSig :: any)[1].Destroys
	expect(destroys == nil or #destroys == 0, "destroying bound instances removes bindDestroy hooks from shared node")

	const frame = Instance.new("Frame")
	frame.Name = "First"
	const sig = Interfacer.Signal("First")
	local userDestroyed = false
	Bind.From(sig, frame, "Name")
	sig:OnDestroy(function()
		userDestroyed = true
	end)
	sig:Destroy()
	expect(userDestroyed, "destroying signal with Bind.from still runs subsequent onDestroy callbacks")
	frame:Destroy()
	sharedSig:Destroy()
end)

test("fromSignal · bridges RBXScriptSignal and custom Connect/connect tables and cleans up", function()
	local disconnected = 0
	const listeners = {}
	const customUpper = {
		Connect = function(_self, fn)
			table.insert(listeners, fn)
			return {
				Disconnect = function()
					disconnected += 1
					const idx = table.find(listeners, fn)
					if idx then
						table.remove(listeners, idx)
					end
				end,
			}
		end,
	}

	const node = Interfacer.FromSignal(customUpper, "idle")
	expect(node:Peek() == "idle", "fromSignal seeds initial value")
	listeners[1]("active")
	expect(node:Peek() == "active", "fromSignal updates node when Connect signal fires")
	node:Destroy()
	expect(disconnected == 1, "fromSignal disconnects on node:Destroy()")

	local scopeDisconnected = 0
	const lowerListeners = {}
	const customLower = {
		Connect = function(_self, fn)
			table.insert(lowerListeners, fn)
			return function()
				scopeDisconnected += 1
				const idx = table.find(lowerListeners, fn)
				if idx then
					table.remove(lowerListeners, idx)
				end
			end
		end,
	}

	const scope, scopedNode = Interfacer.Scope(function()
		return Interfacer.FromSignal(customLower)
	end)
	expect(scopedNode:Peek() == nil, "fromSignal defaults initial to nil")
	lowerListeners[1](42)
	expect(scopedNode:Peek() == 42, "lowercase :connect signal fires node")
	scope:Destroy()
	expect(scopeDisconnected == 1, "enclosing scope teardown disconnects fromSignal listener")

	-- RBXScriptSignal via Instance.Changed
	const box = Instance.new("TextBox")
	box.Text = "one"
	const changedNode = Interfacer.FromSignal(box.Changed, "Text")
	expect(changedNode:Peek() == "Text", "fromSignal supports RBXScriptSignal with initial")
	box.Text = "two"
	settle()
	expect(changedNode:Peek() == "Text", "RBXScriptSignal event updates node")
	changedNode:Destroy()
	box:Destroy()

	-- Strict proxy metatable table passed to Interfacer(proxy) does not fail getSignalConnector
	const strictProxy = setmetatable({}, {
		__index = function(_, key)
			error(`strict miss: {key}`)
		end,
	})
	const proxySig = Interfacer(strictProxy)
	expect(proxySig:Peek() == strictProxy, "Interfacer(strictProxy) creates a signal rather than crashing")
	proxySig:Destroy()

	expectError(function()
		Interfacer.FromSignal(123 :: any)
	end, "Interfacer.FromSignal expects an RBXScriptSignal or signal with :Connect()")
end)

test("bind · idle BindData teardown fires onUnobserved and cleanly rebinds across listen, to, and children", function()
	const s = Interfacer.Signal("A")
	local obs, unobs = 0, 0
	s:OnObserved(function()
		obs += 1
	end)
	s:OnUnobserved(function()
		unobs += 1
	end)

	const host = Instance.new("Frame")
	host.Parent = workspace
	const lbl = Instance.new("TextLabel")
	lbl.Parent = host
	local heard = 0

	local unlisten = Bind.Listen(s, function()
		heard += 1
	end)
	local stopTo = Bind.To(s, lbl, "Text", false)
	expect(obs == 1 and unobs == 0, "listen + to observe shared signal once")

	stopTo()
	expect(obs == 1 and unobs == 0, "stopping to keeps listen active and observed")

	unlisten()
	expect(obs == 1 and unobs == 1, "stopping final binding tears down idle BindData and fires onUnobserved")
	const destroys = (s :: any)[1].Destroys
	expect(destroys == nil or #destroys == 0, "idle BindData teardown prunes node destroys")

	stopTo = Bind.To(s, lbl, "Text", false)
	flush()
	expect(obs == 2 and unobs == 1, "rebinding Bind.to re-creates BindData and fires onObserved")
	s:Set("B")
	flush()
	expect(lbl.Text == "B", "rebound Bind.to tracks updates")

	unlisten = Bind.Listen(s, function()
		heard += 1
	end)
	s:Set("C")
	flush()
	expect(lbl.Text == "C" and heard >= 1, "rebound Bind.listen receives subsequent updates")
	stopTo()
	unlisten()
	expect(obs == 2 and unobs == 2, "releasing rebound listen + to tears down BindData again")

	const childA = Instance.new("Frame")
	const childB = Instance.new("Frame")
	const kidsSig = Interfacer.Signal({ childA } :: any)
	local kObs, kUnobs = 0, 0
	kidsSig:OnObserved(function()
		kObs += 1
	end)
	kidsSig:OnUnobserved(function()
		kUnobs += 1
	end)

	local stopKids = Bind.Children(kidsSig, host)
	flush()
	expect(kObs == 1 and kUnobs == 0 and childA.Parent == host, "Bind.children observes and mounts childA")
	stopKids()
	expect(kObs == 1 and kUnobs == 1 and childA.Parent == nil, "stopping Bind.children tears down idle BindData")

	stopKids = Bind.Children(kidsSig, host)
	flush()
	expect(kObs == 2 and kUnobs == 1 and childA.Parent == host, "rebinding Bind.children re-observes signal")
	kidsSig:Set({ childB })
	flush()
	expect(childA.Parent == nil and childB.Parent == host, "rebound Bind.children updates mounted children")
	stopKids()
	expect(kObs == 2 and kUnobs == 2, "releasing rebound Bind.children fires onUnobserved")

	host:Destroy()
	lbl:Destroy()
	childA:Destroy()
	childB:Destroy()
	s:Destroy()
	kidsSig:Destroy()
end)

test("bind · applyChildren keeps unchanged portals mounted and stops removed portals before replacements", function()
	const overlay = Instance.new("Frame")
	overlay.Parent = workspace
	const host = Instance.new("Frame")
	host.Parent = workspace
	const sharedChild = Instance.new("Frame")
	const extra = Instance.new("Frame")

	const portal1 = Interfacer.Portal(overlay, sharedChild)
	const kids = Interfacer.Signal({ portal1 } :: any)
	const stop = Bind.Children(kids, host)
	expect(sharedChild.Parent == overlay, "initial portal mounts child into overlay")

	const ancestryParents: { any } = {}
	const conn = sharedChild.AncestryChanged:Connect(function()
		table.insert(ancestryParents, if sharedChild.Parent == nil then "nil" else sharedChild.Parent)
	end)

	kids:Set({ portal1, extra })
	flush()
	expect(
		#ancestryParents == 0 and sharedChild.Parent == overlay and extra.Parent == host,
		`unchanged portal stays mounted without AncestryChanged (got {#ancestryParents})`
	)

	const portal2 = Interfacer.Portal(overlay, sharedChild)
	kids:Set({ portal2 })
	flush()
	expect(
		sharedChild.Parent == overlay
			and #ancestryParents == 2
			and ancestryParents[1] == "nil"
			and ancestryParents[2] == overlay,
		`removed portal stops before replacement shares child ({#ancestryParents})`
	)

	conn:Disconnect()
	stop()
	overlay:Destroy()
	host:Destroy()
	sharedChild:Destroy()
	extra:Destroy()
	kids:Destroy()
end)

test("bind · mountPortal cleans up already-mounted children when a nested item errors", function()
	const overlay = Instance.new("Frame")
	overlay.Parent = workspace
	const host = Instance.new("Frame")
	host.Parent = workspace
	const goodChild = Instance.new("Frame")
	const throwing = Interfacer.Computed(function()
		error("nested portal boom", 0)
	end)

	const portal = Interfacer.Portal(overlay, { goodChild, throwing })
	const ok, err = pcall(function()
		Bind.Children(Interfacer.Signal(portal :: any), host)
	end)
	expect(
		not ok and string.find(tostring(err), "nested portal boom", 1, true) ~= nil,
		"nested portal error propagates"
	)
	expect(goodChild.Parent == nil, "already-mounted portal child is cleaned up on error")

	throwing:Destroy()
	goodChild:Destroy()
	overlay:Destroy()
	host:Destroy()
end)

test(
	"bind & portal & on · fromSignal isolation, listen NaN/epoch, children portal switching, and Interfacer.On modes",
	function()
		-- 1. fromSignal owner/untrack isolation, metatable Connect/connect, throwing Connect, and sync destroy inside Connect
		const trackedDep = Interfacer.Signal(1)
		local leakedCleanups = 0
		local badOuter = false
		const mtUpperSig = setmetatable({}, {
			__index = {
				Connect = function(_self, fn)
					if Interfacer.GetOwner() ~= nil then
						badOuter = true
					end
					pcall(Interfacer.Cleanup, function()
						leakedCleanups += 1
					end)
					const _ = trackedDep()
					fn("hello")
					return function() end
				end,
			},
		})
		const mtLowerSig = setmetatable({}, {
			__index = {
				Connect = function(_self, fn)
					fn(42)
					return function() end
				end,
			},
		})
		local nUpper: any
		local nLower: any
		local effectRuns = 0
		const sc = Interfacer.Scope(function()
			Interfacer.Effect(function()
				effectRuns += 1
				nUpper = Interfacer.FromSignal(mtUpperSig)
				nLower = Interfacer.FromSignal(mtLowerSig)
			end)
		end)
		flush()
		expect(not badOuter and leakedCleanups == 0, "fromSignal Connect runs ownerless")
		expect(nUpper() == "hello" and nLower() == 42, "fromSignal supports metatable Connect and connect")
		trackedDep:Set(2)
		flush()
		expect(effectRuns == 1, "tracked reads inside Connect do not subscribe outer effect")
		sc:Destroy()

		-- Throwing Connect / __index error propagates cleanly without leaking node
		const throwingConnectSig = {
			Connect = function()
				error("connect boom")
			end,
		}
		expectError(function()
			Interfacer.FromSignal(throwingConnectSig)
		end, "connect boom")

		const badIndexSig = setmetatable({}, {
			__index = function()
				error("index boom")
			end,
		})
		expectError(function()
			Interfacer.FromSignal(badIndexSig)
		end, "RBXScriptSignal")

		expectError(function()
			Interfacer.FromSignal(123 :: any)
		end)

		local syncConnDisconnected = 0
		const raceSig = {
			Connect = function(_self, fn)
				env.Task.Defer(function()
					fn(1)
				end)
				return function()
					syncConnDisconnected += 1
				end
			end,
		}
		const killerNode = Interfacer.FromSignal(raceSig)
		killerNode:Destroy()
		settle()
		expect(syncConnDisconnected == 1, "destroying fromSignal node disconnects listener")

		local directDisconn = 0
		const bombSig = {
			Connect = function(_self, _fn)
				return {
					Disconnect = function()
						directDisconn += 1
					end,
				}
			end,
		}
		const bomb = Interfacer.FromSignal(bombSig)
		bomb:Destroy()
		expect(directDisconn == 1, "Disconnect method on connection is called on Destroy")

		-- 2. Bind.listen with NaN initial / updates and rapid round-trip writes across flush
		const lSig = Interfacer.Signal(0 / 0 :: any)
		const seenListen = {}
		const unlisten = Interfacer.Listen(lSig, function(v)
			table.insert(seenListen, v)
		end)
		flush()
		expect(#seenListen == 0, "listen does not fire on initial flush when initial value is NaN")
		lSig:Set(1)
		lSig:Set(2)
		lSig:Set(1)
		flush()
		expect(#seenListen == 1 and seenListen[1] == 1, "listen detects rapid round-trip version change after NaN")
		lSig:Set(0 / 0)
		flush()
		expect(#seenListen == 2 and seenListen[2] ~= seenListen[2], "listen delivers NaN update")
		unlisten()
		lSig:Destroy()

		-- 3. Bind.children switching between direct Portal, Portal array, Child table, and Instance, plus autoOrder & dead prefix pruning
		const portalTarget = Instance.new("Folder")
		const childA = Instance.new("Frame")
		childA.Name = "ChildA"
		const childB = Instance.new("Frame")
		childB.Name = "ChildB"
		const pChild1 = Instance.new("Frame")
		pChild1.Name = "PortalChild1"
		const pChild2 = Instance.new("Frame")
		pChild2.Name = "PortalChild2"
		const pSpec1 = Interfacer.Portal(portalTarget, pChild1)
		const pSpec2 = Interfacer.Portal(portalTarget, pChild2)

		const kidsNode = Interfacer.Signal(pSpec1 :: any)
		const parent = Interfacer.New("Frame")({
			Interfacer.New("Frame")({ Name = "ManualOrder", LayoutOrder = 5 }),
			kidsNode,
			Interfacer.New("Frame")({ Name = "TailSibling" }),
		})
		flush()
		expect(pChild1.Parent == portalTarget, "direct portal in reactive children mounts")

		kidsNode:Set({ pSpec1, pSpec2, childA })
		flush()
		expect(
			pChild1.Parent == portalTarget and pChild2.Parent == portalTarget and childA.Parent == parent,
			"table of portals + child mounts"
		)

		kidsNode:Set(childB)
		flush()
		expect(
			childB.Parent == parent and childA.Parent == nil and pChild1.Parent == nil and pChild2.Parent == nil,
			"switching to single Instance unmounts portals and prior table children"
		)

		kidsNode:Set({ childA, childB })
		flush()
		expect(
			childA.Parent == parent and childB.Parent == parent,
			"single child survives transition to multi-child array"
		)

		parent:Destroy()
		portalTarget:Destroy()
		childA:Destroy()
		childB:Destroy()
		pChild1:Destroy()
		pChild2:Destroy()
		kidsNode:Destroy()

		-- 4. Interfacer.On with single node, empty array, and record / store non-array dep
		const recDep = Interfacer.CreateStore({ Count = 3 })
		const onStore = Interfacer.Computed(Interfacer.On(recDep, function(s)
			return s.Count * 10
		end))
		expect(onStore() == 30, "Interfacer.On reads store directly rather than treating non-array table as array")
		const onEmpty = Interfacer.Computed(Interfacer.On({}, function(inp)
			return #inp
		end))
		expect(onEmpty() == 0, "Interfacer.On handles empty array deps")
		onEmpty:Destroy()
		onStore:Destroy()
		Interfacer.Dispose(recDep)

		-- 5. Dynamic Interfacer.Portal evaluates targetSpec once on initial mount
		local targetEvalCount = 0
		const dest = Instance.new("Folder")
		const payload = Instance.new("Frame")
		const portalHost = Interfacer.New("Frame")({
			Interfacer.Portal(function()
				targetEvalCount += 1
				return dest
			end, payload),
		})
		flush()
		expect(
			targetEvalCount == 1 and payload.Parent == dest,
			"dynamic portal evaluates target getter once on initial mount"
		)
		portalHost:Destroy()
		dest:Destroy()
		payload:Destroy()
		trackedDep:Destroy()
	end
)

test(
	"bind · mixed static + multiple dynamic child slots, slot compaction, portal cleanup, and Bind.on edges",
	function()
		-- 1. Frame with staticA, kids1, staticB, kids2 shifts LayoutOrder and compacts removed slots
		const staticA = Interfacer.New("Frame")({ Name = "StaticA" })
		const staticB = Interfacer.New("Frame")({ Name = "StaticB" })
		const k1a, k1b, k1c = Instance.new("Frame"), Instance.new("Frame"), Instance.new("Frame")
		const k2a = Instance.new("Frame")
		const kids1 = Interfacer.Signal({ k1a } :: any)
		const kids2 = Interfacer.Signal({ k2a } :: any)

		const listHost = Interfacer.New("Frame")({
			staticA,
			kids1,
			staticB,
			kids2,
		})
		flush()
		expect(
			(staticA :: any).LayoutOrder == 1
				and k1a.LayoutOrder == 2
				and (staticB :: any).LayoutOrder == 3
				and k2a.LayoutOrder == 4,
			"mixed static and dynamic child slots receive contiguous LayoutOrder"
		)

		-- Expanding kids1 pushes staticB and kids2 forward
		kids1:Set({ k1a, k1b, k1c })
		flush()
		expect(
			k1b.LayoutOrder == 3 and k1c.LayoutOrder == 4 and (staticB :: any).LayoutOrder == 5 and k2a.LayoutOrder == 6,
			"expanding middle children slot shifts following static sibling and second children slot"
		)

		-- Reparenting staticB marks its slot stale and shrinks k2a to 3 immediately; emptying kids1 shifts k2a to 2
		staticB.Parent = nil
		kids1:Set({ k1a })
		flush()
		expect(k1a.LayoutOrder == 2 and k2a.LayoutOrder == 3, "shrinking kids1 compacts stale staticB and shifts kids2")

		const extraPortalPayload = Instance.new("Frame")
		const extraScope = Interfacer.Scope(function()
			Interfacer.New("Frame")({ Interfacer.Portal(listHost, extraPortalPayload) })
		end)
		kids1:Set({})
		flush()
		expect(k2a.LayoutOrder == 2, "emptying kids1 shifts k2a down to 2")
		extraScope:Destroy()
		expect(k2a.LayoutOrder == 2, "portal teardown runs refreshParentSlots cleanly")
		extraPortalPayload:Destroy()

		-- 2. Portal into target containing static + dynamic slot shifts target orders and cleans on target Destroy
		const portalTarget = Instance.new("Frame")
		const targetStatic = Interfacer.New("Frame")({ Name = "TargetStatic" })
		const pItem1, pItem2 = Instance.new("Frame"), Instance.new("Frame")
		const dynTarget = Interfacer.Signal(portalTarget :: any)
		const hostScope = Interfacer.Scope(function()
			Interfacer.Edit(portalTarget)({ targetStatic })
			const pHost = Interfacer.New("Frame")({
				Interfacer.Portal(dynTarget, { pItem1, pItem2 }),
			})
			expect(pHost ~= nil)
		end)
		flush()
		expect(
			pItem1.Parent == portalTarget
				and pItem2.Parent == portalTarget
				and pItem1.LayoutOrder == 2
				and pItem2.LayoutOrder == 3,
			"portal mounts after existing static slot child on target"
		)

		-- Stopping scope unmounts portal children cleanly
		hostScope:Destroy()
		expect(pItem1.Parent == nil and pItem2.Parent == nil, "scope destroy unmounts multi-instance portal cleanly")
		dynTarget:Set(Instance.new("Folder"))
		flush()
		expect(pItem1.Parent == nil, "stopped dynamic portal ignores subsequent target changes")

		-- Separate portal attached to target that gets destroyed cleans up cleanly
		const fragileTarget = Instance.new("Frame")
		const payload = Instance.new("Frame")
		const fragileScope = Interfacer.Scope(function()
			Interfacer.New("Frame")({ Interfacer.Portal(fragileTarget, payload) })
		end)
		expect(payload.Parent == fragileTarget)
		fragileTarget:Destroy()
		expect(payload.Parent == nil, "destroying portal target clears mounted payload Parent")
		fragileScope:Destroy()

		-- 3. Bind.on / fromSignal error validation, pre-flush/post-flush listen, self-write, and sibling disconnect
		expectError(function()
			Interfacer.FromSignal(123 :: any)
		end, "Signal")
		expectError(function()
			Interfacer.FromSignal({} :: any)
		end, "Signal")

		const src = Interfacer.Signal(1)
		local preSeen = 0
		const d1 = Interfacer.Listen(src, function(v)
			preSeen += v
		end)
		src:Set(2)
		flush()
		expect(preSeen == 2, "pre-flush Bind.on listener receives flushed value once")

		const postSeen = {}
		local d2: any, d3: any
		d2 = Interfacer.Listen(src, function(v)
			table.insert(postSeen, `d2:{v}`)
			if v == 5 then
				src:Set(6) -- mid-dispatch write updates ver without skipping d3 on next flush
				d3() -- disconnect sibling mid-dispatch
			end
		end)
		d3 = Interfacer.Listen(src, function(v)
			table.insert(postSeen, `d3:{v}`)
		end)
		src:Set(5)
		flush()
		flush()
		expect(
			postSeen[1] == "d2:5" and src:Peek() == 6,
			"listener mid-dispatch mutation and sibling disconnect stay safe"
		)
		d1()
		d2()

		const deadSigTable = {
			Connect = function()
				return { Disconnect = function() end }
			end,
		}
		const bridged = Interfacer.FromSignal(deadSigTable :: any, "start")
		bridged:Destroy()
		expect(bridged:Peek() == nil, "destroyed fromSignal node reads nil cleanly")

		listHost:Destroy()
		portalTarget:Destroy()
		k1a:Destroy()
		k1b:Destroy()
		k1c:Destroy()
		k2a:Destroy()
		pItem1:Destroy()
		pItem2:Destroy()
		payload:Destroy()
		kids1:Destroy()
		kids2:Destroy()
		dynTarget:Destroy()
		src:Destroy()

		-- 4. Non-instance children fallback and preserving parentSlots when 1 slot remains
		const slotHost = Instance.new("Frame")
		const slotA = Interfacer.Signal({ Instance.new("Frame") } :: any)
		const sHost = Interfacer.Edit(slotHost)({ slotA })
		expect(sHost == slotHost)
		slotA:Set("non-instance-string" :: any)
		flush()
		const f1 = Instance.new("Frame")
		slotA:Set({ f1 })
		flush()
		const extraP = Instance.new("Frame")
		const sc = Interfacer.Scope(function()
			Interfacer.New("Frame")({ Interfacer.Portal(slotHost, extraP) })
		end)
		sc:Destroy() -- unmounts portal while slotA remains (#slots == 1; kills #slots - 1 == 0 off-by-one)
		const fNew = Instance.new("Frame")
		slotA:Set({ f1, fNew })
		flush()
		expect(fNew.LayoutOrder == 2, "parentSlots retains single remaining slot after portal teardown")
		extraP:Destroy()
		slotHost:Destroy()
		slotA:Destroy()
	end
)

test("bind.to · skips redundant initial flush write and prunes destroyed parent slots", function()
	local writes = 0
	local lastWritten: any = nil
	const proxyTarget = setmetatable({}, {
		__newindex = function(_, key, value)
			if key == "Value" then
				writes += 1
				lastWritten = value
			end
		end,
	})
	const src = Interfacer.Signal("alpha")
	const off = Bind.To(src, proxyTarget, "Value")
	expect(writes == 1 and lastWritten == "alpha", "Bind.to performs initial write synchronously once")
	flush()
	expect(writes == 1, "first flush skips redundant identical initial write")
	src:Set("beta")
	flush()
	expect(writes == 2 and lastWritten == "beta", "subsequent signal change writes once")
	off()
	src:Destroy()

	const host = Instance.new("Frame")
	const kids = Interfacer.Signal({ Instance.new("Frame") } :: { any })
	const sc = Interfacer.Scope(function()
		Interfacer.Edit(host)({ kids })
	end)
	expect(#host:GetChildren() == 1, "child slot mounted initially")
	host:Destroy()
	settle()
	kids:Set({ Instance.new("Frame") })
	flush()
	expect(#host:GetChildren() == 0, "destroying host cleans slot listeners safely")
	sc:Destroy()
	kids:Destroy()
end)

test("property · AbsoluteSize catches off-tree sizing on mount and stays quiet on Destroy", function()
	const screenParent = if IS_ROBLOX
		then (if game:GetService("Players").LocalPlayer
			then game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")
			else workspace)
		else env.engine.LocalPlayer.PlayerGui

	local frame: Frame
	local sizeNode: any
	local updates = 0
	local destroyed = false
	local destroyUpdates = 0

	const sc = Interfacer.Scope(function()
		frame = Interfacer.New("Frame")({})
		sizeNode = Interfacer.Property(frame, "AbsoluteSize")
		frame.Size = env.UDim2.fromOffset(220, 44)
		Interfacer.Effect(function()
			const _ = sizeNode:Get()
			if destroyed then
				destroyUpdates += 1
			else
				updates += 1
			end
		end)
	end)
	flush()

	const screen = Instance.new("ScreenGui")
	screen.IgnoreGuiInset = true
	frame.Parent = screen
	screen.Parent = screenParent
	if IS_ROBLOX then
		const runService = game:GetService("RunService")
		for _ = 1, 3 do
			runService.PreRender:Wait()
		end
	end
	flush()

	const measured = sizeNode:Peek()
	expect(
		measured.X == 220 and measured.Y == 44,
		`AbsoluteSize reflects mounted offset size (got {measured.X}x{measured.Y})`
	)

	destroyed = true
	screen:Destroy()
	flush()
	expect(destroyUpdates == 0, "destroying ancestor does not fire teardown AbsoluteSize updates")
	sc:Destroy()
end)

test("property · AbsolutePosition matches settled layout inside ScreenGui with IgnoreGuiInset = false", function()
	const screenParent = if IS_ROBLOX
		then (if game:GetService("Players").LocalPlayer
			then game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")
			else workspace)
		else env.engine.LocalPlayer.PlayerGui

	local frame: Frame
	local posNode: any
	const sc = Interfacer.Scope(function()
		frame = Interfacer.New("Frame")({ Size = env.UDim2.fromOffset(120, 48) })
		posNode = Interfacer.Property(frame, "AbsolutePosition")
	end)
	flush()

	const screen = Instance.new("ScreenGui")
	screen.IgnoreGuiInset = false
	screen.Parent = screenParent
	frame.Parent = screen
	if IS_ROBLOX then
		const runService = game:GetService("RunService")
		for _ = 1, 3 do
			runService.Heartbeat:Wait()
		end
	end
	flush()

	expect(
		posNode:Peek() == frame.AbsolutePosition,
		`AbsolutePosition node matches live layout ({posNode:Peek()} vs {frame.AbsolutePosition})`
	)

	-- Rapid reparenting across ScreenGuis with different IgnoreGuiInset values stays accurate without leaks.
	const screenIgnore = Instance.new("ScreenGui")
	screenIgnore.IgnoreGuiInset = true
	screenIgnore.Parent = screenParent
	frame.Parent = screenIgnore
	frame.Parent = screen
	frame.Parent = screenIgnore
	if IS_ROBLOX then
		const runService = game:GetService("RunService")
		for _ = 1, 3 do
			runService.Heartbeat:Wait()
		end
	end
	flush()
	expect(
		posNode:Peek() == frame.AbsolutePosition,
		`AbsolutePosition matches after rapid ScreenGui reparenting ({posNode:Peek()} vs {frame.AbsolutePosition})`
	)

	screen:Destroy()
	screenIgnore:Destroy()
	sc:Destroy()
end)

test("bind · destroying target parent or child mid-flush stays silent for portals and children", function()
	const host = Instance.new("Frame")
	host.Parent = workspace
	const target = Instance.new("Frame")
	target.Parent = workspace
	const targetSig = Interfacer.Signal(target :: Instance?)
	const child = Instance.new("Frame")
	const listChild = Instance.new("Frame")
	const kidsSig = Interfacer.Signal({ listChild } :: any)

	const sc = Interfacer.Scope(function()
		Interfacer.Edit(host)({
			kidsSig,
			Interfacer.Portal(targetSig, child),
		})
	end)
	flush()
	expect(child.Parent == target and listChild.Parent == host, "initial portal and child mount cleanly")

	-- Destroy target and child before flushing a target switch and list update.
	child:Destroy()
	target:Destroy()
	const nextTarget = Instance.new("Frame")
	nextTarget.Parent = workspace
	targetSig:Set(nextTarget)
	listChild:Destroy()
	kidsSig:Set(listChild)
	flush()

	sc:Destroy()
	nextTarget:Destroy()
	host:Destroy()
	targetSig:Destroy()
	kidsSig:Destroy()
end)

test(
	"bind.to · sibling write error warns without double-writing earlier instances or dropping initial skip",
	function()
		const holder = Instance.new("ObjectValue")
		holder.Name = "FailHolder"
		const labels: { TextLabel } = {}
		const attrWrites: { number } = {}
		const conns: { RBXScriptConnection } = {}

		const sig = Interfacer.Signal(nil :: any)
		Bind.To(sig, holder, "Value")

		for i = 1, 4 do
			const lbl = Instance.new("TextLabel")
			attrWrites[i] = 0
			conns[i] = lbl:GetAttributeChangedSignal("Tint"):Connect(function()
				attrWrites[i] += 1
			end)
			labels[i] = lbl
			if i <= 2 then
				Bind.To(sig, lbl, "Tint", true)
			end
		end

		-- Update signal before flush, then bind labels 3 and 4 at the new value so their skipBucket matches ver.
		attrWrites[1], attrWrites[2], attrWrites[3], attrWrites[4] = 0, 0, 0, 0
		sig:Set("not-an-instance")
		Bind.To(sig, labels[3], "Tint", true)
		Bind.To(sig, labels[4], "Tint", true)
		attrWrites[3], attrWrites[4] = 0, 0

		const warned = env.warnings(flush)
		expect(
			#warned == 1 and string.find(warned[1], 'failed to set property "Value" of FailHolder', 1, true) ~= nil,
			`expected single warning for FailHolder (got {#warned})`
		)
		expect(
			attrWrites[1] == 1 and attrWrites[2] == 1,
			`sibling labels written exactly once without double-write ({attrWrites[1]}, {attrWrites[2]})`
		)
		expect(
			attrWrites[3] == 0 and attrWrites[4] == 0,
			`initial Bind.to skip preserved when sibling fails ({attrWrites[3]}, {attrWrites[4]})`
		)
		for i = 1, 4 do
			expect(labels[i]:GetAttribute("Tint") == "not-an-instance", `label {i} holds final value`)
			conns[i]:Disconnect()
			labels[i]:Destroy()
		end
		holder:Destroy()
		sig:Destroy()
	end
)

test("Interfacer.Collection validates args and wraps CollectionService:CreateCollection or falls back safely", function()
	expect.throws(function()
		(Interfacer.Collection :: any)(123)
	end, "Interfacer.Collection expects a query string")
	expect.throws(function()
		(Interfacer.Collection :: any)("Frame", "not-an-instance")
	end, "Interfacer.Collection expects an Instance root or nil")

	-- Headless or unsupported root without QueryDescendants yields empty node cleanly
	const emptyNode = Interfacer.Collection("Part", nil)
	if not env.IS_ROBLOX then
		expect(#emptyNode() == 0, "Interfacer.Collection with nil root returns empty list headless")
	end
	emptyNode:Destroy()

	-- Mock CollectionService:CreateCollection path (both headless and testable deterministically)
	const cs = env.Compat.GetService("CollectionService")
	if not env.IS_ROBLOX then
		const fakeInstA = Instance.new("Frame")
		const fakeInstB = Instance.new("Frame")
		local destroyedCount = 0
		local createdHandle: any = nil
		const services = (env.Compat :: any).services
		const prevCS = services.CollectionService
		services.CollectionService = {
			CreateCollection = function(_self: any, query: string, root: Instance?)
				expect.eq(query, "Frame.Item", "CreateCollection receives query")
				expect.eq(root, fakeInstA, "CreateCollection receives root")
				const handle: any = {
					ForEach = function(_col: any, cb: (Instance) -> ())
						cb(fakeInstA)
					end,
					Destroy = function(_col: any)
						destroyedCount += 1
					end,
				}
				createdHandle = handle
				return handle
			end,
		}
		const scope, colNode = Interfacer.Scope(function()
			return Interfacer.Collection("Frame.Item", fakeInstA)
		end)
		expect(#colNode() == 1 and colNode()[1] == fakeInstA, "ForEach seeds initial item")
		-- Dedupe OnAdded for same item, add new item, then remove
		createdHandle.OnAdded(fakeInstA)
		expect(#colNode() == 1, "OnAdded deduplicates item already seeded by ForEach")
		createdHandle.OnAdded(fakeInstB)
		expect(#colNode() == 2 and colNode()[2] == fakeInstB, "OnAdded appends newly matched item")
		createdHandle.OnRemoved(fakeInstA)
		expect(#colNode() == 1 and colNode()[1] == fakeInstB, "OnRemoved removes item and shifts indices")
		createdHandle.OnRemoved(fakeInstA)
		expect(#colNode() == 1, "OnRemoved ignores absent item")
		scope:Destroy()
		expect.eq(destroyedCount, 1, "scope destruction destroys underlying Collection")
		-- Post-destroy callbacks are ignored cleanly
		createdHandle.OnAdded(fakeInstA)
		createdHandle.OnRemoved(fakeInstB)
		services.CollectionService = prevCS
		fakeInstA:Destroy()
		fakeInstB:Destroy()

		-- Fallback path via QueryDescendants + DescendantAdded / DescendantRemoving when CreateCollection errors
		const realRoot = Instance.new("Folder")
		const btn1 = Instance.new("TextButton")
		btn1.Parent = realRoot
		services.CollectionService = {
			CreateCollection = function()
				error("CreateCollection unsupported", 0)
			end,
		}
		const fbNode = Interfacer.Collection("TextButton", realRoot)
		local updates = 0
		const stopListen = Interfacer.Listen(fbNode, function()
			updates += 1
		end)
		expect(#fbNode() == 1 and fbNode()[1] == btn1, "fallback seeds initial QueryDescendants match")
		const btn2 = Instance.new("TextButton")
		btn2.Parent = realRoot
		expect(#fbNode() == 2, "fallback updates on DescendantAdded")
		btn1:Destroy()
		expect(#fbNode() == 1 and fbNode()[1] == btn2, "fallback updates on DescendantRemoving")
		flush()
		const beforeDestroyUpdates = updates
		fbNode:Destroy()
		stopListen()
		const btn3 = Instance.new("TextButton")
		btn3.Parent = realRoot
		flush()
		expect(fbNode:Peek() == nil and updates == beforeDestroyUpdates, "destroyed fallback collection stops reacting")
		services.CollectionService = prevCS
		btn2:Destroy()
		btn3:Destroy()
		realRoot:Destroy()
	end

	-- Studio live CollectionService:CreateCollection check (updates asynchronously after parenting)
	if env.IS_ROBLOX and cs ~= nil then
		const container = Instance.new("Folder")
		container.Name = "FluxCollectionProbe"
		container.Parent = workspace
		const scope, liveNode = Interfacer.Scope(function()
			return Interfacer.Collection("Frame.FluxLiveTag", container)
		end)
		const box = Instance.new("Frame")
		box:AddTag("FluxLiveTag")
		box.Parent = container
		local deadline = os.clock() + 3
		while #liveNode:Peek() == 0 and os.clock() < deadline do
			task.wait(0.05)
		end
		expect(
			#liveNode:Peek() == 1 and liveNode:Peek()[1] == box,
			"live Studio CollectionService updates Interfacer.Collection"
		)
		box:Destroy()
		deadline = os.clock() + 3
		while #liveNode:Peek() > 0 and os.clock() < deadline do
			task.wait(0.05)
		end
		expect(#liveNode:Peek() == 0, "live Studio CollectionService removes destroyed item")
		scope:Destroy()
		container:Destroy()
	end
end)

test("model · same-frame clamp back to prior value and forced single-instance writes resync instance", function()
	const text = Interfacer.Signal("abc")
	const box = Interfacer.New("TextBox")({ Text = Interfacer.Model(text) })
	flush()
	expect(box.Text == "abc", "initial flush sets model Text")

	box.Text = "abcd"
	expect(text:Peek() == "abcd", "TextBox change writes back to signal")
	text:Set("abc")
	flush()
	expect(box.Text == "abc", "same-frame clamp back to previous value resyncs TextBox.Text")

	const label = Interfacer.New("TextLabel")({ Text = text })
	flush()
	expect(label.Text == "abc", "single-instance binding seeded")
	label.Text = "external"
	text:Set("abc", true)
	flush()
	expect(label.Text == "abc", "forced :set(val, true) overwrites external drift on single-instance binding")

	label.Text = "external2"
	text:Update()
	flush()
	expect(label.Text == "abc", "forced :update() overwrites external drift on single-instance binding")

	box:Destroy()
	label:Destroy()
	text:Destroy()
end)

test(
	"bind · 0.6.0 regressions: Bind.to error/re-entrancy, listen auto-clean & dirty computed, sparse on, sync portal, rootless collection",
	function()
		-- 1. Bind.to error restores caller owner
		const badSig = Interfacer.Signal("not-a-color" :: any)
		local ownerAfterError: any = nil
		const errHost = Instance.new("TextLabel")
		const errScope = Interfacer.Scope(function()
			const before = Interfacer.GetOwner()
			pcall(function()
				Bind.To(badSig, errHost, "NonExistentReadOnlyProp")
			end)
			ownerAfterError = Interfacer.GetOwner()
			expect(ownerAfterError == before and before ~= nil, "Bind.to error preserves caller reactive owner")
		end)
		errScope:Destroy()
		errHost:Destroy()
		badSig:Destroy()

		-- 2. Re-entrant Changed handler binding a newer signal is not clobbered by outer Bind.to
		const sig1 = Interfacer.Signal("v1")
		const sig2 = Interfacer.Signal("v2")
		const reHost = Instance.new("TextLabel")
		local reentered = false
		const reConn = reHost:GetPropertyChangedSignal("Text"):Connect(function()
			if not reentered then
				reentered = true
				Bind.To(sig2, reHost, "Text")
			end
		end)
		Bind.To(sig1, reHost, "Text")
		flush()
		expect(reHost.Text == "v2", "re-entrant newer binding wins initial write")
		sig1:Set("stale-v1")
		flush()
		expect(reHost.Text == "v2", "outer Bind.to did not overwrite re-entrant claim or leak binding")
		sig2:Set("fresh-v2")
		flush()
		expect(reHost.Text == "fresh-v2", "re-entrant newer binding remains active")
		reConn:Disconnect()
		reHost:Destroy()
		sig1:Destroy()
		sig2:Destroy()

		-- 3. Bind.listen auto-cleans in Interfacer.Scope, handles dirty computed skipVer, and avoids sync DOM flush
		const src = Interfacer.Signal(1)
		const doubled = Interfacer.Computed(function()
			return src() * 2
		end)
		local scopeHits = 0
		const ls = Interfacer.Scope(function()
			Interfacer.Listen(src, function()
				scopeHits += 1
			end)
		end)
		src:Set(2)
		flush()
		settle()
		expect(scopeHits == 1, "scoped Interfacer.Listen fires while scope is live")
		ls:Destroy()
		src:Set(3)
		flush()
		settle()
		expect(scopeHits == 1, "scoped Interfacer.Listen auto-disconnects when scope destroys")

		-- Dirty computed skipVer
		local c1Hits, c2Hits = 0, 0
		const u1 = Interfacer.Listen(doubled, function()
			c1Hits += 1
		end)
		src:Set(4) -- doubled is now dirty, not flushed yet
		const u2 = Interfacer.Listen(doubled, function()
			c2Hits += 1
		end)
		flush()
		settle()
		expect(c1Hits == 1 and c2Hits == 0, "listen on dirty computed skips pre-subscription write consistently")
		src:Set(5)
		flush()
		settle()
		expect(c1Hits == 2 and c2Hits == 1, "both listeners receive subsequent computed updates")
		u1()
		u2()

		-- Listen on Bind.to-bound signal does not synchronously flush DOM
		const domSig = Interfacer.Signal("A")
		const domLbl = Instance.new("TextLabel")
		const unbindDom = Bind.To(domSig, domLbl, "Text")
		expect(domLbl.Text == "A", "initial Bind.to applied")
		domSig:Set("B")
		local domHeard = 0
		const unlistenDom = Interfacer.Listen(domSig, function()
			domHeard += 1
		end)
		expect(domLbl.Text == "A", "Interfacer.Listen does not synchronously flush pending DOM write")
		flush()
		settle()
		expect(domLbl.Text == "B" and domHeard == 0, "flush updates DOM without firing post-write listener")
		domSig:Set("C")
		flush()
		settle()
		expect(domLbl.Text == "C" and domHeard == 1, "subsequent write updates DOM and fires listener")
		unlistenDom()
		unbindDom()
		domLbl:Destroy()
		domSig:Destroy()
		doubled:Destroy()
		src:Destroy()

		-- 4. Interfacer.On with nil at index 1 still tracks index 2
		const optB = Interfacer.Signal(10)
		local onSum = 0
		const onEff = Interfacer.Effect(Interfacer.On({ nil :: any, optB }, function(vals)
			onSum = vals[2]
		end))
		flush()
		expect(onSum == 10, "sparse Interfacer.On array with nil at [1] reads [2]")
		optB:Set(25)
		flush()
		expect(onSum == 25, "sparse Interfacer.On array tracks signal at [2]")
		onEff:Destroy()
		optB:Destroy()

		-- 5. Dynamic Interfacer.Portal mounts synchronously on frame 0 and supports function children
		const pTarget = Interfacer.Signal(Instance.new("Folder"))
		const fnText = Interfacer.Signal("hello")
		const pScope = Interfacer.Scope(function()
			Interfacer.New("Frame")({
				Interfacer.Portal(pTarget, function()
					return Interfacer.New("TextLabel")({ Name = "FnPortalKid", Text = fnText })
				end),
			})
		end)
		expect(
			pTarget:Peek():FindFirstChild("FnPortalKid") ~= nil,
			"dynamic portal with function child mounts synchronously"
		)
		pScope:Destroy()
		expect(pTarget:Peek():FindFirstChild("FnPortalKid") == nil, "portal function child unmounts on scope destroy")
		pTarget:Peek():Destroy()
		pTarget:Destroy()
		fnText:Destroy()

		-- 6. Bind.collection handles container DescendantRemoving by excluding removed subtree descendants
		if not env.IS_ROBLOX then
			const root = Instance.new("Folder")
			const container = Instance.new("Folder")
			const nested = Instance.new("Frame")
			nested.Parent = container
			container.Parent = root
			local liveFound = { nested }
			rawset(root :: any, "QueryDescendants", function(_self: any, _q: string)
				return liveFound
			end)
			const col = Interfacer.Collection("Frame", root)
			expect(#col:Peek() == 1 and col:Peek()[1] == nested, "collection seeds from root:QueryDescendants")
			liveFound = { nested } -- still returned during DescendantRemoving
			(root :: any).DescendantRemoving:Fire(container)
			expect(#col:Peek() == 0, "container DescendantRemoving excludes removed subtree descendants")
			col:Destroy()
			root:Destroy()
		end
	end
)

test("bind · pre-flush listeners straddling a write fire only the earlier listener", function()
	const sig = Interfacer.Signal("A")
	const lbl = Instance.new("TextLabel")
	const unbind = Bind.To(sig, lbl, "Text")
	const seen1: { string } = {}
	const seen2: { string } = {}
	const un1 = Interfacer.Listen(sig, function(v)
		table.insert(seen1, v)
	end)
	sig:Set("B")
	const un2 = Interfacer.Listen(sig, function(v)
		table.insert(seen2, v)
	end)
	flush()
	settle()
	expect.eq(#seen1, 1, "pre-write listener fires once on first flush")
	expect.eq(seen1[1], "B", "pre-write listener receives written value")
	expect.eq(#seen2, 0, "post-write listener skips pre-subscription write on shared first flush")
	expect.eq(lbl.Text, "B", "bound property updates on flush")

	sig:Set("C")
	flush()
	settle()
	expect.eq(#seen1, 2, "first listener continues receiving updates")
	expect.eq(#seen2, 1, "second listener receives subsequent updates")
	expect.eq(seen2[1], "C", "second listener receives subsequent value")

	un1()
	un2()
	unbind()
	lbl:Destroy()
	sig:Destroy()
end)

test("bind · Interfacer.Collection single-tag CollectionService and DescendantRemoving prune fast paths", function()
	if env.IS_ROBLOX then
		return
	end

	-- 1. Rootless single-tag selector uses CollectionService:GetTagged + tag signals when CreateCollection is unavailable
	const services = (env.Compat :: any).services
	const prevCS = services.CollectionService
	const itemA = Instance.new("Frame")
	const itemB = Instance.new("Frame")
	local addedCb: ((Instance) -> ())? = nil
	local removedCb: ((Instance) -> ())? = nil
	local disconnected = 0
	local queriedTag: string? = nil
	services.CollectionService = {
		GetTagged = function(_self: any, tag: string)
			queriedTag = tag
			return { itemA }
		end,
		GetInstanceAddedSignal = function(_self: any, tag: string)
			expect.eq(tag, "Enemy_1-a", "GetInstanceAddedSignal receives tag without leading dot")
			return {
				Connect = function(_sig: any, cb: (Instance) -> ())
					addedCb = cb
					return {
						Disconnect = function()
							disconnected += 1
						end,
					}
				end,
			}
		end,
		GetInstanceRemovedSignal = function(_self: any, tag: string)
			expect.eq(tag, "Enemy_1-a", "GetInstanceRemovedSignal receives tag without leading dot")
			return {
				Connect = function(_sig: any, cb: (Instance) -> ())
					removedCb = cb
					return {
						Disconnect = function()
							disconnected += 1
						end,
					}
				end,
			}
		end,
	}

	const tagCol = Interfacer.Collection(".Enemy_1-a")
	expect.eq(queriedTag, "Enemy_1-a", "single-tag rootless query uses CollectionService:GetTagged")
	expect(#tagCol:Peek() == 1 and tagCol:Peek()[1] == itemA, "single-tag fast path seeds tagged items")
	assert(addedCb ~= nil and removedCb ~= nil, "tag add/remove signals connected")
	addedCb(itemA)
	expect.eq(#tagCol:Peek(), 1, "duplicate tag add is ignored")
	addedCb(itemB)
	expect(#tagCol:Peek() == 2 and tagCol:Peek()[2] == itemB, "tag added signal appends item")
	removedCb(itemA)
	expect(#tagCol:Peek() == 1 and tagCol:Peek()[1] == itemB, "tag removed signal removes item")
	tagCol:Destroy()
	expect.eq(disconnected, 2, "destroying single-tag collection disconnects both tag signals")
	addedCb(itemA)
	removedCb(itemB)
	expect.eq(tagCol:Peek(), nil, "post-destroy tag callbacks are ignored cleanly")
	queriedTag = nil
	const compoundCol = Interfacer.Collection(".A.B")
	expect.eq(queriedTag, nil, "compound selector does not use single-tag GetTagged fast path")
	compoundCol:Destroy()
	services.CollectionService = prevCS
	itemA:Destroy()
	itemB:Destroy()

	-- 2. QueryDescendants fallback prunes DescendantRemoving in O(|items|) without re-querying
	const root = Instance.new("Folder")
	const container = Instance.new("Folder")
	const nestedA = Instance.new("Frame")
	const keepB = Instance.new("Frame")
	const unrelated = Instance.new("TextLabel")
	nestedA.Parent = container
	container.Parent = root
	keepB.Parent = root
	unrelated.Parent = root

	const rootAny: any = root
	local queryCalls = 0
	rawset(rootAny, "QueryDescendants", function(_self: any, _q: string)
		queryCalls += 1
		return { nestedA, keepB }
	end)
	services.CollectionService = {
		CreateCollection = function()
			error("CreateCollection unsupported", 0)
		end,
	}

	const pruneCol = Interfacer.Collection("Frame", root)
	local publishCount = 0
	const unlistenPrune = Interfacer.Listen(pruneCol, function()
		publishCount += 1
	end)
	expect.eq(queryCalls, 1, "initial seed runs QueryDescendants once")
	expect.eq(#pruneCol:Peek(), 2, "seeded both matching Frames")

	rootAny.DescendantRemoving:Fire(unrelated)
	flush()
	settle()
	expect.eq(queryCalls, 1, "removing unrelated descendant does not call QueryDescendants")
	expect.eq(publishCount, 0, "removing unrelated descendant does not publish")
	expect.eq(#pruneCol:Peek(), 2, "tracked items remain unchanged")

	rootAny.DescendantRemoving:Fire(container)
	flush()
	settle()
	expect.eq(queryCalls, 1, "removing container prunes subtree without calling QueryDescendants")
	expect.eq(publishCount, 1, "pruning matched subtree publishes once")
	expect(#pruneCol:Peek() == 1 and pruneCol:Peek()[1] == keepB, "remaining item stays tracked after prune")

	rootAny.DescendantRemoving:Fire(keepB)
	flush()
	settle()
	expect.eq(queryCalls, 1, "removing final matched item prunes without calling QueryDescendants")
	expect.eq(#pruneCol:Peek(), 0, "final item pruned cleanly")
	unlistenPrune()
	pruneCol:Destroy()

	-- 3. Structural / negation pseudo-selectors (:not, :has, :empty) still refresh on DescendantRemoving
	for _, selector in { "Frame:not(.Hidden)", "Frame:has(UICorner)", "Frame:empty" } do
		local pseudoCalls = 0
		local currentResult: { Instance } = {}
		rawset(rootAny, "QueryDescendants", function(_self: any, _q: string)
			pseudoCalls += 1
			return currentResult
		end)
		const pseudoCol = Interfacer.Collection(selector, root)
		expect.eq(pseudoCalls, 1, `{selector} seeds via QueryDescendants`)
		currentResult = { keepB }
		rootAny.DescendantRemoving:Fire(unrelated)
		expect.eq(pseudoCalls, 2, `{selector} re-runs QueryDescendants on DescendantRemoving`)
		expect(
			#pseudoCol:Peek() == 1 and pseudoCol:Peek()[1] == keepB,
			`{selector} publishes newly matching item after DescendantRemoving`
		)
		pseudoCol:Destroy()
	end

	services.CollectionService = prevCS
	root:Destroy()
end)

test("bind.release & attach · releases function and cleanable releasers once and isolates sibling claims", function()
	const label = Instance.new("TextLabel")
	const sigText = Interfacer.Signal("t1")
	const sigName = Interfacer.Signal("n1")
	const sigAttr = Interfacer.Signal(10)

	Bind.To(sigText, label, "Text")
	Bind.To(sigName, label, "Name")
	Bind.To(sigAttr, label, "Score", true)

	local fnReleases = 0
	local tableReleases = 0
	local nodeReleases = 0
	const auxNode = Interfacer.Signal(0)
	auxNode:OnDestroy(function()
		nodeReleases += 1
	end)
	Bind.Attach(label, "Text", false, function()
		fnReleases += 1
	end)
	Bind.Attach(label, "Text", false, {
		Destroy = function()
			tableReleases += 1
		end,
	})
	Bind.Attach(label, "Text", false, auxNode)

	Bind.Release(label, "Text", false)
	expect.eq(fnReleases, 1, "attached function releaser runs once on release")
	expect.eq(tableReleases, 1, "attached cleanable table releaser is disposed on release")
	expect.eq(nodeReleases, 1, "attached node releaser is destroyed on release")

	Bind.Release(label, "Text", false)
	expect.eq(fnReleases, 1, "re-releasing cleared key does not re-run function releaser")
	expect.eq(tableReleases, 1, "re-releasing cleared key does not re-run cleanable releaser")

	sigText:Set("t2")
	flush()
	expect.eq(label.Text, "t1", "released Text binding no longer writes")

	-- Sibling claims on the same instance stay intact until individually released
	Bind.Release(label, "Name", false)
	Bind.Release(label, "Score", true)
	sigName:Set("n2")
	sigAttr:Set(20)
	flush()
	expect.eq(label.Name, "n1", "sibling property claim remained releasable")
	expect.eq(label:GetAttribute("Score"), 10, "sibling attribute claim remained releasable")

	-- Replacing a function-backed Interfacer.Edit property disposes its computed immediately
	const src = Interfacer.Signal("live")
	local observed = false
	src:OnObserved(function()
		observed = true
	end)
	src:OnUnobserved(function()
		observed = false
	end)
	local evals = 0
	const s = Interfacer.Scope(function()
		Interfacer.Edit(label)({
			Text = function()
				evals += 1
				return src()
			end,
		})
	end)
	flush()
	expect(observed and label.Text == "live", "function binding observes source")
	const beforeReplace = evals
	Interfacer.Edit(label)({ Text = "static" })
	flush()
	expect(not observed and label.Text == "static", "static overwrite releases and destroys function computed")
	src:Set("after")
	flush()
	expect.eq(evals, beforeReplace, "destroyed function computed no longer evaluates")
	expect.eq(label.Text, "static", "static overwrite sticks after source updates")

	s:Destroy()
	src:Destroy()
	sigText:Destroy()
	sigName:Destroy()
	sigAttr:Destroy()
	label:Destroy()
end)

test("bind.order · parent Destroying resets slot, static, pinned, and auto LayoutOrder tracking", function()
	-- Parent without a Destroying signal still assigns static order safely
	const noDestroyParent: any = {}
	const orphan = Instance.new("Frame")
	Bind.PlaceChildOrder(noDestroyParent, orphan)
	expect.eq(orphan.LayoutOrder, 1, "placeChildOrder succeeds when parent has no Destroying signal")
	orphan:Destroy()

	if IS_ROBLOX then
		return
	end

	-- 1. watchParent deduplicates Destroying:Once, clears staticOrder + watchedParents, and re-watches on reuse
	const parent = Instance.new("Frame")
	const parentAny: any = parent
	const c1 = Instance.new("Frame")
	const c2 = Instance.new("Frame")
	const c3 = Instance.new("Frame")
	const c4 = Instance.new("Frame")
	Bind.PlaceChildOrder(parent, c1)
	Bind.PlaceChildOrder(parent, c2)
	expect.eq(c1.LayoutOrder, 1, "first static child gets order 1")
	expect.eq(c2.LayoutOrder, 2, "second static child gets order 2")
	expect.eq(parentAny.Destroying:connections(), 1, "watchParent registers only one Destroying listener")

	parentAny.Destroying:Fire()
	Bind.PlaceChildOrder(parent, c3)
	expect.eq(c3.LayoutOrder, 1, "Destroying resets staticOrder tracking for parent")
	expect.eq(parentAny.Destroying:connections(), 1, "Destroying clears watchedParents so reuse re-watches")

	parentAny.Destroying:Fire()
	Bind.PlaceChildOrder(parent, c4)
	expect.eq(c4.LayoutOrder, 1, "second Destroying clears staticOrder again after re-watching")

	-- 2. Destroying clears parentSlots even when a trailing static slot still points at parent
	const parent2 = Instance.new("Frame")
	const parent2Any: any = parent2
	const a1 = Instance.new("Frame")
	const staticAfter = Instance.new("Frame")
	const fresh = Instance.new("Frame")
	const sig = Interfacer.Signal({ a1 })
	const unbindSig = Bind.Children(sig, parent2)
	Bind.PlaceChildOrder(parent2, staticAfter)
	staticAfter.Parent = parent2
	expect.eq(staticAfter.LayoutOrder, 2, "static child after children slot gets order 2")
	parent2Any.Destroying:Fire()
	Bind.PlaceChildOrder(parent2, fresh)
	expect.eq(fresh.LayoutOrder, 1, "Destroying clears parentSlots so fresh child starts at order 1")
	unbindSig()
	sig:Destroy()

	-- 3. Destroying clears pinnedOrder and autoOrder for the destroyed instance
	const p3 = Instance.new("Frame")
	const p3Any: any = p3
	const helper1 = Instance.new("Frame")
	Bind.PinOrder(p3)
	Bind.PlaceChildOrder(p3, helper1)
	expect.eq(Bind.ApplyLayoutOrder(p3, 5), 5, "pinned instance skips applyLayoutOrder before Destroying")
	expect.eq(p3.LayoutOrder, 0, "pinned instance keeps LayoutOrder 0")
	p3Any.Destroying:Fire()
	expect.eq(Bind.ApplyLayoutOrder(p3, 5), 6, "Destroying clears pinnedOrder")
	expect.eq(p3.LayoutOrder, 5, "cleared instance accepts applyLayoutOrder")

	const p4 = Instance.new("Frame")
	const p4Any: any = p4
	const helper2 = Instance.new("Frame")
	Bind.ApplyLayoutOrder(p4, 3)
	Bind.PlaceChildOrder(p4, helper2)
	expect.eq(p4.LayoutOrder, 3, "autoOrder recorded for p4")
	p4Any.Destroying:Fire()
	expect.eq(Bind.ApplyLayoutOrder(p4, 7), 7, "Destroying clears autoOrder so non-zero LayoutOrder is preserved")
	expect.eq(p4.LayoutOrder, 3, "non-zero LayoutOrder is not overwritten once autoOrder is cleared")

	for _, inst in { parent, c1, c2, c3, c4, parent2, a1, staticAfter, fresh, p3, helper1, p4, helper2 } do
		inst:Destroy()
	end
end)

test("bind.order · dynamic slot compaction across shrink, unbind, rebind, dead prefixes, and init errors", function()
	-- 1. Shrinking and unbinding dynamic slots compacts trailing slots and updates bindState.order
	const host = Instance.new("Frame")
	const a1 = Instance.new("Frame")
	const a2 = Instance.new("Frame")
	const b1 = Instance.new("Frame")
	const b2 = Instance.new("Frame")
	const trailing = Instance.new("Frame")
	const pinned = Interfacer.New("Frame")({ LayoutOrder = 99 })

	const sig1 = Interfacer.Signal({ a1, a2 } :: { Instance })
	const sig2 = Interfacer.Signal({ b1 } :: { Instance })
	const disc1 = Bind.Children(sig1, host)
	const disc2 = Bind.Children(sig2, host)
	Bind.PlaceChildOrder(host, trailing)
	trailing.Parent = host
	Bind.PlaceChildOrder(host, pinned)
	pinned.Parent = host
	expect(
		a1.LayoutOrder == 1
			and a2.LayoutOrder == 2
			and b1.LayoutOrder == 3
			and trailing.LayoutOrder == 4
			and pinned.LayoutOrder == 99,
		"initial slots assign sequential orders while respecting pinned sibling"
	)

	sig1:Set({})
	flush()
	expect(b1.LayoutOrder == 1 and trailing.LayoutOrder == 2 and pinned.LayoutOrder == 99, "shrinking slot 1 compacts")

	-- Updating slot 2 after compaction uses its updated bindState.order (1), not stale 3
	sig2:Set({ b2 })
	flush()
	expect(b2.LayoutOrder == 1 and trailing.LayoutOrder == 2, "compacted slot 2 applies its updated start order")

	sig1:Set({ a1, a2 })
	flush()
	expect(a1.LayoutOrder == 1 and a2.LayoutOrder == 2 and b2.LayoutOrder == 3 and trailing.LayoutOrder == 4, "regrown")

	-- Removing slot 1 compacts slot 2 and trailing static child
	disc1()
	expect(b2.LayoutOrder == 1 and trailing.LayoutOrder == 2, "removing slot 1 compacts remaining slots")
	disc2()
	expect.eq(trailing.LayoutOrder, 1, "removing slot 2 compacts trailing static child to order 1")

	-- 2. Removing one of two slots retains parentSlots (#slots == 1), removing the last clears parentSlots (#slots == 0)
	const pKeep = Instance.new("Frame")
	const x1 = Instance.new("Frame")
	const x2 = Instance.new("Frame")
	const y1 = Instance.new("Frame")
	const afterX = Instance.new("Frame")
	const sx = Interfacer.Signal({ x1, x2 })
	const sy = Interfacer.Signal({ y1 })
	const dx = Bind.Children(sx, pKeep)
	const dy = Bind.Children(sy, pKeep)
	dy()
	Bind.PlaceChildOrder(pKeep, afterX)
	afterX.Parent = pKeep
	expect.eq(afterX.LayoutOrder, 3, "removing last of two slots keeps remaining slot tracked")
	dx()

	const pEmpty = Instance.new("Frame")
	const onlyChild = Instance.new("Frame")
	const sOnly = Interfacer.Signal({ onlyChild })
	const dOnly = Bind.Children(sOnly, pEmpty)
	dOnly()
	const s1 = Instance.new("Frame")
	const s2 = Instance.new("Frame")
	Bind.PlaceChildOrder(pEmpty, s1)
	s1.Parent = pEmpty
	expect.eq(s1.LayoutOrder, 1, "first static child after emptying slots gets order 1")
	s1.Parent = nil
	Bind.PlaceChildOrder(pEmpty, s2)
	s2.Parent = pEmpty
	expect.eq(s2.LayoutOrder, 2, "clearing empty parentSlots restores staticOrder fast path")

	-- 3. Dead prefix slot before final dynamic slot triggers full compaction
	const pPrefix = Instance.new("Frame")
	const pHead = Instance.new("Frame")
	const t1 = Instance.new("Frame")
	const t2 = Instance.new("Frame")
	const stopPortal = Bind.MountPortal(Interfacer.Portal(pPrefix, pHead))
	const sTail = Interfacer.Signal({ t1 })
	const dTail = Bind.Children(sTail, pPrefix)
	expect(pHead.LayoutOrder == 1 and t1.LayoutOrder == 2, "portal child precedes dynamic tail slot")
	pHead.Parent = nil
	sTail:Set({ t1, t2 })
	flush()
	expect(
		t1.LayoutOrder == 1 and t2.LayoutOrder == 2,
		"dead prefix slot triggers compaction for trailing dynamic slot"
	)
	dTail()
	stopPortal()

	-- 4. Rebinding Bind.children: same-parent no detach, cross-parent token + slot cleanup, moved child, parent destroy
	const hostA = Instance.new("Frame")
	const hostB = Instance.new("Frame")
	const otherHost = Instance.new("Frame")
	const c1 = Instance.new("Frame")
	const c2 = Instance.new("Frame")
	const afterA = Instance.new("Frame")
	const rebindSig = Interfacer.Signal(c1 :: Instance)
	local rebindObserved = false
	rebindSig:OnObserved(function()
		rebindObserved = true
	end)
	rebindSig:OnUnobserved(function()
		rebindObserved = false
	end)

	local removedOnSame = 0
	const sameConn = hostA.ChildRemoved:Connect(function()
		removedOnSame += 1
	end)
	const dSame1 = Bind.Children(rebindSig, hostA)
	const dSame2 = Bind.Children(rebindSig, hostA)
	expect.eq(removedOnSame, 0, "rebinding children to the same parent does not detach existing child")
	sameConn:Disconnect()

	Bind.PlaceChildOrder(hostA, afterA)
	afterA.Parent = hostA
	expect.eq(afterA.LayoutOrder, 2, "static sibling after rebindSig on hostA gets order 2")

	-- Interleave Bind.to between Bind.children calls to verify monotonic tokens
	const tmpLabel = Instance.new("TextLabel")
	const tmpSig = Interfacer.Signal("tok")
	const unbindTmp = Bind.To(tmpSig, tmpLabel, "Text")
	const dHostB = Bind.Children(rebindSig, hostB)
	expect.eq(afterA.LayoutOrder, 1, "rebinding to hostB removes old slot and compacts hostA")
	if not IS_ROBLOX then
		expect.eq((hostA :: any).Destroying:connections(), 1, "rebinding disconnects old parent's children cleanup")
	end
	dSame1()
	dSame2()
	rebindSig:Set(c2)
	flush()
	expect.eq(c2.Parent, hostB, "stale disconnects do not sever live binding on hostB")
	dHostB()
	expect(not rebindObserved, "rebinding destroys prior child effect so final unbind leaves node unobserved")
	unbindTmp()

	-- Manually reparented child is not detached from its new parent when computed rebinds elsewhere
	const mSrc = Interfacer.Signal(c1 :: Instance)
	const mComp = Interfacer.Computed(function()
		return mSrc()
	end)
	const dMove1 = Bind.Children(mComp, hostA)
	expect.eq(c1.Parent, hostA, "computed mounts c1 into hostA")
	c1.Parent = otherHost
	mSrc:Set(c2)
	const dMove2 = Bind.Children(mComp, hostB)
	expect.eq(c1.Parent, otherHost, "child already moved to otherHost is left untouched on rebind")
	expect.eq(c2.Parent, hostB, "new computed child mounts into hostB")
	dMove1()
	dMove2()

	-- Destroying parent disconnects Bind.children automatically
	const hostDoom = Instance.new("Frame")
	const doomChild1 = Instance.new("Frame")
	const doomChild2 = Instance.new("Frame")
	const doomSig = Interfacer.Signal(doomChild1 :: Instance)
	Bind.Children(doomSig, hostDoom)
	expect.eq(doomChild1.Parent, hostDoom, "mounted before parent destroy")
	hostDoom:Destroy()
	doomSig:Set(doomChild2)
	flush()
	expect.eq(doomChild2.Parent, nil, "destroying parent unbinds Bind.children")

	-- Initial Bind.children error cleans up slot and unsubscribes; re-entrant rebind preserves new parent
	const hostErr = Instance.new("Frame")
	const hostLive = Instance.new("Frame")
	const errDep = Interfacer.Signal(0)
	local errObserved = false
	errDep:OnObserved(function()
		errObserved = true
	end)
	errDep:OnUnobserved(function()
		errObserved = false
	end)
	const badComp = Interfacer.Computed(function()
		errDep()
		error("child boom", 0)
	end)
	expectError(function()
		Bind.Children(badComp, hostErr)
	end, "child boom")
	expect(not errObserved, "initial Bind.children error cleans up effect and unsubscribes deps")
	const afterErr = Instance.new("Frame")
	Bind.PlaceChildOrder(hostErr, afterErr)
	expect.eq(afterErr.LayoutOrder, 1, "initial Bind.children error removes failed slot from parent")

	const liveChild = Instance.new("Frame")
	const liveChild2 = Instance.new("Frame")
	local reentrantSig: any = nil
	local liveDisc: (() -> ())? = nil
	const badPortal = Interfacer.Portal(hostErr, function()
		reentrantSig:Set(liveChild)
		liveDisc = Bind.Children(reentrantSig, hostLive)
		error("stale init fail", 0)
	end)
	reentrantSig = Interfacer.Signal(badPortal :: any)
	expectError(function()
		Bind.Children(reentrantSig, hostErr)
	end, "stale init fail")
	expect.eq(liveChild.Parent, hostLive, "stale init error after re-entrant rebind keeps new parent's binding")
	reentrantSig:Set(liveChild2)
	flush()
	expect.eq(liveChild2.Parent, hostLive, "rebound parent continues receiving reactive child updates")
	if liveDisc then
		liveDisc()
	end

	for _, node in
		{ sig1, sig2, sx, sy, sOnly, sTail, rebindSig, tmpSig, mComp, mSrc, doomSig, badComp, errDep, reentrantSig } :: { any }
	do
		node:Destroy()
	end
	for _, inst in
		{
			host,
			a1,
			a2,
			b1,
			b2,
			trailing,
			pinned,
			pKeep,
			x1,
			x2,
			y1,
			afterX,
			pEmpty,
			onlyChild,
			s1,
			s2,
			pPrefix,
			pHead,
			t1,
			t2,
			hostA,
			hostB,
			otherHost,
			c1,
			c2,
			afterA,
			tmpLabel,
			doomChild1,
			doomChild2,
			hostErr,
			hostLive,
			afterErr,
			liveChild,
			liveChild2,
		}
	do
		inst:Destroy()
	end
end)

test("bind.children & portal · multi-child diff, primitive values, portal reuse, nil target, and teardown", function()
	-- 1. Multi-child diff keeps surviving children attached without firing ChildRemoved; primitive clears cleanly
	const host = Instance.new("Frame")
	const a = Instance.new("Frame")
	const b = Instance.new("Frame")
	const c = Instance.new("Frame")
	const childrenSig = Interfacer.Signal({ a, b } :: any)
	const disc = Bind.Children(childrenSig, host)

	const removed: { Instance } = {}
	const remConn = host.ChildRemoved:Connect(function(child: Instance)
		table.insert(removed, child)
	end)
	childrenSig:Set({ c, b })
	flush()
	expect(#removed == 1 and removed[1] == a, "multi-child diff detaches only removed children, not retained b")
	expect(b.Parent == host and c.Parent == host, "retained and incoming children stay parented")

	childrenSig:Set(false)
	flush()
	expect(b.Parent == nil and c.Parent == nil, "non-instance primitive clears children without error")
	remConn:Disconnect()
	disc()

	-- 2. Destroying bound node directly detaches children; function portal stop keeps child already moved elsewhere
	const k1 = Instance.new("Frame")
	const directNode = Interfacer.Signal(k1 :: Instance)
	Bind.Children(directNode, host)
	expect.eq(k1.Parent, host, "direct node mounted k1")
	directNode:Destroy()
	expect.eq(k1.Parent, nil, "destroying node directly detaches its bound children")

	const otherHost = Instance.new("Frame")
	const k2 = Instance.new("Frame")
	const stopFnPortal = Bind.MountPortal(Interfacer.Portal(host, function()
		return k2
	end))
	expect.eq(k2.Parent, host, "function portal mounted k2")
	k2.Parent = otherHost
	stopFnPortal()
	expect.eq(k2.Parent, otherHost, "stopping function portal preserves child already reparented elsewhere")

	-- 3. Portal spec reuse across reactive child array updates
	const target = Instance.new("Frame")
	const pChild1 = Instance.new("Frame")
	const pChild2 = Instance.new("Frame")
	local p1Mounts = 0
	const portal1 = Interfacer.Portal(target, function()
		p1Mounts += 1
		return pChild1
	end)
	const portal2 = Interfacer.Portal(target, pChild2)
	const portalList = Interfacer.Signal({ portal1 } :: { any })
	const discPortals = Bind.Children(portalList, host)
	expect(p1Mounts == 1 and pChild1.Parent == target, "first portal mounts once")

	portalList:Set({ portal1, portal2 })
	flush()
	expect.eq(p1Mounts, 1, "retained portal spec is reused without remounting")
	expect(pChild1.Parent == target and pChild2.Parent == target, "both portals mounted")

	portalList:Set({ portal2 })
	flush()
	expect(pChild1.Parent == nil and pChild2.Parent == target, "removed portal unmounts while retained portal stays")
	discPortals()

	-- 4. Unmounting a portal compacts trailing target LayoutOrder slots
	const orderTarget = Instance.new("Frame")
	const pFrame = Instance.new("Frame")
	const afterFrame = Instance.new("Frame")
	const stopOrderPortal = Bind.MountPortal(Interfacer.Portal(orderTarget, pFrame))
	Interfacer.Edit(orderTarget)({ afterFrame })
	expect(pFrame.LayoutOrder == 1 and afterFrame.LayoutOrder == 2, "portal child precedes static sibling in target")
	stopOrderPortal()
	expect(pFrame.Parent == nil and afterFrame.LayoutOrder == 1, "unmounting portal compacts trailing target slots")

	-- 5. Nil target, unchanged reactive target, target Destroying nested portals, and re-entrant stop
	const nilChild = Instance.new("Frame")
	const stopNil = Bind.MountPortal(Interfacer.Portal(nil, nilChild))
	expect.eq(nilChild.Parent, nil, "nil portal target mounts nothing without error")
	stopNil()

	const sameTarget = Instance.new("Frame")
	const sameChild = Instance.new("Frame")
	local sameAdds = 0
	const addConn = sameTarget.ChildAdded:Connect(function()
		sameAdds += 1
	end)
	const tick = Interfacer.Signal(1)
	local tickObserved = false
	tick:OnObserved(function()
		tickObserved = true
	end)
	tick:OnUnobserved(function()
		tickObserved = false
	end)
	const stopSame = Bind.MountPortal(Interfacer.Portal(function()
		tick()
		return sameTarget
	end, sameChild))
	expect.eq(sameAdds, 1, "reactive target mounts initially")
	tick:Set(2)
	flush()
	expect.eq(sameAdds, 1, "reactive target returning same instance does not remount")
	stopSame()
	expect(not tickObserved and sameChild.Parent == nil, "stopping reactive portal destroys target effect")
	addConn:Disconnect()

	const outerTarget = Instance.new("Frame")
	const innerTarget = Instance.new("Frame")
	const nestedChild = Instance.new("Frame")
	Bind.MountPortal(Interfacer.Portal(outerTarget, Interfacer.Portal(innerTarget, nestedChild)))
	expect.eq(nestedChild.Parent, innerTarget, "nested portal mounted")
	outerTarget:Destroy()
	expect.eq(nestedChild.Parent, nil, "destroying outer portal target clears nested portal sub-cleanups")

	const switchA = Instance.new("Frame")
	const switchB = Instance.new("Frame")
	const reChild = Instance.new("Frame")
	const switchTarget = Interfacer.Signal(switchA :: Instance?)
	local stopSwitch: () -> () = function() end
	stopSwitch = Bind.MountPortal(Interfacer.Portal(switchTarget, reChild))
	expect.eq(reChild.Parent, switchA, "mounted into switchA")
	switchA.ChildRemoved:Once(function()
		stopSwitch()
	end)
	switchTarget:Set(switchB)
	flush()
	expect.eq(reChild.Parent, nil, "re-entrant stop during target switch cancels mounting into next target")

	for _, node in { childrenSig, portalList, tick, switchTarget } :: { any } do
		node:Destroy()
	end
	for _, inst in
		{
			host,
			a,
			b,
			c,
			k1,
			otherHost,
			k2,
			target,
			pChild1,
			pChild2,
			orderTarget,
			pFrame,
			afterFrame,
			nilChild,
			sameTarget,
			sameChild,
			innerTarget,
			nestedChild,
			switchA,
			switchB,
			reChild,
		}
	do
		inst:Destroy()
	end
end)

test("bind.to · single-target warnings, initial-flush skip across promotion, and error recovery", function()
	-- 1. Single-target fast path warns only on failing writes
	const holder = Instance.new("ObjectValue")
	holder.Name = "SingleHolder"
	const targetFolder = Instance.new("Folder")
	const singleSig = Interfacer.Signal(nil :: any)
	const unbindSingle = Bind.To(singleSig, holder, "Value")

	const okWarns = env.warnings(function()
		singleSig:Set(targetFolder)
		flush()
	end)
	expect(#okWarns == 0 and holder.Value == targetFolder, "valid single-target write emits no warning")

	const badWarns = env.warnings(function()
		singleSig:Set(env.Color3.new(1, 0, 0))
		flush()
	end)
	expect(
		#badWarns == 1 and string.find(badWarns[1], 'failed to set property "Value" of SingleHolder', 1, true) ~= nil,
		"failing single-target write emits warning"
	)
	unbindSingle()

	-- 2. Initial flush skips redundant writes after single -> multi-target promotion and handles nil skipBucket
	const lblA = Instance.new("TextLabel")
	const lblB = Instance.new("TextLabel")
	const promoSig = Interfacer.Signal("init")
	const uA = Bind.To(promoSig, lblA, "Text")
	const uB = Bind.To(promoSig, lblB, "Text")
	const uAttr = Bind.To(promoSig, lblA, "Tag", true)
	lblA.Text = "manualA"
	lblB.Text = "manualB"
	lblA:SetAttribute("Tag", "manualTag")
	flush()
	expect(
		lblA.Text == "manualA" and lblB.Text == "manualB" and lblA:GetAttribute("Tag") == "manualTag",
		"initial flush skips redundant writes for promoted property, sibling property, and attribute"
	)
	promoSig:Set("next")
	flush()
	expect(
		lblA.Text == "next" and lblB.Text == "next" and lblA:GetAttribute("Tag") == "next",
		"subsequent change writes all targets"
	)
	uA()
	uB()
	uAttr()

	-- Post-flush promotion leaves prop skipBucket nil while attr skipBucket exists
	const nilBucketSig = Interfacer.Signal("v0")
	const uNB1 = Bind.To(nilBucketSig, lblA, "Text")
	flush()
	const uNB2 = Bind.To(nilBucketSig, lblA, "Extra", true)
	nilBucketSig:Set("v1")
	flush()
	expect(
		lblA.Text == "v1" and lblA:GetAttribute("Extra") == "v1",
		"missing skipBucket still allows subsequent property writes"
	)
	uNB1()
	uNB2()

	-- 3. Multi-target failure recovery warns failed attr/prop without double-writing completed targets
	local okAttrWrites = 0
	const propWrites: { [string]: number } = {}
	local firstPropKey: string? = nil
	const stub: any = setmetatable({
		GetFullName = function()
			return "RecoveryStub"
		end,
		SetAttribute = function(_self: any, attr: string, val: any)
			if attr == "OkAttr" then
				okAttrWrites += 1
			elseif attr == "BadAttr" and val == "fail" then
				error("bad attr", 0)
			end
		end,
	}, {
		__newindex = function(_self: any, key: string, val: any)
			if val == "fail" then
				if firstPropKey == nil then
					firstPropKey = key
				end
				if key ~= firstPropKey then
					error("bad prop", 0)
				end
			end
			propWrites[key] = (propWrites[key] or 0) + 1
		end,
	})

	const errSig = Interfacer.Signal("ok")
	const ue1 = Bind.To(errSig, stub, "OkAttr", true)
	const ue2 = Bind.To(errSig, stub, "PropA")
	const ue3 = Bind.To(errSig, stub, "PropB")
	flush()
	okAttrWrites = 0
	table.clear(propWrites)
	firstPropKey = nil

	const propErrWarns = env.warnings(function()
		errSig:Set("fail")
		flush()
	end)
	expect.eq(okAttrWrites, 1, "completed attribute write is not duplicated during recovery")
	assert(firstPropKey ~= nil, "first property write executed")
	expect.eq(propWrites[firstPropKey], 1, "completed property write is not duplicated during recovery")
	expect(
		#propErrWarns == 1 and string.find(propErrWarns[1], "failed to set property", 1, true) ~= nil,
		"failing property warns during recovery"
	)
	ue1()
	ue2()
	ue3()

	const attrErrSig = Interfacer.Signal("ok")
	const ua1 = Bind.To(attrErrSig, stub, "OkAttr", true)
	const ua2 = Bind.To(attrErrSig, stub, "BadAttr", true)
	flush()
	const attrErrWarns = env.warnings(function()
		attrErrSig:Set("fail")
		flush()
	end)
	expect(
		#attrErrWarns == 1 and string.find(attrErrWarns[1], 'failed to set attribute "BadAttr"', 1, true) ~= nil,
		"failing attribute warns during recovery without warning on ok attribute"
	)
	ua1()
	ua2()

	for _, node in { singleSig, promoSig, nilBucketSig, errSig, attrErrSig } :: { any } do
		node:Destroy()
	end
	for _, inst in { holder, targetFolder, lblA, lblB } do
		inst:Destroy()
	end
end)

test("bind.to · init errors, re-entrant handoff, promoted unbind, and idle effect teardown", function()
	-- 1. Failed initial Bind.to cleans pendingClaim, unsubscribes node, and preserves sibling claims
	const holder = Instance.new("ObjectValue")
	const nameSig = Interfacer.Signal("orig")
	Bind.To(nameSig, holder, "Name")
	const badSig = Interfacer.Signal(env.Color3.new(1, 0, 0) :: any)
	local badObserved = false
	badSig:OnObserved(function()
		badObserved = true
	end)
	badSig:OnUnobserved(function()
		badObserved = false
	end)
	expectError(function()
		Bind.To(badSig, holder, "Value")
	end)
	expect(not badObserved, "failed initial Bind.to releases idle effect")
	local ghostCalls = 0
	Bind.Attach(holder, "Value", false, function()
		ghostCalls += 1
	end)
	Bind.Release(holder, "Value", false)
	expect.eq(ghostCalls, 0, "failed initial Bind.to leaves no pendingClaim behind")
	Bind.Release(holder, "Name", false)
	nameSig:Set("changed")
	flush()
	expect.eq(holder.Name, "orig", "failed Bind.to preserves sibling claims on the same instance")

	-- 2. Re-entrant claim handoff and node destroy during initial write
	const sigA = Interfacer.Signal("fromA")
	const sigB = Interfacer.Signal("fromB")
	local obsA = false
	sigA:OnObserved(function()
		obsA = true
	end)
	sigA:OnUnobserved(function()
		obsA = false
	end)
	local writtenVal: any = nil
	local handoff = true
	const reStub: any = setmetatable({}, {
		__newindex = function(self: any, _key: string, val: any)
			writtenVal = val
			if handoff then
				handoff = false
				Bind.To(sigB, self, "Val")
			end
		end,
	})
	const unbindA = Bind.To(sigA, reStub, "Val")
	expect.eq(type(unbindA), "function", "overridden Bind.to returns callable noop unbind")
	unbindA()
	expect(not obsA, "overridden Bind.to releases idle effect")
	expect.eq(writtenVal, "fromB", "re-entrant winner wrote its value")
	sigB:Set("fromB2")
	flush()
	expect.eq(writtenVal, "fromB2", "re-entrant winner continues driving target")

	const sigC = Interfacer.Signal("fromC")
	const destroyStub: any = setmetatable({}, {
		__newindex = function()
			sigC:Destroy()
		end,
	})
	const unbindC = Bind.To(sigC, destroyStub, "Val")
	expect.eq(type(unbindC), "function", "destroyed-mid-init Bind.to returns callable noop")
	local leakedC = 0
	Bind.Attach(destroyStub, "Val", false, function()
		leakedC += 1
	end)
	Bind.Release(destroyStub, "Val", false)
	expect.eq(leakedC, 0, "destroyed-mid-init Bind.to clears pendingClaim")

	-- 3. Promoted-single unbind paths (nil instSkip, nil skipBucket, sibling prop/attr retention, stale unbind)
	const a = Instance.new("TextLabel")
	const b = Instance.new("TextLabel")
	const s1 = Interfacer.Signal("v1")
	local s1Observed = false
	s1:OnObserved(function()
		s1Observed = true
	end)
	s1:OnUnobserved(function()
		s1Observed = false
	end)

	const u1 = Bind.To(s1, a, "Text")
	flush()
	const u2 = Bind.To(s1, b, "Text")
	u1()
	u2()
	expect(not s1Observed, "unbinding promoted single then second binding leaves signal unobserved")

	const u3 = Bind.To(s1, a, "Text")
	flush()
	const u4 = Bind.To(s1, a, "Attr", true)
	u3()
	u4()
	expect(not s1Observed, "unbinding promoted single with nil prop skipBucket succeeds cleanly")

	-- Two properties on same instance (binds[1] == nil, binds[2] keeps sibling)
	const uProp1 = Bind.To(s1, a, "Text")
	const uProp2 = Bind.To(s1, a, "Name")
	uProp1()
	s1:Set("propStay")
	flush()
	expect.eq(a.Name, "propStay", "unbinding one property keeps sibling property on same instance")
	uProp2()

	-- Two attributes on same instance (binds[2] == nil, binds[1] keeps sibling)
	const uAttr1 = Bind.To(s1, a, "A1", true)
	const uAttr2 = Bind.To(s1, a, "A2", true)
	uAttr1()
	s1:Set("attrStay")
	flush()
	expect.eq(a:GetAttribute("A2"), "attrStay", "unbinding one attribute keeps sibling attribute on same instance")
	uAttr2()

	-- Stale promoted unbind when rbx[a] was recreated with attributes only (binds[2] == nil)
	const uStale = Bind.To(s1, a, "Text")
	const uOther = Bind.To(s1, b, "Text")
	uStale()
	const uAttrOnly = Bind.To(s1, a, "Only", true)
	uStale()
	uOther()
	uAttrOnly()

	-- 4. Idle signal effect teardown while Bind.children stays attached, and full bindData reset on idle
	const host = Instance.new("Frame")
	const child1 = Instance.new("Frame")
	const child2 = Instance.new("Frame")
	const sharedSig = Interfacer.Signal(child1 :: Instance)
	const discShared = Bind.Children(sharedSig, host)
	const un1 = Interfacer.Listen(sharedSig, function() end)
	un1()
	const received: { Instance } = {}
	const un2 = Interfacer.Listen(sharedSig, function(v)
		table.insert(received, v)
	end)
	sharedSig:Set(child2)
	flush()
	settle()
	expect(#received == 1 and received[1] == child2, "re-listening after idle signal-effect teardown restarts effect")
	un2()
	discShared()

	const reuseSig = Interfacer.Signal(child1 :: Instance)
	local reuseObserved = false
	reuseSig:OnObserved(function()
		reuseObserved = true
	end)
	reuseSig:OnUnobserved(function()
		reuseObserved = false
	end)
	const unReuse = Interfacer.Listen(reuseSig, function() end)
	unReuse()
	expect(not reuseObserved, "unlistening idle node destroys its bind effect")
	Bind.Children(reuseSig, host)
	expect.eq(child1.Parent, host, "children mounted after prior bindData teardown")
	reuseSig:Destroy()
	expect.eq(child1.Parent, nil, "fresh destroyCleanup detaches children after bindData reset")

	for _, node in { nameSig, badSig, sigA, sigB, s1, sharedSig } :: { any } do
		node:Destroy()
	end
	for _, inst in { holder, a, b, host, child1, child2 } do
		inst:Destroy()
	end
end)

test("bind.listen, tag ancestry, fromSignal, on, and collection · edge cases", function()
	-- 1. Single pre-write listener registered before first flush fires on flush
	const lSig = Interfacer.Signal("A")
	const lbl = Instance.new("TextLabel")
	const unTo = Bind.To(lSig, lbl, "Text")
	const seen: { string } = {}
	const unListen = Interfacer.Listen(lSig, function(v)
		table.insert(seen, v)
	end)
	lSig:Set("B")
	flush()
	settle()
	expect(#seen == 1 and seen[1] == "B", "sole pre-write listener fires on first flush")
	unListen()
	unTo()
	lbl:Destroy()
	lSig:Destroy()

	-- 2. onTagChanged re-checks HasTag on AncestryChanged
	local stubTagged = false
	local ancestryCb: (() -> ())? = nil
	const tagStub: any = {
		HasTag = function()
			return stubTagged
		end,
		AncestryChanged = {
			Connect = function(_self: any, cb: () -> ())
				ancestryCb = cb
				return { Disconnect = function() end }
			end,
		},
		Destroying = {
			Connect = function()
				return { Disconnect = function() end }
			end,
		},
	}
	const tagEvents: { boolean } = {}
	const stopTag = Bind.OnTagChanged(tagStub, "AncestryTag", function(hasTag: boolean)
		table.insert(tagEvents, hasTag)
	end)
	assert(ancestryCb ~= nil, "AncestryChanged connected")
	stubTagged = true
	ancestryCb()
	expect(#tagEvents == 1 and tagEvents[1] == true, "AncestryChanged refreshes tag state")
	stopTag()

	-- 3. Interfacer.FromSignal with metatable non-function connect, userdata signals, and rawset Instance
	expectError(function()
		Interfacer.FromSignal(setmetatable({ Connect = 123 }, {}) :: any)
	end, "expects an RBXScriptSignal")

	local udCb: ((any) -> ())? = nil
	const udSig = newproxy(true)
	getmetatable(udSig).__index = {
		Connect = function(_self: any, cb: (any) -> ())
			udCb = cb
			return { Disconnect = function() end }
		end,
	}
	const udNode = Interfacer.FromSignal(udSig :: any, "init")
	expect.eq(udNode:Get(), "init", "userdata signal seeds from initial value")
	assert(udCb ~= nil, "userdata signal connected")
	udCb("fired")
	expect.eq(udNode:Get(), "fired", "userdata signal delivers updates")
	udNode:Destroy()

	const bareProxy = newproxy(false)
	expectError(function()
		Interfacer.FromSignal(bareProxy :: any)
	end, "expects an RBXScriptSignal")

	if not IS_ROBLOX then
		const fakeSigInst = Instance.new("Frame")
		rawset(fakeSigInst :: any, "Connect", function()
			return { Disconnect = function() end }
		end)
		expectError(function()
			Interfacer.FromSignal(fakeSigInst :: any)
		end, "expects an RBXScriptSignal")
		fakeSigInst:Destroy()
	end

	-- 4. Interfacer.On treats non-array tables (string keys or key 0) as single static values
	const depSig = Interfacer.Signal(1)
	const dictInput = { a = depSig }
	const zeroInput = { [0] = depSig }
	const dictComp = Interfacer.Computed(Interfacer.On(dictInput, function(input)
		return input
	end))
	const zeroComp = Interfacer.Computed(Interfacer.On(zeroInput, function(input)
		return input
	end))
	expect.eq(dictComp:Get(), dictInput, "string-keyed table is passed as a single input, not unpacked as array")
	expect.eq(zeroComp:Get(), zeroInput, "zero-keyed table is passed as a single input, not unpacked as array")
	dictComp:Destroy()
	zeroComp:Destroy()
	depSig:Destroy()

	if IS_ROBLOX then
		return
	end

	-- 5. Interfacer.Collection edge cases (duplicate add / unknown remove silence, index reindex on 3 items, partial CS, refresh dedup/equality)
	const services = (env.Compat :: any).services
	const prevCS = services.CollectionService
	const iA = Instance.new("Frame")
	const iB = Instance.new("Frame")
	const iC = Instance.new("Frame")
	const iUnknown = Instance.new("Frame")
	local addedCb: ((Instance) -> ())? = nil
	local removedCb: ((Instance) -> ())? = nil
	services.CollectionService = {
		GetTagged = function()
			return { iA, iB, iC }
		end,
		GetInstanceAddedSignal = function()
			return {
				Connect = function(_s: any, cb: (Instance) -> ())
					addedCb = cb
					return { Disconnect = function() end }
				end,
			}
		end,
		GetInstanceRemovedSignal = function()
			return {
				Connect = function(_s: any, cb: (Instance) -> ())
					removedCb = cb
					return { Disconnect = function() end }
				end,
			}
		end,
	}
	const col = Interfacer.Collection(".ThreeItems")
	local publishes = 0
	const unCol = Interfacer.Listen(col, function()
		publishes += 1
	end)
	assert(addedCb ~= nil and removedCb ~= nil, "tag callbacks attached")
	addedCb(iA)
	removedCb(iUnknown)
	flush()
	settle()
	expect.eq(publishes, 0, "duplicate add and unknown remove do not publish")

	-- Removing item 1 of 3 reindexes item 3 so removing item 3 succeeds
	removedCb(iA)
	removedCb(iC)
	expect(#col:Peek() == 1 and col:Peek()[1] == iB, "removing first then last of three items reindexes cleanly")
	unCol()
	col:Destroy()

	-- Partial signal (missing removedSig.Connect) skips fast path without throwing
	services.CollectionService = {
		GetTagged = function()
			return {}
		end,
		GetInstanceAddedSignal = function()
			return {
				Connect = function()
					return { Disconnect = function() end }
				end,
			}
		end,
		GetInstanceRemovedSignal = function()
			return {}
		end,
	}
	const partialCol = Interfacer.Collection(".Partial")
	expect.eq(#partialCol:Peek(), 0, "partial CollectionService signals fall through cleanly")
	partialCol:Destroy()

	-- QueryDescendants refresh: nil return, duplicate dedup, unchanged silence, and same-length reorder publish
	services.CollectionService = {}
	const qRoot = Instance.new("Folder")
	const qRootAny: any = qRoot
	local queryResult: any = { iA, iA, iB }
	rawset(qRootAny, "QueryDescendants", function()
		return queryResult
	end)
	const qCol = Interfacer.Collection("Frame", qRoot)
	expect(#qCol:Peek() == 2 and qCol:Peek()[1] == iA and qCol:Peek()[2] == iB, "refresh deduplicates returned items")

	local qPublishes = 0
	const unQ = Interfacer.Listen(qCol, function()
		qPublishes += 1
	end)
	qRootAny.DescendantAdded:Fire(iC)
	flush()
	settle()
	expect.eq(qPublishes, 0, "refresh with unchanged result does not publish")

	queryResult = { iB, iA }
	qRootAny.DescendantAdded:Fire(iC)
	flush()
	settle()
	expect(
		qPublishes == 1 and qCol:Peek()[1] == iB and qCol:Peek()[2] == iA,
		"refresh with same-length reordered result publishes"
	)

	queryResult = nil
	qRootAny.DescendantAdded:Fire(iC)
	flush()
	settle()
	expect.eq(qPublishes, 1, "non-table QueryDescendants return is ignored safely")

	unQ()
	qCol:Destroy()
	services.CollectionService = prevCS
	for _, inst in { iA, iB, iC, iUnknown, qRoot } do
		inst:Destroy()
	end
end)

test("listen · throwing initial computed evaluation cleans up effect without leaking on later flushes", function()
	const trigger = Interfacer.Signal(0)
	local evals = 0
	const badComp = Interfacer.Computed(function()
		evals += 1
		const _ = trigger()
		error("listen boom")
	end)
	const ok = pcall(function()
		Interfacer.Listen(badComp, function() end)
	end)
	expect(not ok, "Interfacer.Listen propagates initial computed error")
	const evalsAfterFail = evals
	const warnings = env.warnings(function()
		trigger(1)
		flush()
	end)
	expect(
		#warnings == 0 and evals == evalsAfterFail,
		`failed Interfacer.Listen left no leaking effect (warnings={#warnings}, evals={evals}/{evalsAfterFail})`
	)
	badComp:Destroy()
	trigger:Destroy()
end)

test("listen · second Interfacer.Listen on throwing computed propagates error without leaking listener", function()
	const trigger = Interfacer.Signal(0)
	const comp = Interfacer.Computed(function()
		const v = trigger()
		if v > 0 then
			error("second listen boom")
		end
		return v
	end)
	local firstCalls = 0
	const un1 = Interfacer.Listen(comp, function()
		firstCalls += 1
	end)
	local secondCalls = 0
	trigger(1)
	const ok, err = pcall(function()
		Interfacer.Listen(comp, function()
			secondCalls += 1
		end)
	end)
	expect(
		not ok and string.find(tostring(err), "second listen boom", 1, true) ~= nil,
		"second Interfacer.Listen propagates error from throwing dirty computed"
	)

	trigger(-1)
	flush()
	settle()
	expect(firstCalls == 1, "existing first listener remains functional after failed second listen")
	expect(secondCalls == 0, "failed second Interfacer.Listen did not register a leaking listener")

	un1()
	comp:Destroy()
	trigger:Destroy()
end)

test("listen · Interfacer.Listen on already-bound throwing computed propagates error cleanly", function()
	const trigger = Interfacer.Signal(0)
	const comp = Interfacer.Computed(function()
		const v = trigger()
		if v > 0 then
			error("bound listen boom")
		end
		return `val:{v}`
	end)
	const lbl = Instance.new("TextLabel")
	const unbind = Bind.To(comp, lbl, "Text")
	expect.eq(lbl.Text, "val:0", "initial Bind.to applies computed value")

	trigger(1)
	local listenerCalls = 0
	const ok, err = pcall(function()
		Interfacer.Listen(comp, function()
			listenerCalls += 1
		end)
	end)
	expect(
		not ok and string.find(tostring(err), "bound listen boom", 1, true) ~= nil,
		"Interfacer.Listen on already-bound throwing computed propagates error"
	)
	expect.eq(lbl.Text, "val:0", "Bind.to value unchanged after failed Interfacer.Listen")

	trigger(-1)
	flush()
	settle()
	expect.eq(lbl.Text, "val:-1", "existing Bind.to continues updating after failed Interfacer.Listen")
	expect.eq(listenerCalls, 0, "failed Interfacer.Listen did not register a leaking listener")

	unbind()
	lbl:Destroy()
	comp:Destroy()
	trigger:Destroy()
end)

test("collection · fallback DescendantRemoving schedules coalesced deferred refresh for :empty/:has/:not", function()
	if env.IS_ROBLOX then
		return
	end
	const services = (env.Compat :: any).services
	const prevCS = services.CollectionService
	services.CollectionService = {}

	const qRoot = Instance.new("Folder")
	const qRootAny: any = qRoot
	const box = Instance.new("Frame")
	box.Parent = qRoot
	const childA = Instance.new("Frame")
	childA.Parent = box
	const childB = Instance.new("Frame")
	childB.Parent = box

	local detached = false
	local queryCalls = 0
	rawset(qRootAny, "QueryDescendants", function()
		queryCalls += 1
		if detached then
			return { box }
		end
		return {}
	end)

	const col = Interfacer.Collection("Frame:empty", qRoot)
	expect.eq(#col:Peek(), 0, "initial :empty collection is empty while children are attached")
	const callsAfterInit = queryCalls

	-- Simulate Roblox DescendantRemoving firing BEFORE child.Parent changes
	qRootAny.DescendantRemoving:Fire(childA)
	qRootAny.DescendantRemoving:Fire(childB)
	expect.eq(#col:Peek(), 0, "synchronous DescendantRemoving still sees children attached")
	const callsBeforeDefer = queryCalls

	-- Detach completes immediately after DescendantRemoving signals finish
	detached = true
	settle()
	expect.eq(#col:Peek(), 1, "deferred refresh picks up :empty match after detachment completes")
	expect.eq(col:Peek()[1], box, "deferred refresh returns newly empty container")
	expect.eq(
		queryCalls - callsBeforeDefer,
		1,
		`multiple synchronous removals coalesce into one deferred refresh (init={callsAfterInit}, after={queryCalls})`
	)

	-- Destroying the collection before the deferred callback runs skips refresh
	const callsBeforeDestroy = queryCalls
	qRootAny.DescendantRemoving:Fire(childA)
	const callsAfterSyncRemove = queryCalls
	col:Destroy()
	settle()
	expect.eq(
		queryCalls,
		callsAfterSyncRemove,
		`destroyed collection skips queued deferred refresh (before={callsBeforeDestroy}, after={queryCalls})`
	)

	services.CollectionService = prevCS
	for _, inst in { childA, childB, box, qRoot } do
		inst:Destroy()
	end
end)

test("portal · captures active Interfacer.Context for reactive target, child factories, and error restore", function()
	const ThemeCtx = Interfacer.Context("default")
	const TargetCtx = Interfacer.Context(nil :: Instance?)

	const overlayA = Instance.new("Frame")
	const overlayB = Instance.new("Frame")
	const host = Instance.new("Frame")
	const targetTick = Interfacer.Signal(0)
	const labelTick = Interfacer.Signal(1)
	const useB = Interfacer.Signal(false)

	local capturedPortal: any = nil
	local staticPortal: any = nil
	ThemeCtx:Provide("dark", function()
		TargetCtx:Provide(overlayA, function()
			capturedPortal = Interfacer.Portal(function()
				targetTick()
				return if useB() then overlayB else TargetCtx:Get()
			end, function()
				return Interfacer.New("TextLabel")({
					Name = "PortalLabel",
					Text = `{ThemeCtx:Get()}:{labelTick()}`,
				})
			end)
			staticPortal = Interfacer.Portal(overlayA, {
				function()
					return Interfacer.New("TextLabel")({
						Name = "StaticPortalLabel",
						Text = ThemeCtx:Get(),
					})
				end,
			})
		end)
	end)

	-- Mount AFTER provide exits and inside a conflicting context to prove creation-site capture
	local scope: any = nil
	ThemeCtx:Provide("override", function()
		scope = Interfacer.Scope(function()
			Interfacer.New("Frame")({
				Parent = host,
				capturedPortal,
				staticPortal,
			})
		end)
	end)
	flush()

	const lbl1 = overlayA:FindFirstChild("PortalLabel") :: TextLabel?
	const staticLbl = overlayA:FindFirstChild("StaticPortalLabel") :: TextLabel?
	expect(lbl1 ~= nil and lbl1.Text == "dark:1", "portal reactive target and child factory read captured context")
	expect(staticLbl ~= nil and staticLbl.Text == "dark", "static-target portal table factory reads captured context")

	-- Later reactive child update outside provide still uses captured context
	labelTick:Set(2)
	flush()
	const lbl2 = overlayA:FindFirstChild("PortalLabel") :: TextLabel?
	expect(lbl2 ~= nil and lbl2.Text == "dark:2", "portal child factory retains captured context across updates")

	-- Later reactive target update outside provide still uses captured context
	useB:Set(true)
	flush()
	const lblB = overlayB:FindFirstChild("PortalLabel") :: TextLabel?
	expect(lblB ~= nil and lblB.Text == "dark:2", "portal remount on target switch preserves captured context")
	useB:Set(false)
	targetTick:Set(1)
	flush()
	const lblBack = overlayA:FindFirstChild("PortalLabel") :: TextLabel?
	expect(lblBack ~= nil and lblBack.Text == "dark:2", "portal target getter reads captured TargetCtx on re-run")

	-- Error inside portal child factory restores caller context frame cleanly
	local badPortal: any = nil
	ThemeCtx:Provide("inner", function()
		badPortal = Interfacer.Portal(overlayB, function()
			error("portal ctx boom", 0)
		end)
	end)
	ThemeCtx:Provide("outer", function()
		const ok = pcall(function()
			Interfacer.New("Frame")({ badPortal })
		end)
		expect(not ok, "throwing portal factory propagates error")
		expect.eq(ThemeCtx:Get(), "outer", "caller context is restored after portal mount error")
	end)

	scope:Destroy()
	for _, sig in { targetTick, labelTick, useB } :: { any } do
		sig:Destroy()
	end
	for _, inst in { host, overlayA, overlayB } do
		inst:Destroy()
	end
end)

test(
	"bind · Interfacer.Collection rootless CreateCollection target and rooted fallback AddTag/RemoveTag & reparenting",
	function()
		if env.IS_ROBLOX then
			return
		end

		const services = (env.Compat :: any).services
		const prevCS = services.CollectionService

		-- 1. Rootless Interfacer.Collection(query) passes `game` to CollectionService:CreateCollection
		const fakeGame = Instance.new("Folder")
		fakeGame.Name = "FakeDataModel"
		const bindEnv = (getfenv :: any)(Bind.Collection)
		const prevGame = bindEnv.game
		local seenRoot: any = "unset"
		services.CollectionService = {
			CreateCollection = function(_self: any, _query: string, colRoot: any)
				seenRoot = colRoot
				return {
					ForEach = function() end,
					Destroy = function() end,
				}
			end,
		}
		const okRootless, errRootless = pcall(function()
			bindEnv.game = fakeGame
			const col = Interfacer.Collection("Frame.Item")
			col:Destroy()
		end)
		bindEnv.game = prevGame
		services.CollectionService = prevCS
		fakeGame:Destroy()
		if not okRootless then
			error(errRootless, 0)
		end
		expect.eq(seenRoot, fakeGame, "rootless CreateCollection receives game as root")

		-- 2. Single-tag rooted fallback responds to AddTag, RemoveTag, and reparenting in/out of root
		const tagRoot = Instance.new("Folder")
		tagRoot.Parent = workspace
		const outside = Instance.new("Folder")
		outside.Parent = workspace
		const initialIn = Instance.new("Frame")
		initialIn.Parent = tagRoot
		initialIn:AddTag("Hero")
		const initialOut = Instance.new("Frame")
		initialOut.Parent = outside
		initialOut:AddTag("Hero")

		const liveCS = prevCS
		services.CollectionService = {
			GetTagged = function(_self: any, tag: string)
				return liveCS:GetTagged(tag)
			end,
			GetInstanceAddedSignal = function(_self: any, tag: string)
				return liveCS:GetInstanceAddedSignal(tag)
			end,
			GetInstanceRemovedSignal = function(_self: any, tag: string)
				return liveCS:GetInstanceRemovedSignal(tag)
			end,
			HasTag = function(_self: any, inst: Instance, tag: string)
				return liveCS:HasTag(inst, tag)
			end,
		}
		const addedSigBefore = liveCS:GetInstanceAddedSignal("Hero"):connections()
		const removedSigBefore = liveCS:GetInstanceRemovedSignal("Hero"):connections()
		const rootAddedBefore = (tagRoot :: any).DescendantAdded:connections()
		const rootRemovingBefore = (tagRoot :: any).DescendantRemoving:connections()

		const rootedTagCol = Interfacer.Collection(".Hero", tagRoot)
		expect(
			#rootedTagCol:Peek() == 1 and rootedTagCol:Peek()[1] == initialIn,
			"single-tag rooted fallback seeds only descendants of root"
		)

		-- AddTag on existing descendant inside root adds it; AddTag outside root is ignored
		const insideLate = Instance.new("Frame")
		insideLate.Parent = tagRoot
		const outsideLate = Instance.new("Frame")
		outsideLate.Parent = outside
		outsideLate:AddTag("Hero")
		expect.eq(#rootedTagCol:Peek(), 1, "AddTag outside root is ignored")
		insideLate:AddTag("Hero")
		expect(
			#rootedTagCol:Peek() == 2 and rootedTagCol:Peek()[2] == insideLate,
			"single-tag rooted fallback adds existing descendant on AddTag"
		)

		-- RemoveTag removes it
		initialIn:RemoveTag("Hero")
		expect(
			#rootedTagCol:Peek() == 1 and rootedTagCol:Peek()[1] == insideLate,
			"single-tag rooted fallback removes descendant on RemoveTag"
		)

		-- Reparenting a pre-tagged instance into root adds it; reparenting container out removes descendants
		const carrier = Instance.new("Folder")
		const preTagged = Instance.new("Frame")
		preTagged:AddTag("Hero")
		preTagged.Parent = carrier
		carrier.Parent = tagRoot
		expect(
			#rootedTagCol:Peek() == 2 and rootedTagCol:Peek()[2] == preTagged,
			"single-tag rooted fallback adds pre-tagged instance reparented into root"
		)
		carrier.Parent = outside
		expect(
			#rootedTagCol:Peek() == 1 and rootedTagCol:Peek()[1] == insideLate,
			"single-tag rooted fallback removes tagged descendants reparented out of root"
		)

		rootedTagCol:Destroy()
		expect.eq(
			liveCS:GetInstanceAddedSignal("Hero"):connections(),
			addedSigBefore,
			"destroy cleans tag added listener"
		)
		expect.eq(
			liveCS:GetInstanceRemovedSignal("Hero"):connections(),
			removedSigBefore,
			"destroy cleans tag removed listener"
		)
		expect.eq(
			(tagRoot :: any).DescendantAdded:connections(),
			rootAddedBefore,
			"destroy cleans DescendantAdded listener"
		)
		expect.eq(
			(tagRoot :: any).DescendantRemoving:connections(),
			rootRemovingBefore,
			"destroy cleans DescendantRemoving listener"
		)

		-- 3. Selector rooted QueryDescendants fallback responds to AddTag / RemoveTag on existing descendants
		const qRoot = Instance.new("Folder")
		qRoot.Parent = workspace
		const qFrame = Instance.new("Frame")
		qFrame.Parent = qRoot
		const qOutside = Instance.new("Frame")
		qOutside.Parent = outside
		local queryRuns = 0
		rawset(qRoot :: any, "QueryDescendants", function(self: any, _q: string)
			queryRuns += 1
			const found: { Instance } = {}
			for _, child in self:GetDescendants() do
				if child:IsA("Frame") and child:HasTag("ActiveBtn") then
					table.insert(found, child)
				end
			end
			return found
		end)

		const qTagAddBefore = liveCS:GetInstanceAddedSignal("ActiveBtn"):connections()
		const qTagRemBefore = liveCS:GetInstanceRemovedSignal("ActiveBtn"):connections()
		const selectorCol = Interfacer.Collection("Frame.ActiveBtn", qRoot)
		expect.eq(#selectorCol:Peek(), 0, "selector fallback initially excludes untagged descendant")
		expect.eq(queryRuns, 1, "selector fallback runs initial QueryDescendants")

		qOutside:AddTag("ActiveBtn")
		expect.eq(queryRuns, 1, "AddTag outside queryRoot does not trigger QueryDescendants refresh")

		qFrame:AddTag("ActiveBtn")
		expect(
			#selectorCol:Peek() == 1 and selectorCol:Peek()[1] == qFrame,
			"selector QueryDescendants fallback updates when existing descendant gains tag"
		)
		expect.eq(queryRuns, 2, "AddTag on descendant refreshed QueryDescendants")

		qFrame:RemoveTag("ActiveBtn")
		expect.eq(
			#selectorCol:Peek(),
			0,
			"selector QueryDescendants fallback updates when existing descendant loses tag"
		)
		expect.eq(queryRuns, 3, "RemoveTag on descendant refreshed QueryDescendants")

		selectorCol:Destroy()
		expect.eq(
			liveCS:GetInstanceAddedSignal("ActiveBtn"):connections(),
			qTagAddBefore,
			"destroy cleans selector tag added listener"
		)
		expect.eq(
			liveCS:GetInstanceRemovedSignal("ActiveBtn"):connections(),
			qTagRemBefore,
			"destroy cleans selector tag removed listener"
		)

		services.CollectionService = prevCS
		for _, inst in
			{ initialIn, initialOut, insideLate, outsideLate, carrier, tagRoot, qFrame, qOutside, qRoot, outside }
		do
			inst:Destroy()
		end
	end
)

test("portal · cyclic child tables mount without stack overflow and unmount cleanly", function()
	const target = Instance.new("Folder")
	const child = Interfacer.New("Frame")({ Name = "PortalLeaf" })
	const cyc: any = { child }
	cyc[2] = cyc

	const a: any = {}
	const b: any = {}
	a[1] = b
	b[1] = a
	cyc[3] = a

	const host = Interfacer.New("Frame")({
		Interfacer.Portal(target, cyc),
	})
	flush()
	expect.eq(child.Parent, target, "cyclic portal child table mounts leaf into target")

	host:Destroy()
	flush()
	expect.eq(child.Parent, nil, "destroying portal host unmounts cyclic portal leaf")
	child:Destroy()
	target:Destroy()
end)

test("Interfacer(...) · custom :Connect() and :connect() signals work with 1 or 2 arguments", function()
	local cbUpper: ((any) -> ())? = nil
	local discUpper = 0
	const upperSig = {
		Connect = function(_self: any, fn: (any) -> ())
			cbUpper = fn
			return function()
				discUpper += 1
				cbUpper = nil
			end
		end,
	}

	const n1 = Interfacer(upperSig)
	expect.eq(n1:Peek(), nil, "1-arg Interfacer(customSig) starts nil")
	assert(cbUpper ~= nil, "1-arg Interfacer(customSig) connects");
	(cbUpper :: any)("hello")
	expect.eq(n1:Peek(), "hello", "1-arg Interfacer(customSig) updates on fire")
	n1:Destroy()
	expect.eq(discUpper, 1, "1-arg Interfacer(customSig) disconnects on destroy")

	local cbLower: ((any) -> ())? = nil
	local discLower = 0
	const lowerSig = {
		Connect = function(_self: any, fn: (any) -> ())
			cbLower = fn
			return function()
				discLower += 1
				cbLower = nil
			end
		end,
	}

	const n2 = Interfacer(lowerSig, 42)
	expect.eq(n2:Peek(), 42, "2-arg Interfacer(customSig, initial) seeds initial value")
	assert(cbLower ~= nil, "2-arg Interfacer(customSig, initial) connects");
	(cbLower :: any)(99)
	expect.eq(n2:Peek(), 99, "2-arg Interfacer(customSig, initial) updates on fire")
	n2:Destroy()
	expect.eq(discLower, 1, "2-arg Interfacer(customSig, initial) disconnects on destroy")
end)

test("bind · abandoned listeners, property claims, and watched parents collect without ephemeron leaks", function()
	const collect = if env.IS_ROBLOX then nil else (_G :: any).collectgarbage
	if type(collect) ~= "function" then
		return
	end
	const weak: { [number]: any } = setmetatable({}, { __mode = "v" }) :: any
	do
		-- Use an isolated sert.env so the shared test harness engine does not retain mock Instances
		const iso = env.sert.env.new({ isClient = true })
		for i = 1, 10 do
			const sig = Interfacer.Signal(i)
			Interfacer.Listen(sig, function() end)
			const f1 = iso.Instance.new("Frame")
			Interfacer.Edit(f1)({ Name = sig })
			const f2 = iso.Instance.new("Frame")
			Interfacer.Edit(f2)({
				Name = function()
					return `fn_{sig()}`
				end,
			})
			const parent = iso.Instance.new("Frame")
			const child = iso.Instance.new("Frame")
			Interfacer.Edit(parent)({ child })
			weak[#weak + 1] = sig
			weak[#weak + 1] = f1
			weak[#weak + 1] = f2
			weak[#weak + 1] = parent
		end
		flush()
	end
	collect("collect")
	collect("collect")
	local retained = 0
	for _ in weak do
		retained += 1
	end
	expect.eq(retained, 0, "abandoned listen/to/toFn/watchedParent entries must be garbage collected")
end)
