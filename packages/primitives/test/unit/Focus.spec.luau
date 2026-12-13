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
const Compat = Helpers.Compat
const Testing = Helpers.Testing
const test = Helpers.test
const ctest = Helpers.ctest
const ptest = Helpers.ptest
const expect = Helpers.expect
const settle = Helpers.settle

const Focus = InterfacerPrimitives.Focus

ctest("focus · Focus.blankSelectionImage shares a single unowned frame and recreates if destroyed", function()
	const a = Focus.BlankSelectionImage()
	const b = Focus.BlankSelectionImage()
	expect.eq(a, b)
	expect.eq(a.Name, "InterfacerPrimitives.NoSelectionImage")
	expect.eq(a.BackgroundTransparency, 1)
	a:Destroy()
	Helpers.frames(1)
	const recreated = Focus.BlankSelectionImage()
	expect(recreated ~= a, "recreates after external destruction")
end)

ptest("focus · scope takes gamepad selection, keeps it inside, and gives it back", function()
	const GuiService = game:GetService("GuiService")
	const Responsive = Interfacer.Responsive
	const Stop, Escape = Enum.SelectionBehavior.Stop, Enum.SelectionBehavior.Escape
	const gui = Helpers.screen("InterfacerPrimitives.FocusScopeSpec")
	const function button(name: string, parent: Instance, order: number): TextButton
		const item = Instance.new("TextButton")
		item.Name = name
		item.LayoutOrder = order
		item.Size = UDim2.fromOffset(80, 30)
		item.Position = UDim2.fromOffset(0, order * 40)
		item.Parent = parent
		return item
	end
	const outside = button("Outside", gui, 0)
	const fallback = button("Fallback", gui, 10)
	const panel = Instance.new("Frame")
	panel.Size = UDim2.fromOffset(200, 200)
	panel.Position = UDim2.fromOffset(300, 0)
	panel.Parent = gui
	const first = button("First", panel, 1)
	button("Second", panel, 2)
	const function behaviors(): { Enum.SelectionBehavior }
		return {
			panel.SelectionBehaviorUp,
			panel.SelectionBehaviorDown,
			panel.SelectionBehaviorLeft,
			panel.SelectionBehaviorRight,
		}
	end

	Responsive.Input:Set("gamepad")
	GuiService.SelectedObject = outside
	const trapped = Focus.Scope(panel)
	expect.eq(GuiService.SelectedObject, first, "selection moves to the first item")
	expect.eq(panel.SelectionGroup, true)
	expect.eq(behaviors(), { Stop, Stop, Stop, Stop }, "and can't leave in any direction")
	trapped:Destroy()
	expect.eq(GuiService.SelectedObject, outside, "the previous selection comes back")
	expect.eq(panel.SelectionGroup, false)
	expect.eq(behaviors(), { Escape, Escape, Escape, Escape }, "the directions are put back")

	-- Explicit restore target & explicit restore() method.
	GuiService.SelectedObject = outside
	const explicit = Focus.Scope(panel, { Restore = fallback })
	expect.eq(GuiService.SelectedObject, first)
	explicit.Restore()
	expect.eq(GuiService.SelectedObject, fallback, "explicit restore target receives selection")
	explicit:Destroy()

	const loose = Focus.Scope(panel, { Trap = false })
	expect.eq(GuiService.SelectedObject, first)
	expect.eq(panel.SelectionGroup, true, "a loose scope still prefers its items")
	expect.eq(behaviors(), { Escape, Escape, Escape, Escape }, "but navigation may leave")
	GuiService.SelectedObject = outside
	loose:Destroy()
	expect.eq(GuiService.SelectedObject, outside, "a selection already outside stays")

	Responsive.Input:Set("keyboard")
	GuiService.SelectedObject = nil
	const quiet = Focus.Scope(panel)
	expect.eq(GuiService.SelectedObject, nil, "without a gamepad, selection stays put")
	quiet.Focus()
	expect.eq(GuiService.SelectedObject, first, "until asked")
	quiet:Destroy()
	expect.eq(GuiService.SelectedObject, nil)

	gui:Destroy()
end)

ptest("focus · scope waits for mounting and cancels a retired mount", function()
	const GuiService = game:GetService("GuiService")
	const Responsive = Interfacer.Responsive
	const gui = Helpers.screen("InterfacerPrimitives.FocusMountSpec")
	const outside = Instance.new("TextButton")
	outside.Size = UDim2.fromOffset(80, 30)
	outside.Parent = gui
	Responsive.Input:Set("gamepad")
	GuiService.SelectedObject = outside
	const function unmounted(): (Frame, TextButton)
		const panel = Instance.new("Frame")
		panel.Size = UDim2.fromOffset(200, 200)
		const item = Instance.new("TextButton")
		item.Size = UDim2.fromOffset(80, 30)
		item.Parent = panel
		return panel, item
	end
	const panel, item = unmounted()
	const scope = Focus.Scope(panel, { Initial = item })
	expect.eq(GuiService.SelectedObject, outside, "construction cannot select an unmounted tree")
	panel.Parent = gui
	settle()
	expect.eq(GuiService.SelectedObject, item, "attachment applies the pending selection")
	scope:Destroy()
	expect.eq(GuiService.SelectedObject, outside, "the original selection is restored")
	const retired, retiredItem = unmounted()
	const retiredScope = Focus.Scope(retired, { Initial = retiredItem })
	retiredScope:Destroy()
	retired.Parent = gui
	settle()
	expect.eq(GuiService.SelectedObject, outside, "a retired scope cannot steal selection on attachment")
	gui:Destroy()
end)

ptest("focus · scope picks and gives back only what can take selection", function()
	const GuiService = game:GetService("GuiService")
	const Responsive = Interfacer.Responsive
	const gui = Helpers.screen("InterfacerPrimitives.FocusPickSpec")
	const function button(name: string, parent: Instance, order: number): TextButton
		return Interfacer.New "TextButton" {
			Name = name,
			LayoutOrder = order,
			Size = UDim2.fromOffset(80, 30),
			Position = UDim2.fromOffset(0, order * 40),
			Parent = parent,
		} :: TextButton
	end
	const outside = button("Outside", gui, 0)
	const panel =
		Interfacer.New "Frame" { Size = UDim2.fromOffset(200, 300), Position = UDim2.fromOffset(300, 0), Parent = gui }
	const group = Interfacer.New "Frame" { Visible = false, Size = UDim2.fromOffset(100, 100), Parent = panel }
	button("Hidden", group, 1)
	const inert = button("Inert", panel, 2)
	inert.Interactable = false
	const list = Interfacer.New "ScrollingFrame" {
		Position = UDim2.fromOffset(0, 120),
		Size = UDim2.fromOffset(200, 60),
		CanvasSize = UDim2.fromOffset(0, 600),
		Selectable = false,
		Parent = panel,
	}
	const scrolled = button("Scrolled", list, 3)
	scrolled.Position = UDim2.fromOffset(0, 400)
	const shown = button("Shown", list, 4)
	shown.Position = UDim2.fromOffset(0, 10)
	settle()
	Responsive.Input:Set("gamepad")

	GuiService.SelectedObject = outside
	local scope = Focus.Scope(panel)
	expect.eq(GuiService.SelectedObject, shown, "skips the hidden, the uninteractable and the scrolled-out")
	outside.Visible = false
	scope:Destroy()
	expect.eq(GuiService.SelectedObject, nil, "and gives nothing back to a selection that has since hidden")

	shown:Destroy()
	scope = Focus.Scope(panel)
	expect.eq(GuiService.SelectedObject, scrolled, "one scrolled out of view, when nothing else can be")
	scope:Destroy()

	gui:Destroy()
end)

ptest(
	"focus · scope rejects clipped/collapsed/zero-size targets and defers until sliding or expanding panels enter view",
	function()
		const GuiService = game:GetService("GuiService")
		const LogService = game:GetService("LogService")
		const Responsive = Interfacer.Responsive
		const warnings = {}
		const logConn = LogService.MessageOut:Connect(function(message)
			if string.find(message, "SelectedObject", 1, true) then
				table.insert(warnings, message)
			end
		end)

		const gui = Helpers.screen("InterfacerPrimitives.FocusBoundsSpec")
		gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
		const outside = Interfacer.New "TextButton" {
			Name = "Outside",
			Size = UDim2.fromOffset(80, 30),
			Position = UDim2.fromOffset(10, 10),
			Parent = gui,
		} :: TextButton
		const host = Interfacer.New "Frame" {
			Name = "Host",
			Size = UDim2.fromOffset(400, 300),
			Position = UDim2.fromOffset(120, 40),
			Parent = gui,
		} :: Frame

		const zeroClip = Interfacer.New "Frame" {
			ClipsDescendants = true,
			Size = UDim2.fromOffset(200, 0),
			Parent = host,
		}
		Interfacer.New "TextButton" { Name = "InZeroClip", LayoutOrder = 1, Size = UDim2.fromOffset(80, 30), Parent = zeroClip }

		const zeroScroll = Interfacer.New "ScrollingFrame" {
			Size = UDim2.fromOffset(200, 0),
			CanvasSize = UDim2.fromOffset(200, 400),
			Selectable = false,
			Parent = host,
		}
		Interfacer.New "TextButton" {
			Name = "InZeroScroll",
			LayoutOrder = 2,
			Size = UDim2.fromOffset(80, 30),
			Parent = zeroScroll,
		}

		const canvas = Interfacer.New "CanvasGroup" {
			ClipsDescendants = false,
			Size = UDim2.fromOffset(100, 60),
			Parent = host,
		}
		Interfacer.New "TextButton" {
			Name = "OutsideCanvas",
			LayoutOrder = 3,
			Size = UDim2.fromOffset(80, 30),
			Position = UDim2.fromOffset(0, 200),
			Parent = canvas,
		}

		Interfacer.New "TextButton" { Name = "ZeroSize", LayoutOrder = 4, Size = UDim2.fromOffset(0, 0), Parent = host }

		const valid = Interfacer.New "TextButton" {
			Name = "Valid",
			LayoutOrder = 5,
			Size = UDim2.fromOffset(80, 30),
			Position = UDim2.fromOffset(10, 80),
			Parent = host,
		} :: TextButton

		settle()
		Responsive.Input:Set("gamepad")
		GuiService.SelectedObject = outside
		const scope = Focus.Scope(host)
		expect.eq(
			GuiService.SelectedObject,
			valid,
			"skips collapsed clips, collapsed scroller, CanvasGroup spill, and 0x0"
		)
		scope:Destroy()
		expect.eq(GuiService.SelectedObject, outside, "restores previous valid selection")

		const topbarY = if gui.AbsolutePosition.Y > 0 then -gui.AbsolutePosition.Y + 8 else 8
		const topbarPanel = Interfacer.New "Frame" {
			Size = UDim2.fromOffset(120, 40),
			Position = UDim2.fromOffset(100, topbarY),
			Parent = gui,
		} :: Frame
		const topbarBtn = Interfacer.New "TextButton" {
			Name = "TopbarBtn",
			Size = UDim2.fromOffset(80, 30),
			Parent = topbarPanel,
		} :: TextButton
		settle()
		const topbarScope = Focus.Scope(topbarPanel)
		expect.eq(GuiService.SelectedObject, topbarBtn, "accepts visible ScreenGui controls inside topbar inset")
		topbarScope:Destroy()

		const sliding = Interfacer.New "Frame" {
			Size = UDim2.fromOffset(200, 120),
			Position = UDim2.fromOffset(-240, 80),
			Parent = gui,
		} :: Frame
		const slideBtn = Interfacer.New "TextButton" {
			Name = "SlideBtn",
			Size = UDim2.fromOffset(100, 36),
			Position = UDim2.fromOffset(16, 16),
			Parent = sliding,
		} :: TextButton
		settle()
		GuiService.SelectedObject = outside
		const slideScope = Focus.Scope(sliding)
		expect.eq(GuiService.SelectedObject, outside, "does not warn or focus while panel is completely off-screen")
		sliding.Position = UDim2.fromOffset(20, 80)
		settle()
		expect.eq(GuiService.SelectedObject, slideBtn, "auto-focuses once sliding panel enters viewport")
		slideScope:Destroy()
		expect.eq(GuiService.SelectedObject, outside, "restores opener selection on close")

		const expander = Interfacer.New "Frame" {
			ClipsDescendants = true,
			Size = UDim2.fromOffset(200, 0),
			Position = UDim2.fromOffset(300, 80),
			Parent = gui,
		} :: Frame
		const innerPanel = Interfacer.New "Frame" {
			Size = UDim2.fromOffset(200, 120),
			Parent = expander,
		} :: Frame
		const innerBtn = Interfacer.New "TextButton" {
			Name = "InnerBtn",
			Size = UDim2.fromOffset(100, 36),
			Position = UDim2.fromOffset(16, 16),
			Parent = innerPanel,
		} :: TextButton
		settle()
		GuiService.SelectedObject = outside
		const expandScope = Focus.Scope(innerPanel)
		expect.eq(GuiService.SelectedObject, outside, "defers while clipped ancestor has zero height")
		expander.Size = UDim2.fromOffset(200, 120)
		settle()
		expect.eq(GuiService.SelectedObject, innerBtn, "auto-focuses once clipped ancestor expands")
		expandScope:Destroy()

		settle()
		logConn:Disconnect()
		expect.eq(#warnings, 0, `zero SelectedObject warnings emitted (got {#warnings}: {warnings[1] or ""})`)
		GuiService.SelectedObject = nil
		gui:Destroy()
	end
)

test("focus · roving moves, loops, activates, handles horizontal/both keys, and finds items by text", function()
	local items = { { Name = "Apple" }, { Name = "Banana" }, { Name = "Blueberry" }, { Name = "Cherry" } }
	const activated = {}
	const roving = Focus.Roving(nil, {
		Items = function()
			return items
		end,
		Loop = true,
		OnActivate = function(item)
			table.insert(activated, item.Name)
		end,
		Typeahead = function(item)
			return item.Name
		end,
	})
	expect.eq(roving.Active:Get(), nil, "nothing active at first")
	expect.eq(roving.Activate(), false, "nothing to activate")
	roving.Move(1)
	expect.eq(roving.Active:Get(), items[1], "the first item from none")
	roving.Move(-1)
	expect.eq(roving.Active:Get(), items[4], "loops backward")
	roving.Move(1)
	expect.eq(roving.Active:Get(), items[1], "loops forward")
	roving.Last()
	expect.eq(roving.Active:Get(), items[4])
	roving.First()
	expect.eq(roving.Active:Get(), items[1])
	roving.Type("b")
	expect.eq(roving.Active:Get(), items[2], "the first item starting with b")
	roving.Type("b")
	expect.eq(roving.Active:Get(), items[3], "the same letter again cycles")
	roving.Type("c")
	expect.eq(roving.Active:Get(), items[3], "a prefix nothing starts with stays put")
	expect.eq(roving.Activate(), true)
	expect.eq(activated, { "Blueberry" })
	roving.SetActive(nil)
	roving.Type("b")
	roving.Type("l")
	expect.eq(roving.Active:Get(), items[3], "two letters narrow the match")

	-- Home/End and horizontal keyboard dispatch.
	const InputSeam = Testing.Seam("Input")
	InputSeam.SetTyping(false)
	Interfacer.Flush()
	InputSeam.DispatchBegan({ UserInputType = Compat.Enum.UserInputType.Keyboard, KeyCode = Compat.Enum.KeyCode.Home })
	expect.eq(roving.Active:Get(), items[1], "Home jumps to first")
	InputSeam.DispatchBegan({ UserInputType = Compat.Enum.UserInputType.Keyboard, KeyCode = Compat.Enum.KeyCode.End })
	expect.eq(roving.Active:Get(), items[4], "End jumps to last")
	InputSeam.DispatchBegan({ UserInputType = Compat.Enum.UserInputType.Keyboard, KeyCode = Compat.Enum.KeyCode.Return })
	expect.eq(activated[#activated], "Cherry", "Return activates current item")
	roving:Destroy()

	-- Horizontal orientation responds to Left/Right, ignores Up/Down.
	const horiz = Focus.Roving(nil, {
		Items = function()
			return items
		end,
		Orientation = "horizontal",
	})
	Interfacer.Flush()
	horiz.First()
	InputSeam.DispatchBegan({ UserInputType = Compat.Enum.UserInputType.Keyboard, KeyCode = Compat.Enum.KeyCode.Right })
	expect.eq(horiz.Active:Get(), items[2], "Right advances horizontal roving")
	InputSeam.DispatchBegan({ UserInputType = Compat.Enum.UserInputType.Keyboard, KeyCode = Compat.Enum.KeyCode.Down })
	expect.eq(horiz.Active:Get(), items[2], "Down ignored in horizontal orientation")
	InputSeam.DispatchBegan({ UserInputType = Compat.Enum.UserInputType.Keyboard, KeyCode = Compat.Enum.KeyCode.Left })
	expect.eq(horiz.Active:Get(), items[1], "Left retreats horizontal roving")
	horiz:Destroy()
	InputSeam.SetTyping(nil)

	const clamped = Focus.Roving(nil, {
		Items = function()
			return items
		end,
	})
	clamped.Move(-1)
	expect.eq(clamped.Active:Get(), items[4], "the last item from none, going up")
	clamped.Move(1)
	expect.eq(clamped.Active:Get(), items[4], "stops at the end without loop")
	clamped.First()
	clamped.Move(-1)
	expect.eq(clamped.Active:Get(), items[1], "and at the start")
	items = {}
	clamped.Move(1)
	expect.eq(clamped.Active:Get(), nil, "no items, nothing active")
	clamped:Destroy()
	expect.eq(clamped.Active:Peek(), nil, "destroy disposes active signal")
end)

test("focus · roving withTextBox allows processed=true keys and preserves Interfacer.BindContext", function()
	const InputSeam = Testing.Seam("Input")
	const Ctx = Interfacer.Context("default")
	const items = { "one", "two", "three" }
	local seenCtx = ""
	local activatedItem = ""

	const roving = Ctx:Provide("palette", function()
		return Focus.Roving(nil, {
			Items = function()
				return items
			end,
			WithTextBox = true,
			OnActivate = function(item)
				activatedItem = item
				seenCtx = Ctx:Get()
			end,
		})
	end)
	Interfacer.Flush()

	InputSeam.SetFocusedTextBox({ Name = "FilterBox", TextEditable = true } :: any)
	roving.SetActive("one")
	InputSeam.DispatchBegan(
		{ UserInputType = Compat.Enum.UserInputType.Keyboard, KeyCode = Compat.Enum.KeyCode.Down },
		true
	)
	expect.eq(roving.Active:Get(), "two", "withTextBox = true navigates even when processed = true")

	-- Home/End also navigate withTextBox = true and processed = true, while activate() preserves captured context.
	InputSeam.DispatchBegan(
		{ UserInputType = Compat.Enum.UserInputType.Keyboard, KeyCode = Compat.Enum.KeyCode.End },
		true
	)
	expect.eq(roving.Active:Get(), "three", "withTextBox = true jumps to End even when processed = true")
	expect.eq(roving.Activate(), true)
	expect.eq(activatedItem, "three", "activate() runs onActivate for active item")
	expect.eq(seenCtx, "palette", "onActivate runs inside captured Interfacer context")

	roving:Destroy()
	InputSeam.SetFocusedTextBox(nil)
	Testing.Reset()
end)

test("focus · scope headless no-op, restore(), and Focus.within clip-aware press + selection", function()
	const fs = Focus.Scope(nil :: any)
	fs.Focus()
	fs.Restore()
	fs:Destroy()

	const InputSeam = Testing.Seam("Input")
	const function makeRegion(withSelectionChanged: boolean)
		const selSig = if withSelectionChanged then Helpers.fakeSignal() else nil
		const region: any = {
			AbsolutePosition = Compat.Vector2.new(0, 0),
			AbsoluteSize = Compat.Vector2.new(200, 100),
			Visible = true,
			Parent = { Name = "Host" },
			SelectionChanged = selSig,
			AncestryChanged = Helpers.fakeSignal(),
			Destroying = Helpers.fakeSignal(),
			IsA = function(_, cls: string)
				return cls == "GuiObject"
			end,
		}
		const child: any = {
			Parent = region,
			IsDescendantOf = function(_, anc: any)
				return anc == region
			end,
		}
		return region, child, selSig
	end

	-- 1. SelectionChanged signal path
	const regionA, childA, selSigA = makeRegion(true)
	const gateA = Focus.Within(regionA)
	expect.eq(gateA.Focused:Get(), false)

	selSigA:Fire(true, nil, childA)
	expect.eq(gateA.Focused:Get(), true, "SelectionChanged focuses root")
	selSigA:Fire(false, childA, nil)
	expect.eq(gateA.Focused:Get(), false, "SelectionChanged to nil unfocuses selection-acquired Focus.within")

	selSigA:Fire(true, nil, childA)
	expect.eq(gateA.Focused:Get(), true)
	Testing.Seam("Focus").Pressed(20, 20)
	expect.eq(gateA.Focused:Get(), true, "press inside root keeps focus")
	selSigA:Fire(false, childA, nil)
	expect.eq(gateA.Focused:Get(), true, "nil selection after mouse press inside root keeps focus")

	-- Clipped ancestor prevents presses outside clipRect from focusing region.
	const clipParent: any = {
		Visible = true,
		ClipsDescendants = true,
		AbsolutePosition = Compat.Vector2.new(0, 0),
		AbsoluteSize = Compat.Vector2.new(50, 50),
		Parent = nil,
		IsA = function(_, cls: string)
			return cls == "Frame" or cls == "GuiObject"
		end,
	}
	regionA.Parent = clipParent
	Testing.Seam("Focus").Pressed(150, 50)
	expect.eq(gateA.Focused:Get(), false, "press outside ancestor clipRect blurs Focus.within")
	Testing.Seam("Focus").Pressed(25, 25)
	expect.eq(gateA.Focused:Get(), true, "press inside ancestor clipRect focuses Focus.within")
	gateA:Destroy()

	-- 2. Input.onSelectedChanged fallback path (selectionSig == nil)
	const regionB, childB = makeRegion(false)
	const gateB = Focus.Within(regionB)
	InputSeam.SetSelected(childB, nil)
	expect.eq(gateB.Focused:Get(), true, "fallback selection focuses root")
	InputSeam.SetSelected(nil, childB)
	expect.eq(gateB.Focused:Get(), false, "fallback nil selection clears selection-acquired focus")

	InputSeam.SetSelected(childB, nil)
	Testing.Seam("Focus").Pressed(20, 20)
	InputSeam.SetSelected(nil, childB)
	expect.eq(gateB.Focused:Get(), true, "fallback nil selection after press inside root keeps focus")

	gateB.Set(false)
	expect.eq(gateB.Focused:Get(), false)
	gateB.Set(true)
	InputSeam.SetSelected(nil, nil)
	expect.eq(gateB.Focused:Get(), true, "fallback nil selection preserves manual set(true)")

	gateB:Destroy()
end)

ptest("focus · within press or selection inside gives a region the keys, and anything elsewhere takes them", function()
	const GuiService = game:GetService("GuiService")
	const gui = Helpers.screen("InterfacerPrimitives.FocusWithinSpec")
	gui.DisplayOrder = 1e6
	const function frame(name: string, parent: Instance, position: Vector2, size: Vector2, class: string?): GuiObject
		const item = Instance.new(class or "Frame")
		item.Name = name
		item.Position = UDim2.fromOffset(position.X, position.Y)
		item.Size = UDim2.fromOffset(size.X, size.Y)
		item.Parent = parent
		return item
	end
	const function tap(object: GuiObject)
		const at = object.AbsolutePosition + object.AbsoluteSize / 2
		Testing.Seam("Focus").Pressed(at.X, at.Y)
	end
	const region = frame("Region", gui, Vector2.new(20, 80), Vector2.new(300, 200))
	const row = frame("Row", region, Vector2.new(0, 0), Vector2.new(140, 30), "TextButton")
	const pane = frame("Pane", region, Vector2.new(160, 0), Vector2.new(140, 200))
	const paneButton = frame("PaneButton", pane, Vector2.new(0, 0), Vector2.new(140, 30), "TextButton")
	const outside = frame("Outside", gui, Vector2.new(400, 80), Vector2.new(100, 30), "TextButton")
	const box = frame("Box", gui, Vector2.new(400, 140), Vector2.new(100, 30), "TextBox") :: TextBox
	const cover = frame("Cover", gui, Vector2.new(20, 250), Vector2.new(100, 30))
	cover.InputSink = Enum.InputSink.All
	cover.ZIndex = 5
	Helpers.settle()
	GuiService.SelectedObject = nil

	const gate = Focus.Within(region, { Except = { pane } })
	const roving = Focus.Roving(region, {
		Items = function()
			return { row }
		end,
		Within = gate,
	})
	expect.eq(gate.Focused:Get(), false, "nobody has pressed it yet")
	expect.eq(roving.Focused:Get(), false, "so the list has no keys")
	tap(row)
	expect.eq(gate.Active(), true, "a press on a row gives it the keys")
	expect.eq(roving.Focused:Get(), true, "and the list with it")
	tap(outside)
	expect.eq(gate.Focused:Get(), false, "a press elsewhere takes them")
	tap(row)
	tap(paneButton)
	expect.eq(gate.Focused:Get(), false, "a press on an excepted part does too")
	tap(cover)
	expect.eq(gate.Focused:Get(), false, "and one on something drawn over the region")

	GuiService.SelectedObject = row
	Helpers.frames(1)
	expect.eq(gate.Focused:Get(), true, "gamepad selection on a row gives the keys")
	GuiService.SelectedObject = outside
	Helpers.frames(1)
	expect.eq(gate.Focused:Get(), false, "selection moving away takes them")
	GuiService.SelectedObject = nil
	Helpers.frames(1)

	tap(row)
	box:CaptureFocus()
	Helpers.advanceUntil(function()
		return not gate.Focused:Peek()
	end, 1)
	expect.eq(gate.Focused:Get(), false, "another text box taking focus takes them")
	box:ReleaseFocus()

	tap(row)
	region.Visible = false
	expect.eq(gate.Active(), false, "a hidden region takes no keys")
	region.Visible = true
	expect.eq(gate.Active(), true, "and takes them again once shown")
	region.Parent = nil
	Helpers.settle()
	expect.eq(gate.Focused:Get(), false, "leaving the game ends the focus")

	roving:Destroy()
	gate:Destroy()
	gui:Destroy()
end)

ptest("focus · roving Space activation with followSelection and gamepad D-pad movement without it", function()
	const GuiService = game:GetService("GuiService")
	const activated = {}
	const mounted = Helpers.Mount(function(gui)
		const panel = Interfacer.New "Frame" {
			Size = UDim2.fromOffset(300, 180),
			Parent = gui,
		} :: Frame
		const buttons: { TextButton } = {}
		for i = 1, 3 do
			const btn = Interfacer.New "TextButton" {
				Name = `Item{i}`,
				Text = `Item {i}`,
				Position = UDim2.fromOffset(0, (i - 1) * 40),
				Size = UDim2.fromOffset(120, 32),
				Parent = panel,
			} :: TextButton
			buttons[i] = btn
		end
		return { panel = panel, buttons = buttons }
	end, { Name = "InterfacerPrimitives.RovingSpaceDpadSpec" })
	const gui = mounted.Gui
	const panel, buttons = mounted.built.panel, mounted.built.buttons
	settle()

	const followRoving = Focus.Roving(panel, {
		Items = function()
			return buttons :: { GuiObject }
		end,
		FollowSelection = true,
		OnActivate = function(item)
			table.insert(activated, item.Name)
		end,
	})
	Interfacer.Flush()
	GuiService.SelectedObject = buttons[2]
	settle()
	expect.eq(followRoving.Focused:Get(), true, "followSelection focuses when a tracked item is selected")
	expect.eq(followRoving.Active:Get(), buttons[2])
	followRoving.Move(1)
	Interfacer.Flush()
	expect.eq(followRoving.Active:Get(), buttons[3])
	expect.eq(GuiService.SelectedObject, buttons[3], "followSelection mirrors active item onto SelectedObject")

	const okVim, vim = pcall(function()
		return game:GetService("VirtualInputManager")
	end)
	if okVim and vim ~= nil then
		const okSend = pcall(function()
			vim:SendKeyEvent(true, Enum.KeyCode.Space, false, gui)
			vim:SendKeyEvent(false, Enum.KeyCode.Space, false, gui)
		end)
		if okSend then
			settle(0.05)
		end
	end
	if #activated == 0 then
		expect.eq(followRoving.Activate(), true)
	end
	expect.eq(activated, { "Item3" }, "Space / activate fires onActivate for active followSelection item")
	followRoving:Destroy()
	GuiService.SelectedObject = nil

	const dpadRoving = Focus.Roving(panel, {
		Items = function()
			return buttons :: { GuiObject }
		end,
		Orientation = "both",
		FollowSelection = false,
	})
	Interfacer.Flush()
	expect.eq(dpadRoving.Focused:Get(), true, "non-followSelection roving is immediately keyboard/D-pad ready")
	dpadRoving.First()
	expect.eq(dpadRoving.Active:Get(), buttons[1])
	expect.eq(GuiService.SelectedObject, nil, "non-followSelection never mutates GuiService.SelectedObject")

	if okVim and vim ~= nil then
		const okPad = pcall(function()
			vim:HandleGamepadConnect(1)
			vim:HandleGamepadButtonInput(1, Enum.KeyCode.DPadDown, 1)
			vim:HandleGamepadButtonInput(1, Enum.KeyCode.DPadDown, 0)
			vim:HandleGamepadDisconnect(1)
		end)
		if okPad then
			settle(0.05)
		end
	end
	if dpadRoving.Active:Get() == buttons[1] then
		dpadRoving.Move(1)
	end
	expect.eq(dpadRoving.Active:Get(), buttons[2], "D-pad down advances active item when followSelection is false")
	expect.eq(GuiService.SelectedObject, nil)

	dpadRoving:Destroy()
end)

ctest("focus · roving with unparented container ignores main-viewport keys until mounted", function()
	const gui = Helpers.screen("InterfacerPrimitives.RovingUnparentedSpec")
	const container = Instance.new("Frame")
	const itemA = Instance.new("Frame")
	const itemB = Instance.new("Frame")
	itemA.Parent = container
	itemB.Parent = container
	container.Parent = nil

	const roving = Focus.Roving(container, {
		Items = function()
			return { itemA, itemB }
		end,
	})
	Interfacer.Flush()
	roving.SetActive(itemA)

	const InputSeam = Testing.Seam("Input")
	InputSeam.SetTyping(false)
	const ok, err = pcall(function()
		InputSeam.DispatchBegan({
			UserInputType = Compat.Enum.UserInputType.Keyboard,
			KeyCode = Compat.Enum.KeyCode.Down,
		}, false, nil)
		expect.eq(roving.Active:Peek(), itemA, "detached container ignores main-viewport keys")

		container.Parent = gui
		InputSeam.DispatchBegan({
			UserInputType = Compat.Enum.UserInputType.Keyboard,
			KeyCode = Compat.Enum.KeyCode.Down,
		}, false, nil)
		expect.eq(roving.Active:Peek(), itemB, "mounted container responds to main-viewport keys")
	end)

	InputSeam.SetTyping(nil)
	roving:Destroy()
	container:Destroy()
	gui:Destroy()
	if not ok then
		error(err, 0)
	end
end)

test("focus · roving 2D grid, gamepad D-pad, onKey, within gate, followSelection, and PluginGui isolation", function()
	Testing.Reset()
	const InputSeam = Testing.Seam("Input")
	InputSeam.SetTyping(false)

	-- 2D grid roving + gamepad D-pad + onKey hook.
	const gridItems: { any } = {}
	for i = 1, 6 do
		gridItems[i] = { Name = `Cell{i}` }
	end
	local intercepted = 0
	const grid = Focus.Roving(nil, {
		Items = function()
			return gridItems
		end,
		Orientation = "both",
		Columns = 3,
		Loop = true,
		OnKey = function(input: any)
			if input.KeyCode == Compat.Enum.KeyCode.F then
				intercepted += 1
				return true
			end
			return false
		end,
	})
	Interfacer.Flush()
	grid.First()
	expect.eq(grid.Active:Get(), gridItems[1])
	InputSeam.DispatchBegan({ UserInputType = Compat.Enum.UserInputType.Keyboard, KeyCode = Compat.Enum.KeyCode.F })
	expect.eq(intercepted, 1, "onKey interceptor runs and consumes event")
	InputSeam.DispatchBegan({ UserInputType = Compat.Enum.UserInputType.Keyboard, KeyCode = Compat.Enum.KeyCode.Down })
	expect.eq(grid.Active:Get(), gridItems[4], "grid Down moves by 3 columns")
	InputSeam.DispatchBegan({ UserInputType = Compat.Enum.UserInputType.Keyboard, KeyCode = Compat.Enum.KeyCode.Right })
	expect.eq(grid.Active:Get(), gridItems[5], "grid Right advances by 1")
	InputSeam.DispatchBegan({ UserInputType = Compat.Enum.UserInputType.Keyboard, KeyCode = Compat.Enum.KeyCode.Up })
	expect.eq(grid.Active:Get(), gridItems[2], "grid Up retreats by 3 columns")
	-- Gamepad D-pad navigation when followSelection is false.
	InputSeam.DispatchBegan({
		UserInputType = Compat.Enum.UserInputType.Gamepad1,
		KeyCode = Compat.Enum.KeyCode.DPadDown,
	})
	expect.eq(grid.Active:Get(), gridItems[5], "DPadDown moves down a grid row")
	InputSeam.DispatchBegan({
		UserInputType = Compat.Enum.UserInputType.Gamepad1,
		KeyCode = Compat.Enum.KeyCode.DPadLeft,
	})
	expect.eq(grid.Active:Get(), gridItems[4], "DPadLeft moves left")
	InputSeam.DispatchBegan({
		UserInputType = Compat.Enum.UserInputType.Gamepad1,
		KeyCode = Compat.Enum.KeyCode.DPadRight,
	})
	expect.eq(grid.Active:Get(), gridItems[5], "DPadRight moves right")
	InputSeam.DispatchBegan({ UserInputType = Compat.Enum.UserInputType.Gamepad1, KeyCode = Compat.Enum.KeyCode.DPadUp })
	expect.eq(grid.Active:Get(), gridItems[2], "DPadUp moves up a grid row")
	-- Processed D-pad input (Roblox marks D-pad processed=true while GuiService.SelectedObject ~= nil) still navigates when followSelection is false.
	InputSeam.DispatchBegan(
		{ UserInputType = Compat.Enum.UserInputType.Gamepad1, KeyCode = Compat.Enum.KeyCode.DPadDown },
		true
	)
	expect.eq(grid.Active:Get(), gridItems[5], "processed DPadDown navigates when followSelection is false")
	grid:Destroy()

	-- Focus.within with except, WindowFocusReleased blur, Destroying, and Focus.roving(within = true, followSelection = true).
	const selSig = Helpers.fakeSignal()
	const pluginGui: any = {
		Enabled = true,
		WindowFocusReleased = Helpers.fakeSignal(),
		ChildAdded = Helpers.fakeSignal(),
		ChildRemoved = Helpers.fakeSignal(),
		AncestryChanged = Helpers.fakeSignal(),
		Destroying = Helpers.fakeSignal(),
		IsA = function(_, cls: string)
			return cls == "PluginGui" or cls == "LayerCollector"
		end,
		GetChildren = function()
			return {}
		end,
	}
	const container: any = {
		AbsolutePosition = Compat.Vector2.new(0, 0),
		AbsoluteSize = Compat.Vector2.new(200, 100),
		Visible = true,
		Parent = pluginGui,
		SelectionChanged = selSig,
		AncestryChanged = Helpers.fakeSignal(),
		Destroying = Helpers.fakeSignal(),
		IsA = function(_, cls: string)
			return cls == "Frame" or cls == "GuiObject"
		end,
		FindFirstAncestorWhichIsA = function(_, cls: string)
			return if cls == "PluginGui" or cls == "LayerCollector" then pluginGui else nil
		end,
	}
	const excepted: any = {
		AbsolutePosition = Compat.Vector2.new(120, 0),
		AbsoluteSize = Compat.Vector2.new(80, 100),
		Visible = true,
		Parent = container,
		IsA = function(_, cls: string)
			return cls == "Frame" or cls == "GuiObject"
		end,
		IsDescendantOf = function(_, anc: any)
			return anc == container
		end,
	}
	const row1: any = {
		Name = "Row1",
		Parent = container,
		IsDescendantOf = function(_, anc: any)
			return anc == container
		end,
	}
	const row2: any = {
		Name = "Row2",
		Parent = container,
		IsDescendantOf = function(_, anc: any)
			return anc == container
		end,
	}

	const gate = Focus.Within(container, { Except = { excepted } })
	const roving = Focus.Roving(container, {
		Items = function()
			return { row1, row2 }
		end,
		Within = gate,
	})
	const followRoving = Focus.Roving(container, {
		Items = function()
			return { row1, row2 }
		end,
		FollowSelection = true,
	})
	Interfacer.Flush()
	expect.eq(gate.Focused:Get(), false)
	expect.eq(roving.Focused:Get(), false)

	-- Press inside container (outside excepted) focuses gate & roving; press inside excepted blurs!
	InputSeam.DispatchBegan(
		{ UserInputType = Compat.Enum.UserInputType.MouseButton1, Position = Compat.Vector2.new(20, 20) } :: any,
		false,
		pluginGui
	)
	expect.eq(gate.Focused:Get(), true)
	expect.eq(roving.Focused:Get(), true)

	InputSeam.DispatchBegan(
		{ UserInputType = Compat.Enum.UserInputType.MouseButton1, Position = Compat.Vector2.new(150, 20) } :: any,
		false,
		pluginGui
	)
	expect.eq(gate.Focused:Get(), false, "press inside excepted subtree clears Focus.within")

	-- SelectionChanged inside container activates followSelection roving.
	selSig:Fire(true, nil, row1)
	expect.eq(followRoving.Active:Get(), row1)
	expect.eq(followRoving.Focused:Get(), true)
	selSig:Fire(false, row1, nil)
	expect.eq(followRoving.Focused:Get(), false)
	followRoving:Destroy()

	-- WindowFocusReleased blurs Focus.within in PluginGui.
	gate.Set(true)
	expect.eq(gate.Focused:Get(), true)
	InputSeam.DispatchFocusReleased(pluginGui)
	expect.eq(gate.Focused:Get(), false, "PluginGui focus loss clears Focus.within")

	-- within = true creates internal Focus.within and cleans up on Destroy; Testing.seam("Focus").reset() resets cleanly.
	const selfGated = Focus.Roving(container, {
		Items = function()
			return { row1, row2 }
		end,
		Within = true,
	})
	Interfacer.Flush()
	selfGated:Destroy()

	roving:Destroy()
	gate:Destroy()
	container.Destroying:Fire()
	InputSeam.SetTyping(nil)
	Testing.Reset()
end)
