--!nonstrict
local Helpers
if game ~= nil then
	Helpers =
		require(game:GetService("ReplicatedStorage"):WaitForChild("InterfacerPrimitives.unit"):WaitForChild("Helpers")) :: any
else
	Helpers = require("./Helpers")
end
const Compat = Helpers.Compat
const Testing = Helpers.Testing
const Enum = Compat.Enum
const InputSeam = Testing.Seam("Input")
const HotkeysSeam = Testing.Seam("Hotkeys")

const Interfacer = Helpers.Interfacer
const InterfacerPrimitives = Helpers.InterfacerPrimitives

const test = Helpers.test
const ctest = Helpers.ctest
const ptest = Helpers.ptest
const expect = Helpers.expect

const Hotkeys = InterfacerPrimitives.Hotkeys

const function keyCodeFor(name: string?): any
	if name == nil then
		return nil
	end
	const ok, item = pcall(function()
		return (Enum.KeyCode :: any)[name]
	end)
	return if ok and item ~= nil then item else { Name = name }
end

const function makeInput(text: string, gamepad: boolean?)
	const modifiers = { Ctrl = false, Shift = false, Alt = false, Meta = false }
	const parts = string.split(text, "+")
	for index = 1, #parts - 1 do
		modifiers[parts[index]] = true
	end
	return {
		UserInputType = if gamepad then Enum.UserInputType.Gamepad1 else Enum.UserInputType.Keyboard,
		KeyCode = keyCodeFor(parts[#parts]),
		IsModifierKeyDown = function(_, mod: any): boolean
			if mod == Enum.ModifierKey.Ctrl then
				return modifiers.Ctrl
			elseif mod == Enum.ModifierKey.Shift then
				return modifiers.Shift
			elseif mod == Enum.ModifierKey.Alt then
				return modifiers.Alt
			elseif mod == Enum.ModifierKey.Meta then
				return modifiers.Meta
			end
			return false
		end,
	}
end

const function press(text: string, processed: boolean?, gamepad: boolean?)
	InputSeam.DispatchBegan(makeInput(text, gamepad), processed == true, nil)
end

test("hotkeys · reads combos and labels them", function()
	const combo = Hotkeys.Parse("Ctrl+Shift+k")
	expect.eq(combo.Key, "K")
	expect.eq({ combo.Ctrl, combo.Shift, combo.Alt, combo.Meta, combo.Mod }, { true, true, false, false, false })
	expect.eq(Hotkeys.Parse(" alt + F5 ").Alt, true, "spaces around the parts")
	expect.eq(Hotkeys.Parse("Cmd+Option+Esc").Key, "Escape")
	expect.eq(Hotkeys.Parse("Cmd+Option+Esc").Meta, true)
	expect.eq(Hotkeys.Parse("Mod+1").Mod, true)
	expect.eq(Hotkeys.Parse("Mod+1").Key, "One")
	expect.eq(Hotkeys.Parse("'").Key, "Quote")
	expect.eq(Hotkeys.Parse("Ctrl++").Key, "Plus", "the plus key")
	expect.eq(Hotkeys.Parse("+").Key, "Plus")
	const gamepad = Hotkeys.Parse("ButtonL1+ButtonA")
	expect.eq(gamepad.Held, { "ButtonL1" })
	expect.eq(gamepad.Key, "ButtonA")
	expect.throws(function()
		Hotkeys.Parse("Ctrl++K")
	end, "empty key")

	expect.eq(Hotkeys.Label("shift+ctrl+k"), "Ctrl+Shift+K", "modifiers in a fixed order")
	expect.eq(Hotkeys.Label("Alt+Enter"), "Alt+Enter")
	expect.eq(Hotkeys.Label("Return"), "Enter")
	expect.eq(Hotkeys.Label("Ctrl+Quote"), "Ctrl+'")
	expect.eq(Hotkeys.Label("Mod+Slash"), "Ctrl+/")
	expect.eq(Hotkeys.Label("Meta+Del"), "Meta+Del")
	expect.eq(Hotkeys.Label("ButtonL1+ButtonA"), "LB+A")
	expect.eq(Hotkeys.Label(Hotkeys.Parse("PageDown")), "PgDn")
	expect.eq(Hotkeys.Label("LeftAlt"), "Left Alt", "a modifier key on its own says which")
	expect.eq(Hotkeys.Label("Ctrl+RightShift"), "Ctrl+Right Shift")
end)

ctest("hotkeys · unknown keys are refused, and key names ignore case", function()
	expect.eq(Hotkeys.Parse("ctrl+f5").Key, "F5")
	expect.eq(Hotkeys.Parse("buttonx").Key, "ButtonX")
	expect.eq(Hotkeys.Parse("leftshift").Key, "LeftShift")
	expect.throws(function()
		Hotkeys.Parse("Ctrl+Nope")
	end, 'unknown key "Nope"')
end)

test("hotkeys · a binding's callback runs in the contexts it was bound in", function()
	const ctx = Interfacer.Context("default")
	const seen = {}
	const binding = ctx:Provide("page", function()
		return Hotkeys.Bind("Ctrl+K", function()
			table.insert(seen, ctx:Get())
		end)
	end)
	press("Ctrl+K")
	Hotkeys.Trigger("Ctrl+K")
	expect.eq(seen, { "page", "page" }, "a key press and a trigger both read the bound-in value")
	binding:Destroy()
end)

test("hotkeys · a binding fires on its combo with exactly its modifiers", function()
	const log = {}
	const function note(name)
		return function(input)
			table.insert(log, if input then `{name}:{input.KeyCode.Name}` else `{name}:triggered`)
		end
	end
	const search = Hotkeys.Bind("Ctrl+K", note("search"))
	const delete = Hotkeys.Bind({ "Delete", "Backspace" }, note("delete"))
	const any = Hotkeys.Bind("Mod+S", note("save"))
	expect.eq(Hotkeys.Count(), 3)

	press("Ctrl+K")
	press("K")
	press("Ctrl+Shift+K")
	press("Alt+K")
	expect.eq(log, { "search:K" }, "exact modifiers only")
	press("Delete")
	press("Backspace")
	press("Shift+Delete")
	expect.eq(log, { "search:K", "delete:Delete", "delete:Backspace" }, "a list binds each combo")
	press("Ctrl+S")
	press("Meta+S")
	press("S")
	expect.eq(#log, 5, "Mod is Ctrl or Meta")
	InputSeam.DispatchBegan({ UserInputType = Enum.UserInputType.MouseMovement, KeyCode = nil } :: any, false, nil)
	expect.eq(#log, 5, "input without a key is ignored")

	expect.eq(Hotkeys.Trigger("Ctrl+K"), true)
	expect.eq(log[6], "search:triggered")
	expect.eq(Hotkeys.Trigger("Ctrl+J"), false, "nothing bound")
	expect.eq(Hotkeys.Trigger("Mod+K"), false, "Mod+K trigger does not misfire a Ctrl+K-only binding")
	expect.eq(Hotkeys.Trigger("Ctrl+S"), true, "Mod answers to Ctrl")

	expect.eq(Hotkeys.Matches("Ctrl+K", makeInput("Ctrl+K")), true, "one input judged on its own")
	expect.eq(Hotkeys.Matches("Ctrl+K", makeInput("Ctrl+Shift+K")), false)
	expect.eq(Hotkeys.Matches(Hotkeys.Parse("Mod+S"), makeInput("Meta+S")), true)
	expect.eq(
		Hotkeys.Matches("K", { UserInputType = Enum.UserInputType.Keyboard, KeyCode = nil }),
		false,
		"input without a key"
	)
	HotkeysSeam.SetDown("ButtonL1", true)
	expect.eq(Hotkeys.Matches("ButtonL1+ButtonA", makeInput("ButtonA", true)), true)
	HotkeysSeam.SetDown("ButtonL1", nil)
	expect.eq(Hotkeys.Matches("ButtonL1+ButtonA", makeInput("ButtonA", true)), false, "LB isn't held")
	expect.eq(#log, 7, "matching fires nothing")

	search:Destroy()
	search:Destroy()
	press("Ctrl+K")
	expect.eq(#log, 7, "a destroyed binding is gone")
	delete:Destroy()
	any:Destroy()
	expect.eq(Hotkeys.Count(), 0)
end)

test("hotkeys · typing, handled input, when, priority and the newest binding", function()
	const log = {}
	const focused = Interfacer.Signal(false)
	const page = Interfacer.Signal("home")
	const scope = Interfacer.Scope(function()
		Hotkeys.Bind("Escape", function()
			table.insert(log, "base")
		end)
		Hotkeys.Bind("Escape", function()
			table.insert(log, "window")
		end, { When = focused })
		Hotkeys.Bind("F", function()
			table.insert(log, "find")
		end, {
			When = function()
				return page:Get() == "logs"
			end,
		})
		Hotkeys.Bind("Slash", function()
			table.insert(log, "slash")
		end, { Typing = true })
		Hotkeys.Bind("Tab", function()
			table.insert(log, "tab")
		end, { Processed = true })
	end)

	press("Escape")
	expect.eq(log, { "base" }, "an inactive binding doesn't count")
	focused:Set(true)
	press("Escape")
	expect.eq(log, { "base", "window" }, "the newest active binding wins, alone")
	press("F")
	page:Set("logs")
	press("F")
	expect.eq(log, { "base", "window", "find" }, "when may be a function")

	InputSeam.SetTyping(true)
	press("Escape")
	press("F")
	press("Slash")
	expect.eq(log, { "base", "window", "find", "slash" }, "only typing = true fires while typing")
	InputSeam.SetTyping(false)
	press("Escape", true)
	press("Tab", true)
	expect.eq(log, { "base", "window", "find", "slash", "tab" }, "handled input needs processed = true")

	const urgent = Hotkeys.Bind("Escape", function()
		table.insert(log, "urgent")
	end, { Priority = 10 })
	Hotkeys.Bind("Escape", function()
		table.insert(log, "newest")
	end)
	press("Escape")
	expect.eq(log[#log], "urgent", "priority beats the newest")
	urgent:Destroy()
	press("Escape")
	expect.eq(log[#log], "newest")

	scope:Destroy()
	expect.eq(Hotkeys.Count(), 1, "bindings end with their scope")
end)

test("hotkeys · gamepad combos hold buttons and ignore keyboard modifiers", function()
	const log = {}
	Hotkeys.Bind("ButtonL1+ButtonA", function()
		table.insert(log, "combo")
	end)
	Hotkeys.Bind("ButtonY", function()
		table.insert(log, "menu")
	end)
	press("ButtonA", false, true)
	expect.eq(log, {}, "LB isn't held")
	HotkeysSeam.SetDown("ButtonL1", true)
	press("ButtonA", false, true)
	expect.eq(log, { "combo" })
	press("Shift+ButtonY", false, true)
	expect.eq(log, { "combo", "menu" }, "keyboard modifiers don't matter to a gamepad")
end)

test("hotkeys · a modifier key can be bound on its own", function()
	const log = {}
	Hotkeys.Bind("LeftShift", function()
		table.insert(log, "shift")
	end)
	Hotkeys.Bind("Ctrl+LeftAlt", function()
		table.insert(log, "ctrl alt")
	end)
	press("Shift+LeftShift")
	press("Ctrl+Alt+LeftAlt")
	press("Alt+LeftAlt")
	expect.eq(log, { "shift", "ctrl alt" })
end)

test("hotkeys · described bindings keep Mod and Ctrl distinct in Hotkeys.list()", function()
	const open = Interfacer.Signal(false)
	Hotkeys.Bind("Ctrl+K", function() end, { Description = "Search", Group = "General" })
	Hotkeys.Bind("Ctrl+K", function() end, { Description = "Search logs", Group = "Logs", When = open })
	Hotkeys.Bind({ "Delete", "Backspace" }, function() end, { Description = "Delete", Group = "Explorer" })
	Hotkeys.Bind("F1", function() end)
	const entries = Hotkeys.List()
	expect.eq(entries, {
		{ Label = "Backspace", Combo = "Backspace", Description = "Delete", Group = "Explorer", Active = true },
		{ Label = "Del", Combo = "Delete", Description = "Delete", Group = "Explorer", Active = true },
		{ Label = "Ctrl+K", Combo = "Ctrl+K", Description = "Search", Group = "General", Active = true },
	}, "each combo once, the one a press fires; undescribed bindings left out")
	open:Set(true)
	expect.eq(
		Hotkeys.List()[3],
		{ Label = "Ctrl+K", Combo = "Ctrl+K", Description = "Search logs", Group = "Logs", Active = true }
	)

	Hotkeys.Bind("Mod+K", function() end, { Description = "Palette", Group = "Logs" })
	const logs = {}
	for _, entry in Hotkeys.List() do
		if entry.Group == "Logs" then
			table.insert(logs, entry.Combo)
		end
	end
	expect.eq(#logs, 2, "Mod+K and Ctrl+K stay distinct in list")
	expect.eq(logs[1], "Ctrl+K")
	expect.eq(logs[2], "Mod+K")

	Hotkeys.Bind("ButtonL1+ButtonA", function() end, { Description = "Menu", Group = "Gamepad" })
	const gamepad = Hotkeys.List()[3]
	expect.eq(
		{ gamepad.Label, gamepad.Combo },
		{ "LB+A", "ButtonL1+ButtonA" },
		"a label can't be parsed back; combo can"
	)

	Testing.Reset()
	expect.eq(Hotkeys.List(), {})
end)

test("hotkeys · nothing fires while suspended", function()
	const log = {}
	Hotkeys.Bind("Ctrl+K", function()
		table.insert(log, "k")
	end, { Typing = true, Processed = true })
	const resume = Hotkeys.Suspend()
	const again = Hotkeys.Suspend()
	expect.eq(Hotkeys.Suspended(), true)
	press("Ctrl+K")
	expect.eq(Hotkeys.Trigger("Ctrl+K"), false, "trigger is held back too")
	resume()
	resume()
	press("Ctrl+K")
	expect.eq(log, {}, "a resume counts once, and the other suspension still holds")
	again()
	expect.eq(Hotkeys.Suspended(), false)
	press("Ctrl+K")
	expect.eq(Hotkeys.Trigger("Ctrl+K"), true)
	expect.eq(log, { "k", "k" })

	const envScope = Interfacer.Scope(function()
		Hotkeys.Suspend()
		expect.eq(Hotkeys.Suspended(), true)
	end)
	envScope:Destroy()
	expect.eq(Hotkeys.Suspended(), false, "scoped suspend resumes on teardown")
	expect.eq(Hotkeys.Typing(), false)
	InputSeam.SetTyping(true)
	expect.eq(Hotkeys.Typing(), true)
	InputSeam.SetTyping(nil)
	expect.eq(Hotkeys.Image("ButtonA"), nil, "headless image returns nil")
	expect.throws(function()
		Hotkeys.Parse("")
	end, "empty key")
end)

test("hotkeys · a combo written back as a string reads the same", function()
	for _, combo in { "Shift+Ctrl+K", "Mod+Enter", "Cmd+Alt+'", "Ctrl++", "ButtonL1+ButtonA", "Esc", "F5" } do
		const parsed = Hotkeys.Parse(combo)
		const written = Hotkeys.Format(parsed)
		expect.eq(Hotkeys.Parse(written), parsed, combo)
	end
	expect.eq(Hotkeys.Format(Hotkeys.Parse("shift+ctrl+alt+meta+k")), "Ctrl+Alt+Shift+Meta+K")
	expect.eq(Hotkeys.Format(Hotkeys.Parse("Mod+Enter")), "Mod+Return")
	expect.eq(Hotkeys.Format(Hotkeys.Parse("Ctrl++")), "Ctrl+Plus")
end)

ptest("hotkeys · Roblox's input: bindings, typing and cleanup", function()
	const before = Hotkeys.Count()
	local fired = 0
	const scope = Interfacer.Scope(function()
		Hotkeys.Bind("Ctrl+Shift+F12", function()
			fired += 1
		end, { Description = "A test binding" })
	end)
	expect.eq(Hotkeys.Count(), before + 1)
	expect.eq(Hotkeys.Trigger("Shift+Ctrl+F12"), true)
	expect.eq(fired, 1)
	local found = false
	for _, entry in Hotkeys.List() do
		if entry.Label == "Ctrl+Shift+F12" then
			found = entry.Description == "A test binding" and entry.Active
		end
	end
	expect.eq(found, true, "listed")

	const gui = Helpers.screen("InterfacerPrimitives.HotkeysSpec")
	const box = Instance.new("TextBox")
	box.Size = UDim2.fromOffset(200, 40)
	box.Parent = gui
	expect.eq(Hotkeys.Typing(), false)
	box:CaptureFocus()
	Helpers.Drain()
	expect.eq(Hotkeys.Typing(), true, "a focused TextBox is typing")
	box:ReleaseFocus()
	Helpers.Drain()
	expect.eq(Hotkeys.Typing(), false)
	gui:Destroy()

	scope:Destroy()
	expect.eq(Hotkeys.Count(), before, "gone with its scope")
	expect.eq(Hotkeys.Trigger("Ctrl+Shift+F12"), false)
end)

ctest("hotkeys · LayerCollector targets and LayerHost roots coexist with global UserInputService bindings", function()
	const LogService = game:GetService("LogService")
	const errors = {}
	const connection = LogService.MessageOut:Connect(function(message, kind)
		if kind == Enum.MessageType.MessageError then
			table.insert(errors, message)
		end
	end)

	const gui = Helpers.screen("InterfacerPrimitives.HotkeysLayerSpec")
	const part = Instance.new("Part")
	part.Name = "HotkeysSurfaceHost"
	part.Parent = workspace
	const surfaceGui = Instance.new("SurfaceGui")
	surfaceGui.Name = "HotkeysSurface"
	surfaceGui.Parent = part

	const panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.Size = UDim2.fromOffset(200, 120)
	panel.Parent = gui

	const before = Hotkeys.Count()
	const fired = { global = 0, Target = 0, provided = 0 }
	const scope = Interfacer.Scope(function()
		Hotkeys.Bind("Ctrl+Shift+F9", function()
			fired.global += 1
		end, { Description = "Global binding" })
		Hotkeys.Bind("Ctrl+Shift+F10", function()
			fired.Target += 1
		end, { Target = panel, Description = "Target binding" })
		InterfacerPrimitives.LayerHost.Provide(panel, function()
			Hotkeys.Bind("Ctrl+Shift+F11", function()
				fired.provided += 1
			end, { Description = "Provided root binding" })
		end)
	end)

	expect.eq(Hotkeys.Count(), before + 3, "global, target, and LayerHost.provide bindings all register")
	expect.eq(Hotkeys.Trigger("Ctrl+Shift+F9"), true)
	expect.eq(Hotkeys.Trigger("Ctrl+Shift+F10"), true)
	expect.eq(Hotkeys.Trigger("Ctrl+Shift+F11"), true)
	expect.eq(fired, { global = 1, Target = 1, provided = 1 }, "all three fire independently")

	panel.Parent = surfaceGui
	Helpers.Drain()
	panel.Parent = nil
	Helpers.Drain()
	panel.Parent = gui
	Helpers.Drain()
	expect.eq(Hotkeys.Trigger("Ctrl+Shift+F10"), true, "target binding survives LayerCollector reparenting")
	expect.eq(fired.Target, 2)

	scope:Destroy()
	expect.eq(Hotkeys.Count(), before, "all bindings tear down cleanly with their scope")
	expect.eq(Hotkeys.Trigger("Ctrl+Shift+F9"), false)
	expect.eq(Hotkeys.Trigger("Ctrl+Shift+F10"), false)
	expect.eq(Hotkeys.Trigger("Ctrl+Shift+F11"), false)

	connection:Disconnect()
	gui:Destroy()
	part:Destroy()
	expect.eq(errors, {}, "zero runtime errors across LayerCollector reparenting and teardown")
end)

test("hotkeys · headless key casing, target PluginGui isolation, and Destroying cleanup", function()
	expect.eq(Hotkeys.Parse("ctrl+k").Key, "K")
	expect.eq(Hotkeys.Parse("escape").Key, "Escape")

	const guiA: any = {
		WindowFocusReleased = Helpers.fakeSignal(),
		DescendantAdded = Helpers.fakeSignal(),
		DescendantRemoving = Helpers.fakeSignal(),
		AncestryChanged = Helpers.fakeSignal(),
		Destroying = Helpers.fakeSignal(),
		IsA = function(_, cls: string)
			return cls == "PluginGui" or cls == "LayerCollector"
		end,
		GetDescendants = function()
			return {}
		end,
	}
	const guiB: any = {
		WindowFocusReleased = Helpers.fakeSignal(),
		DescendantAdded = Helpers.fakeSignal(),
		DescendantRemoving = Helpers.fakeSignal(),
		AncestryChanged = Helpers.fakeSignal(),
		Destroying = Helpers.fakeSignal(),
		IsA = function(_, cls: string)
			return cls == "PluginGui" or cls == "LayerCollector"
		end,
		GetDescendants = function()
			return {}
		end,
	}
	const function makeTarget(pluginGui: any)
		return {
			Parent = pluginGui,
			AncestryChanged = Helpers.fakeSignal(),
			Destroying = Helpers.fakeSignal(),
			IsA = function()
				return false
			end,
			FindFirstAncestorWhichIsA = function(self, cls: string)
				return if cls == "PluginGui" then self.Parent else nil
			end,
		}
	end

	const targetA = makeTarget(guiA)
	local hitsA, hitsGlobal = 0, 0
	const scope = Interfacer.Scope(function()
		Hotkeys.Bind("Ctrl+K", function()
			hitsA += 1
		end, { Target = targetA :: any })
		Hotkeys.Bind("Ctrl+J", function()
			hitsGlobal += 1
		end)
	end)

	-- Target binding inside guiA ignores input originating from guiB or nil source, and responds to guiA.
	InputSeam.DispatchBegan(makeInput("Ctrl+K"), false, guiB)
	InputSeam.DispatchBegan(makeInput("Ctrl+K"), false, nil)
	expect.eq(hitsA, 0, "target binding ignores other PluginGui and global events")
	InputSeam.DispatchBegan(makeInput("Ctrl+K"), false, guiA)
	expect.eq(hitsA, 1, "target binding fires for its hosting PluginGui")

	-- Global binding without target stays active across PluginGui and nil sources.
	InputSeam.DispatchBegan(makeInput("Ctrl+J"), false, guiA)
	expect.eq(hitsGlobal, 1)
	InputSeam.DispatchBegan(makeInput("Ctrl+J"), false, nil)
	expect.eq(hitsGlobal, 2)

	-- Target Destroying automatically removes binding without waiting for scope teardown.
	const before = Hotkeys.Count()
	targetA.Destroying:Fire()
	expect.eq(Hotkeys.Count(), before - 1, "target Destroying drops hotkey binding")

	scope:Destroy()
	guiA.Destroying:Fire()
	guiB.Destroying:Fire()
end)

test(
	"hotkeys · target childFrame normalizes to enclosing PluginGui, hears sibling controls, and tracks reparenting",
	function()
		const LayerHost = InterfacerPrimitives.LayerHost
		const function makePluginGui()
			const descendants: { any } = {}
			const gui: any = {
				WindowFocusReleased = Helpers.fakeSignal(),
				DescendantAdded = Helpers.fakeSignal(),
				DescendantRemoving = Helpers.fakeSignal(),
				AncestryChanged = Helpers.fakeSignal(),
				Destroying = Helpers.fakeSignal(),
				IsA = function(_, cls: string)
					return cls == "PluginGui" or cls == "LayerCollector"
				end,
				GetDescendants = function()
					return table.clone(descendants)
				end,
			}
			const function addControl(className: string): any
				const ctrl = {
					ClassName = className,
					Parent = gui,
					InputBegan = Helpers.fakeSignal(),
					InputEnded = Helpers.fakeSignal(),
					AncestryChanged = Helpers.fakeSignal(),
					Destroying = Helpers.fakeSignal(),
					IsA = function(_, cls: string)
						return cls == className
							or cls == "GuiObject"
							or (className == "TextButton" and cls == "GuiButton")
					end,
					FindFirstAncestorWhichIsA = function(self, cls: string)
						return if cls == "PluginGui" then self.Parent else nil
					end,
				}
				table.insert(descendants, ctrl)
				return ctrl
			end
			return gui, addControl
		end

		const guiA, addA = makePluginGui()
		const guiB, addB = makePluginGui()
		const childFrame = addA("Frame")
		const siblingBtnA = addA("TextButton")
		const siblingBtnB = addB("TextButton")

		local targetHits = 0
		const binding = Hotkeys.Bind("Ctrl+K", function()
			targetHits += 1
		end, { Target = childFrame })

		-- Keypress fired on a sibling control in the same PluginGui reaches the childFrame-targeted hotkey.
		siblingBtnA.InputBegan:Fire(makeInput("Ctrl+K"), false)
		expect.eq(targetHits, 1, "sibling control keypress in same PluginGui triggers target hotkey")

		-- Keypress in another PluginGui is ignored.
		Helpers.Drain()
		siblingBtnB.InputBegan:Fire(makeInput("Ctrl+K"), false)
		expect.eq(targetHits, 1, "other PluginGui remains isolated")

		-- Reparenting childFrame from guiA to guiB switches the watched PluginGui cleanly.
		childFrame.Parent = guiB
		childFrame.AncestryChanged:Fire()
		Helpers.Drain()
		siblingBtnA.InputBegan:Fire(makeInput("Ctrl+K"), false)
		expect.eq(targetHits, 1, "previous PluginGui is unwatched after reparenting")
		Helpers.Drain()
		siblingBtnB.InputBegan:Fire(makeInput("Ctrl+K"), false)
		expect.eq(targetHits, 2, "new PluginGui sibling control triggers target hotkey after reparenting")

		binding:Destroy()
		Helpers.Drain()
		siblingBtnB.InputBegan:Fire(makeInput("Ctrl+K"), false)
		expect.eq(targetHits, 2, "unbinding cleans up PluginGui watch and AncestryChanged listener")

		-- LayerHost.root pointing at a childFrame inside a PluginGui also normalizes to the enclosing PluginGui.
		childFrame.Parent = guiA
		LayerHost.Root:Set(childFrame)
		local globalHits = 0
		const globalBinding = Hotkeys.Bind("Ctrl+M", function()
			globalHits += 1
		end)
		Interfacer.Flush()
		Helpers.Drain()
		siblingBtnA.InputBegan:Fire(makeInput("Ctrl+M"), false)
		expect.eq(globalHits, 1, "LayerHost.root childFrame normalizes to enclosing PluginGui")

		globalBinding:Destroy()
		LayerHost.Root:Set(nil)
		guiA.Destroying:Fire()
		guiB.Destroying:Fire()
	end
)

test("hotkeys · snapshots bucket across when-triggered bind/destroy in dispatch and trigger", function()
	local firedA, firedB, firedC = 0, 0, 0
	local handleA: any = nil
	local destroyTarget = false

	const whenB = function(): boolean
		if destroyTarget and handleA ~= nil then
			handleA:Destroy()
			handleA = nil
		end
		return false
	end

	-- Bind A, B, C on the same key; destroying A during B's `when` swaps C into A's slot in bucket.
	handleA = Hotkeys.Bind("Ctrl+K", function()
		firedA += 1
	end, {
		When = function()
			return false
		end,
	})
	const handleB = Hotkeys.Bind("Ctrl+K", function()
		firedB += 1
	end, { When = whenB })
	const handleC = Hotkeys.Bind("Ctrl+K", function()
		firedC += 1
	end)

	destroyTarget = true
	press("Ctrl+K")
	expect.eq(firedA, 0)
	expect.eq(firedB, 0)
	expect.eq(firedC, 1, "dispatch visits swapped tail record C after B destroys A")

	handleB:Destroy()
	handleC:Destroy()

	-- Repeat for Hotkeys.trigger: destroying A during B's `when` must not skip swapped C, and must not fire destroyed A.
	firedA, firedB, firedC = 0, 0, 0
	destroyTarget = false
	local trigA: any = nil
	trigA = Hotkeys.Bind("Ctrl+L", function()
		firedA += 1
	end, { Priority = 1 })
	const trigB = Hotkeys.Bind("Ctrl+L", function()
		firedB += 1
	end, {
		Priority = 2,
		When = function()
			if destroyTarget and trigA ~= nil then
				trigA:Destroy()
				trigA = nil
			end
			return false
		end,
	})
	const trigC = Hotkeys.Bind("Ctrl+L", function()
		firedC += 1
	end)

	destroyTarget = true
	expect.eq(Hotkeys.Trigger("Ctrl+L"), true, "trigger finds C even when B destroys higher-priority A mid-loop")
	expect.eq(firedA, 0, "destroyed A never fires")
	expect.eq(firedB, 0)
	expect.eq(firedC, 1, "swapped tail record C fires in Hotkeys.trigger")

	trigB:Destroy()
	trigC:Destroy()

	-- Self-destroying higher-priority `when` returning true must not clobber surviving lower-priority `best`/`found`.
	local survFired, selfFired = 0, 0
	const survHandle = Hotkeys.Bind("Ctrl+M", function()
		survFired += 1
	end, { Priority = 1 })
	local selfHandle: any = nil
	selfHandle = Hotkeys.Bind("Ctrl+M", function()
		selfFired += 1
	end, {
		Priority = 10,
		When = function()
			if selfHandle ~= nil then
				selfHandle:Destroy()
				selfHandle = nil
			end
			return true
		end,
	})

	press("Ctrl+M")
	expect.eq(survFired, 1, "dispatch preserves surviving binding when higher-priority when destroys itself")
	expect.eq(selfFired, 0, "self-destroyed binding does not fire in dispatch")

	selfHandle = Hotkeys.Bind("Ctrl+M", function()
		selfFired += 1
	end, {
		Priority = 10,
		When = function()
			if selfHandle ~= nil then
				selfHandle:Destroy()
				selfHandle = nil
			end
			return true
		end,
	})
	expect.eq(Hotkeys.Trigger("Ctrl+M"), true, "trigger preserves surviving binding on self-destroy")
	expect.eq(survFired, 2)
	expect.eq(selfFired, 0)

	survHandle:Destroy()
end)

test("hotkeys · throwing when() clears dispatchScratch and never locks future dispatches", function()
	HotkeysSeam.Reset()
	InputSeam.SetTyping(false)

	local shouldThrow = true
	local fired = 0
	const h1 = Hotkeys.Bind("Ctrl+K", function()
		fired += 1
	end, {
		Priority = 10,
		When = function()
			if shouldThrow then
				error("when exploded")
			end
			return true
		end,
	})
	const h2 = Hotkeys.Bind("Ctrl+K", function()
		fired += 100
	end, { Priority = 1 })

	-- First dispatch throws inside holds() while dispatchScratch is borrowed (bucketLen == 2).
	InputSeam.DispatchBegan(makeInput("Ctrl+K"), false, nil)
	expect.eq(fired, 0, "throwing when() aborted the first dispatch")

	-- Subsequent dispatches must continue working cleanly with dispatchScratch released.
	shouldThrow = false
	InputSeam.DispatchBegan(makeInput("Ctrl+K"), false, nil)
	expect.eq(fired, 1, "subsequent dispatch succeeds after when() threw")

	h1:Destroy()
	h2:Destroy()
	InputSeam.SetTyping(nil)
	HotkeysSeam.Reset()
end)

ctest("hotkeys · unparented Instance targets ignore main-viewport input until mounted", function()
	const gui = Helpers.screen("InterfacerPrimitives.HotkeysUnparentedSpec")
	const panel = Instance.new("Frame")
	panel.Name = "DetachedPanel"
	panel.Parent = nil

	local hits = 0
	const binding = Hotkeys.Bind("Ctrl+Shift+F8", function()
		hits += 1
	end, { Target = panel })

	const ok, err = pcall(function()
		InputSeam.DispatchBegan(makeInput("Ctrl+Shift+F8"), false, nil)
		expect.eq(hits, 0, "detached Instance target ignores main-viewport input")

		panel.Parent = gui
		InputSeam.DispatchBegan(makeInput("Ctrl+Shift+F8"), false, nil)
		expect.eq(hits, 1, "mounted Instance target responds to main-viewport input")
	end)

	binding:Destroy()
	panel:Destroy()
	gui:Destroy()
	if not ok then
		error(err, 0)
	end
end)

test("hotkeys · matches bare modifier keys cleanly", function()
	const shiftInput = makeInput("LeftShift")
	expect.eq(
		Hotkeys.Matches("LeftShift", shiftInput),
		true,
		"bare LeftShift matches itself without self-modifier conflict"
	)
	expect.eq(Hotkeys.Matches("Ctrl+LeftShift", shiftInput), false, "Ctrl+LeftShift still requires Ctrl")
end)

test("hotkeys · InputBinding bridge (fromBinding, formatBinding, applyBinding)", function()
	const binding: any = {
		KeyCode = Enum.KeyCode.K,
		PrimaryModifier = Enum.KeyCode.LeftControl,
		SecondaryModifier = Enum.KeyCode.LeftShift,
	}
	const combo = Hotkeys.FromBinding(binding)
	expect(combo ~= nil, "fromBinding parses KeyCode and two modifiers")
	expect.eq(combo.Key, "K")
	expect.eq(combo.Ctrl, true)
	expect.eq(combo.Shift, true)
	expect.eq(combo.Alt, false)
	expect.eq(Hotkeys.FormatBinding(binding), "Ctrl+Shift+K")

	expect.eq(Hotkeys.FromBinding(nil), nil, "fromBinding returns nil for nil")
	expect.eq(Hotkeys.FormatBinding(nil), nil, "formatBinding returns nil for nil")
	expect.eq(
		Hotkeys.FromBinding({ KeyCode = Enum.KeyCode.Unknown }),
		nil,
		"fromBinding returns nil for Enum.KeyCode.Unknown"
	)

	-- applyBinding mutates KeyCode/PrimaryModifier/SecondaryModifier from string or Combo
	const target: any = {
		KeyCode = Enum.KeyCode.A,
		PrimaryModifier = Enum.KeyCode.Unknown,
		SecondaryModifier = Enum.KeyCode.Unknown,
	}
	expect.eq(Hotkeys.ApplyBinding(target, "Ctrl+Alt+S"), true)
	expect.eq(target.KeyCode, Enum.KeyCode.S)
	expect.eq(target.PrimaryModifier, Enum.KeyCode.LeftControl)
	expect.eq(target.SecondaryModifier, Enum.KeyCode.LeftAlt)
	expect.eq(Hotkeys.FormatBinding(target), "Ctrl+Alt+S")

	-- Rejects >2 modifiers or invalid combos without mutating target
	expect.eq(Hotkeys.ApplyBinding(target, "Ctrl+Shift+Alt+S"), false, ">2 modifiers rejected cleanly")
	expect.eq(target.KeyCode, Enum.KeyCode.S, "target unchanged on >2 modifiers")
	expect.eq(Hotkeys.ApplyBinding(target, "NotAKeyCombo"), false, "malformed combo rejected cleanly")
	expect.eq(target.KeyCode, Enum.KeyCode.S, "target unchanged on malformed combo")

	-- Clearing with nil resets KeyCode and modifiers to Unknown
	expect.eq(Hotkeys.ApplyBinding(target, nil), true)
	expect.eq(target.KeyCode, Enum.KeyCode.Unknown)
	expect.eq(target.PrimaryModifier, Enum.KeyCode.Unknown)
	expect.eq(target.SecondaryModifier, Enum.KeyCode.Unknown)
	expect.eq(Hotkeys.FormatBinding(target), nil)
end)

test("hotkeys · fromBinding/applyBinding cover Right modifiers, Super/Meta, and Combo struct input", function()
	const rightMod: any = {
		KeyCode = Enum.KeyCode.S,
		PrimaryModifier = Enum.KeyCode.RightControl,
		SecondaryModifier = Enum.KeyCode.RightAlt,
	}
	const c1 = Hotkeys.FromBinding(rightMod)
	expect(c1 ~= nil)
	expect.eq(c1.Ctrl, true)
	expect.eq(c1.Alt, true)
	expect.eq(c1.Key, "S")

	const superMod: any = {
		KeyCode = Enum.KeyCode.P,
		PrimaryModifier = Enum.KeyCode.LeftMeta,
		SecondaryModifier = Enum.KeyCode.RightShift,
	}
	const c2 = Hotkeys.FromBinding(superMod)
	expect(c2 ~= nil)
	expect.eq(c2.Meta, true)
	expect.eq(c2.Shift, true)

	const target: any = {
		KeyCode = Enum.KeyCode.Unknown,
		PrimaryModifier = Enum.KeyCode.Unknown,
		SecondaryModifier = Enum.KeyCode.Unknown,
	}
	expect.eq(Hotkeys.ApplyBinding(target, { Key = "F", Shift = true, Mod = true }), true)
	expect.eq(target.KeyCode, Enum.KeyCode.F)
	expect.eq(Hotkeys.ApplyBinding(nil, "Ctrl+K"), false)
end)
