--!nonstrict
local Helpers
if game ~= nil then
	Helpers =
		require(game:GetService("ReplicatedStorage"):WaitForChild("InterfacerPrimitives.unit"):WaitForChild("Helpers")) :: any
else
	Helpers = require("./Helpers")
end

const Interfacer = Helpers.Interfacer
const InterfacerPrimitives = Helpers.InterfacerPrimitives
const test = Helpers.test
const expect = Helpers.expect

const Controllable = InterfacerPrimitives.Controllable

test("controllable · owns the value unless the caller does", function()
	const changes = {}
	const function onValueChange(value)
		table.insert(changes, value)
	end

	const own = Controllable.Value({ OnValueChange = onValueChange }, false)
	expect.eq(own.Controlled, false)
	expect.eq(own.Value:Get(), false, "the fallback")
	own.Set(true)
	expect.eq(own.Value:Get(), true)
	own.Set(true)
	own.Update(function(current)
		return not current
	end)
	expect.eq(own.Value:Get(), false)
	expect.eq(changes, { true, false }, "onValueChange fires on changes only")

	const seeded = Controllable.Value({ DefaultValue = 3 }, 0)
	expect.eq(seeded.Value:Get(), 3, "defaultValue seeds the value")
	seeded.Set(4)
	expect.eq(seeded.Value:Get(), 4)

	table.clear(changes)
	const outside = Interfacer.Signal("a")
	const controlled = Controllable.Value({ Value = outside, OnValueChange = onValueChange }, "")
	expect.eq(controlled.Controlled, true)
	expect.eq(controlled.Value:Get(), "a")
	controlled.Set("b")
	expect.eq(controlled.Value:Get(), "a", "a controlled value only asks the caller")
	expect.eq(changes, { "b" })
	outside:Set("c")
	expect.eq(controlled.Value:Get(), "c", "and follows the caller's node")
	controlled.Set("c")
	expect.eq(changes, { "b" }, "the value it already shows asks for nothing")
	const static = Controllable.Value({ Value = 7 }, 0)
	expect.eq(static.Value:Get(), 7, "a plain value is controlled too")
	static.Set(8)
	expect.eq(static.Value:Get(), 7)
	const derived = Controllable.Value({
		Value = function()
			return outside:Get() .. "!"
		end,
	}, "")
	expect.eq(derived.Value:Get(), "c!", "a function is a computed")

	table.clear(changes)
	const model = Interfacer.Signal(1)
	const twoWay = Controllable.Value({ Value = Interfacer.Model(model), OnValueChange = onValueChange }, 0)
	expect.eq(twoWay.Controlled, true)
	expect.eq(twoWay.Value:Get(), 1)
	twoWay.Set(2)
	expect.eq(model:Get(), 2, "a model writes back")
	twoWay.Set(2)
	expect.eq(changes, { 2 })
	model:Set(3)
	expect.eq(twoWay.Value:Get(), 3)
end)

test("controllable · fields, NaN equality, and open state (including controlled nil)", function()
	const changes = {}
	const checked = Controllable.Field({
		DefaultChecked = true,
		OnCheckedChange = function(value)
			table.insert(changes, value)
		end,
	}, "Checked", false)
	expect.eq(checked.Controlled, false)
	expect.eq(checked.Value:Get(), true, "DefaultChecked seeds it")
	checked.Set(false)
	expect.eq(checked.Value:Get(), false)
	expect.eq(changes, { false }, "OnCheckedChange hears the change")

	-- NaN-safe equality.
	local emits = 0
	const ctrl = Controllable.Value({
		DefaultValue = 0 / 0,
		OnValueChange = function()
			emits += 1
		end,
	}, 0)
	ctrl.Set(0 / 0)
	expect.eq(emits, 0, "NaN to NaN does not re-emit onValueChange")
	ctrl.Set(5)
	expect.eq(emits, 1)

	-- Uncontrolled open.
	const stampChanges = {}
	const open = Controllable.Open({
		OnOpenChange = function(v)
			table.insert(stampChanges, v)
		end,
	})
	expect.eq(open.Controlled, false)
	expect.eq(open.Open:Get(), false)
	open.SetOpen(true)
	open.Toggle()
	expect.eq(open.Open:Get(), false)
	open.SetOpen(true)
	open.Close()
	expect.eq(open.Open:Get(), false)
	expect.eq(stampChanges, { true, false, true, false })

	-- Controlled open with nil source value must not emit spurious onOpenChange(false) when calling close().
	const ctrlOpenChanges = {}
	const openSig = Interfacer.Signal(nil :: boolean?)
	const ctrlOpen = Controllable.Open({
		Open = openSig :: any,
		OnOpenChange = function(v)
			table.insert(ctrlOpenChanges, v)
		end,
	})
	expect.eq(ctrlOpen.Controlled, true)
	expect.eq(ctrlOpen.Open:Get(), false)
	ctrlOpen.Close()
	expect.eq(ctrlOpenChanges, {}, "controlled nil coerces to false and does not emit spurious onOpenChange(false)")
	ctrlOpen.SetOpen(true)
	expect.eq(ctrlOpenChanges, { true })
	openSig:Set(true)
	expect.eq(ctrlOpen.Open:Get(), true)
	ctrlOpen.Toggle()
	expect.eq(ctrlOpenChanges, { true, false })
end)

test("controllable · list handles single, multiple, required, stable order, and duplicate removal", function()
	const List = Controllable.List

	expect.eq(List.Of(nil), {})
	expect.eq(List.Of("a"), { "a" })
	expect.eq(List.Of({ "a", "b" }), { "a", "b" })
	expect.eq(List.Has({ "a", "b" }, "b"), true)
	expect.eq(List.Has("a", "b"), false)

	expect.eq(List.Toggle(nil, "a"), "a")
	expect.eq(List.Toggle("a", "a"), nil)
	expect.eq(List.Toggle("a", "a", { Required = true }), "a")

	const order = { "c", "a", "b" }
	const list1 = List.Toggle({ "b" }, "a", { Multiple = true, Order = order })
	expect.eq(list1, { "a", "b" })
	const list2 = List.Toggle(list1, "c", { Multiple = true, Order = order })
	expect.eq(list2, { "c", "a", "b" })
	const list3 = List.Toggle(list2, "a", { Multiple = true, Order = order })
	expect.eq(list3, { "c", "b" })

	const singleReq = { "c" }
	expect.eq(List.Toggle(singleReq, "c", { Multiple = true, Required = true }), singleReq)

	-- Cloning, single+required on table current, and large order sorting.
	const source = { "b", "a" }
	const cloned = List.Of(source)
	table.insert(cloned, "c")
	expect.eq(source, { "b", "a" }, "List.of clones input table")
	expect.eq(List.Toggle({ "a" }, "a", { Multiple = false, Required = true }), "a")
	expect.eq(List.Toggle({ "a", "a" }, "a", { Multiple = false }), nil)
	expect.eq(List.Toggle({ "a", "b" }, "a", { Multiple = false }), "a")
	const order10 = { "o1", "o2", "o3", "o4", "o5", "o6", "o7", "o8", "o9", "o10" }
	expect.eq(List.Toggle({ "o9" }, "o2", { Multiple = true, Order = order10 }), { "o2", "o9" })

	-- Stable sort on unlisted ties preserves original relative order.
	expect.eq(
		List.Order({ "z2", "b", "z1", "a", "z0" }, { "a", "b" }),
		{ "a", "b", "z2", "z1", "z0" },
		"unlisted entries sort last in original relative order"
	)
	expect.eq(List.Order({ "only" }, { "a" }), { "only" })

	-- Removing and toggling off removes ALL duplicate occurrences.
	expect.eq(List.Toggle({ "a", "b", "a", "c", "a" }, "a", { Multiple = true }), { "b", "c" })
	expect.eq(List.Remove({ "a", "b", "a" }, "a", { Multiple = true }), { "b" })
	const allDupes = { "a", "a" }
	expect.eq(List.Remove(allDupes, "a", { Multiple = true, Required = true }), allDupes)
	expect.eq(List.Remove({ "b" }, "missing", { Multiple = true }), { "b" })
	expect.eq(List.Remove("a", "a"), nil)
	expect.eq(List.Remove("a", "a", { Required = true }), "a")
	expect.eq(List.Remove("a", "b"), "a")
	expect.eq(List.Remove({ "a", "b" }, "a"), "b")
	expect.eq(List.Remove({ "a", "b", "c" }, "a"), { "b", "c" })
	expect.eq(List.Remove({ "a" }, "a"), nil)
	expect.eq(List.Remove({ "a" }, "a", { Required = true }), { "a" })
	expect.eq(List.Remove({ "a" }, "missing"), { "a" })
end)

test("controllable · draft P0 untouched focus->external->blur, typing, holds, commit, reset, and destroy", function()
	const backing = Interfacer.Signal(10)
	const inputs = {}
	const commits = {}

	const scope, draft = Interfacer.Scope(function()
		return Controllable.Draft({
			Format = function()
				return `{backing:Get()}px`
			end,
			Input = function(text)
				table.insert(inputs, text)
				const num = tonumber(text)
				if num ~= nil then
					backing:Set(num)
				end
			end,
			Commit = function(text, typed)
				table.insert(commits, { Text = text, Typed = typed })
				if text == "keep" then
					return true
				end
				return false
			end,
			Holds = function(text)
				return tonumber(text) == backing:Get()
			end,
		})
	end)
	Interfacer.Flush()

	expect.eq(draft.Text:Get(), "10px")
	expect.eq(draft.Editing:Get(), false)

	-- P0 regression: focus -> external update -> blur without typing follows external value,
	-- never sets editing = true, and never commits stale text!
	draft.Focus()
	expect.eq(draft.Editing:Get(), false, "focus alone does not mark editing")
	backing:Set(42)
	Interfacer.Flush()
	expect.eq(draft.Text:Get(), "42px", "untouched focused draft tracks external updates")
	expect.eq(draft.Editing:Get(), false, "untouched focused draft never sets editing = true")
	draft.Commit()
	Interfacer.Flush()
	expect.eq(commits, { { Text = "42px", Typed = false } }, "commit receives updated external text with typed = false")
	expect.eq(draft.Text:Get(), "42px")
	expect.eq(draft.Editing:Get(), false)

	-- Typing marks dirty & editing, blocks external overwrite while focused, and syncs on commit.
	draft.Focus()
	draft.Set("99")
	Interfacer.Flush()
	expect.eq(draft.Text:Get(), "99", "holds preserves typed equivalent text while focused")
	expect.eq(backing:Get(), 99, "input updated backing")
	expect.eq(draft.Editing:Get(), true)

	draft.Set("bad")
	Interfacer.Flush()
	expect.eq(draft.Text:Get(), "bad")
	expect.eq(draft.Editing:Get(), true)
	backing:Set(77)
	Interfacer.Flush()
	expect.eq(draft.Text:Get(), "bad", "dirty focused field resists external overwrite")

	-- Commit returning true keeps typed text on screen until reset or external change.
	draft.Set("keep")
	draft.Commit()
	Interfacer.Flush()
	expect.eq(draft.Text:Get(), "keep", "commit returning true keeps typed text")

	-- Reset restores formatted value and clears editing.
	draft.Reset()
	Interfacer.Flush()
	expect.eq(draft.Text:Get(), "77px")
	expect.eq(draft.Editing:Get(), false)

	-- Commit returning false snaps back to formatted value.
	draft.Focus()
	draft.Set("temp")
	draft.Commit()
	Interfacer.Flush()
	expect.eq(draft.Text:Get(), "77px")
	expect.eq(draft.Editing:Get(), false)

	-- Unfocused external update syncs cleanly; Destroy disposes reactive nodes.
	backing:Set(100)
	Interfacer.Flush()
	expect.eq(draft.Text:Get(), "100px")

	scope:Destroy()
	expect.eq(draft.Text:Peek(), nil, "Destroy disposes draft.text")
	expect.eq(draft.Editing:Peek(), nil, "Destroy disposes draft.editing")
	-- Post-destroy methods are safe no-ops.
	draft.Focus()
	draft.Set("after")
	draft.Commit()
	draft.Reset()
	draft:Destroy()
end)

test("controllable · draft without commit/holds handles unfocused set and list.toggle edge cases", function()
	const val = Interfacer.Signal("init")
	const simple = Controllable.Draft({
		Format = function()
			return val:Get()
		end,
	})
	Interfacer.Flush()
	simple.Set("typed")
	expect.eq(simple.Text:Get(), "typed")
	expect.eq(simple.Editing:Get(), true)
	simple.Commit()
	Interfacer.Flush()
	expect.eq(simple.Text:Get(), "init")
	expect.eq(simple.Editing:Get(), false)
	simple:Destroy()

	-- Multiple toggle without order appends directly.
	expect.eq(Controllable.List.Toggle({ "a" }, "b", { Multiple = true }), { "a", "b" })
end)
