--!nonstrict
const env = if game
	then require(game:GetService("ReplicatedStorage"):WaitForChild("Interfacer.lib"):WaitForChild("env")) :: any
	else require("../lib/env") :: any

const Interfacer = env.Interfacer
const sert = env.sert
const test = sert.test
const expect = sert
const flush = Interfacer.Flush
const settle = env.settle
const Instance = env.Instance
const workspace = env.workspace
const Find = Interfacer.Find
const expectError = sert.throws

const function tagsOf(instance: Instance): string
	const tags = instance:GetTags()
	table.sort(tags)
	return table.concat(tags, ",")
end

test("new · rejects a non-string className", function()
	expectError(function()
		Interfacer.New(123 :: any)
	end, "String expected, got number")
end)

test("edit · Interfacer.Tag takes a string, an array, a node, a function or a mixed array; reactive tags swap", function()
	const status, alive = Interfacer.Signal("Idle"), Interfacer.Signal(true)
	const cases = {
		{ "Enemy", "Enemy", "Enemy" },
		{ { "Enemy", "Boss" }, "Boss,Enemy", "Boss,Enemy" },
		{ status, "Idle", "Running" },
		{
			function()
				return if alive() then "Alive" else "Dead"
			end,
			"Alive",
			"Dead",
		},
		{ { "Enemy", status }, "Enemy,Idle", "Enemy,Running" },
	}
	const frames = {}
	const s = Interfacer.Scope(function()
		for i, case in cases do
			frames[i] = Instance.new("Frame")
			Interfacer.Edit(frames[i])({ Interfacer.Tag(case[1]) })
		end
	end)
	flush()
	for i, case in cases do
		expect.eq(tagsOf(frames[i]), case[2], `case {i} applied`)
	end
	status:Set("Running")
	alive:Set(false)
	flush()
	for i, case in cases do
		expect.eq(tagsOf(frames[i]), case[3], `case {i} after its nodes changed`)
	end
	s:Destroy()
	status:Set("Done")
	flush()
	expect.eq(tagsOf(frames[3]), "Running", "the scope's Destroy ends the binding, leaving the last tag in place")
	for _, frame in frames do
		frame:Destroy()
	end
end)

test("edit · a Interfacer.Tag node diffs its table or string value, keeping tags a static sibling declares", function()
	const frame = Instance.new("Frame")
	const tags = Interfacer.Signal({ "A", "B" } :: any)
	const s = Interfacer.Scope(function()
		Interfacer.Edit(frame)({ Interfacer.Tag({ "S", tags }) })
	end)
	flush()
	expect.eq(tagsOf(frame), "A,B,S")
	for _, step in
		{ { { "B", "C" }, "B,C,S" }, { "B", "B,S" }, { { "B", "D" }, "B,D,S" }, { "S", "S" }, { "E", "E,S" } }
	do
		tags:Set(step[1])
		flush()
		expect.eq(
			tagsOf(frame),
			step[2],
			`after {if type(step[1]) == "table" then table.concat(step[1], "+") else step[1]}`
		)
	end
	s:Destroy()
	frame:Destroy()
end)

test("edit · a Interfacer.Tag node bound without an owner stops when the instance is destroyed", function()
	const frame = Instance.new("Frame")
	const status = Interfacer.Signal("Idle")
	Interfacer.Edit(frame)({ Interfacer.Tag(status) })
	status:Set("Running")
	flush()
	expect.eq(tagsOf(frame), "Running", "the node's tag swaps on the flush")
	frame:Destroy()
	settle()
	status:Set("Done")
	flush()
	expect.eq(tagsOf(frame), "Running", "the binding ends with the instance")
end)

test("edit · Interfacer.Changed rejects a node, a non-function value, empty names, or an event key", function()
	const label = Instance.new("TextButton")
	const mirror = Interfacer.Signal(nil)
	expectError(function()
		Interfacer.Changed("Text", mirror :: any)
	end, "use Interfacer.Model(node) for two-way binding")
	expectError(function()
		Interfacer.Edit(label)({ Interfacer.Changed({ Text = mirror :: any }) })
	end, "Interfacer.Changed.Text is a node")
	expectError(function()
		Interfacer.Edit(label)({ Interfacer.Changed.Attribute({ Level = mirror :: any }) })
	end, "Interfacer.Changed.Attribute.Level is a node")
	expectError(function()
		Interfacer.Edit(label)({ Interfacer.Changed.Tag({ Boss = mirror :: any }) })
	end, "Interfacer.Changed.Tag.Boss is a node")
	expectError(function()
		Interfacer.Changed("Text", "nope" :: any)
	end, "expects a listener function")
	expectError(function()
		Interfacer.Edit(label)({ Interfacer.Changed({ Text = "nope" :: any }) })
	end, "expects a function")
	expectError(function()
		Interfacer.Edit(label)({ Interfacer.Changed("Activated", function() end) })
	end, "connect `Activated` as a top-level key")
	expectError(function()
		Interfacer.Changed("", function() end)
	end, "name cannot be empty")
	expectError(function()
		Interfacer.Changed.Attribute("", function() end)
	end, "name cannot be empty")
	expectError(function()
		Interfacer.Changed.Tag("", function() end)
	end, "name cannot be empty")
	expectError(function()
		Interfacer.Changed(123 :: any)
	end, "expects (name, listener) or a listener map")
	expectError(function()
		Interfacer.Attribute("", 1)
	end, "attribute name cannot be empty")
	expectError(function()
		Interfacer.Attribute(123 :: any)
	end, "expects (name, value), an attribute map, or (instance, name)")
	expectError(function()
		Interfacer.Tag("")
	end, "tag name cannot be empty")
	expectError(function()
		Interfacer.Tag(123 :: any)
	end, "expects a tag name")
	expectError(function()
		Interfacer.Ref(123 :: any)
	end, "expects a writable state node or callback")
	label:Destroy()
end)

test("edit · Interfacer.Changed listeners get the new value and end with the scope; a frozen map is taken as is", function()
	const label = Instance.new("TextLabel")
	label:SetAttribute("Score", 1)
	const texts, scores = {}, {}
	const s = Interfacer.Scope(function()
		Interfacer.Edit(label)({
			Interfacer.Changed(table.freeze({
				Text = function(text)
					table.insert(texts, text)
				end,
			})),
			Interfacer.Changed.Attribute(table.freeze({
				Score = function(score)
					table.insert(scores, score)
				end,
			})),
		})
	end)
	settle()
	expect(#texts == 0 and #scores == 0, "nothing fires on connect")
	label.Text = "b"
	label:SetAttribute("Score", 2)
	settle()
	expect(texts[1] == "b" and scores[1] == 2, "each listener is called with the new value")
	s:Destroy()
	label.Text = "c"
	label:SetAttribute("Score", 3)
	settle()
	expect(#texts == 1 and #scores == 1, "both connections end with the scope")
	label:Destroy()
end)

test("edit · handlers run with the contexts provided where they were declared", function()
	const ctx = Interfacer.Context("default")
	const label = Instance.new("TextLabel")
	const seen = {}
	const s = Interfacer.Scope(function()
		ctx:Provide("declared", function()
			Interfacer.Edit(label)({
				Interfacer.Changed("Text", function()
					table.insert(seen, `listener {ctx:Get()}`)
				end),
				function()
					table.insert(seen, `action {ctx:Get()}`)
				end,
			})
		end)
	end)
	settle()
	label.Text = "b"
	settle()
	expect(table.find(seen, "action declared") ~= nil, "an init action reads the declared value")
	expect(table.find(seen, "listener declared") ~= nil, "a change listener reads the declared value")
	expect(ctx:Get() == "default", "and the caller's value is restored")
	s:Destroy()
	label:Destroy()
end)

test("edit · handlers declared outside any provide read what their caller provides", function()
	const listeners = {}
	const stub = { Text = "a" }
	function stub:GetPropertyChangedSignal()
		return {
			Connect = function(_, fn)
				table.insert(listeners, fn)
				return { Disconnect = function() end }
			end,
		}
	end
	stub.Destroying = {
		Once = function()
			return { Disconnect = function() end }
		end,
	}
	const ctx = Interfacer.Context("default")
	local seen
	const s = Interfacer.Scope(function()
		Interfacer.Edit(stub)({
			Interfacer.Changed("Text", function()
				seen = ctx:Get()
			end),
		})
	end)
	ctx:Provide("caller", function()
		listeners[1]()
	end)
	expect(seen == "default", "handlers declared at root preserve root defaults against caller provide")
	s:Destroy()
end)

test("edit · init actions run via task.defer, after the instance is parented", function()
	local ran, parentSeen = 0, nil
	const holder = Instance.new("Folder")
	const frame = Interfacer.New("Frame")({
		Parent = holder,
		function(inst)
			ran += 1
			parentSeen = inst.Parent
		end,
	})
	expect(ran == 0, "an init action waits for the deferred queue")
	settle()
	expect(ran == 1, "init action ran")
	expect(parentSeen == holder, "and saw the Parent the table set last")
	frame:Destroy()
	holder:Destroy()
end)

test("new · an event handler runs with the contexts provided where it was declared", function()
	const ctx = Interfacer.Context("default")
	const seen = {}
	const event = ctx:Provide("declared", function()
		return Interfacer.New("BindableEvent")({
			Event = function(tag)
				table.insert(seen, `{tag} {ctx:Get()}`)
			end,
		})
	end)
	ctx:Provide("caller", function()
		event:Fire("bound")
	end)
	settle()
	expect(table.find(seen, "bound declared") ~= nil, "a handler declared under provide reads that value")
	event:Destroy()
end)

test("new · a node or a function value binds a property, and edit binds one on an existing instance", function()
	const text, count = Interfacer("hello"), Interfacer(1)
	const existing = Instance.new("TextLabel")
	local label, counter
	const s = Interfacer.Scope(function()
		label = Interfacer.New("TextLabel")({ Text = text })
		counter = Interfacer.New("TextLabel")({
			Text = function()
				return "Count: " .. count
			end,
		})
		Interfacer.Edit(existing)({ Name = "Edited", Text = text })
	end)
	flush()
	expect(label.Text == "hello" and counter.Text == "Count: 1", "bound to the initial values")
	expect(existing.Name == "Edited" and existing.Text == "hello", "edit applies static props and bindings")
	text("world")
	count(2)
	flush()
	expect(label.Text == "world" and counter.Text == "Count: 2", "properties track their node and function")
	expect(existing.Text == "world", "and so does the existing instance's")
	s:Destroy()
	existing:Destroy()
end)

test("new · children at numeric indices and in plain arrays are parented and numbered", function()
	local a, b, c, parent
	const s = Interfacer.Scope(function()
		a = Interfacer.New("TextLabel")({ Name = "A" })
		b = Interfacer.New("TextLabel")({ Name = "B" })
		c = Interfacer.New("TextLabel")({ Name = "C" })
		parent = Interfacer.New("Frame")({
			Name = "Parent",
			a,
			{ b, c },
		})
	end)
	expect(a.Parent == parent and b.Parent == parent and c.Parent == parent, "every child parented")
	expect(a.LayoutOrder == 1 and b.LayoutOrder == 2 and c.LayoutOrder == 3, "children get incrementing LayoutOrder")
	s:Destroy()
end)

test("new · an explicit LayoutOrder 0 is kept, siblings still auto-number", function()
	local first, second, third
	const s = Interfacer.Scope(function()
		first = Interfacer.New("TextLabel")({ Name = "First", LayoutOrder = 0 })
		second = Interfacer.New("TextLabel")({ Name = "Second" })
		third = Interfacer.New("TextLabel")({ Name = "Third", LayoutOrder = 1 })
		Interfacer.New("Frame")({ first, second, third })
	end)
	expect(first.LayoutOrder == 0, "an explicit zero stays zero instead of taking its index")
	expect(second.LayoutOrder == 1, "the next child without an order numbers from 1")
	expect(third.LayoutOrder == 1, "an explicit order is never touched")
	s:Destroy()
end)

test("new · array flattening binds a node child (Interfacer.Show)", function()
	const cond = Interfacer.Signal(true)
	local static, shown, parent
	const s = Interfacer.Scope(function()
		shown = Interfacer.Show(cond, function()
			return Interfacer.New("Frame")({ Name = "Shown" })
		end)
		static = Interfacer.New("TextLabel")({ Name = "Static" })
		parent = Interfacer.New("Frame")({
			Name = "Parent",
			{ static, shown },
		})
	end)
	flush()
	expect(parent:FindFirstChild("Static") ~= nil, "static array child parented")
	expect(parent:FindFirstChild("Shown") ~= nil, "node child in the array mounted via Bind.children")
	cond:Set(false)
	flush()
	expect(parent:FindFirstChild("Shown") == nil, "node child unmounts when its source goes falsy")
	s:Destroy()
end)

test("new · Interfacer.Model two-way binds a property", function()
	const text = Interfacer.Signal("hello")
	local box
	const s = Interfacer.Scope(function()
		box = Interfacer.New("TextBox")({
			Text = Interfacer.Model(text),
		})
	end)
	flush()
	expect(box.Text == "hello", "instance is driven from the node (authored value wins)")

	text:Set("world")
	flush()
	expect(box.Text == "world", "writing the node updates the instance")

	box.Text = "typed"
	settle()
	flush()
	expect(text() == "typed", "changing the instance writes back to the node")
	s:Destroy()
end)

test("new · Interfacer.Model two-way binds an attribute via Interfacer.Attribute", function()
	const level = Interfacer.Signal(1)
	local frame
	const s = Interfacer.Scope(function()
		frame = Interfacer.New("Frame")({
			Interfacer.Attribute("Level", Interfacer.Model(level)),
		})
	end)
	flush()
	expect(frame:GetAttribute("Level") == 1, "attribute driven from the node")

	level:Set(5)
	flush()
	expect(frame:GetAttribute("Level") == 5, "writing the node updates the attribute")

	frame:SetAttribute("Level", 9)
	settle()
	flush()
	expect(level() == 9, "changing the attribute writes back to the node")
	s:Destroy()
end)

test("new · Interfacer.Ref (callback and node forms)", function()
	local captured
	const refNode = Interfacer.Signal(nil)
	const s = Interfacer.Scope(function()
		Interfacer.New("Frame")({
			Interfacer.Ref(function(inst)
				captured = inst
			end),
		})
		Interfacer.New("Frame")({ Interfacer.Ref(refNode) })
	end)
	expect(captured ~= nil and captured:IsA("Frame"), "Interfacer.Ref callback received the instance")
	expect(refNode() ~= nil and refNode():IsA("Frame"), "Interfacer.Ref node set to the instance")
	s:Destroy()
end)

test("new · Interfacer.Attribute sets and clears static attributes", function()
	const f = Interfacer.New("Frame")({ Interfacer.Attribute({ Level = 7, Tag = "boss" }) })
	expect(f:GetAttribute("Level") == 7, "static numeric attribute set")
	expect(f:GetAttribute("Tag") == "boss", "static string attribute set")
	Interfacer.Edit(f)({ Interfacer.Attribute("Level", nil) })
	expect(f:GetAttribute("Level") == nil, "Interfacer.Attribute(name, nil) clears attribute")
	f:Destroy()
end)

test("new · directives in nested tables at numeric indices", function()
	const lvl = Interfacer.Signal(1)
	const status = Interfacer.Signal("Idle")
	local cleaned = 0
	local captured
	local f
	const s = Interfacer.Scope(function()
		f = Interfacer.New("Frame")({
			{ Interfacer.Attribute("Level", lvl) },
			{ Interfacer.Attribute("Kind", "NPC") },
			{ Interfacer.Tag({ "Enemy", status }) },
			{
				Interfacer.Ref(function(inst)
					captured = inst
				end),
			},
			{
				Interfacer.Clean(function()
					cleaned += 1
				end),
			},
		})
	end)
	flush()
	expect(f:GetAttribute("Level") == 1, "reactive nested attr applied")
	expect(f:GetAttribute("Kind") == "NPC", "second nested attr applied")
	expect(f:HasTag("Enemy") and f:HasTag("Idle"), "tag array applied static and node values")
	expect(captured == f, "ref callback received the instance")
	lvl:Set(2)
	status:Set("Running")
	flush()
	expect(f:GetAttribute("Level") == 2, "nested attr tracks its node")
	expect(f:HasTag("Running") and not f:HasTag("Idle"), "node inside the tag array swaps")
	s:Destroy()
	expect(cleaned == 1, "nested Interfacer.Clean ran on scope destroy")
end)

test("edit · nested changed and tag directives accumulate", function()
	const label = Instance.new("TextLabel")
	label.Text = "start"
	local a, b = 0, 0
	local mirror
	const function follow(text)
		mirror = text
	end
	const s = Interfacer.Scope(function()
		Interfacer.Edit(label)({
			{ Interfacer.Tag("Enemy") },
			{ Interfacer.Tag("Boss") },
			{
				Interfacer.Changed("Text", function()
					a += 1
				end),
			},
			{
				Interfacer.Changed("Text", function()
					b += 1
				end),
			},
			{ Interfacer.Changed("Text", follow) },
		})
	end)
	expect(label:HasTag("Enemy") and label:HasTag("Boss"), "each nested tag applied")
	label.Text = "next"
	settle()
	expect(a == 1 and b == 1, "both nested changed handlers connected")
	expect(mirror == "next", "and a third, called with the new value")
	label:Destroy()
	s:Destroy()
end)

test("new · duplicate attr names dedupe with the root and rightmost directive winning", function()
	local f
	const s = Interfacer.Scope(function()
		f = Interfacer.New("Frame")({
			Interfacer.Attribute("Kind", "first"),
			Interfacer.Attribute("Kind", "root"),
			{ Interfacer.Attribute({ Kind = "nested", Other = "kept" }) },
		})
	end)
	expect(f:GetAttribute("Kind") == "root", "rightmost root Interfacer.Attribute wins over earlier and nested duplicates")
	expect(f:GetAttribute("Other") == "kept", "non-duplicate nested attr still applied")
	s:Destroy()
end)

test("new · Interfacer.Attribute map sets static, node, function, and Interfacer.Model attributes", function()
	const level = Interfacer.Signal(3)
	const bonus = Interfacer.Signal(2)
	const twoWay = Interfacer.Signal("initial")
	local frame
	const s = Interfacer.Scope(function()
		frame = Interfacer.New("Frame")({
			Interfacer.Attribute({
				Kind = "Boss",
				Level = level,
				Total = function()
					return level() + bonus()
				end,
				Status = Interfacer.Model(twoWay),
			}),
		})
	end)
	flush()
	expect(frame:GetAttribute("Kind") == "Boss", "static Interfacer.Attribute assigned")
	expect(frame:GetAttribute("Level") == 3, "node Interfacer.Attribute initial value")
	expect(frame:GetAttribute("Total") == 5, "function Interfacer.Attribute initial value")
	expect(frame:GetAttribute("Status") == "initial", "Interfacer.Model Interfacer.Attribute initial value")

	level:Set(10)
	flush()
	expect(frame:GetAttribute("Level") == 10, "node Interfacer.Attribute updates")
	expect(frame:GetAttribute("Total") == 12, "function Interfacer.Attribute updates")

	frame:SetAttribute("Status", "enraged")
	settle()
	expect(twoWay() == "enraged", "Interfacer.Model Interfacer.Attribute writes back when attribute changes")
	s:Destroy()
end)

test("new & edit · Interfacer.Tag map sets static, node, function, and Interfacer.Model tags", function()
	const alive = Interfacer.Signal(true)
	const hp = Interfacer.Signal(100)
	const stunned = Interfacer.Signal(false)
	local frame
	const s = Interfacer.Scope(function()
		frame = Interfacer.New("Frame")({
			Parent = workspace,
			Interfacer.Tag({
				Enemy = true,
				Ignored = false,
				Alive = alive,
				LowHealth = function()
					return hp() < 25
				end,
				Stunned = Interfacer.Model(stunned),
			}),
		})
	end)
	flush()
	expect(frame:HasTag("Enemy"), "static true Interfacer.Tag map entry applied")
	expect(not frame:HasTag("Ignored"), "static false Interfacer.Tag map entry not applied")
	expect(frame:HasTag("Alive"), "node Interfacer.Tag map entry applied when truthy")
	expect(not frame:HasTag("LowHealth"), "function Interfacer.Tag map entry false initially")
	expect(not frame:HasTag("Stunned"), "Interfacer.Model Interfacer.Tag map entry false initially")

	alive:Set(false)
	hp:Set(10)
	flush()
	expect(not frame:HasTag("Alive"), "node Interfacer.Tag map entry removed when falsy")
	expect(frame:HasTag("LowHealth"), "function Interfacer.Tag map entry added when truthy")

	frame:AddTag("Stunned")
	settle()
	expect(stunned() == true, "Interfacer.Model Interfacer.Tag map entry writes true back when tag is added")

	stunned:Set(false)
	flush()
	expect(not frame:HasTag("Stunned"), "Interfacer.Model Interfacer.Tag map entry removes tag when node is set to false")

	-- Array refcount keeps tag alive even when sibling false map entry exists
	const shared = Instance.new("Frame")
	const s2 = Interfacer.Scope(function()
		Interfacer.Edit(shared)({
			Interfacer.Tag({
				"Shared",
				Shared = false,
			}),
		})
	end)
	expect(shared:HasTag("Shared"), "managed array Interfacer.Tag ref is preserved alongside map false")
	shared:Destroy()
	s2:Destroy()
	s:Destroy()
end)

test("new · single Interfacer.Attribute(name, val) sets static, node, function, and Interfacer.Model attributes", function()
	const level = Interfacer.Signal(3)
	const bonus = Interfacer.Signal(2)
	const twoWay = Interfacer.Signal("initial")
	local frame
	const s = Interfacer.Scope(function()
		frame = Interfacer.New("Frame")({
			Interfacer.Attribute("Kind", "Boss"),
			Interfacer.Attribute("Level", level),
			Interfacer.Attribute("Total", function()
				return level() + bonus()
			end),
			Interfacer.Attribute("Status", Interfacer.Model(twoWay)),
		})
	end)
	flush()
	expect(frame:GetAttribute("Kind") == "Boss", "static Interfacer.Attribute(name, val) assigned")
	expect(frame:GetAttribute("Level") == 3, "node Interfacer.Attribute(name, val) initial value")
	expect(frame:GetAttribute("Total") == 5, "function Interfacer.Attribute(name, val) initial value")
	expect(frame:GetAttribute("Status") == "initial", "Interfacer.Model Interfacer.Attribute(name, val) initial value")

	level:Set(10)
	flush()
	expect(frame:GetAttribute("Level") == 10, "node Interfacer.Attribute(name, val) updates")
	expect(frame:GetAttribute("Total") == 12, "function Interfacer.Attribute(name, val) updates")

	frame:SetAttribute("Status", "enraged")
	settle()
	expect(twoWay() == "enraged", "Interfacer.Model Interfacer.Attribute(name, val) writes back when attribute changes")
	s:Destroy()
end)

test("new & edit · single Interfacer.Tag(name, val) sets static, node, function, and Interfacer.Model tags", function()
	const alive = Interfacer.Signal(true)
	const hp = Interfacer.Signal(100)
	const stunned = Interfacer.Signal(false)
	local frame
	const s = Interfacer.Scope(function()
		frame = Interfacer.New("Frame")({
			Parent = workspace,
			Interfacer.Tag("Enemy", true),
			Interfacer.Tag("Ignored", false),
			Interfacer.Tag("Alive", alive),
			Interfacer.Tag("LowHealth", function()
				return hp() < 25
			end),
			Interfacer.Tag("Stunned", Interfacer.Model(stunned)),
		})
	end)
	flush()
	expect(frame:HasTag("Enemy"), "static true Interfacer.Tag(name, val) applied")
	expect(not frame:HasTag("Ignored"), "static false Interfacer.Tag(name, val) not applied")
	expect(frame:HasTag("Alive"), "node Interfacer.Tag(name, val) applied when truthy")
	expect(not frame:HasTag("LowHealth"), "function Interfacer.Tag(name, val) false initially")
	expect(not frame:HasTag("Stunned"), "Interfacer.Model Interfacer.Tag(name, val) false initially")

	alive:Set(false)
	hp:Set(10)
	flush()
	expect(not frame:HasTag("Alive"), "node Interfacer.Tag(name, val) removed when falsy")
	expect(frame:HasTag("LowHealth"), "function Interfacer.Tag(name, val) added when truthy")

	frame:AddTag("Stunned")
	settle()
	expect(stunned() == true, "Interfacer.Model Interfacer.Tag(name, val) writes true back when tag is added")

	stunned:Set(false)
	flush()
	expect(not frame:HasTag("Stunned"), "Interfacer.Model Interfacer.Tag(name, val) removes tag when node is set to false")

	const existing = Instance.new("Frame")
	existing:AddTag("Legacy")
	existing:AddTag("Shared")
	const s2 = Interfacer.Scope(function()
		Interfacer.Edit(existing)({
			Interfacer.Tag("Legacy", false),
			Interfacer.Tag("Shared"),
			{
				Interfacer.Tag("Shared", false),
			},
		})
	end)
	expect(not existing:HasTag("Legacy"), "pre-existing unmanaged tag stripped when Interfacer.Tag(name, false)")
	expect(existing:HasTag("Shared"), "managed Interfacer.Tag ref is preserved")
	existing:Destroy()
	s2:Destroy()
	s:Destroy()
end)

test("edit · Interfacer.Tag(name, val) replaces prior static, reactive, and Interfacer.Model claims on the same tag", function()
	const sig1 = Interfacer.Signal(true)
	const sig2 = Interfacer.Signal(false)
	const model1 = Interfacer.Signal(true)
	const model2 = Interfacer.Signal(false)
	local getterRuns = 0
	const getterSig = Interfacer.Signal(true)
	local btn
	const s = Interfacer.Scope(function()
		btn = Interfacer.New("TextButton")({
			Parent = workspace,
			Interfacer.Tag("Kept"),
			Interfacer.Tag("Kept", true),
			Interfacer.Tag("Static", true),
			Interfacer.Tag("Reactive", sig1),
			Interfacer.Tag("Getter", function()
				getterRuns += 1
				return getterSig()
			end),
			Interfacer.Tag("TwoWay", Interfacer.Model(model1)),
		})
	end)
	flush()
	expect(
		btn:HasTag("Kept")
			and btn:HasTag("Static")
			and btn:HasTag("Reactive")
			and btn:HasTag("Getter")
			and btn:HasTag("TwoWay"),
		"all initial Interfacer.Tag(name, val) bindings applied"
	)

	const s2 = Interfacer.Scope(function()
		Interfacer.Edit(btn)({
			Interfacer.Tag("Kept", false),
			Interfacer.Tag("Static", false),
			Interfacer.Tag("Reactive", sig2),
			Interfacer.Tag("Getter", false),
			Interfacer.Tag("TwoWay", Interfacer.Model(model2)),
		})
	end)
	flush()
	expect(btn:HasTag("Kept"), "unnamed Interfacer.Tag ref stays when named claim is released")
	expect(not btn:HasTag("Static"), "static false overrides prior true")
	expect(not btn:HasTag("Reactive"), "new reactive tag overrides prior reactive tag")
	expect(not btn:HasTag("Getter"), "static false overrides prior getter tag")
	expect(not btn:HasTag("TwoWay") and model2() == false, "new Interfacer.Model overrides prior Interfacer.Model tag")

	const beforeRuns = getterRuns
	sig1:Set(false)
	flush()
	sig1:Set(true)
	getterSig:Set(false)
	flush()
	expect(not btn:HasTag("Reactive"), "old reactive tag no longer drives the instance")
	expect(getterRuns == beforeRuns, "old getter tag node was disposed")

	sig2:Set(true)
	flush()
	expect(btn:HasTag("Reactive"), "new reactive tag drives the instance")

	model1:Set(false)
	flush()
	btn:AddTag("TwoWay")
	settle()
	expect(model2() == true and model1() == false, "only the new Interfacer.Model receives tag writebacks")

	s2:Destroy()
	s:Destroy()
end)

test("edit · Interfacer.Changed, Interfacer.Changed.Attribute, and Interfacer.Changed.Tag single-arg forms", function()
	const label = Instance.new("TextLabel")
	label.Parent = workspace
	label:SetAttribute("Score", 1)
	local seenText: string? = nil
	local seenScore: number? = nil
	local seenTag: boolean? = nil
	const s = Interfacer.Scope(function()
		Interfacer.Edit(label)({
			Interfacer.Changed("Text", function(newText)
				seenText = newText
			end),
			Interfacer.Changed.Attribute("Score", function(newScore)
				seenScore = newScore
			end),
			Interfacer.Changed.Tag("Marked", function(hasTag)
				seenTag = hasTag
			end),
		})
	end)
	expect(seenText == nil and seenScore == nil and seenTag == nil, "changed listeners do not fire on initial connect")

	label.Text = "hello"
	label:SetAttribute("Score", 42)
	label:AddTag("Marked")
	settle()
	expect(seenText == "hello", "Interfacer.Changed listener received new property value")
	expect(seenScore == 42, "Interfacer.Changed.Attribute listener received new attribute value")
	expect(seenTag == true, "Interfacer.Changed.Tag listener received true when tag added")

	label:RemoveTag("Marked")
	settle()
	expect(seenTag == false, "Interfacer.Changed.Tag listener received false when tag removed")

	const bindable = Instance.new("BindableEvent")
	expectError(function()
		Interfacer.Edit(bindable)({
			Interfacer.Changed("Event", function() end),
		})
	end, "connect `Event` as a top-level key")
	bindable:Destroy()

	label:Destroy()
	s:Destroy()
end)

test("new · flattened tables deduplicate single and map Interfacer.Attribute/Interfacer.Tag while accumulating Interfacer.Changed", function()
	const p1 = Instance.new("Folder")
	const p2 = Instance.new("Folder")
	p1.Parent = workspace
	p2.Parent = workspace
	const useSecond = Interfacer.Signal(false)
	local rootTextSeen = 0
	local childTextSeen = 0
	local rootAttrSeen = 0
	local childAttrSeen = 0
	local rootTagSeen = 0
	local childTagSeen = 0

	local label
	const s = Interfacer.Scope(function()
		label = Interfacer.New("TextLabel")({
			Parent = function()
				return if useSecond() then p2 else p1
			end,
			Interfacer.Attribute("A", "root-single"),
			Interfacer.Attribute({ B = "root-map" }),
			Interfacer.Tag("Boss", true),
			Interfacer.Changed("Text", function()
				rootTextSeen += 1
			end),
			Interfacer.Changed.Attribute("Count", function()
				rootAttrSeen += 1
			end),
			Interfacer.Changed.Tag("Tracked", function()
				rootTagSeen += 1
			end),
			{
				Interfacer.Attribute("A", "child-single"),
				Interfacer.Attribute("B", "child-single-b"),
				Interfacer.Attribute({ A = "child-map" }),
				Interfacer.Tag("Boss", false),
				Interfacer.Attribute("C", "child-only"),
				Interfacer.Changed("Text", function()
					childTextSeen += 1
				end),
				Interfacer.Changed.Attribute("Count", function()
					childAttrSeen += 1
				end),
				Interfacer.Changed.Tag("Tracked", function()
					childTagSeen += 1
				end),
			},
		})
	end)
	flush()
	expect(label:GetAttribute("A") == "root-single", "root Interfacer.Attribute single wins over flattened single and map")
	expect(label:GetAttribute("B") == "root-map", "root Interfacer.Attribute map wins over flattened single")
	expect(label:GetAttribute("C") == "child-only", "unseen flattened Interfacer.Attribute is applied")
	expect(label:HasTag("Boss"), "root Interfacer.Tag wins over flattened Interfacer.Tag")
	expect(label.Parent == p1, "initial Parent getter mounted under p1")
	useSecond:Set(true)
	flush()
	expect(label.Parent == p2, "Parent getter updated parent to p2")

	label.Text = "changed"
	label:SetAttribute("Count", 5)
	label:AddTag("Tracked")
	settle()
	expect(rootTextSeen == 1 and childTextSeen == 1, "both root and flattened Interfacer.Changed listeners fire")
	expect(rootAttrSeen == 1 and childAttrSeen == 1, "both root and flattened Interfacer.Changed.Attribute listeners fire")
	expect(rootTagSeen == 1 and childTagSeen == 1, "both root and flattened Interfacer.Changed.Tag listeners fire")

	s:Destroy()
	p1:Destroy()
	p2:Destroy()
end)

test("new · rightmost nested { base, rest } wins and root still overrides nested", function()
	const sig1 = Interfacer.Signal(true)
	const sig2 = Interfacer.Signal(false)
	const frame = Interfacer.New("Frame")({
		Name = "RootWon",
		Interfacer.Attribute("RootKey", "root"),
		Interfacer.Tag("Active", sig2),
		{
			Name = "BaseName",
			ZIndex = 1,
			BackgroundTransparency = 0.25,
			Interfacer.Attribute({ Shared = "first", OnlyFirst = 1 }),
			Interfacer.Tag({ Active = sig1, BaseTag = true }),
		},
		{
			Name = "RestName",
			ZIndex = 9,
			Interfacer.Attribute({ Shared = "second", RootKey = "overriddenByRoot" }),
			Interfacer.Tag({ BaseTag = false, RestTag = true }),
		},
	})
	flush()
	expect.eq(frame.Name, "RootWon", "root scalar property wins over nested rest and base")
	expect.eq(frame.ZIndex, 9, "rightmost nested table wins over earlier base")
	expect.near(frame.BackgroundTransparency, 0.25, nil, "unoverridden base property kept")
	expect.eq(frame:GetAttribute("RootKey"), "root", "root Interfacer.Attribute wins over nested Interfacer.Attribute")
	expect.eq(frame:GetAttribute("Shared"), "second", "rightmost nested Interfacer.Attribute wins over base Interfacer.Attribute")
	expect.eq(frame:GetAttribute("OnlyFirst"), 1, "unoverridden base Interfacer.Attribute preserved")
	expect(frame:HasTag("RestTag") and not frame:HasTag("BaseTag"), "rightmost nested Interfacer.Tag map wins")
	expect(not frame:HasTag("Active"), "root Interfacer.Tag overrides nested Interfacer.Tag")
	sig1:Set(false)
	flush()
	expect(not frame:HasTag("Active"), "displaced nested Interfacer.Tag signal does not drive target")
	frame:Destroy()
	sig1:Destroy()
	sig2:Destroy()
end)

test("edit · Interfacer.Changed, Interfacer.Changed.Attribute, and Interfacer.Changed.Tag map forms connect listeners", function()
	const label = Instance.new("TextLabel")
	label.Parent = workspace
	label:SetAttribute("Score", 1)
	local seenText: string? = nil
	local seenScore: number? = nil
	local seenEventTag: boolean? = nil
	const s = Interfacer.Scope(function()
		Interfacer.Edit(label)({
			Interfacer.Changed({
				Text = function(newText)
					seenText = newText
				end,
			}),
			Interfacer.Changed.Attribute({
				Score = function(newScore)
					seenScore = newScore
				end,
			}),
			Interfacer.Changed.Tag({
				Pinned = function(hasTag)
					seenEventTag = hasTag
				end,
			}),
		})
	end)
	expect(
		seenText == nil and seenScore == nil and seenEventTag == nil,
		"changed listeners do not fire on initial connect"
	)

	label.Text = "hello"
	label:SetAttribute("Score", 42)
	label:AddTag("Pinned")
	settle()
	expect(seenText == "hello", "Interfacer.Changed map listener received new property value")
	expect(seenScore == 42, "Interfacer.Changed.Attribute map listener received new attribute value")
	expect(seenEventTag == true, "Interfacer.Changed.Tag map listener received true when tag added")

	label:RemoveTag("Pinned")
	settle()
	expect(seenEventTag == false, "Interfacer.Changed.Tag map listener received false when tag removed")

	label:Destroy()
	s:Destroy()
end)

test(
	"new · nested flattened tables deduplicate Interfacer.Attribute, Interfacer.Tag map, and Parent while accumulating Interfacer.Changed",
	function()
		const p1 = Instance.new("Folder")
		const p2 = Instance.new("Folder")
		p1.Parent = workspace
		p2.Parent = workspace
		const useSecond = Interfacer.Signal(false)
		local rootTextSeen = 0
		local childTextSeen = 0
		local rootAttrSeen = 0
		local childAttrSeen = 0
		local rootTagSeen = 0
		local childTagSeen = 0

		local label
		const s = Interfacer.Scope(function()
			label = Interfacer.New("TextLabel")({
				Parent = function()
					return if useSecond() then p2 else p1
				end,
				Interfacer.Attribute({ A = "root-attr", B = "root-table" }),
				Interfacer.Tag({ Boss = true }),
				Interfacer.Changed({
					Text = function()
						rootTextSeen += 1
					end,
				}),
				Interfacer.Changed.Attribute({
					Count = function()
						rootAttrSeen += 1
					end,
				}),
				Interfacer.Changed.Tag({
					Tracked = function()
						rootTagSeen += 1
					end,
				}),
				{
					Interfacer.Attribute({ A = "child-attr", B = "child-attr-b", C = "child-only" }),
					Interfacer.Tag({ Boss = false }),
					Interfacer.Changed({
						Text = function()
							childTextSeen += 1
						end,
					}),
					Interfacer.Changed.Attribute({
						Count = function()
							childAttrSeen += 1
						end,
					}),
					Interfacer.Changed.Tag({
						Tracked = function()
							childTagSeen += 1
						end,
					}),
				},
			})
		end)
		flush()
		expect(label:GetAttribute("A") == "root-attr", "root Interfacer.Attribute.A wins over flattened Interfacer.Attribute.A")
		expect(label:GetAttribute("B") == "root-table", "root Interfacer.Attribute.B wins over flattened Interfacer.Attribute.B")
		expect(label:GetAttribute("C") == "child-only", "unseen flattened Interfacer.Attribute.C is applied")
		expect(label:HasTag("Boss"), "root Interfacer.Tag.Boss wins over flattened Interfacer.Tag.Boss")
		expect(label.Parent == p1, "initial Parent getter mounted under p1")
		useSecond:Set(true)
		flush()
		expect(label.Parent == p2, "Parent getter updated parent to p2")

		label.Text = "changed"
		label:SetAttribute("Count", 5)
		label:AddTag("Tracked")
		settle()
		expect(rootTextSeen == 1 and childTextSeen == 1, "both root and flattened Interfacer.Changed Text listeners fire")
		expect(
			rootAttrSeen == 1 and childAttrSeen == 1,
			"both root and flattened Interfacer.Changed.Attribute Count listeners fire"
		)
		expect(
			rootTagSeen == 1 and childTagSeen == 1,
			"both root and flattened Interfacer.Changed.Tag Tracked listeners fire"
		)

		s:Destroy()
		p1:Destroy()
		p2:Destroy()
	end
)

test("new · defaults applied and toggleable via Interfacer.Flags", function()
	local btn
	const s = Interfacer.Scope(function()
		btn = Interfacer.New("ImageButton")({})
	end)
	expect(btn.BorderSizePixel == 0, "class defaults applied when Flags.defaults is true")
	expect(btn.AutoButtonColor == false, "AutoButtonColor off via Interfacer.Defaults")
	s:Destroy()
	Interfacer.Flags.Defaults = false
	local btn2, btn3
	const s2 = Interfacer.Scope(function()
		btn2 = Interfacer.New("ImageButton")({})
		btn3 = Interfacer.New("TextButton")({ AutoButtonColor = true })
	end)
	const borderWithoutDefaults = btn2.BorderSizePixel
	const autoColorWithoutDefaults = btn2.AutoButtonColor
	const autoColorOverridden = btn3.AutoButtonColor
	s2:Destroy()
	expect(borderWithoutDefaults == 1, "no class defaults applied when Flags.defaults is false")
	expect(autoColorWithoutDefaults == true, "AutoButtonColor keeps engine default when Flags.defaults is false")
	expect(autoColorOverridden == true, "your own properties still win")
end)

test(
	"edit · Interfacer.Clean runs once on an immediate destroy, owned or not; variadic & nil-safe; node Parent keeps following",
	function()
		const screen = Instance.new("ScreenGui")
		const parentFrame = Instance.new("Frame")
		parentFrame.Parent = screen
		const parentNode = Interfacer.Signal(parentFrame)
		for _, owned in { false, true } do
			local cleaned = 0
			const child = Instance.new("Frame")
			const function build()
				Interfacer.Edit(child)({
					Parent = parentNode,
					Interfacer.Clean(),
					Interfacer.Clean(nil),
					Interfacer.Clean(nil, function()
						cleaned += 1
					end, nil),
				})
			end
			const s = if owned then Interfacer.Scope(build) else build()
			expect(child.Parent == parentFrame, `node-driven Parent applied (owned: {owned})`)
			child:Destroy()
			settle()
			expect(cleaned == 1, `Interfacer.Clean flushed on immediate destroy (owned: {owned})`)
			if s then
				s:Destroy()
				expect(cleaned == 1, "scope destroy does not re-run the cleanup")
			end
		end

		const child2 = Instance.new("Frame")
		Interfacer.Edit(child2)({ Parent = parentNode })
		const otherParent = Instance.new("Frame")
		otherParent.Parent = screen
		parentNode:Set(otherParent)
		flush()
		expect(child2.Parent == otherParent, "node Parent retargets")
		screen:Destroy()
	end
)

const TAG_POOL = { { "A" }, { "B" }, { "A", "B" }, { "B", "C" }, {} }

const function syncEditChildren(sut: any, mountedIds: { number })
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

local pendingEditState: any = nil
sert.model(
	"edit · dynamic DOM hierarchy, reactive properties, attributes, tags and two-way models stay synchronized",
	{
		init = function()
			const state = {
				mounted = {} :: { number },
				expectedText = "t0",
				expectedAttr = 1,
				expectedFlag = false,
				expectedSet = { "A" } :: { string },
			}
			pendingEditState = state
			return state
		end,
		setup = function()
			const state = pendingEditState
			pendingEditState = nil
			const textSig = Interfacer.Signal("t0")
			const attrSig = Interfacer.Signal(1)
			const tagBool = Interfacer.Signal(false)
			const tagSet = Interfacer.Signal({ "A" } :: any)
			const childrenSig = Interfacer.Signal({} :: { any })

			const pool = {
				Interfacer.New("Frame")({ Name = "EditChild1" }),
				Interfacer.New("Frame")({ Name = "EditChild2" }),
				Interfacer.New("Frame")({ Name = "EditChild3" }),
			}

			local box, propText, propAttr, propFlag
			const scope = Interfacer.Scope(function()
				box = Interfacer.New("TextBox")({
					Parent = workspace,
					Text = Interfacer.Model(textSig),
					Interfacer.Attribute("Score", Interfacer.Model(attrSig)),
					Interfacer.Tag({ "Static", tagSet, Flag = Interfacer.Model(tagBool) }),
					childrenSig,
				})
				propText = Interfacer.Property(box, "Text")
				propAttr = Interfacer.Attribute(box, "Score")
				propFlag = Interfacer.Tag(box, "Flag")
			end)
			flush()
			settle()

			return {
				State = state,
				Scope = scope,
				box = box,
				pool = pool,
				childrenSig = childrenSig,
				textSig = textSig,
				attrSig = attrSig,
				tagBool = tagBool,
				tagSet = tagSet,
				propText = propText,
				propAttr = propAttr,
				propFlag = propFlag,
			}
		end,
		teardown = function(sut)
			sut.Scope:Destroy()
			for _, c in sut.pool do
				c:Destroy()
			end
			sut.box:Destroy()
			Interfacer.Flush()
			sert.eq(env.idle(Interfacer), nil, "zero-leak reactive state on teardown")
		end,
		commands = {
			MountChild = {
				weight = 2,
				gen = function(_state, g)
					return g:int(1, 3)
				end,
				run = function(sut, id)
					const state = sut.State
					if table.find(state.mounted, id) ~= nil then
						return
					end
					const nextIds = table.clone(state.mounted)
					table.insert(nextIds, id)
					syncEditChildren(sut, nextIds)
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
					return g:int(1, 3)
				end,
				run = function(sut, id)
					const state = sut.State
					const idx = table.find(state.mounted, id)
					if idx == nil then
						return
					end
					const nextIds = table.clone(state.mounted)
					table.remove(nextIds, idx)
					syncEditChildren(sut, nextIds)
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
					syncEditChildren(sut, nextIds)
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
					return "n" .. tostring(g:int(1, 9))
				end,
				run = function(sut, text)
					sut.textSig:Set(text)
					flush()
				end,
				next = function(state, text)
					state.expectedText = text
				end,
			},
			MutateInstanceProp = {
				weight = 2,
				gen = function(_state, g)
					return "i" .. tostring(g:int(1, 9))
				end,
				run = function(sut, text)
					sut.box.Text = text
					settle()
					flush()
				end,
				next = function(state, text)
					state.expectedText = text
				end,
			},
			MutateAttribute = {
				weight = 2,
				gen = function(_state, g)
					return { score = g:int(1, 20), viaInstance = g:bool() }
				end,
				run = function(sut, arg)
					if arg.viaInstance then
						sut.box:SetAttribute("Score", arg.score)
						settle()
					else
						sut.attrSig:Set(arg.score)
					end
					flush()
				end,
				next = function(state, arg)
					state.expectedAttr = arg.score
				end,
			},
			ToggleTag = {
				weight = 2,
				gen = function(_state, g)
					return { flag = g:bool(), viaInstance = g:bool() }
				end,
				run = function(sut, arg)
					if arg.viaInstance then
						if arg.flag then
							sut.box:AddTag("Flag")
						else
							sut.box:RemoveTag("Flag")
						end
					else
						sut.tagBool:Set(arg.flag)
						flush()
					end
					settle()
					flush()
				end,
				next = function(state, arg)
					state.expectedFlag = arg.flag
				end,
			},
			Tags = {
				weight = 2,
				gen = function(_state, g)
					return TAG_POOL[g:int(1, #TAG_POOL)]
				end,
				run = function(sut, set)
					sut.tagSet:Set(set)
					flush()
				end,
				next = function(state, set)
					state.expectedSet = set
				end,
			},
		},
		invariants = {
			staticTagRetained = function(_state, sut)
				expect(sut.box:HasTag("Static"), "Static tag is never lost")
			end,
			childrenOrderSynchronized = function(state, sut)
				const children = sut.box:GetChildren()
				sert.eq(#children, #state.mounted, "mounted child count")
				for idx, id in state.mounted do
					sert.eq(children[idx], sut.pool[id], `GetChildren()[{idx}]`)
					sert.eq((children[idx] :: Frame).LayoutOrder, idx, `GetChildren()[{idx}] LayoutOrder`)
				end
			end,
			textSynchronized = function(state, sut)
				sert.eq(sut.box.Text, state.expectedText, "box.Text")
				sert.eq(sut.textSig:Peek(), state.expectedText, "textSig")
				sert.eq(sut.propText:Peek(), state.expectedText, "propText")
			end,
			attrSynchronized = function(state, sut)
				sert.eq(sut.box:GetAttribute("Score"), state.expectedAttr, "Score attr")
				sert.eq(sut.attrSig:Peek(), state.expectedAttr, "attrSig")
				sert.eq(sut.propAttr:Peek(), state.expectedAttr, "propAttr")
			end,
			tagsSynchronized = function(state, sut)
				sert.eq(sut.box:HasTag("Flag"), state.expectedFlag, "Flag tag")
				sert.eq(sut.tagBool:Peek(), state.expectedFlag, "tagBool")
				sert.eq(sut.propFlag:Peek(), state.expectedFlag, "propFlag")
				for _, t in { "A", "B", "C" } do
					const inSet = table.find(state.expectedSet, t) ~= nil
					sert.eq(sut.box:HasTag(t), inSet, `tag {t}`)
				end
			end,
		},
	},
	{
		runs = 120,
		length = 14,
		exhaustive = { size = 2 },
	}
)

test("edit · a later edit replaces a property's binding instead of stacking it", function()
	const first = Interfacer.Signal(1)
	const second = Interfacer.Signal(0.5)
	local frame
	const s = Interfacer.Scope(function()
		frame = Interfacer.New("Frame")({ BackgroundTransparency = first })
	end)
	flush()
	expect.near(frame.BackgroundTransparency, 1, nil, "first binding applied")

	-- static override releases the first binding
	Interfacer.Edit(frame)({ BackgroundTransparency = 0 })
	first:Set(0.75)
	flush()
	expect.near(frame.BackgroundTransparency, 0, nil, "static override sticks after the old source changes")

	-- node override replaces, and the older source stays released
	Interfacer.Edit(frame)({ BackgroundTransparency = second })
	flush()
	expect.near(frame.BackgroundTransparency, 0.5, nil, "node override applied")
	first:Set(0.25)
	second:Set(0.4)
	flush()
	expect.near(frame.BackgroundTransparency, 0.4, nil, "only the newest binding drives the property")

	-- a getter override replaces the node and disposes on the next override
	local getterRuns = 0
	Interfacer.Edit(frame)({
		BackgroundTransparency = function()
			getterRuns += 1
			return second() / 2
		end,
	})
	flush()
	expect.near(frame.BackgroundTransparency, 0.2, nil, "getter override applied")
	Interfacer.Edit(frame)({ BackgroundTransparency = 0.9 })
	const runsAtOverride = getterRuns
	second:Set(0.1)
	flush()
	expect.near(frame.BackgroundTransparency, 0.9, nil, "static override replaced the getter")
	expect.eq(getterRuns, runsAtOverride, "the replaced getter node was disposed, not recomputed")

	s:Destroy()
end)

test("edit · attribute and Parent overrides replace their bindings", function()
	const score = Interfacer.Signal(1)
	const p1 = Instance.new("Folder")
	const p2 = Instance.new("Folder")
	const parent = Interfacer.Signal(p1)
	local frame
	const s = Interfacer.Scope(function()
		frame = Interfacer.New("Frame")({ Interfacer.Attribute("Score", score), Parent = parent })
	end)
	flush()
	expect(frame:GetAttribute("Score") == 1 and frame.Parent == p1, "initial attribute and Parent bound")

	Interfacer.Edit(frame)({ Interfacer.Attribute("Score", 7), Parent = p2 })
	score:Set(2)
	parent:Set(p1)
	flush()
	expect.eq(frame:GetAttribute("Score"), 7, "static attribute override sticks")
	expect(frame.Parent == p2, "static Parent override sticks")

	s:Destroy()
	p1:Destroy()
	p2:Destroy()
end)

test("edit · a replaced binding's original cleanup stays safe to run", function()
	const first = Interfacer.Signal("a")
	const second = Interfacer.Signal("b")
	const label = Instance.new("TextLabel")
	const s1 = Interfacer.Scope(function()
		Interfacer.Edit(label)({ Text = first })
	end)
	const s2 = Interfacer.Scope(function()
		Interfacer.Edit(label)({ Text = second })
	end)
	flush()
	expect.eq(label.Text, "b", "override applied")
	-- disposing the original edit must not release the newer binding
	s1:Destroy()
	second:Set("c")
	flush()
	expect.eq(label.Text, "c", "newer binding survives the older edit's cleanup")
	s2:Destroy()
	second:Set("d")
	flush()
	expect.eq(label.Text, "c", "binding released with its own edit")
	label:Destroy()
end)

-- Find ----------------------------------------------------------------------------------------------------------------

const function make(class: string, name: string, parent: Instance?): Instance
	const inst = Instance.new(class)
	inst.Name = name
	inst.Parent = parent
	return inst
end

test("find.parent · a selector miss warns without erroring", function()
	const orphan = Instance.new("Folder")
	const warned = env.warnings(function()
		Interfacer.Edit(orphan)({ Find.Parent()({ Name = "target" }) })
	end)
	expect.eq(warned[1], "[Interfacer] Instance expected for a Find selector, got nil", "a miss warns")
	expect.eq(orphan.Name, "Folder", "and applies nothing")
	orphan:Destroy()
end)

const walkPath = Find.Path("")({})[2]

test("find.path · walks dot-separated child names", function()
	const root = make("Folder", "Root")
	const a = make("Folder", "A", root)
	const b = make("Folder", "B", a)
	make("Folder", "Decoy", root)

	expect(walkPath(root, "A.B") == b, "descends two named segments")
	expect(walkPath(root, "A") == a, "resolves a single segment")
	expect(walkPath(root, "A.Missing") == nil, "returns nil when a segment misses")
	expect(walkPath(root, "Missing.B") == nil, "returns nil when the first segment misses")
	root:Destroy()
end)

test("find.path · Parent and ^ segments climb, empty segments are skipped", function()
	const root = make("Folder", "Root")
	const a = make("Folder", "A", root)
	const b = make("Folder", "B", a)

	expect(walkPath(b, "Parent") == a, "'Parent' climbs one level")
	expect(walkPath(b, "^.^") == root, "'^' chains climb multiple levels")
	expect(walkPath(b, "^.B") == b, "climb then descend round-trips")
	expect(walkPath(root, "^") == nil, "climbing past a nil Parent returns nil")
	expect(walkPath(root, "") == root, "empty path resolves to the instance itself")
	expect(walkPath(root, ".A..B.") == b, "stray dots are skipped, not treated as misses")
	root:Destroy()
end)

test("find · each selector resolves its target through Interfacer.Edit and applies props to it alone", function()
	const screen = make("ScreenGui", "Grand")
	const mid = make("Folder", "Mid", screen)
	const a = make("Frame", "A", mid)
	const b = make("Frame", "B", a)
	const label = make("TextLabel", "Label", mid)
	const button = make("TextButton", "Button", mid)
	const boxed1, boxed2 = make("Frame", "Boxed", mid), make("Frame", "Boxed", mid)
	const unboxed = make("Frame", "Unboxed", mid)
	const guis = { a, b, label, button, boxed1, boxed2, unboxed } :: { any }

	const cases = {
		{ "Child", Find.Child("A"), mid, { a } },
		{ "ChildClass", Find.ChildClass("TextLabel"), mid, { label } },
		{ "ChildIsA", Find.ChildIsA("GuiButton"), mid, { button } },
		{ "Descendant", Find.Descendant("B"), screen, { b } },
		{ "Path", Find.Path("A.B"), mid, { b } },
		{ "Path climbing", Find.Path("^.^.Label"), b, { label } },
		{ "QueryFirst", Find.QueryFirst("#Boxed"), mid, { boxed1 } },
		{ "Query", Find.Query("#Boxed"), mid, { boxed1, boxed2 } },
	}
	for i, case in cases do
		const name, selector, from, targets = case[1], case[2], case[3], case[4]
		Interfacer.Edit(from)({ selector({ LayoutOrder = i }) })
		for _, gui in guis do
			const hit = table.find(targets, gui) ~= nil
			expect((gui.LayoutOrder == i) == hit, `{name}: {gui.Name} {if hit then "applied" else "untouched"}`)
		end
	end

	Interfacer.Edit(b)({ Find.Ancestor("Mid")({ Name = "MidRenamed" }) })
	expect(mid.Name == "MidRenamed" and screen.Name == "Grand", "Ancestor: the named ancestor, not another")
	Interfacer.Edit(b)({ Find.Parent()({ Name = "ARenamed" }) })
	expect(a.Name == "ARenamed", "Parent: the direct parent")
	for _, selector in { Find.AncestorClass("ScreenGui"), Find.AncestorIsA("LayerCollector") } do
		screen.Enabled = true
		Interfacer.Edit(b)({ selector({ Enabled = false }) })
		expect(screen.Enabled == false, "AncestorClass / AncestorIsA (inherited) resolve the ScreenGui")
	end
	screen:Destroy()
end)

-- Split ---------------------------------------------------------------------------------------------------------------

test("split · separates named keys from everything else", function()
	const size = Interfacer("md")
	const child = {}
	const event = Interfacer.Changed("Name", function() end)
	const function onClick() end
	const input = { variant = "filled", Size = size, onClick = onClick, Name = "Save", [1] = child, [2] = event }

	const own, rest = Interfacer.Split(input, { "variant", "Size", "onClick" })
	expect(own.variant == "filled" and own.Size == size and own.onClick == onClick, "named keys move by reference")
	expect(own.Name == nil and own[1] == nil, "nothing else lands in the named group")
	expect(
		rest.Name == "Save" and rest[1] == child and rest[2] == event,
		"instance props, children and directives stay in the rest"
	)
	expect(rest.variant == nil and rest.Size == nil, "named keys leave the rest")
	expect(input.variant == "filled" and own ~= input and rest ~= input, "the input is left untouched")
end)

test("split · takes schemas and several groups, first group wins", function()
	const DEFAULTS = { Label = "", Disabled = false }
	const style, own, rest = Interfacer.Split(
		{ Label = "Row", Color = "red", Disabled = true, Name = "Item" },
		{ "Color", "Label" },
		DEFAULTS
	)
	expect(style.Color == "red" and style.Label == "Row", "the first group takes the keys it names")
	expect(own.Disabled == true and own.Label == nil, "a schema names the second group; label was already claimed")
	expect(rest.Name == "Item" and rest.Label == nil, "the rest gets what no group named")
end)

test("split · a nil props table yields empty groups", function()
	const own, rest = Interfacer.Split(nil, { "a" })
	expect(next(own) == nil and next(rest) == nil, "both tables are empty")
	const onlyRest = Interfacer.Split({ a = 1 })
	expect(onlyRest.a == 1, "with no groups, everything is the rest")
end)

test("prop and own · schema freezing, merging, and schema-driven split", function()
	const SINGLE = Interfacer.Own({
		Label = Interfacer.Prop() :: string,
		Disabled = Interfacer.Prop() :: boolean?,
	})
	expect(SINGLE.Label == true and SINGLE.Disabled == true and table.isfrozen(SINGLE), "1-arg own freezes schema")

	const EXT = Interfacer.Own(SINGLE, {
		searchable = Interfacer.Prop() :: boolean?,
	})
	expect(EXT.Label == true and EXT.Disabled == true and EXT.searchable == true, "own merges schema keys")
	expect(table.isfrozen(EXT), "own freezes the merged schema")

	const own, rest = Interfacer.Split({ Label = "Find", searchable = true, Name = "SearchBox" }, EXT)
	expect(own.Label == "Find" and own.searchable == true and own.Name == nil, "schema keys split into own")
	expect(rest.Name == "SearchBox" and rest.Label == nil and rest.searchable == nil, "remaining keys land in rest")
end)

test("edit · LayoutOrder model/node pinning, Find numeric ordering, and Interfacer.Ref post-children ordering", function()
	const orderNode = Interfacer.Signal(0)
	const c1 = Interfacer.New("Frame")({ Name = "C1", LayoutOrder = orderNode })
	const c2 = Interfacer.New("Frame")({ Name = "C2" })
	const parent = Interfacer.New("Frame")({ c1, c2 })
	flush()
	expect(
		c1.LayoutOrder == 0 and c2.LayoutOrder == 1,
		"reactive LayoutOrder=0 is pinned and not overwritten by auto-numbering"
	)
	parent:Destroy()

	const modelOrder = Interfacer.Signal(0)
	const m1 = Interfacer.New("Frame")({ Name = "M1", LayoutOrder = Interfacer.Model(modelOrder) })
	const m2 = Interfacer.New("Frame")({ Name = "M2" })
	const parent2 = Interfacer.New("Frame")({ m1, m2 })
	flush()
	expect(m1.LayoutOrder == 0 and m2.LayoutOrder == 1, "Interfacer.Model LayoutOrder=0 is pinned and not overwritten")
	parent2:Destroy()

	local refSawChild = false
	local foundChild = false
	local refCleaned = false
	const host = Interfacer.New("Frame")({
		[10] = Interfacer.New("TextLabel")({ Name = "Second" }),
		[2] = Interfacer.New("TextLabel")({ Name = "Target", Text = "Initial" }),
		[5] = Interfacer.Find.Child("Target")({ Text = "Hydrated" }),
		Interfacer.Ref(function(inst: Instance)
			const target = inst:FindFirstChild("Target") :: TextLabel?
			refSawChild = target ~= nil
			foundChild = target ~= nil and target.Text == "Hydrated"
			return function()
				refCleaned = true
			end
		end),
	})
	expect(refSawChild and foundChild, "Interfacer.Ref runs after numeric children and Find selectors")
	expect(
		(host:FindFirstChild("Target") :: TextLabel).LayoutOrder == 1
			and (host:FindFirstChild("Second") :: TextLabel).LayoutOrder == 2,
		"sparse numeric child keys sort in ascending order"
	)
	host:Destroy()
	expect(refCleaned, "Interfacer.Ref cleanup function runs on Destroy")

	const auto1 = Interfacer.New("Frame")({ BackgroundTransparency = 0 })
	const auto2 = Interfacer.New("Frame")({ BackgroundTransparency = Interfacer.Signal(0.5) })
	const auto3 = Interfacer.New("Frame")({ Visible = Interfacer.Model(Interfacer.Signal(true)) })
	const autoHost = Interfacer.New("Frame")({ auto1, auto2, auto3 })
	flush()
	expect(
		auto1.LayoutOrder == 1 and auto2.LayoutOrder == 2 and auto3.LayoutOrder == 3,
		"non-LayoutOrder zero/node/model properties do not pin LayoutOrder=0"
	)
	autoHost:Destroy()

	const preTagged = Instance.new("Folder")
	const tagSig = Interfacer.Signal(1 :: any)
	Interfacer.Edit(preTagged)({ Interfacer.Tag("Preexisting", Interfacer.Model(tagSig)) })
	expect(tagSig:Peek() == true, "Interfacer.Tag model normalizes initial HasTag boolean")
	preTagged:Destroy()

	const childA = Instance.new("Frame")
	const childB = Instance.new("Frame")
	const childC = Instance.new("Frame")
	const dynChildren = Interfacer.Signal({ childA, childB } :: any)
	const dynHost = Interfacer.New("Frame")({ dynChildren })
	flush()
	expect(childA.Parent == dynHost and childB.Parent == dynHost, "initial 2 children mounted")
	dynChildren:Set({ childA, childC })
	flush()
	expect(
		childA.Parent == dynHost and childB.Parent == nil and childC.Parent == dynHost,
		"2-to-2 swap keeps shared child and unparents removed child"
	)
	dynChildren:Set({ childA })
	flush()
	expect(childA.Parent == dynHost and childC.Parent == nil, "2-to-1 table keeps remaining child")
	dynChildren:Set(childC)
	flush()
	expect(childA.Parent == nil and childC.Parent == dynHost, "table-to-Instance unparents old child")
	dynHost:Destroy()
	childA:Destroy()
	childB:Destroy()
	childC:Destroy()
end)

test("edit · defaults, scope cleanup, Parent/model replacement, tag refcounts, and invalid numeric keys", function()
	const scroll = Interfacer.New("ScrollingFrame")({})
	const box = Interfacer.New("TextBox")({})
	const label = Interfacer.New("TextLabel")({})
	expect(scroll.ScrollBarImageColor3 == Color3.new(0, 0, 0), "ScrollingFrame default ScrollBarImageColor3")
	expect(box.ClearTextOnFocus == false and box.Text == "", "TextBox default ClearTextOnFocus and empty Text")
	expect(label.Text == "" and label.TextColor3 == Color3.new(0, 0, 0), "TextLabel default Text and TextColor3")
	scroll:Destroy()
	box:Destroy()
	label:Destroy()

	-- Instance created inside Interfacer.Scope is destroyed when scope tears down
	local scopedFrame: Frame = nil :: any
	const sc = Interfacer.Scope(function()
		scopedFrame = Interfacer.New("Frame")({ Parent = workspace })
	end)
	expect(scopedFrame.Parent == workspace, "scoped Frame mounted")
	sc:Destroy()
	expect(scopedFrame.Parent == nil, "scope teardown destroys created Instance")

	-- Replacing reactive Parent with static Parent releases reactive Parent binding
	const folderA = Instance.new("Folder")
	const folderB = Instance.new("Folder")
	const folderC = Instance.new("Folder")
	folderA.Parent = workspace
	folderB.Parent = workspace
	folderC.Parent = workspace
	const parentSig = Interfacer.Signal(folderA :: Instance?)
	const movable = Interfacer.New("Frame")({ Parent = parentSig })
	expect(movable.Parent == folderA, "initial reactive Parent")
	Interfacer.Edit(movable)({ Parent = folderB })
	parentSig:Set(folderC)
	flush()
	expect(movable.Parent == folderB, "static Parent edit releases prior reactive Parent binding")
	movable:Destroy()
	folderA:Destroy()
	folderB:Destroy()
	folderC:Destroy()

	-- Replacing Interfacer.Model binding with static property releases model binding
	const modelSig = Interfacer.Signal("initial")
	const inputBox = Interfacer.New("TextBox")({ Parent = workspace, Text = Interfacer.Model(modelSig) })
	Interfacer.Edit(inputBox)({ Text = "locked" })
	inputBox.Text = "userTyped"
	settle()
	expect(modelSig:Peek() == "initial", "static edit releases prior two-way Interfacer.Model listener")
	modelSig:Set("fromSignal")
	flush()
	expect(inputBox.Text == "userTyped", "static edit releases prior two-way Interfacer.Model writer")
	local activeChanges = 0
	Interfacer.Edit(inputBox)({
		Interfacer.Changed("Active", function()
			activeChanges += 1
		end),
	})
	inputBox.Active = not inputBox.Active
	settle()
	expect(activeChanges == 1, "Interfacer.Changed connects Active property listener")
	inputBox:Destroy()

	-- Multi-source tag refcounting across 3 sources
	const tagHost = Interfacer.New("Folder")({ Parent = workspace })
	const t1 = Interfacer.Signal(true)
	const t2 = Interfacer.Signal(true)
	const t3 = Interfacer.Signal(true)
	Interfacer.Edit(tagHost)({
		Interfacer.Tag({ Interfacer.Pick(t1, "SharedTag", nil), Interfacer.Pick(t2, "SharedTag", nil), Interfacer.Pick(t3, "SharedTag", nil) }),
	})
	expect(tagHost:HasTag("SharedTag"), "tag added when 3 sources claim it")
	t1:Set(false)
	flush()
	expect(tagHost:HasTag("SharedTag"), "tag stays when 2 of 3 sources still claim it")
	t2:Set(false)
	flush()
	expect(tagHost:HasTag("SharedTag"), "tag stays when 1 of 3 sources still claims it")
	t3:Set(false)
	flush()
	expect(not tagHost:HasTag("SharedTag"), "tag removed once all 3 sources release it")

	-- Interfacer.Defaults base tables and scoped cleanup of function-form tags/attrs
	expect(
		Interfacer.Defaults.Frame.BorderSizePixel == 0
			and Interfacer.Defaults.ScrollingFrame.ScrollBarImageColor3 == Color3.new(0, 0, 0)
			and Interfacer.Defaults.TextBox.ClearTextOnFocus == false
			and Interfacer.Defaults.TextBox.Text == "",
		"Interfacer.Defaults populates guiBase and textBase overrides"
	)
	const dynSig = Interfacer.Signal(true)
	local dynFolder: Folder = nil :: any
	const dynScope = Interfacer.Scope(function()
		dynFolder = Interfacer.New("Folder")({
			Interfacer.Tag({
				DynTag = function()
					return dynSig()
				end,
				function()
					return if dynSig() then "ArrTag" else nil
				end,
			}),
			Interfacer.Attribute("DynNum", function()
				return if dynSig() then 10 else 20
			end),
		})
	end)
	expect(
		dynFolder:HasTag("DynTag") and dynFolder:HasTag("ArrTag") and dynFolder:GetAttribute("DynNum") == 10,
		"initial function-form tags and attr applied"
	)
	dynScope:Destroy()
	dynSig:Set(false)
	flush()
	expect(
		dynFolder:HasTag("DynTag") and dynFolder:HasTag("ArrTag") and dynFolder:GetAttribute("DynNum") == 10,
		"scope teardown stops reactive tag and attr effects while leaving last applied tags in place"
	)
	dynFolder:Destroy()

	-- Non-integer numeric key is not treated as an integer child key
	const fracOk = pcall(function()
		Interfacer.Edit(tagHost)({ [1.5] = "invalid" :: any })
	end)
	expect(not fracOk, "fractional numeric key falls through instead of acting as child index")
	tagHost:Destroy()
end)

test(
	"mount · mounts returned instances and portals without owning target; target destroy and unmount clean up",
	function()
		expectError(function()
			Interfacer.Mount("not a function" :: any)
		end, "Interfacer.Mount expects a function")
		expectError(function()
			Interfacer.Mount(function()
				return nil
			end, 123 :: any)
		end, "Interfacer.Mount expects an Instance target")

		const target = Instance.new("Folder")
		target.Name = "MountTarget"
		const tick = Interfacer.Signal(0)
		local runs, cleanups = 0, 0
		const rawChild = Instance.new("Folder")
		rawChild.Name = "RawChild"

		const unmount = Interfacer.Mount(function()
			Interfacer.Effect(function()
				tick()
				runs += 1
			end)
			Interfacer.Cleanup(function()
				cleanups += 1
			end)
			return {
				Interfacer.New("Frame")({ Name = "MountedCard" }),
				rawChild,
			}
		end, target)

		flush()
		expect(
			target:FindFirstChild("MountedCard") ~= nil and rawChild.Parent == target and runs == 1,
			"mount parents returned Interfacer and raw instances into target and runs scoped effects"
		)

		tick:Set(1)
		flush()
		expect(runs == 2, "mounted effects stay active while mounted")

		unmount()
		unmount()
		tick:Set(2)
		flush()
		expect(
			cleanups == 1 and runs == 2 and target:FindFirstChild("MountedCard") == nil and rawChild.Parent == nil,
			"idempotent unmount destroys mounted scope and raw instances while sparing target"
		)
		target:Destroy()

		-- Target destruction automatically unmounts
		const autoTarget = Instance.new("Folder")
		local autoRuns, autoCleanups = 0, 0
		const autoSig = Interfacer.Signal(1)
		Interfacer.Mount(function()
			Interfacer.Effect(function()
				autoSig()
				autoRuns += 1
			end)
			Interfacer.Cleanup(function()
				autoCleanups += 1
			end)
			return Interfacer.New("Frame")({ Name = "AutoChild" })
		end, autoTarget)
		flush()
		autoTarget:Destroy()
		autoSig:Set(2)
		flush()
		expect(autoCleanups == 1 and autoRuns == 1, "destroying target automatically unmounts scope and stops effects")

		-- Mounting with nil target mounts returned nested/top-level portals
		const overlay = Instance.new("Folder")
		overlay.Name = "Overlay"
		const modal = Instance.new("Frame")
		modal.Name = "Modal"
		const unmountNil = Interfacer.Mount(function()
			return {
				Interfacer.Portal(overlay, modal),
			}
		end)
		expect(modal.Parent == overlay, "mount with nil target activates returned portals")
		unmountNil()
		expect(modal.Parent == nil, "unmount clears top-level portals without destroying overlay")
		overlay:Destroy()
	end
)

test("portal · mounts static, reactive target, conditional, and array children safely", function()
	expectError(function()
		Interfacer.Portal(123 :: any, {})
	end, "Interfacer.Portal expects an Instance")

	const overlayA = Instance.new("Folder")
	overlayA.Name = "OverlayA"
	const overlayB = Instance.new("Folder")
	overlayB.Name = "OverlayB"

	const targetSig = Interfacer.Signal(overlayA :: Instance?)
	const showModal = Interfacer.Signal(true)

	const portaledStatic = Instance.new("Frame")
	portaledStatic.Name = "PortaledStatic"
	const condModal = Instance.new("Frame")
	condModal.Name = "CondModal"
	const arrayBadge = Instance.new("Frame")
	arrayBadge.Name = "ArrayBadge"
	const inlineChild = Instance.new("Frame")
	inlineChild.Name = "InlineChild"

	const arrayPortalChild = Interfacer.New("Frame")({ Name = "ArrayPortalChild" })
	const dynArray = Interfacer.Computed(function()
		return {
			inlineChild,
			Interfacer.Portal(overlayB, arrayPortalChild),
		}
	end)

	const host = Interfacer.New("Frame")({
		Name = "Host",
		Interfacer.Portal(overlayA, portaledStatic),
		Interfacer.Show(showModal, function()
			return Interfacer.Portal(targetSig, {
				condModal,
				Interfacer.Portal(overlayB, arrayBadge),
			})
		end),
		dynArray,
	})
	flush()

	expect(
		portaledStatic.Parent == overlayA and host:FindFirstChild("PortaledStatic") == nil,
		"portal in children mounts into target instead of host"
	)
	expect(condModal.Parent == overlayA, "conditional portal mounts to reactive target A")
	expect(arrayBadge.Parent == overlayB, "nested portal mounts to its own target B")
	expect(
		inlineChild.Parent == host and overlayB:FindFirstChild("ArrayPortalChild") ~= nil,
		"array child mixes normal instances into host and portals into target"
	)

	targetSig:Set(overlayB)
	flush()
	expect(condModal.Parent == overlayB, "reactive portal target switch moves child cleanly")

	targetSig:Set(nil)
	flush()
	expect(condModal.Parent == nil, "nil reactive target unparents portal children cleanly")

	targetSig:Set(overlayA)
	flush()
	expect(condModal.Parent == overlayA, "non-nil reactive target remounts portal children")

	showModal:Set(false)
	flush()
	expect(
		condModal.Parent == nil and arrayBadge.Parent == nil,
		"falsy show unmounts conditional portal and nested portal"
	)

	host:Destroy()
	flush()
	expect(
		portaledStatic.Parent == nil and overlayB:FindFirstChild("ArrayPortalChild") == nil,
		"destroying host unparents all portaled children without destroying targets"
	)

	-- Destroying portal target cleans up without throwing
	const ephemeral = Instance.new("Folder")
	const orphan = Instance.new("Frame")
	const s = Interfacer.Scope(function()
		Interfacer.New("Frame")({
			Interfacer.Portal(ephemeral, orphan),
		})
	end)
	expect(orphan.Parent == ephemeral, "mounted into ephemeral target")
	ephemeral:Destroy()
	s:Destroy()

	-- Invalid runtime target warns cleanly
	const badTarget = Interfacer.Signal("bad" :: any)
	local badHost: any = nil
	const warnings = env.warnings(function()
		badHost = Interfacer.New("Frame")({
			Interfacer.Portal(badTarget, Instance.new("Frame")),
		})
		flush()
	end)
	expect(
		#warnings == 1
			and string.find(warnings[1], "Interfacer.Portal target must resolve to an Instance or nil", 1, true) ~= nil,
		"invalid runtime portal target reports error"
	)
	badHost:Destroy()
	dynArray:Destroy()
	portaledStatic:Destroy()
	condModal:Destroy()
	arrayBadge:Destroy()
	inlineChild:Destroy()
	arrayPortalChild:Destroy()
	orphan:Destroy()
	overlayA:Destroy()
	overlayB:Destroy()
end)

test("split · Interfacer.Prop(default) fills missing or nil values while preserving false", function()
	const SCHEMA = Interfacer.Own({
		Gap = Interfacer.Prop(16),
		Visible = Interfacer.Prop(false),
		Enabled = Interfacer.Prop(true),
		Label = Interfacer.Prop() :: string?,
	})

	const own1, rest1 = Interfacer.Split({ Label = "Hi", Enabled = false, Name = "Card" }, SCHEMA)
	expect(
		own1.Gap == 16
			and own1.Visible == false
			and own1.Enabled == false
			and own1.Label == "Hi"
			and rest1.Name == "Card",
		"single-group split applies defaults for missing keys and keeps explicit false"
	)

	const ownNil = Interfacer.Split(nil :: any, SCHEMA)
	expect(
		ownNil.Gap == 16 and ownNil.Visible == false and ownNil.Enabled == true and ownNil.Label == nil,
		"single-group split applies defaults when props is nil"
	)

	const SCHEMA_B = {
		Gap = Interfacer.Prop(99),
		tone = Interfacer.Prop("solid"),
	}
	const g1, g2, gRest = Interfacer.Split({ Enabled = false, Name = "Multi" } :: any, SCHEMA, SCHEMA_B)
	expect(
		g1.Gap == 16 and g1.Enabled == false and g2.Gap == nil and g2.tone == "solid" and gRest.Name == "Multi",
		"multi-group split applies schema defaults per group without stealing prior owner's key"
	)
end)

test("merge · merges tables rightmost-first into a frozen snapshot", function()
	expectError(function()
		Interfacer.Merge({}, 123 :: any)
	end, "Interfacer.Merge expects tables or nil")

	const base = { Gap = 8, Label = "Default", "a", "b" }
	const store = Interfacer.CreateStore({ Gap = 12, accent = "blue" })
	const overrides: { [any]: any } = { Label = "Custom" }

	const merged = Interfacer.Merge(nil, base, store, nil, overrides)
	expect(table.isfrozen(merged), "merged result is eagerly frozen")
	expect(
		merged.Gap == 12 and merged.Label == "Custom" and merged.accent == "blue",
		"rightmost non-nil values override earlier tables"
	)
	expect(#merged == 2 and merged[1] == "a" and merged[2] == "b", "array elements copied rightmost-first")

	overrides.Label = "Updated"
	store.Gap = 24
	expect(
		merged.Label == "Custom" and merged.Gap == 12,
		"eager merge snapshot is unaffected by later source mutations"
	)

	expect(not pcall(function()
		(merged :: any).Gap = 0
	end), "merged table is frozen / read-only")

	const cloned = Interfacer.Split(merged)
	expect(
		not table.isfrozen(cloned) and getmetatable(cloned) == nil and cloned.Gap == 12 and cloned.Label == "Custom",
		"1-arg Interfacer.Split clones a frozen merged table into a plain writable table"
	)

	const frame = Interfacer.New("Frame")(Interfacer.Merge({ Name = "Base", ZIndex = 1 }, { ZIndex = 5 }))
	expect(frame.Name == "Base" and frame.ZIndex == 5, "Interfacer.New applies merged property tables")
	frame:Destroy()
	Interfacer.Dispose(store)
end)

test("edit · forKey and forValue reorder updates auto LayoutOrder while preserving static 0 and 10 pins", function()
	const pinZero = Interfacer.New("Frame")({ Name = "PinZero", LayoutOrder = 0 })
	const pinTen = Interfacer.New("Frame")({ Name = "PinTen", LayoutOrder = 10 })
	const rows = Interfacer.Signal({ { Id = "a" }, { Id = "b" } })
	const vals = Interfacer.Signal({ "x", "y" })

	const container = Interfacer.New("Frame")({
		pinZero,
		Interfacer.ForKey(rows, function(item)
			return item.Id
		end, function(_idx, item)
			return Interfacer.New("Frame")({ Name = `k_{item:Peek().Id}` })
		end),
		Interfacer.ForValue(vals, function(_idx, label)
			return Interfacer.New("Frame")({ Name = `v_{label}` })
		end),
		pinTen,
	})
	flush()

	const ka = container:FindFirstChild("k_a") :: Frame
	const kb = container:FindFirstChild("k_b") :: Frame
	const vx = container:FindFirstChild("v_x") :: Frame
	const vy = container:FindFirstChild("v_y") :: Frame
	expect(
		pinZero.LayoutOrder == 0
			and pinTen.LayoutOrder == 10
			and ka.LayoutOrder == 1
			and kb.LayoutOrder == 2
			and vx.LayoutOrder == 3
			and vy.LayoutOrder == 4,
		`initial LayoutOrder pins and auto-order ({ka.LayoutOrder},{kb.LayoutOrder},{vx.LayoutOrder},{vy.LayoutOrder})`
	)

	rows:Set({ { Id = "b" }, { Id = "a" } })
	vals:Set({ "y", "x" })
	flush()

	expect(
		pinZero.LayoutOrder == 0
			and pinTen.LayoutOrder == 10
			and kb.LayoutOrder == 1
			and ka.LayoutOrder == 2
			and vy.LayoutOrder == 3
			and vx.LayoutOrder == 4,
		`reordered LayoutOrder updates while static 0/10 pins stay untouched ({kb.LayoutOrder},{ka.LayoutOrder},{vy.LayoutOrder},{vx.LayoutOrder})`
	)

	container:Destroy()
	rows:Destroy()
	vals:Destroy()
end)

test(
	"mount · preserves caller-owned instances and unowned portals, supports nil-target conditional portals and reactive target switching",
	function()
		-- 1. Caller-owned instances and unowned portals survive unmount()
		const target = Instance.new("Folder")
		const overlay = Instance.new("Folder")
		const callerOwned = Instance.new("Frame")
		callerOwned.Name = "CallerOwned"
		callerOwned.Parent = target
		const callerOverlayItem = Instance.new("Frame")
		callerOverlayItem.Name = "CallerOverlayItem"
		callerOverlayItem.Parent = overlay

		const unmountOther = Interfacer.Mount(function()
			return Interfacer.Portal(overlay, Instance.new("Frame"))
		end, target)

		const ownedModal = Instance.new("Frame")
		ownedModal.Name = "OwnedModal"
		const unmountMain = Interfacer.Mount(function()
			return {
				Interfacer.New("Frame")({ Name = "MountedChild" }),
				Interfacer.Portal(overlay, ownedModal),
			}
		end, target)
		flush()
		expect(
			target:FindFirstChild("MountedChild") ~= nil
				and target:FindFirstChild("CallerOwned") == callerOwned
				and ownedModal.Parent == overlay
				and #overlay:GetChildren() == 3,
			"mounted children and portal coexist with caller-owned and external portal instances"
		)

		unmountMain()
		expect(
			target:FindFirstChild("MountedChild") == nil
				and callerOwned.Parent == target
				and ownedModal.Parent == nil
				and callerOverlayItem.Parent == overlay
				and #overlay:GetChildren() == 2,
			"unmount preserves caller-owned instances and unowned portals"
		)
		unmountOther()

		-- 2. Nil target mounts conditional Interfacer.Show(..., portal)
		const showPortal = Interfacer.Signal(true)
		const condModal = Instance.new("Frame")
		const unmountCond = Interfacer.Mount(function()
			return Interfacer.Show(showPortal, function()
				return Interfacer.Portal(overlay, condModal)
			end)
		end)
		flush()
		expect(condModal.Parent == overlay, "nil-target mount activates conditional Interfacer.Show portal")
		showPortal:Set(false)
		flush()
		expect(condModal.Parent == nil, "toggling Interfacer.Show off unmounts conditional portal")
		showPortal:Set(true)
		flush()
		expect(condModal.Parent == overlay, "toggling Interfacer.Show back on remounts conditional portal")
		unmountCond()
		expect(condModal.Parent == nil, "unmounting cleans up conditional portal")

		-- 3. Reactive target switching
		const targetA = Instance.new("Folder")
		const targetB = Instance.new("Folder")
		const targetSig = Interfacer.Signal(targetA :: Instance?)
		const moving = Instance.new("Frame")
		moving.Name = "MovingChild"
		const sideModal = Instance.new("Frame")
		const unmountSwitch = Interfacer.Mount(function()
			return {
				moving,
				Interfacer.Portal(overlay, sideModal),
			}
		end, targetSig)
		flush()
		expect(moving.Parent == targetA and sideModal.Parent == overlay, "reactive mount targets A initially")

		targetSig:Set(targetB)
		flush()
		expect(moving.Parent == targetB and sideModal.Parent == overlay, "reactive mount switches target to B")

		targetA:Destroy()
		expect(moving.Parent == targetB, "destroying old target A does not unmount target B")

		targetSig:Set(nil)
		flush()
		expect(
			moving.Parent == nil and sideModal.Parent == nil,
			"switching reactive target to nil unparents mounted child and portal"
		)

		targetSig:Set(targetB)
		flush()
		expect(
			moving.Parent == targetB and sideModal.Parent == overlay,
			"switching reactive target back from nil remounts child and portal"
		)

		unmountSwitch()
		expect(
			moving.Parent == nil and sideModal.Parent == nil,
			"unmount clears reactively mounted children and portals"
		)

		targetB:Destroy()
		target:Destroy()
		overlay:Destroy()
		condModal:Destroy()
		moving:Destroy()
		sideModal:Destroy()
		showPortal:Destroy()
		targetSig:Destroy()
	end
)

test("own · ignores nil schema arguments and rejects non-table inputs", function()
	const a = Interfacer.Own({ alpha = Interfacer.Prop() :: number })
	const b = Interfacer.Own({ beta = Interfacer.Prop() :: string })
	const combined = Interfacer.Own(a, nil :: any, b)
	expect(
		combined.alpha == true and combined.beta == true and table.isfrozen(combined),
		"Interfacer.Own skips nil gaps and freezes merged schema"
	)

	expectError(function()
		Interfacer.Own(123 :: any)
	end)
	expectError(function()
		Interfacer.Own(a, "invalid" :: any)
	end)
end)

test("prop & flags · Interfacer.Prop clones plain defaults per split and Flags.defaults disables AutoButtonColor", function()
	const frozenDefault = table.freeze({ kept = true })
	const SCHEMA = Interfacer.Own({
		Items = Interfacer.Prop({ "one" }),
		Nested = Interfacer.Prop({ inner = { Count = 1 } }),
		frozen = Interfacer.Prop(frozenDefault),
	})

	const first = Interfacer.Split(nil :: any, SCHEMA)
	const second = Interfacer.Split(nil :: any, SCHEMA)
	table.insert(first.Items, "two")
	first.Nested.inner.Count = 99
	expect(#second.Items == 1 and second.Items[1] == "one", "plain array default is cloned per split")
	expect(second.Nested.inner.Count == 1, "nested plain table default is deep-cloned per split")
	expect(first.frozen == frozenDefault and second.frozen == frozenDefault, "frozen default keeps table identity")

	const prevDefaults = Interfacer.Flags.Defaults
	Interfacer.Flags.Defaults = false
	const rawBtn = Instance.new("TextButton")
	const rawAuto = rawBtn.AutoButtonColor
	rawBtn:Destroy()
	const fluxBtn = Interfacer.New("TextButton")({})
	expect(fluxBtn.AutoButtonColor == rawAuto, "Flags.defaults = false keeps engine default AutoButtonColor")
	fluxBtn:Destroy()
	Interfacer.Flags.Defaults = prevDefaults
end)

test(
	"edit & split · diamond default cloning, non-table split args, Interfacer.Tag model guard, and sorted deferred inits",
	function()
		-- 1. Diamond leaf default cloning preserves internal aliasing while isolating instances
		const leaf = { Count = 1 }
		const SCHEMA = Interfacer.Own({
			pair = Interfacer.Prop({ Left = leaf, Right = leaf }),
		})
		const s1 = Interfacer.Split(nil :: any, SCHEMA)
		const s2 = Interfacer.Split(nil :: any, SCHEMA)
		expect(
			s1.pair.Left == s1.pair.Right and s1.pair.Left ~= leaf,
			"diamond leaf aliases internally in cloned default"
		)
		s1.pair.Left.Count = 99
		expect(s2.pair.Left.Count == 1 and s2.pair.Right.Count == 1, "cloned diamond stays isolated across splits")

		-- 2. split degrades gracefully on non-table props and non-table key groups (returns {})
		const ownStr, restStr = Interfacer.Split("not-a-table" :: any, { "a" })
		expect(next(ownStr) == nil and next(restStr) == nil, "non-table props splits into empty own and rest tables")
		const ownBadKey, restBadKey = Interfacer.Split({ a = 1 }, 123 :: any)
		expect(next(ownBadKey) == nil and restBadKey.a == 1, "non-table key group returns empty own and preserves rest")
		const g1, g2, gRest = Interfacer.Split({ a = 1, b = 2 }, 123 :: any, { "a" })
		expect(next(g1) == nil and g2.a == 1 and gRest.b == 2, "non-table multi-group skips bad group cleanly")

		-- 3. Interfacer.Tag rejects bare Interfacer.Model
		const tagNode = Interfacer.Signal(true)
		const tagHost = Instance.new("Frame")
		expectError(function()
			Interfacer.Edit(tagHost)({
				Interfacer.Tag(Interfacer.Model(tagNode) :: any),
			})
		end)
		tagHost:Destroy()
		tagNode:Destroy()

		-- 4. Reactive tag cleanup guard prevents updates after destroy
		const dynTag = Interfacer.Signal("Alpha" :: any)
		const dynFrame = Interfacer.New("Frame")({
			Interfacer.Tag(dynTag),
		})
		flush()
		expect(tagsOf(dynFrame) == "Alpha", "initial reactive tag applied")
		dynFrame:Destroy()
		dynTag:Set("Beta")
		flush()
		dynTag:Destroy()

		-- 5. Dynamic Interfacer.Portal invalid initial target warns without crashing constructor & cleans up
		const portalTarget = Interfacer.Signal("bad-target" :: any)
		const modal = Instance.new("Frame")
		local host = nil :: any
		const warns = env.warnings(function()
			host = Interfacer.New("Frame")({
				Interfacer.Portal(portalTarget, modal),
			})
			flush()
		end)
		expect(
			#warns >= 1 and modal.Parent == nil,
			"invalid initial dynamic portal target warns cleanly without throwing"
		)
		const validParent = Instance.new("Folder")
		portalTarget:Set(validParent)
		flush()
		expect(modal.Parent == validParent, "valid dynamic target mounts portal after prior warning")
		host:Destroy()
		expect(modal.Parent == nil, "destroying host unmounts portal child")
		validParent:Destroy()
		modal:Destroy()
		portalTarget:Destroy()

		-- 6. Deterministic sorted init execution after Parent and cancellation on early Destroy
		const container = Instance.new("Folder")
		const order = {}
		const child = Interfacer.New("Frame")({
			Parent = container,
			[3] = function(inst)
				table.insert(order, `3:{inst.Parent == container}`)
			end,
			[1] = function(inst)
				table.insert(order, `1:{inst.Parent == container}`)
				inst:Destroy()
			end,
			[2] = function()
				table.insert(order, "2")
			end,
		})
		settle()
		expect(
			#order == 1 and order[1] == "1:true",
			"init callbacks run sorted after Parent and skip remaining if destroyed"
		)
		expect(child.Parent == nil, "child destroyed during init")
		container:Destroy()

		-- 7. Static property/attribute writes & Interfacer.New error cleanup isolate owner/untrack
		const leakProbe = Interfacer.Signal(1)
		local leakedScopeCalls = 0
		const outer = Interfacer.Scope(function()
			expectError(function()
				Interfacer.New("Frame")({
					Name = "Doomed",
					Interfacer.Attribute("Ready", true),
					Interfacer.Clean(function()
						leakedScopeCalls += 1
					end),
					NoSuchPropertyForBoom = 123 :: any,
				})
			end)
		end)
		expect(leakedScopeCalls == 1, "throwing Interfacer.New runs Interfacer.Clean synchronously without leaking")
		outer:Destroy()
		leakProbe:Destroy()
	end
)

test(
	"edit · tag refcounting/cleanup, nested Parent vs root Parent, nested action destroy guard, and split table props",
	function()
		-- 1. Shared tag refcounting across two separate reactive edits + double cleanup + reactive map Interfacer.Tag
		const target = Instance.new("Frame")
		const tags1 = Interfacer.Signal({ "Shared", "First" } :: any)
		const tags2 = Interfacer.Signal({ "Shared" } :: any)
		const roleSig = Interfacer.Signal(true)
		const sRole = Interfacer.Scope(function()
			Interfacer.Edit(target)({ Interfacer.Tag("Role", roleSig) })
		end)
		Interfacer.Edit(target)({ Interfacer.Tag(tags1) })
		const c2 = Interfacer.Scope(function()
			Interfacer.Edit(target)({ Interfacer.Tag(tags2) })
		end)
		flush()
		expect(
			target:HasTag("Shared") and target:HasTag("First") and target:HasTag("Role"),
			"initial overlapping tags applied"
		)

		roleSig:Set(false)
		flush()
		expect(not target:HasTag("Role"), "reactive named Interfacer.Tag removes tag when falsy")
		sRole:Destroy()
		roleSig:Destroy()

		tags1:Set({})
		flush()
		expect(target:HasTag("Shared") and not target:HasTag("First"), "Shared tag kept while second claim remains")
		tags2:Set({})
		flush()
		expect(not target:HasTag("Shared"), "Shared tag removed when final claim clears")
		c2:Destroy()
		c2:Destroy() -- idempotent double-destroy
		tags1:Destroy()
		tags2:Destroy()

		-- Destroying instance cleans up tagCounts safely
		const inst2 = Interfacer.New("Frame")({ Interfacer.Tag({ "AutoClean" }) })
		expect(inst2:HasTag("AutoClean"))
		inst2:Destroy()
		expect(inst2.Parent == nil, "destroying tagged instance runs cleanup cleanly")

		-- 2. Nested Parent in child table honored when root omits Parent; root Parent wins when provided
		const nestParent = Instance.new("Folder")
		const rootParent = Instance.new("Folder")
		const usedNested = Interfacer.New("Frame")({
			{ Parent = nestParent, Interfacer.Attribute("NestedAttr", 1) },
			Interfacer.Attribute("Direct", "yes"),
		})
		expect(
			usedNested.Parent == nestParent
				and usedNested:GetAttribute("NestedAttr") == 1
				and usedNested:GetAttribute("Direct") == "yes",
			"nested Parent and merged nested Interfacer.Attribute apply when root omits Parent"
		)

		const rootWins = Interfacer.New("Frame")({
			Parent = rootParent,
			Interfacer.Attribute("NestedAttr", 9),
			{ Parent = nestParent, Interfacer.Attribute({ NestedAttr = 2, Extra = true }) },
		})
		expect(
			rootWins.Parent == rootParent
				and rootWins:GetAttribute("NestedAttr") == 9
				and rootWins:GetAttribute("Extra") == true,
			"root Parent and root Interfacer.Attribute override nested directives while preserving unoverridden attrs"
		)

		-- 3. Nested numeric action callback skipped if instance destroyed before settle()
		local ranAfterDestroy = false
		const ephemeral = Interfacer.New("Frame")({
			{
				function()
					ranAfterDestroy = true
				end,
			},
		})
		ephemeral:Destroy()
		settle()
		expect(not ranAfterDestroy, "deferred nested action skips cleanly when instance is destroyed early")

		-- 4. Interfacer.Split treats non-PROP_DEFAULT literal tables as props, not defaulted schema specs
		const schema = { literalList = { "one", "two" }, flagged = { true }, opt = Interfacer.Prop(42) }
		const matched, rest = Interfacer.Split({ literalList = { "custom" }, extra = "x" }, schema)
		expect(
			matched.opt == 42 and matched.literalList[1] == "custom" and rest.extra == "x",
			"split preserves explicit table props and clones Interfacer.Prop defaults"
		)

		target:Destroy()
		usedNested:Destroy()
		rootWins:Destroy()
		nestParent:Destroy()
		rootParent:Destroy()
	end
)

test("scope + Interfacer.Clean tears down cleanly via scope:Destroy() or root:Destroy() without re-entrancy", function()
	local cleansA = 0
	const scopeA, rootA = Interfacer.Scope(function(scope): Frame
		Interfacer.Cleanup(function()
			cleansA += 1
		end)
		return Interfacer.New("Frame")({ Name = "ScopedA" })
	end)
	Interfacer.Edit(rootA)({ Interfacer.Clean(scopeA) })
	scopeA:Destroy()
	expect.eq(cleansA, 1, "scope:Destroy runs cleanup once")
	scopeA:Destroy()
	expect.eq(cleansA, 1, "repeated scope:Destroy is idempotent")

	local cleansB = 0
	const scopeB, rootB = Interfacer.Scope(function(scope): Frame
		Interfacer.Cleanup(function()
			cleansB += 1
		end)
		return Interfacer.New("Frame")({
			Name = "ScopedB",
			Interfacer.Clean(scope),
		})
	end)
	rootB:Destroy()
	expect.eq(cleansB, 1, "root:Destroy tears down owning scope once even when Interfacer.Clean is attached inside scope")
	scopeB:Destroy()
	expect.eq(cleansB, 1, "later scope:Destroy does not re-run cleanup")
end)

test("Interfacer.TakeChildren extracts children cleanly without mutating frozen or plain props", function()
	const kidA = Interfacer.New("Frame")({ Name = "KidA" })
	const uiCorner = Interfacer.New("UICorner")({})
	const kidB = Interfacer.New("TextLabel")({ Name = "KidB" })
	const sigChild = Interfacer.Signal(Interfacer.New("Frame")({ Name = "SigKid" }))

	const props = table.freeze({
		Name = "Wrapper",
		Size = UDim2.fromOffset(10, 10),
		uiCorner,
		kidA,
		{ kidB },
		sigChild,
	})
	const kids, rest = Interfacer.TakeChildren(props, 5)
	expect(table.isfrozen(props), "input props table remains frozen and unmutated")
	expect.eq(#kids, 3, "extracts GuiObjects, nested child tables, and reactive nodes while keeping non-GuiObjects")
	expect(kids[1] == kidA and kids[2] == kidB and kids[3] == sigChild, "preserves extracted order")
	expect.eq(rest.Name, "Wrapper", "rest keeps string props")
	expect.eq(rest[1], uiCorner, "rest keeps non-GuiObject instances like UICorner")
	expect.eq(rest[2], nil, "rest removes extracted numeric children")
	expect.eq(kidA.LayoutOrder, 6, "GuiObject takes orderFrom + place")
	expect.eq(kidB.LayoutOrder, 7, "nested table child receives sequential orderFrom + place")

	const unorderedKids, unorderedRest = Interfacer.TakeChildren(props)
	expect.eq(#unorderedKids, 3, "orderFrom = nil preserves nested child count")
	expect(type(unorderedKids[2]) == "table", "orderFrom = nil preserves nested table structure")
	expect.eq(unorderedRest.Name, "Wrapper", "orderFrom = nil keeps rest props")

	const emptyKids, emptyRest = Interfacer.TakeChildren(nil)
	expect.eq(#emptyKids, 0, "nil props returns empty children list")
	expect.eq(next(emptyRest), nil, "nil props returns empty rest table")

	const infKid = Interfacer.New("Frame")({ Name = "InfKid" })
	const negInfKid = Interfacer.New("Frame")({ Name = "NegInfKid" })
	const infKids, infRest = Interfacer.TakeChildren({ [math.huge] = infKid, [-math.huge] = negInfKid, kidA })
	expect.eq(#infKids, 1, "takeChildren ignores +-math.huge keys as integer children")
	expect(infRest[math.huge] == infKid and infRest[-math.huge] == negInfKid, "rest retains +-math.huge entries")

	expect(not pcall(function()
		Interfacer.New("Frame")({ [math.huge] = infKid })
	end), "Interfacer.New rejects math.huge key rather than treating it as a child")

	const SPLIT_OWN = Interfacer.Own({
		Label = Interfacer.Prop() :: string,
		Gap = Interfacer.Prop(12),
		Enabled = Interfacer.Prop(true),
		Tags = Interfacer.Prop({ "a" }),
	})
	const rawInput = table.freeze({
		Label = "Go",
		Enabled = false,
		Name = "OwnTarget",
	})
	const splitA, restA = Interfacer.SplitOwn(rawInput, SPLIT_OWN)
	expect.eq(splitA.Label, "Go", "splitOwn extracts required own field")
	expect.eq(splitA.Gap, 12, "splitOwn fills Interfacer.Prop(default)")
	expect.eq(splitA.Enabled, false, "splitOwn preserves explicit false over default true")
	expect.eq(restA.Name, "OwnTarget", "splitOwn forwards remaining props to rest")
	expect.eq(restA.Label, nil, "splitOwn removes own keys from rest")
	table.insert(splitA.Tags, "b")
	const splitB = Interfacer.SplitOwn(rawInput, SPLIT_OWN)
	expect.eq(#splitB.Tags, 1, "splitOwn clones plain table defaults per call")

	infKid:Destroy()
	negInfKid:Destroy()
	kidA:Destroy()
	uiCorner:Destroy()
	kidB:Destroy()
	sigChild():Destroy()
	sigChild:Destroy()
end)

test(
	"edit · reactive Interfacer.Tag error is warned and recovered, and synchronous ChildAdded destroy unbinds Parent",
	function()
		const tagSig = Interfacer.Signal("Init" :: any)
		const stubTags: { [string]: boolean } = {}
		const stub: any = {
			Destroying = {
				Once = function()
					return { Disconnect = function() end }
				end,
			},
			AddTag = function(_self: any, tag: any)
				if tag == "BadTag" then
					error("rejected tag")
				end
				stubTags[tag] = true
			end,
			RemoveTag = function(_self: any, tag: string)
				stubTags[tag] = nil
			end,
		}
		const scope = Interfacer.Scope(function()
			Interfacer.Edit(stub)({ Interfacer.Tag(tagSig) })
		end)
		flush()
		expect(stubTags.Init == true, "initial tag applied")

		-- Falsy/non-string entries in reactive Interfacer.Tag arrays are skipped cleanly
		tagSig:Set({ false :: any, "Filtered" })
		flush()
		expect(stubTags.Filtered == true and stubTags.Init == nil, "reactive Interfacer.Tag filters falsy entries cleanly")

		tagSig:Set({ "BadTag" })
		const warnings = env.warnings(flush)
		expect(
			#warnings == 1 and string.find(warnings[1], "effect error", 1, true) ~= nil,
			"reactive Interfacer.Tag error is caught and reported rather than swallowed"
		)

		tagSig:Set("Recovered")
		flush()
		expect(stubTags.Recovered == true, "reactive Interfacer.Tag recovers on subsequent valid write")
		scope:Destroy()
		tagSig:Destroy()

		const parentSig = Interfacer.Signal(nil :: Instance?)
		local obsCount = 0
		parentSig:OnObserved(function()
			obsCount += 1
		end)
		const host = Interfacer.New("Folder")({ Name = "SyncDestroyHost" })
		const conn = host.ChildAdded:Connect(function(child: Instance)
			child:Destroy()
		end)
		parentSig:Set(host)
		const child = Interfacer.New("Frame")({ Parent = parentSig })
		flush()
		expect(obsCount == 0, "Parent binding unbinds when ChildAdded synchronously destroys child")
		conn:Disconnect()
		child:Destroy()
		host:Destroy()
		parentSig:Destroy()
	end
)

test("edit · 0.6.0 regressions: takeChildren filtering + mixed orderFrom and tag model initial push", function()
	-- 1. takeChildren keeps Find selectors, directives, action functions, and plain prop tables in rest
	const kid = Interfacer.New("Frame")({ Name = "Kid" })
	const cond = Interfacer.Signal(true)
	const dynKid = Interfacer.Show(cond, function()
		return Interfacer.New("Frame")({ Name = "DynKid" })
	end)
	const findSel = Interfacer.Find.Child("Target")({ Visible = false })
	const attrDir = Interfacer.Attribute("Role", "Card")
	const actionFn = function(_inst: Instance) end
	const propBag = { BackgroundTransparency = 0.5 }
	const kids, rest = Interfacer.TakeChildren({
		findSel,
		attrDir,
		actionFn,
		propBag,
		kid,
		dynKid,
		Name = "Root",
	}, 10)
	expect.eq(#kids, 2, "takeChildren extracts only GuiObjects and reactive children")
	expect(kids[1] == kid and kids[2] == dynKid, "extracted children preserve order")
	expect(
		rest[1] == findSel and rest[2] == attrDir and rest[3] == actionFn and rest[4] == propBag,
		"Find, directive, action, and prop table stay in rest"
	)
	expect.eq(kid.LayoutOrder, 11, "static child gets orderFrom + 1")

	const host = Interfacer.New("Frame")({ kids })
	flush()
	const dynInst = host:FindFirstChild("DynKid") :: GuiObject
	expect(dynInst ~= nil and dynInst.LayoutOrder == 12, "reactive child gets monotonic LayoutOrder after static child")
	host:Destroy()
	dynKid:Destroy()
	cond:Destroy()

	-- 2. Tag Interfacer.Model(false) strips pre-existing tag cleanly (matching property/attribute model direction)
	const tagged = Instance.new("Folder")
	tagged:AddTag("Selected")
	const sel = Interfacer.Signal(false)
	const s = Interfacer.Scope(function()
		Interfacer.Edit(tagged)({ Interfacer.Tag("Selected", Interfacer.Model(sel)) })
	end)
	expect(not tagged:HasTag("Selected") and sel:Peek() == false, "tag model pushes initial false and strips tag")
	s:Destroy()
	tagged:Destroy()
	sel:Destroy()
end)

test(
	"edit · Interfacer.TakeChildren orderFrom assigns monotonic LayoutOrder to nested static and reactive arrays",
	function()
		const kid1 = Interfacer.New("Frame")({ Name = "Kid1" })
		const kid2 = Interfacer.New("Frame")({ Name = "Kid2" })
		const explicitKid = Interfacer.New("Frame")({ Name = "ExplicitKid", LayoutOrder = 99 })
		const kid3 = Interfacer.New("Frame")({ Name = "Kid3" })
		const cond1 = Interfacer.Signal(true)
		const cond2 = Interfacer.Signal(true)
		const dyn1 = Interfacer.Show(cond1, function()
			return Interfacer.New("Frame")({ Name = "Dyn1" })
		end)
		const dyn2 = Interfacer.Show(cond2, function()
			return Interfacer.New("Frame")({ Name = "Dyn2" })
		end)
		const nestedFrozen = table.freeze({ kid1, kid2 })
		const deepNested = table.freeze({ [5] = kid3, [1] = dyn1, [3] = explicitKid })
		const props = table.freeze({
			nestedFrozen,
			deepNested,
			dyn2,
			Name = "OrderedHost",
		})
		const kids, rest = Interfacer.TakeChildren(props, 10)
		expect(table.isfrozen(nestedFrozen) and table.isfrozen(deepNested), "nested arrays remain frozen and unmutated")
		expect.eq(#kids, 6, "flattens nested child arrays in deterministic key order")
		expect.eq(rest.Name, "OrderedHost", "string props remain in rest")
		expect.eq(kid1.LayoutOrder, 11, "first nested static child gets orderFrom + 1")
		expect.eq(kid2.LayoutOrder, 12, "second nested static child gets orderFrom + 2")
		expect.eq(explicitKid.LayoutOrder, 99, "non-zero LayoutOrder on nested static child is preserved")
		expect.eq(kid3.LayoutOrder, 15, "sorted nested static child gets monotonic slot after dyn1 and explicitKid")

		const host = Interfacer.New("Frame")({ kids })
		flush()
		const dyn1Inst = host:FindFirstChild("Dyn1") :: GuiObject
		const dyn2Inst = host:FindFirstChild("Dyn2") :: GuiObject
		expect(dyn1Inst ~= nil and dyn1Inst.LayoutOrder == 13, "nested reactive node gets sequential LayoutOrder (13)")
		expect(
			dyn2Inst ~= nil and dyn2Inst.LayoutOrder == 16,
			"trailing reactive node gets sequential LayoutOrder (16)"
		)

		host:Destroy()
		dyn1:Destroy()
		dyn2:Destroy()
		cond1:Destroy()
		cond2:Destroy()
	end
)

test("edit · Defaults, own, split, and takeChildren edge cases", function()
	-- 1. Defaults populated and applied by Interfacer.New
	expect(Interfacer.Defaults.Frame ~= nil and Interfacer.Defaults.TextLabel ~= nil, "per-class Defaults are populated")
	const defFrame = Interfacer.New("Frame")({})
	const defLabel = Interfacer.New("TextLabel")({})
	const defPart = Interfacer.New("Part")({})
	expect.eq(defFrame.BorderSizePixel, 0, "Frame applies default BorderSizePixel")
	expect.eq(defLabel.Text, "", "TextLabel applies default Text")
	expect.eq(defPart.Anchored, true, "Part applies default Anchored")
	defFrame:Destroy()
	defLabel:Destroy()
	defPart:Destroy()

	-- 2. Interfacer.Own validation
	expectError(function()
		Interfacer.Own(123 :: any)
	end, "Interfacer.Own expected table")

	-- 3. Interfacer.Split isKeyList, unfrozen schemas, metatable cloning, and 3-group / nil-group splits
	const idxSchema = { [1] = Interfacer.Prop() }
	const oIdx, rIdx = Interfacer.Split({ [1] = "first", Keep = 2 }, idxSchema)
	expect(oIdx[1] == "first" and rIdx[1] == nil and rIdx.Keep == 2, "schema with [1] = Interfacer.Prop() is not a key list")

	const idxDefSchema = { [1] = Interfacer.Prop("fallback") }
	const oIdxDef, rIdxDef = Interfacer.Split({ Keep = 3 }, idxDefSchema)
	expect(oIdxDef[1] == "fallback" and rIdxDef.Keep == 3, "schema with [1] = Interfacer.Prop(default) fills default")

	const tblKey = {}
	const oTblKey, rTblKey = Interfacer.Split({ [tblKey] = 42, other = 7 }, { tblKey })
	expect(oTblKey[tblKey] == 42 and rTblKey[tblKey] == nil and rTblKey.other == 7, "key list starting with table key")

	const mutableSchema: any = { a = Interfacer.Prop() }
	const oRaw1, rRaw1 = Interfacer.Split({ b = 1 }, mutableSchema)
	expect(oRaw1.a == nil and rRaw1.b == 1, "unfrozen schema without defaults splits cleanly")
	mutableSchema.a = Interfacer.Prop("addedLater")
	const oRaw2 = Interfacer.Split({ b = 1 }, mutableSchema)
	expect.eq(oRaw2.a, "addedLater", "unfrozen schema is not cached so newly added defaults apply")

	const mt = { __index = { inherited = "hidden" } }
	const withMt = setmetatable({ ownKey = "yes" }, mt)
	const clonedMt = Interfacer.Split(withMt)
	expect(
		getmetatable(clonedMt) == nil and clonedMt.ownKey == "yes" and clonedMt.inherited == nil,
		"single-arg split strips metatable and copies own keys"
	)

	const g1, g2, g3, gRest = Interfacer.Split({ d = 4 }, { a = Interfacer.Prop(10) }, { b = Interfacer.Prop(20) }, { c = Interfacer.Prop(30) })
	expect(
		g1.a == 10 and g2.b == 20 and g3.c == 30 and gRest.d == 4,
		"three-group split applies defaults across every schema group"
	)
	const n1, n2, nRest = Interfacer.Split({ a = 1, z = 9 }, { a = Interfacer.Prop() }, nil)
	expect(n1.a == 1 and next(n2) == nil and nRest.z == 9, "two-group split handles nil second group cleanly")

	-- 4. Interfacer.TakeChildren: fractional nested key, sparse out-of-order top-level keys, single reactive orderFrom
	const kFrac = Interfacer.New("Frame")({ Name = "KFrac" })
	const fracBag = { [1.5] = kFrac }
	const tFrac, rFrac = Interfacer.TakeChildren({ fracBag })
	expect(#tFrac == 0 and rFrac[1] == fracBag, "nested table with fractional key stays in rest")

	const s1 = Interfacer.New("Frame")({ Name = "S1" })
	const s1b = Interfacer.New("Frame")({ Name = "S1b" })
	const s2 = Interfacer.New("Frame")({ Name = "S2" })
	const s3 = Interfacer.New("Frame")({ Name = "S3" })
	const s4 = Interfacer.New("Frame")({ Name = "S4" })
	const s5 = Interfacer.New("Frame")({ Name = "S5" })
	const sparseProps: any = {}
	sparseProps[1000] = s5
	sparseProps[2] = s1
	sparseProps[500] = s4
	sparseProps[10] = s2
	sparseProps[200] = s3
	sparseProps[5] = s1b
	const sparseKids = Interfacer.TakeChildren(sparseProps)
	expect(
		sparseKids[1] == s1
			and sparseKids[2] == s1b
			and sparseKids[3] == s2
			and sparseKids[4] == s3
			and sparseKids[5] == s4
			and sparseKids[6] == s5,
		"takeChildren sorts sparse out-of-order top-level integer keys ascending"
	)

	const singleDynSig = Interfacer.Signal(Interfacer.New("Frame")({ Name = "SingleDyn" }))
	const singleKids = Interfacer.TakeChildren({ singleDynSig }, 10)
	const singleHost = Interfacer.New("Frame")({ singleKids })
	flush()
	const mountedSingle = singleHost:FindFirstChild("SingleDyn") :: GuiObject
	expect(mountedSingle ~= nil and mountedSingle.LayoutOrder == 11, "single reactive taken child honors orderFrom")

	singleHost:Destroy()
	singleDynSig:Destroy()
	for _, inst in { kFrac, s1, s1b, s2, s3, s4, s5 } do
		inst:Destroy()
	end
end)

test("edit · Interfacer.Tag ref counting across scopes and named tag claim replacement", function()
	-- 1. Ref counting across overlapping scopes for static string, static named, reactive named, and reactive list tags
	const frame = Instance.new("Frame")
	const listSig = Interfacer.Signal({ "S", "N", "R", "L" })
	const namedSig = Interfacer.Signal(true)
	const list2Sig = Interfacer.Signal({ "L" })

	const sOwner = Interfacer.Scope(function()
		Interfacer.Edit(frame)({ Interfacer.Tag(listSig) })
	end)
	const sStaticStr = Interfacer.Scope(function()
		Interfacer.Edit(frame)({ Interfacer.Tag("S") })
	end)
	const sStaticNamed = Interfacer.Scope(function()
		Interfacer.Edit(frame)({ Interfacer.Tag("N", true) })
	end)
	const sReactiveNamed = Interfacer.Scope(function()
		Interfacer.Edit(frame)({ Interfacer.Tag("R", namedSig) })
	end)
	const sReactiveList = Interfacer.Scope(function()
		Interfacer.Edit(frame)({ Interfacer.Tag(list2Sig) })
	end)
	flush()
	expect.eq(tagsOf(frame), "L,N,R,S", "all four overlapping tags applied")

	-- Destroying each secondary scope decrements ref count without stripping live tags
	sStaticStr:Destroy()
	sStaticNamed:Destroy()
	sReactiveNamed:Destroy()
	sReactiveList:Destroy()
	expect.eq(tagsOf(frame), "L,N,R,S", "scope teardown keeps tags still owned by sOwner")

	-- Turning off sOwner now drops every tag's count to 0 and removes all four
	listSig:Set({})
	flush()
	expect.eq(tagsOf(frame), "", "all four tags are removed once final owner releases them")
	sOwner:Destroy()

	-- Solo static named tag stays on instance when its scope destroys, but is stripped on explicit false overwrite
	const solo = Instance.new("Frame")
	const sSolo = Interfacer.Scope(function()
		Interfacer.Edit(solo)({ Interfacer.Tag("KeepMe", true) })
	end)
	sSolo:Destroy()
	expect(solo:HasTag("KeepMe"), "static named tag stays in place when its scope destroys")
	Interfacer.Edit(solo)({ Interfacer.Tag("KeepMe", false) })
	expect(not solo:HasTag("KeepMe"), "explicit false strips unmanaged tag")

	-- 2. Named tag claim replacement: destroying replaced scope does not corrupt replacement or sibling claims
	const claimed = Instance.new("Frame")
	const sig1 = Interfacer.Signal(true)
	const sig2 = Interfacer.Signal(true)
	const sigB = Interfacer.Signal(true)
	const s1 = Interfacer.Scope(function()
		Interfacer.Edit(claimed)({ Interfacer.Tag("T", sig1) })
	end)
	const s2 = Interfacer.Scope(function()
		Interfacer.Edit(claimed)({ Interfacer.Tag({ T = sig2, B = sigB }) })
	end)
	s1:Destroy()
	Interfacer.Edit(claimed)({ Interfacer.Tag("T", false) })
	sig2:Set(false)
	sig2:Set(true)
	flush()
	expect(not claimed:HasTag("T"), "destroying superseded scope leaves active claim replaceable")

	-- Destroying scope after namedTagClaims[inst] became nil handles nil cleanly
	const cleared = Instance.new("Frame")
	const sCleared = Interfacer.Scope(function()
		Interfacer.Edit(cleared)({ Interfacer.Tag("Gone", true) })
	end)
	Interfacer.Edit(cleared)({ Interfacer.Tag("Gone", false) })
	sCleared:Destroy()
	expect(not cleared:HasTag("Gone"), "destroying scope after claim table emptied succeeds")

	-- Destroying scope owning one of two sibling named tags keeps the other's claim intact
	const sib = Instance.new("Frame")
	const sibA = Interfacer.Signal(true)
	const sibB = Interfacer.Signal(true)
	const sSibA = Interfacer.Scope(function()
		Interfacer.Edit(sib)({ Interfacer.Tag("A", sibA) })
	end)
	const sSibB = Interfacer.Scope(function()
		Interfacer.Edit(sib)({ Interfacer.Tag("B", sibB) })
	end)
	sSibA:Destroy()
	Interfacer.Edit(sib)({ Interfacer.Tag("B", false) })
	sibB:Set(false)
	sibB:Set(true)
	flush()
	expect(not sib:HasTag("B"), "destroying sibling named-tag scope preserves remaining tag claim")
	sSibB:Destroy()
	s2:Destroy()

	-- 3. Function tag computed cleanup (replacement, init error, and scope destroy) and unmanaged strip on falsy update
	const fnHost = Instance.new("Frame")
	const fnSrc = Interfacer.Signal(true)
	local namedFnCleaned = 0
	const sFnNamed = Interfacer.Scope(function()
		Interfacer.Edit(fnHost)({
			Interfacer.Tag("Dyn", function()
				Interfacer.Cleanup(function()
					namedFnCleaned += 1
				end)
				return fnSrc()
			end),
		})
	end)
	flush()
	Interfacer.Edit(fnHost)({ Interfacer.Tag("Dyn", false) })
	expect.eq(namedFnCleaned, 1, "replacing function named tag destroys its computed immediately")
	sFnNamed:Destroy()

	const errSrc = Interfacer.Signal(0)
	local errObserved = false
	errSrc:OnObserved(function()
		errObserved = true
	end)
	errSrc:OnUnobserved(function()
		errObserved = false
	end)
	expectError(function()
		Interfacer.Edit(fnHost)({
			Interfacer.Tag("Boom", function()
				errSrc()
				error("tag boom", 0)
			end),
		})
	end, "tag boom")
	expect(not errObserved, "throwing function named tag disposes its computed")

	local listFnCleaned = 0
	const sFnList = Interfacer.Scope(function()
		Interfacer.Edit(fnHost)({
			Interfacer.Tag(function()
				Interfacer.Cleanup(function()
					listFnCleaned += 1
				end)
				return "ListTag"
			end),
		})
	end)
	flush()
	sFnList:Destroy()
	expect.eq(listFnCleaned, 1, "destroying scope destroys function Interfacer.Tag computed")

	const falsySig = Interfacer.Signal(false :: any)
	const sFalsy = Interfacer.Scope(function()
		Interfacer.Edit(fnHost)({ Interfacer.Tag("Unmanaged", falsySig) })
	end)
	flush()
	fnHost:AddTag("Unmanaged")
	expect(fnHost:HasTag("Unmanaged"), "external tag added")
	falsySig:Set(nil)
	flush()
	expect(not fnHost:HasTag("Unmanaged"), "falsy reactive update strips unmanaged tag")
	sFalsy:Destroy()

	for _, node in { listSig, namedSig, list2Sig, sig1, sig2, sigB, sibA, sibB, fnSrc, errSrc, falsySig } :: { any } do
		node:Destroy()
	end
	for _, inst in { frame, solo, claimed, cleared, sib, fnHost } do
		inst:Destroy()
	end
end)

test("edit · Interfacer.Tag Interfacer.Model ref counting across external AddTag, RemoveTag, and shared tags", function()
	-- 1. External AddTag on model(false) increments refcount so sibling add/remove preserves tag
	const f1 = Instance.new("Frame")
	f1.Parent = workspace
	const m1 = Interfacer.Signal(false)
	const sib1 = Interfacer.Signal({} :: { string })
	const s1 = Interfacer.Scope(function()
		Interfacer.Edit(f1)({ Interfacer.Tag("Active", Interfacer.Model(m1)) })
		Interfacer.Edit(f1)({ Interfacer.Tag(sib1) })
	end)
	flush()
	f1:AddTag("Active")
	settle()
	expect(m1:Peek() == true, "external AddTag updates model signal")
	sib1:Set({ "Active" })
	flush()
	m1:Set(false)
	flush()
	expect(f1:HasTag("Active"), "refcount from external AddTag keeps tag while sibling still holds it")
	sib1:Set({})
	flush()
	expect(not f1:HasTag("Active"), "tag removes once sibling also releases it")

	-- 2. External RemoveTag on model(true) resets active and decrements refcount
	const f2 = Instance.new("Frame")
	f2.Parent = workspace
	const m2 = Interfacer.Signal(true)
	const sib2 = Interfacer.Signal({} :: { string })
	const s2Model = Interfacer.Scope(function()
		Interfacer.Edit(f2)({ Interfacer.Tag("Active", Interfacer.Model(m2)) })
	end)
	const s2Sib = Interfacer.Scope(function()
		Interfacer.Edit(f2)({ Interfacer.Tag(sib2) })
	end)
	flush()
	f2:RemoveTag("Active")
	settle()
	expect(m2:Peek() == false, "external RemoveTag updates model signal to false")
	-- Destroy model scope while active is false (so releaseTagRefOnly does not run) and verify no refcount leaked
	s2Model:Destroy()
	sib2:Set({ "Active" })
	flush()
	sib2:Set({})
	flush()
	expect(not f2:HasTag("Active"), "external RemoveTag decremented refcount cleanly")

	const f2b = Instance.new("Frame")
	f2b.Parent = workspace
	const m2b = Interfacer.Signal(true)
	const s2b = Interfacer.Scope(function()
		Interfacer.Edit(f2b)({ Interfacer.Tag("Active", Interfacer.Model(m2b)) })
	end)
	flush()
	f2b:RemoveTag("Active")
	settle()
	m2b:Set(true)
	flush()
	expect(f2b:HasTag("Active"), "setting model back to true re-applies tag after external RemoveTag")

	-- 3. model(true) initial syncActive(true) preserves refcount against sibling add/remove
	const f3 = Instance.new("Frame")
	f3.Parent = workspace
	const m3 = Interfacer.Signal(true)
	const sib3 = Interfacer.Signal({} :: { string })
	const s3 = Interfacer.Scope(function()
		Interfacer.Edit(f3)({ Interfacer.Tag("Active", Interfacer.Model(m3)) })
		Interfacer.Edit(f3)({ Interfacer.Tag(sib3) })
	end)
	flush()
	sib3:Set({ "Active" })
	flush()
	sib3:Set({})
	flush()
	expect(f3:HasTag("Active"), "initial model(true) retains its refcount after sibling add/remove")

	-- 4. model(false) on already-managed tag adopts initial true + refcount; on absent tag stays inactive
	const f4 = Instance.new("Frame")
	f4.Parent = workspace
	const sib4 = Interfacer.Signal({ "Active" })
	const m4 = Interfacer.Signal(false)
	const m4Absent = Interfacer.Signal(false)
	const s4Sib = Interfacer.Scope(function()
		Interfacer.Edit(f4)({ Interfacer.Tag(sib4) })
	end)
	const s4Model = Interfacer.Scope(function()
		Interfacer.Edit(f4)({ Interfacer.Tag({ Active = Interfacer.Model(m4), Absent = Interfacer.Model(m4Absent) }) })
	end)
	expect(m4:Peek() == true and m4Absent:Peek() == false, "model adopts managed Active tag and keeps Absent false")
	sib4:Set({})
	flush()
	expect(f4:HasTag("Active"), "adopted tag keeps model refcount when sibling drops it")
	m4Absent:Set(true)
	flush()
	expect(f4:HasTag("Absent"), "initially absent model tag applies when set to true")

	-- 5. Destroying tag-model scope releases its refcount via wrappedRelease
	sib4:Set({ "Active" })
	flush()
	s4Model:Destroy()
	sib4:Set({})
	flush()
	expect(not f4:HasTag("Active"), "destroying tag-model scope releases its refcount")

	s1:Destroy()
	s2Sib:Destroy()
	s2b:Destroy()
	s3:Destroy()
	s4Sib:Destroy()
	for _, node in { m1, sib1, m2, m2b, sib2, m3, sib3, sib4, m4, m4Absent } :: { any } do
		node:Destroy()
	end
	for _, inst in { f1, f2, f2b, f3, f4 } do
		inst:Destroy()
	end
end)

test("edit · nested props, prefix events, cleanup/restore on error, Parent claims, and mount edge cases", function()
	-- 1. Mid-edit error outside any scope cleans up Interfacer.Model read-back connection
	const box = Instance.new("TextBox")
	box.Text = "init"
	const modelSig = Interfacer.Signal("fromSig")
	expectError(function()
		Interfacer.Edit(box)({
			Text = Interfacer.Model(modelSig),
			NonExistentProp = 123,
		} :: any)
	end)
	box.Text = "afterError"
	settle()
	expect.eq(modelSig:Peek(), "fromSig", "failed edit outside scope disconnects model read-back listener")

	-- 2. Nested prop tables: rightmost Parent wins, falsy primitive skipped, sparse 2-key and 3-key sort order
	const p1 = Instance.new("Folder")
	const p2 = Instance.new("Folder")
	const nestedHost = Interfacer.New("Frame")({
		false :: any,
		{ Parent = p1 },
		{ Parent = p2 },
	})
	expect.eq(nestedHost.Parent, p2, "rightmost nested table's Parent wins over earlier nested table")

	for _, pair in { { 100, 2 }, { 2, 100 }, { 1000, 3 }, { 50, 5 } } do
		const hi = math.max(pair[1], pair[2])
		const cLo = Interfacer.New("Frame")({ Name = "Lo" })
		const cHi = Interfacer.New("Frame")({ Name = "Hi" })
		const propsChildren: any = {}
		propsChildren[pair[1]] = if pair[1] == hi then cHi else cLo
		propsChildren[pair[2]] = if pair[2] == hi then cHi else cLo
		const orderHost = Interfacer.New("Frame")(propsChildren)
		expect(
			cLo.LayoutOrder == 1 and cHi.LayoutOrder == 2,
			`two sparse children ({pair[1]}, {pair[2]}) sort ascending`
		)
		orderHost:Destroy()

		const propsNested: any = {}
		propsNested[pair[1]] = { Name = if pair[1] == hi then "High" else "Low" }
		propsNested[pair[2]] = { Name = if pair[2] == hi then "High" else "Low" }
		const nameHost = Interfacer.New("Frame")(propsNested)
		expect.eq(nameHost.Name, "High", `two sparse nested tables ({pair[1]}, {pair[2]}) let higher key win`)
		nameHost:Destroy()
	end

	const threeNested: any = {}
	threeNested[100] = { Name = "Third" }
	threeNested[2] = { Name = "First" }
	threeNested[50] = { Name = "Second" }
	const threeHost = Interfacer.New("Frame")(threeNested)
	expect.eq(threeHost.Name, "Third", "three sparse nested tables apply highest integer key last")

	-- 3. Interfacer.Changed connects property change listeners for arbitrary property names
	const propListeners: { [string]: () -> () } = {}
	const prefixStub: any = {
		Active = 1,
		title = "a",
		GetPropertyChangedSignal = function(_self: any, name: string)
			return {
				Connect = function(_s: any, cb: () -> ())
					propListeners[name] = cb
					return { Disconnect = function() end }
				end,
			}
		end,
		Destroying = {
			Once = function()
				return { Disconnect = function() end }
			end,
		},
	}
	local activeSeen: any = nil
	local titleSeen: any = nil
	const sPrefix = Interfacer.Scope(function()
		Interfacer.Edit(prefixStub)({
			Interfacer.Changed("Active", function(v: any)
				activeSeen = v
			end),
			Interfacer.Changed("title", function(v: any)
				titleSeen = v
			end),
		})
	end)
	prefixStub.Active = 2
	prefixStub.title = "b"
	propListeners.Active()
	propListeners.title()
	expect(activeSeen == 2 and titleSeen == "b", "Interfacer.Changed connects active and title property listeners")
	sPrefix:Destroy()

	-- 4. Top-level event handler disconnects when scope destroys while instance stays alive
	const btn = Instance.new("TextButton")
	const btnAny: any = btn
	local clicks = 0
	const sBtn = Interfacer.Scope(function()
		Interfacer.Edit(btn)({
			Activated = function()
				clicks += 1
			end,
		})
	end)
	if not env.IS_ROBLOX then
		btnAny.Activated:Fire()
		expect.eq(clicks, 1, "Activated fires while scope is alive")
		sBtn:Destroy()
		btnAny.Activated:Fire()
		expect.eq(clicks, 1, "Activated disconnects when owning scope destroys")
	else
		sBtn:Destroy()
	end

	-- 5. Reactive Parent cleanup on scope destroy and immediate computed disposal on static replacement
	const pFrame = Instance.new("Frame")
	const folderSig = Interfacer.Signal(p1 :: Instance?)
	const sParentNode = Interfacer.Scope(function()
		Interfacer.Edit(pFrame)({ Parent = folderSig })
	end)
	expect.eq(pFrame.Parent, p1, "Parent signal sets initial Parent")
	sParentNode:Destroy()
	folderSig:Set(p2)
	flush()
	expect.eq(pFrame.Parent, p1, "destroying scope unbinds Parent signal")

	local parentFnCleaned = 0
	const sParentFnScope = Interfacer.Scope(function()
		Interfacer.Edit(pFrame)({
			Parent = function()
				Interfacer.Cleanup(function()
					parentFnCleaned += 1
				end)
				return folderSig()
			end,
		})
	end)
	sParentFnScope:Destroy()
	expect.eq(parentFnCleaned, 1, "destroying scope destroys function Parent computed")

	local parentReplaceCleaned = 0
	const sParentReplace = Interfacer.Scope(function()
		Interfacer.Edit(pFrame)({
			Parent = function()
				Interfacer.Cleanup(function()
					parentReplaceCleaned += 1
				end)
				return folderSig()
			end,
		})
	end)
	Interfacer.Edit(pFrame)({ Parent = p1 })
	expect.eq(parentReplaceCleaned, 1, "replacing function Parent with static Parent destroys its computed immediately")
	sParentReplace:Destroy()

	-- 6. Deferred action is skipped if synchronous ChildAdded destroys the instance during Parent binding
	const trapHost = Instance.new("Folder")
	const trapConn = trapHost.ChildAdded:Connect(function(child: Instance)
		child:Destroy()
	end)
	local trapActionRan = 0
	const trapped = Interfacer.New("Frame")({
		Parent = trapHost,
		function()
			trapActionRan += 1
		end,
	})
	settle()
	expect.eq(trapActionRan, 0, "deferred action is skipped when Parent synchronously destroys instance")
	trapConn:Disconnect()
	trapped:Destroy()
	trapHost:Destroy()

	-- 7. Failed Interfacer.Edit inside computed restores reactive tracking state
	const trackA = Interfacer.Signal(1)
	const trackB = Interfacer.Signal(10)
	const errFrame = Instance.new("Frame")
	const trackedComp = Interfacer.Computed(function()
		const a = trackA()
		pcall(function()
			Interfacer.Edit(errFrame)({ NonExistentProp = 123 } :: any)
		end)
		return a + trackB()
	end)
	expect.eq(trackedComp:Get(), 11, "computed evaluates after caught Interfacer.Edit error")
	trackB:Set(20)
	expect.eq(trackedComp:Get(), 21, "Interfacer.Edit restores tracking observer after error so subsequent reads track")

	-- 8. Interfacer.Mount without target: synchronous reactive top-level portal and non-table return; target Destroying cleanup
	const portalTarget = Instance.new("Frame")
	const portalChild = Instance.new("Frame")
	const topPortalSig = Interfacer.Signal(Interfacer.Portal(portalTarget, portalChild))
	const unmountTop = Interfacer.Mount(function()
		return topPortalSig
	end)
	expect.eq(portalChild.Parent, portalTarget, "reactive top-level portal mounts synchronously before flush")
	unmountTop()
	expect.eq(portalChild.Parent, nil, "unmounting top-level reactive portal detaches child")

	const unmountPrim = Interfacer.Mount(function()
		return 123
	end)
	unmountPrim()

	if not env.IS_ROBLOX then
		const mountTarget = Instance.new("Frame")
		const beforeListeners = (mountTarget :: any).Destroying:connections()
		const unmountManual = Interfacer.Mount(function()
			return nil
		end, mountTarget)
		expect((mountTarget :: any).Destroying:connections() > beforeListeners, "mount subscribes to target.Destroying")
		unmountManual()
		expect.eq(
			(mountTarget :: any).Destroying:connections(),
			beforeListeners,
			"unmount disconnects target.Destroying"
		)

		const outerMountScope = Interfacer.Scope(function()
			Interfacer.Mount(function()
				return nil
			end, mountTarget)
		end)
		expect(
			(mountTarget :: any).Destroying:connections() > beforeListeners,
			"scoped mount subscribes to target.Destroying"
		)
		outerMountScope:Destroy()
		expect.eq(
			(mountTarget :: any).Destroying:connections(),
			beforeListeners,
			"destroying owning scope disconnects mount's target.Destroying listener"
		)
		mountTarget:Destroy()
	end

	for _, node in { modelSig, folderSig, trackA, trackB, trackedComp, topPortalSig } :: { any } do
		node:Destroy()
	end
	for _, inst in { box, p1, p2, nestedHost, threeHost, btn, pFrame, errFrame, portalTarget, portalChild } do
		inst:Destroy()
	end
end)

test(
	"edit · Interfacer.TakeChildren with negative orderFrom pins LayoutOrder == 0 against applyLayoutOrder overwrite",
	function()
		const a = Instance.new("Frame")
		const b = Instance.new("Frame")
		const taken, _rest = Interfacer.TakeChildren({ a, b }, -1)
		const parent = Interfacer.New("Frame")({ taken })
		expect.eq(a.LayoutOrder, 0, "takeChildren orderFrom=-1 pins first child at LayoutOrder 0")
		expect.eq(b.LayoutOrder, 1, "takeChildren orderFrom=-1 assigns second child LayoutOrder 1")
		parent:Destroy()
	end
)

test(
	"edit · Interfacer.TakeChildren registers autoOrder floor so siblings do not collide and shift with reactive growth",
	function()
		-- 1. Mixed reactive show + static Body with orderFrom=10 followed by Footer
		const showBanner = Interfacer.Signal(true)
		const banner = Interfacer.New("Frame")({ Name = "Banner" })
		const body = Interfacer.New("Frame")({ Name = "Body" })
		const footer = Interfacer.New("Frame")({ Name = "Footer" })
		const taken, _rest = Interfacer.TakeChildren({
			Interfacer.Show(showBanner, function()
				return banner
			end),
			body,
		}, 10)
		const host = Interfacer.New("Frame")({ taken, footer })
		flush()
		expect.eq(banner.LayoutOrder, 11, "reactive show child starts at orderFrom + 1")
		expect.eq(body.LayoutOrder, 12, "static Body keeps orderFrom + 2")
		expect.eq(footer.LayoutOrder, 13, "Footer after takeChildren gets 13 instead of colliding at 12")

		showBanner:Set(false)
		flush()
		expect.eq(body.LayoutOrder, 12, "Body keeps its orderFrom + place floor when show hides")
		expect.eq(footer.LayoutOrder, 13, "Footer stays after Body when show hides")
		host:Destroy()
		banner:Destroy()
		showBanner:Destroy()

		-- 2. Preceding forKey expanding shifts takeChildren static Body and Footer forward, then restores floor on shrink
		const items = Interfacer.Signal({ "a" })
		const list = Interfacer.ForKey(items, function(key)
			return key
		end, function(_index, item)
			return Interfacer.New("Frame")({ Name = item:Peek() })
		end)
		const listBody = Interfacer.New("Frame")({ Name = "ListBody" })
		const listFooter = Interfacer.New("Frame")({ Name = "ListFooter" })
		const listTaken, _listRest = Interfacer.TakeChildren({ list, listBody }, 10)
		const listHost = Interfacer.New("Frame")({ listTaken, listFooter })
		flush()
		expect.eq((listHost:FindFirstChild("a") :: GuiObject).LayoutOrder, 11, "initial forKey item gets 11")
		expect.eq(listBody.LayoutOrder, 12, "static sibling after 1-item forKey gets 12")
		expect.eq(listFooter.LayoutOrder, 13, "Footer after listBody gets 13")

		items:Set({ "a", "b", "c" })
		flush()
		expect.eq((listHost:FindFirstChild("a") :: GuiObject).LayoutOrder, 11, "forKey item 1 stays at 11")
		expect.eq((listHost:FindFirstChild("b") :: GuiObject).LayoutOrder, 12, "forKey item 2 gets 12")
		expect.eq((listHost:FindFirstChild("c") :: GuiObject).LayoutOrder, 13, "forKey item 3 gets 13")
		expect.eq(listBody.LayoutOrder, 14, "static takeChildren sibling shifts forward when preceding forKey grows")
		expect.eq(listFooter.LayoutOrder, 15, "Footer shifts forward behind shifted static sibling")

		items:Set({})
		flush()
		expect.eq(listBody.LayoutOrder, 12, "static takeChildren sibling returns to orderFrom + place floor on shrink")
		expect.eq(listFooter.LayoutOrder, 13, "Footer settles right after static sibling floor")
		listHost:Destroy()
		list:Destroy()
		items:Destroy()

		-- 3. Static-only takeChildren with orderFrom=10 advances staticOrder for subsequent siblings and respects pinned orders
		const header = Interfacer.New("Frame")({ Name = "Header" })
		const pinnedZero = Interfacer.New("Frame")({ Name = "PinnedZero", LayoutOrder = 0 })
		const pinnedHigh = Interfacer.New("Frame")({ Name = "PinnedHigh", LayoutOrder = 50 })
		const staticBody = Interfacer.New("Frame")({ Name = "StaticBody" })
		const tail = Interfacer.New("Frame")({ Name = "Tail" })
		const staticTaken, _staticRest = Interfacer.TakeChildren({ pinnedZero, pinnedHigh, staticBody }, 10)
		const staticHost = Interfacer.New("Frame")({ header, staticTaken, tail })
		expect.eq(header.LayoutOrder, 1, "leading static child gets 1")
		expect.eq(pinnedZero.LayoutOrder, 0, "explicitly pinned LayoutOrder = 0 is untouched by takeChildren")
		expect.eq(pinnedHigh.LayoutOrder, 50, "explicitly pinned LayoutOrder = 50 is untouched by takeChildren")
		expect.eq(staticBody.LayoutOrder, 13, "unpinned static sibling takes orderFrom + place")
		expect.eq(tail.LayoutOrder, 14, "trailing sibling after static-only takeChildren advances past 13")
		staticHost:Destroy()
	end
)

test("edit · failed edit does not recycle clean list into subsequent live instance or leak pool state", function()
	const failedSig = Interfacer.Signal("Fail")
	const liveSig = Interfacer.Signal("Initial")
	const scopeA = Interfacer.Scope(function()
		const ok = pcall(function()
			Interfacer.New("Frame")({
				Name = failedSig,
				Parent = 123 :: any,
			})
		end)
		expect(not ok, "invalid Parent errors after registering scope cleanup")
	end)

	const live = Interfacer.New("Frame")({
		Name = liveSig,
	})
	flush()
	expect.eq(live.Name, "Initial", "live frame receives initial reactive Name")

	scopeA:Destroy()
	liveSig:Set("Updated")
	flush()
	expect.eq(live.Name, "Updated", "destroying failed edit's scope does not tear down next instance's bindings")

	live:Destroy()
	failedSig:Destroy()
	liveSig:Destroy()
end)

test("edit · cyclic nested property tables do not stack overflow while DAG reuse still applies", function()
	const cyc: any = { Name = "SelfCycle" }
	cyc[1] = cyc
	const f1 = Interfacer.New("Frame")(cyc)
	expect.eq(f1.Name, "SelfCycle", "self-cyclic prop table applies without stack overflow")
	f1:Destroy()

	const a: any = { Name = "MutualA" }
	const b: any = { LayoutOrder = 7 }
	a[1] = b
	b[1] = a
	const f2 = Interfacer.New("Frame")(a)
	expect.eq(f2.Name, "MutualA", "mutual cycle applies root properties")
	expect.eq(f2.LayoutOrder, 7, "mutual cycle applies nested properties")
	f2:Destroy()

	const shared = { LayoutOrder = 9 }
	const f3 = Interfacer.New("Frame")({ shared, shared })
	expect.eq(f3.LayoutOrder, 9, "shared non-cyclic DAG preset applies cleanly")
	f3:Destroy()
end)

test("edit · abandoned instances with static and reactive named tags collect without ephemeron leaks", function()
	const collect = if env.IS_ROBLOX then nil else (_G :: any).collectgarbage
	if type(collect) ~= "function" then
		return
	end
	const weak: { [number]: any } = setmetatable({}, { __mode = "v" }) :: any
	do
		-- Use an isolated sert.env so the shared test harness engine / CollectionService does not retain mock Instances
		const iso = env.sert.env.new({ isClient = true })
		for _ = 1, 10 do
			const flag = Interfacer.Signal(true)
			const fStatic = iso.Instance.new("Frame")
			Interfacer.Edit(fStatic)({ Interfacer.Tag("StaticTag", true) })
			const fDynamic = iso.Instance.new("Frame")
			Interfacer.Edit(fDynamic)({ Interfacer.Tag("DynamicTag", flag) })
			weak[#weak + 1] = flag
			weak[#weak + 1] = fStatic
			weak[#weak + 1] = fDynamic
		end
		flush()
	end
	collect("collect")
	collect("collect")
	local retained = 0
	for _ in weak do
		retained += 1
	end
	expect.eq(retained, 0, "abandoned tagged instances and signals must be garbage collected")
end)

test("edit · Interfacer.Ref callback runs untracked and nested Defaults are not double-written", function()
	const tracked = Interfacer.Signal(1)
	local effRuns = 0
	local frame: any = nil
	const eff = Interfacer.Effect(function()
		effRuns += 1
		frame = Interfacer.New("Frame")({
			Interfacer.Ref(function()
				const _ = tracked()
			end),
		})
	end)
	flush()
	expect.eq(effRuns, 1, "initial effect run builds frame")
	tracked(2)
	flush()
	expect.eq(effRuns, 1, "Interfacer.Ref callback reads must not subscribe outer effect")
	eff:Destroy()
	frame:Destroy()
	tracked:Destroy()

	-- Nested default table overrides Interfacer.Defaults without double-writing Font
	const label = Interfacer.New("TextLabel")({
		{ Text = "Nested", BackgroundColor3 = Color3.new(0, 0, 0) },
		{ Text = "Override" },
	})
	expect.eq(label.Text, "Override", "rightmost nested table wins over earlier defaults")
	expect.eq(label.BackgroundColor3, Color3.new(0, 0, 0), "earlier nested table wins over Interfacer.Defaults")
	expect.eq(label.BorderSizePixel, 0, "unoverridden Interfacer.Defaults still apply")
	label:Destroy()
end)
