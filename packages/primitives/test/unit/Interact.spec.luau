--!nonstrict
local Helpers
local Interact
if game ~= nil then
	const ReplicatedStorage = game:GetService("ReplicatedStorage")
	Helpers = require(ReplicatedStorage:WaitForChild("InterfacerPrimitives.unit"):WaitForChild("Helpers")) :: any
	Interact = require(ReplicatedStorage:WaitForChild("Interfacer"):WaitForChild("Primitives"):WaitForChild("Interact")) :: any
else
	Helpers = require("./Helpers")
	Interact = require("../../../../src/Primitives/Interact") :: any
end
const Compat, Interfacer, IS_ROBLOX, Testing, sert =
	Helpers.Compat, Helpers.Interfacer, Helpers.IS_ROBLOX, Helpers.Testing, Helpers.sert
const InteractSeam = Testing.Seam("Interact")

const Enum = Compat.Enum
const UDim2 = Compat.UDim2
const Vector2 = Compat.Vector2

const SINK_NONE = Enum.InputSink.None
const SINK_ACTIVATE = Enum.InputSink.Activate
const SINK_ALL = Enum.InputSink.All

const test = Helpers.test
const expect = Helpers.expect
const ptest = Helpers.ptest

const function stepEnv(simEnv: any?)
	if IS_ROBLOX then
		task.wait()
	else
		if simEnv ~= nil then
			simEnv:step(1 / 60)
		end
		Interfacer.Clock.Drain()
	end
end

test("interact · pointIn tests inclusive absolute bounds", function()
	const object = { AbsolutePosition = Vector2.new(100, 50), AbsoluteSize = Vector2.new(200, 100) } :: any
	expect(Interact.PointIn(100, 50, object) == true, "top-left corner is inside")
	expect(Interact.PointIn(300, 150, object) == true, "bottom-right corner is inside")
	expect(Interact.PointIn(200, 100, object) == true, "interior point is inside")
	expect(Interact.PointIn(99, 100, object) == false, "left of bounds")
	expect(Interact.PointIn(301, 100, object) == false, "right of bounds")
	expect(Interact.PointIn(200, 49, object) == false, "above bounds")
	expect(Interact.PointIn(200, 151, object) == false, "below bounds")
end)

const function claimers(x: number, y: number, object: GuiObject): string
	const player = game:GetService("Players").LocalPlayer
	const names = {}
	for _, gui in player.PlayerGui:GetGuiObjectsAtPosition(x, y) do
		if gui == object then
			break
		elseif gui.Active or gui.InputSink.Value ~= 0 then
			table.insert(names, gui:GetFullName())
		end
	end
	return table.concat(names, ", ")
end

const function renderAt(target: GuiObject): (number, number)
	const run = game:GetService("RunService")
	const playerGui = game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")
	local x, y = 0, 0
	for _ = 1, 30 do
		run.RenderStepped:Wait()
		run.Heartbeat:Wait()
		const pos, size = target.AbsolutePosition, target.AbsoluteSize
		if size.X > 0 and size.Y > 0 then
			x = math.floor(pos.X + size.X * 0.5)
			y = math.floor(pos.Y + size.Y * 0.5)
			if table.find(playerGui:GetGuiObjectsAtPosition(x, y), target) ~= nil then
				return x, y
			end
		end
	end
	return x, y
end

ptest("interact · sunk detects an input-claiming gui above the object", function()
	const player = game:GetService("Players").LocalPlayer
	const gui = Interfacer.New("ScreenGui")({
		DisplayOrder = 1000,
		ScreenInsets = Enum.ScreenInsets.None,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		Parent = player:WaitForChild("PlayerGui"),
	})
	const position = UDim2.fromOffset(80, 120)
	const under = Interfacer.New("Frame")({ Parent = gui, Position = position, Size = UDim2.fromOffset(100, 100) })
	const over = Interfacer.New("Frame")({
		Parent = gui,
		Position = position,
		Size = UDim2.fromOffset(100, 100),
		InputSink = SINK_ALL,
		ZIndex = 2,
	})

	local x, y = renderAt(over)
	expect(
		Interact.Sunk(x, y, under) == true,
		`an All sink above sinks the point (at {x}, {y}; claimed by {claimers(x, y, under)})`
	)

	over.InputSink = SINK_NONE
	expect(Interact.Sunk(x, y, under) == false, `a None sink above does not sink (claimed by {claimers(x, y, under)})`)
	expect(Interact.Sunk(x, y, over) == false, "the topmost gui itself is never sunk")

	const button = Instance.new("TextButton")
	button.Parent = gui
	button.Position = position
	button.Size = under.Size
	button.ZIndex = 3
	x, y = renderAt(button)
	expect.eq(Interact.Sunk(x, y, under), true, "a native button (Activate by default) claims the press")
	button.InputSink = Enum.InputSink.None
	button.Active = false
	expect.eq(Interact.Sunk(x, y, under), false, "a decorative native button with None permits the underlying control")
	button.InputSink = Enum.InputSink.All
	expect.eq(Interact.Sunk(x, y, under), true, "the native All button claims the point")

	gui:Destroy()
end)

ptest("interact · covered ignores the object's own buttons and hears only what is on top of it", function()
	const player = game:GetService("Players").LocalPlayer
	const gui = Interfacer.New("ScreenGui")({
		DisplayOrder = 1000,
		ScreenInsets = Enum.ScreenInsets.None,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		Parent = player:WaitForChild("PlayerGui"),
	})
	const position = UDim2.fromOffset(80, 120)
	const list = Interfacer.New("Frame")({ Parent = gui, Position = position, Size = UDim2.fromOffset(100, 100) })
	const rowButton = Interfacer.New("TextButton")({ Parent = list, Size = UDim2.fromScale(1, 1), Text = "" })
	local x, y = renderAt(rowButton)
	expect(
		Interact.Sunk(x, y, list) == true,
		`its own row sinks the point for sunk (at {x}, {y}; claimed by {claimers(x, y, list)})`
	)
	expect(Interact.Covered(x, y, list) == false, `but doesn't cover it (claimed by {claimers(x, y, list)})`)

	const panel = Interfacer.New("Frame")({
		Parent = gui,
		Position = position,
		Size = UDim2.fromOffset(100, 100),
		InputSink = SINK_ALL,
		ZIndex = 5,
	})
	x, y = renderAt(panel)
	expect(
		Interact.Covered(x, y, list) == true,
		`a panel on top covers it (at {x}, {y}; claimed by {claimers(x, y, list)})`
	)
	panel.InputSink = SINK_NONE
	expect(Interact.Covered(x, y, list) == false, "unless the panel doesn't claim input")

	gui:Destroy()
end)

local virtualInput
if IS_ROBLOX and game:GetService("Players").LocalPlayer ~= nil then
	const ok, result = pcall(function()
		return game:GetService("UserInputService"):CreateVirtualInput()
	end)
	if ok and result ~= nil then
		const gui = Instance.new("ScreenGui")
		gui.Name = "VirtualInputCalibration"
		gui.DisplayOrder = 1000000
		gui.ScreenInsets = Enum.ScreenInsets.None
		gui.Parent = game:GetService("Players").LocalPlayer.PlayerGui
		const button = Instance.new("TextButton")
		button.Size = UDim2.fromOffset(160, 100)
		button.Position = UDim2.new(0.5, -80, 0.5, -50)
		button.InputSink = Enum.InputSink.Activate
		button.Parent = gui
		local began, entered, activated = 0, 0, 0
		button.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 then
				began += 1
			end
		end)
		button.MouseEnter:Connect(function()
			entered += 1
		end)
		button.Activated:Connect(function()
			activated += 1
		end)
		const delivered = pcall(function()
			task.wait(0.1)
			const at = button.AbsolutePosition + Vector2.new(32, 32) + game:GetService("GuiService"):GetGuiInset()
			result:SendMousePosition(at)
			result:SendMouseButton(at, Enum.UserInputType.MouseButton1, true)
			task.wait(0.05)
			result:SendMouseButton(at, Enum.UserInputType.MouseButton1, false)
			task.wait(0.05)
		end)
		gui:Destroy()
		if delivered and began > 0 and entered > 0 and activated > 0 then
			virtualInput = result
		end
	end
end

if virtualInput ~= nil then
	ptest("interact · native InputSink None Activate All and release outside bounds", function()
		const playerGui = game:GetService("Players").LocalPlayer.PlayerGui
		const run = game:GetService("RunService")
		const function stepFrames(count: number)
			for _ = 1, count do
				run.RenderStepped:Wait()
				run.Heartbeat:Wait()
			end
			Interfacer.Flush()
		end
		const function waitFramesUntil(pred: () -> boolean, maxFrames: number)
			for _ = 1, maxFrames do
				run.RenderStepped:Wait()
				run.Heartbeat:Wait()
				Interfacer.Flush()
				if pred() then
					return
				end
			end
		end
		const gui = Instance.new("ScreenGui")
		gui.Name = "InputSinkRegression"
		gui.DisplayOrder = 1000000
		gui.ResetOnSpawn = false
		gui.ScreenInsets = Enum.ScreenInsets.None
		gui.Parent = playerGui
		const button = Instance.new("TextButton")
		button.Size = UDim2.fromOffset(160, 100)
		button.Position = UDim2.new(0.5, -80, 0.5, -50)
		button.InputSink = Enum.InputSink.Activate
		button.Parent = gui
		const cover = Instance.new("Frame")
		cover.Size = button.Size
		cover.Position = button.Position
		cover.ZIndex = 2
		cover.Parent = gui
		local hovering, pressing
		const scope = Interfacer.Scope(function()
			hovering = Interact.Hover(button)
			pressing = Interact.Press(button)
		end)
		local left = 0
		button.MouseLeave:Connect(function()
			left += 1
		end)
		const ok, failure = pcall(function()
			renderAt(cover)
			const at = button.AbsolutePosition + Vector2.new(32, 32) + game:GetService("GuiService"):GetGuiInset()
			const outside = at + Vector2.new(0, 120)
			virtualInput:SendMousePosition(outside)
			stepFrames(3)
			for _, sink in { Enum.InputSink.All, Enum.InputSink.Activate } do
				cover.InputSink = sink
				virtualInput:SendMousePosition(at)
				stepFrames(4)
				expect.eq(hovering:Peek(), false, `{sink.Name} cover suppresses Interfacer hover`)
				virtualInput:SendMouseButton(at, Enum.UserInputType.MouseButton1, true)
				stepFrames(3)
				expect.eq(pressing:Peek(), false, `{sink.Name} cover suppresses Interfacer press`)
				virtualInput:SendMouseButton(at, Enum.UserInputType.MouseButton1, false)
				stepFrames(2)
			end
			cover.InputSink = Enum.InputSink.None
			const leftBefore = left
			virtualInput:SendMousePosition(outside)
			stepFrames(3)
			if left == leftBefore then
				waitFramesUntil(function()
					return left > leftBefore
				end, 10)
			end
			virtualInput:SendMousePosition(at)
			stepFrames(2)
			waitFramesUntil(function()
				return hovering:Peek() == true
			end, 20)
			expect.eq(hovering:Peek(), true, "None decoration permits hover")
			virtualInput:SendMouseButton(at, Enum.UserInputType.MouseButton1, true)
			stepFrames(2)
			waitFramesUntil(function()
				return pressing:Peek() == true
			end, 15)
			expect.eq(pressing:Peek(), true, "None decoration permits a press")
			virtualInput:SendMousePosition(outside)
			stepFrames(3)
			virtualInput:SendMouseButton(outside, Enum.UserInputType.MouseButton1, false)
			stepFrames(2)
			waitFramesUntil(function()
				return pressing:Peek() == false
			end, 15)
			expect.eq(pressing:Peek(), false, "release outside the button settles the press")
		end)
		scope:Destroy()
		gui:Destroy()
		if not ok then
			error(failure, 0)
		end
	end)
end

const function fakeSignal()
	const entries: { { Fn: (...any) -> (), Connected: boolean } } = {}
	const sig = {}

	function sig:Connect(fn: (...any) -> ())
		const conn: any = { Fn = fn, Connected = true }
		function conn:Disconnect()
			if not self.Connected then
				return
			end
			self.Connected = false
			const idx = table.find(entries, self)
			if idx ~= nil then
				table.remove(entries, idx)
			end
		end
		table.insert(entries, conn)
		return conn
	end

	function sig:Fire(...: any)
		for _, conn in table.clone(entries) do
			if conn.Connected then
				conn.Fn(...)
			end
		end
	end

	function sig:listeners(): number
		return #entries
	end

	return sig
end

const function fakeGui(cover)
	const gui = {
		InputBegan = fakeSignal(),
		InputChanged = fakeSignal(),
		InputEnded = fakeSignal(),
		Destroying = fakeSignal(),
		Focused = fakeSignal(),
		FocusLost = fakeSignal(),
	}
	const root = {}
	function root:GetGuiObjectsAtPosition()
		return { cover, gui }
	end
	function gui:FindFirstAncestorWhichIsA()
		return if cover then root else nil
	end
	function gui:IsFocused()
		return false
	end
	return gui
end

const function fakeCover()
	return {
		InputSink = SINK_ALL,
		IsA = function()
			return false
		end,
	}
end

test("interact · InputSink controls claiming, descendants, decorative buttons, and nil InputSink", function()
	expect.eq(Interact.Sunk(0, 0, fakeGui()), false, "an object outside a player gui is never sunk")
	const over = fakeCover()
	const under = fakeGui(over)
	over.InputSink = SINK_NONE
	expect.eq(Interact.Sunk(10, 10, under), false, "explicit None does not claim")
	over.InputSink = SINK_ACTIVATE
	expect.eq(Interact.Sunk(10, 10, under), true, "Activate claims the press without a boolean Active flag")
	over.IsDescendantOf = function(_, object)
		return object == under
	end
	expect.eq(Interact.Covered(10, 10, under), false, "the container permits its descendant control")
	over.InputSink = SINK_ALL
	over.IsDescendantOf = function()
		return false
	end
	expect.eq(Interact.Covered(10, 10, under), true, "an unrelated All sink covers the container")
	over.InputSink = SINK_NONE
	over.IsA = function(_, class)
		return class == "GuiButton"
	end
	expect.eq(Interact.Sunk(10, 10, under), false, "a decorative button explicitly permits input")
	over.IsA = function()
		return false
	end
	over.Active = true
	expect.eq(Interact.Sunk(10, 10, under), true, "an Active gui claims with InputSink None")
	expect.eq(Interact.Covered(10, 10, under), true, "and covers a container it isn't inside")

	over.Active = false
	over.InputSink = nil :: any
	expect.eq(Interact.Sunk(10, 10, under), false, "nil InputSink on custom objects is safely treated as unclaimed")
	expect.eq(Interact.Covered(10, 10, under), false, "covered safely handles nil InputSink")

	local sinkReads = 0
	const throwingCover: any = setmetatable({
		Active = false,
		IsA = function()
			return false
		end,
		IsDescendantOf = function()
			return false
		end,
	}, {
		__index = function(_, key: string)
			if key == "InputSink" then
				sinkReads += 1
				error("InputSink is not a valid member")
			end
			return nil
		end,
	})
	const underThrowing = fakeGui(throwingCover)
	expect.eq(Interact.Sunk(10, 10, underThrowing), false, "throwing InputSink falls back to Active = false")
	expect.eq(Interact.Covered(10, 10, underThrowing), false, "covered handles throwing InputSink")
	expect(sinkReads > 0, "InputSink was probed when Active = false")

	const readsBeforeActive = sinkReads
	throwingCover.Active = true
	expect.eq(Interact.Sunk(10, 10, underThrowing), true, "Active = true claims and short-circuits before InputSink")
	expect.eq(Interact.Covered(10, 10, underThrowing), true, "covered honors Active = true without reading InputSink")
	expect.eq(sinkReads, readsBeforeActive, "Active = true skips InputSink lookup")
end)

const function fakeServices()
	const selectionChanged = fakeSignal()
	const menuChanged = fakeSignal()
	const guiService = { MenuIsOpen = false }
	function guiService:GetPropertyChangedSignal(property)
		return if property == "MenuIsOpen" then menuChanged else selectionChanged
	end
	const userInputService = { InputBegan = fakeSignal(), InputEnded = fakeSignal(), FocusedTextBox = nil }
	function userInputService:GetFocusedTextBox()
		return self.FocusedTextBox
	end
	return {
		GuiService = guiService,
		UserInputService = userInputService,
		selectionChanged = selectionChanged,
		menuChanged = menuChanged,
	}
end

const MOUSE_MOVEMENT = Enum.UserInputType.MouseMovement
const MOUSE_BUTTON1 = Enum.UserInputType.MouseButton1
const TOUCH = Enum.UserInputType.Touch
const GAMEPAD1 = Enum.UserInputType.Gamepad1
const KEYBOARD = Enum.UserInputType.Keyboard
const BUTTON_A = Enum.KeyCode.ButtonA
const BUTTON_B = Enum.KeyCode.ButtonB
const KEY_SPACE = Enum.KeyCode.Space
const KEY_RETURN = Enum.KeyCode.Return
const UNKNOWN_KEY = Enum.KeyCode.Unknown

const function fakeInput(kind, keyCode)
	return { UserInputType = kind, KeyCode = keyCode or UNKNOWN_KEY, Position = Vector2.new(5, 5) }
end

test("interact · hover follows the pointer in and out", function()
	const gui = fakeGui()
	const hovering = Interact.Hover(gui)
	expect(hovering:Get() == false, "starts unhovered")

	gui.InputBegan:Fire(fakeInput(MOUSE_MOVEMENT))
	expect(hovering:Get() == true, "the pointer entering hovers")
	gui.InputEnded:Fire(fakeInput(MOUSE_MOVEMENT))
	expect(hovering:Get() == false, "the pointer leaving unhovers")

	const touch = fakeInput(TOUCH)
	gui.InputChanged:Fire(touch)
	expect(hovering:Get() == true, "a touch contact moving over the object hovers")
	gui.InputEnded:Fire(touch)
	expect(hovering:Get() == false, "lifting the touch unhovers")

	gui.InputBegan:Fire(fakeInput(MOUSE_BUTTON1))
	expect(hovering:Get() == false, "a button press is not hover")
	hovering:Destroy()
end)

test("interact · hover drops while an input-claiming gui covers the object", function()
	const cover = fakeCover()
	const gui = fakeGui(cover)
	const hovering = Interact.Hover(gui)

	gui.InputChanged:Fire(fakeInput(MOUSE_MOVEMENT))
	expect(hovering:Get() == false, "an Active gui above claims the pointer")
	cover.InputSink = SINK_NONE
	gui.InputChanged:Fire(fakeInput(MOUSE_MOVEMENT))
	expect(hovering:Get() == true, "the pointer reaches the object once the cover stops sinking input")
	cover.InputSink = SINK_ALL
	gui.InputChanged:Fire(fakeInput(MOUSE_MOVEMENT))
	expect(hovering:Get() == false, "a cover arriving mid-hover drops it on the next move")
	hovering:Destroy()
end)

const function hoverWorld()
	const world = { At = {} }
	const root = { queries = 0 }
	function root:GetGuiObjectsAtPosition(x, y)
		root.queries += 1
		return world.At(x, y)
	end
	local lastInput = MOUSE_MOVEMENT
	world.Root = root
	world.Env = {
		GuiService = { MenuIsOpen = false },
		UserInputService = {
			InputChanged = fakeSignal(),
			InputEnded = fakeSignal(),
			LastInputTypeChanged = fakeSignal(),
			WindowFocusReleased = fakeSignal(),
			GetLastInputType = function()
				return lastInput
			end,
		},
		RunService = { Heartbeat = fakeSignal() },
	}
	function world.Input(kind)
		lastInput = kind
		world.Env.UserInputService.LastInputTypeChanged:Fire(kind)
	end
	function world.Gui(parent)
		const gui = fakeGui()
		gui.MouseEnter = fakeSignal()
		gui.MouseLeave = fakeSignal()
		gui.InputSink = SINK_NONE
		function gui:FindFirstAncestorWhichIsA()
			return root
		end
		function gui:IsA()
			return false
		end
		function gui:IsDescendantOf(other)
			return parent ~= nil and (parent == other or parent:IsDescendantOf(other))
		end
		return gui
	end
	function world.Frame()
		world.Env.RunService.Heartbeat:Fire(1 / 60)
	end
	function world.listening()
		const uis = world.Env.UserInputService
		return world.Env.RunService.Heartbeat:listeners()
			+ uis.InputChanged:listeners()
			+ uis.InputEnded:listeners()
			+ uis.LastInputTypeChanged:listeners()
			+ uis.WindowFocusReleased:listeners()
	end
	return world
end

const function moveAt(x, y)
	const move = fakeInput(MOUSE_MOVEMENT)
	move.Position = Vector2.new(x, y)
	return move
end

test("interact · a menu over a hovered card unhovers it on the next frame, and closing it hovers it again", function()
	const world = hoverWorld()
	const card = world.Gui()
	const row = world.Gui()
	row.InputSink = SINK_ALL
	local menuOpen = false
	world.At = function(x)
		return if menuOpen and x >= 50 then { row, card } else { card }
	end
	const hovering = InteractSeam.HoverWith(card, world.Env)
	expect(world.listening() == 0, "nothing listens globally while nothing is hovered")

	card.InputChanged:Fire(moveAt(60, 10))
	expect(hovering:Get() == true, "the pointer on the card hovers it")
	expect(world.listening() > 0, "and the tracker steps each frame while it is")

	menuOpen = true
	world.Frame()
	expect(hovering:Get() == false, "a menu opening under a still pointer unhovers the card on the next frame")
	menuOpen = false
	world.Frame()
	expect(hovering:Get() == true, "and closing it with the pointer still there hovers it again")

	menuOpen = true
	world.Env.UserInputService.InputChanged:Fire(moveAt(20, 10))
	world.Frame()
	expect(hovering:Get() == true, "on the card's uncovered half it stays hovered")
	world.Env.UserInputService.InputChanged:Fire(moveAt(70, 10))
	world.Frame()
	expect(hovering:Get() == false, "moving onto the menu inside the card's bounds unhovers it")

	world.At = function()
		return {}
	end
	world.Frame()
	expect(hovering:Get() == false, "a scroll or hide that takes the card from under the pointer unhovers it")
	expect(world.listening() == 0, "and the tracker stops once nothing is under the pointer")
	hovering:Destroy()
end)

test("interact · hover asks one hit test per frame, however many objects are hovered", function()
	const world = hoverWorld()
	const outer = world.Gui()
	const inner = world.Gui(outer)
	world.At = function()
		return { inner, outer }
	end
	const outerHover = InteractSeam.HoverWith(outer, world.Env, { Within = true })
	const innerHover = InteractSeam.HoverWith(inner, world.Env)
	outer.InputChanged:Fire(moveAt(5, 5))
	inner.InputChanged:Fire(moveAt(5, 5))
	const before = world.Root.queries
	world.Frame()
	expect(world.Root.queries - before == 1, "two hovered objects, one query a frame")
	expect(outerHover:Get() and innerHover:Get(), "and both are hovered")
	outerHover:Destroy()
	innerHover:Destroy()
	expect(world.listening() == 0, "destroying the last hover disconnects the tracker")
end)

test("interact · with within, only a gui outside the object covers it", function()
	const world = hoverWorld()
	const rowArea = world.Gui()
	const button = world.Gui(rowArea)
	button.InputSink = SINK_ALL
	const panel = world.Gui()
	panel.InputSink = SINK_ALL
	local above = { button, rowArea }
	world.At = function()
		return above
	end
	const prev = InteractSeam.UseHoverServices(world.Env)
	const within = Interact.Hover(rowArea, { Within = true })
	const plain = Interact.Hover(rowArea)
	rowArea.InputChanged:Fire(moveAt(5, 5))
	world.Frame()
	expect(within:Get() == true, "its own button doesn't cover it with within")
	expect(plain:Get() == false, "but does without")
	above = { panel, button, rowArea }
	world.Frame()
	expect(within:Get() == false, "a panel on top covers it either way")
	within:Destroy()
	plain:Destroy()
	InteractSeam.UseHoverServices(prev)
end)

test("interact · hover under a cover joins on enter and lights when the cover goes, the pointer still", function()
	const world = hoverWorld()
	const card = world.Gui()
	const sheet = world.Gui()
	sheet.InputSink = SINK_ALL
	local open = true
	world.At = function()
		return if open then { sheet, card } else { card }
	end
	const hovering = InteractSeam.HoverWith(card, world.Env)
	card.MouseEnter:Fire(5, 5)
	world.Env.UserInputService.InputChanged:Fire(moveAt(5, 5))
	world.Frame()
	expect(hovering:Get() == false, "entering under a sheet doesn't hover")
	open = false
	world.Frame()
	expect(hovering:Get() == true, "the sheet closing does")
	world.Env.GuiService.MenuIsOpen = true
	world.Frame()
	expect(hovering:Get() == false, "nothing is hovered under the Roblox menu")
	world.Env.GuiService.MenuIsOpen = false
	world.Frame()
	expect(hovering:Get() == true)
	card.MouseLeave:Fire(0, 0)
	expect(hovering:Get() == false, "leaving unhovers at once")
	expect(world.listening() == 0)
	hovering:Destroy()
end)

test("interact · the native menu releases touch hover without a mouse position", function()
	const world = hoverWorld()
	const card = world.Gui()
	world.At = function()
		return { card }
	end
	const hovering = InteractSeam.HoverWith(card, world.Env)
	card.InputBegan:Fire(fakeInput(TOUCH))
	expect.eq(hovering:Get(), true)
	world.Env.GuiService.MenuIsOpen = true
	world.Frame()
	expect.eq(hovering:Get(), false, "opening the system menu releases held touch hover")
	expect.eq(world.listening(), 0, "the touch tracker disconnects while the system menu owns input")
	card.InputBegan:Fire(fakeInput(TOUCH))
	expect.eq(hovering:Get(), false, "the system menu keeps fresh touches")
	world.Env.GuiService.MenuIsOpen = false
	card.InputBegan:Fire(fakeInput(TOUCH))
	expect.eq(hovering:Get(), true, "a fresh contact works after the menu closes")
	hovering:Destroy()
end)

test("interact · touch and gamepad leave no hover behind", function()
	const world = hoverWorld()
	const card = world.Gui()
	world.At = function()
		return { card }
	end
	const hovering = InteractSeam.HoverWith(card, world.Env)

	const touch = fakeInput(TOUCH)
	card.InputBegan:Fire(touch)
	expect(hovering:Get() == true, "a touch contact on the card hovers it")
	world.Env.UserInputService.InputEnded:Fire(touch)
	expect(hovering:Get() == false, "lifting it anywhere, not only on the card, unhovers it")
	expect(world.listening() == 0)

	card.InputChanged:Fire(moveAt(5, 5))
	expect(hovering:Get() == true)
	world.Input(TOUCH)
	expect(hovering:Get() == false, "a touch taking over from the mouse unhovers what the mouse hovered")
	world.Input(MOUSE_MOVEMENT)
	card.InputChanged:Fire(moveAt(5, 5))
	world.Input(GAMEPAD1)
	expect(hovering:Get() == false, "and so does a gamepad")
	world.Input(MOUSE_MOVEMENT)
	card.MouseEnter:Fire(5, 5)
	card.InputChanged:Fire(moveAt(5, 5))
	world.Env.UserInputService.WindowFocusReleased:Fire()
	expect(hovering:Get() == false, "and the window losing focus")
	world.Input(TOUCH)
	card.MouseEnter:Fire(5, 5)
	expect(world.listening() == 0, "an enter the engine sends for a tap doesn't start the tracker")
	hovering:Destroy()
end)

test("interact · press holds until that input ends, wherever it is released", function()
	const env = fakeServices()
	const gui = fakeGui()
	const pressed = InteractSeam.PressWith(gui, env)
	const ended = env.UserInputService.InputEnded

	const click = fakeInput(MOUSE_BUTTON1)
	gui.InputBegan:Fire(click)
	expect(pressed:Get() == true, "a mouse press on the object presses it")
	expect(ended:listeners() == 1, "the release is watched while held")

	ended:Fire(fakeInput(TOUCH))
	expect(pressed:Get() == true, "an unrelated input ending does not release")
	ended:Fire(click)
	expect(pressed:Get() == false, "the same input ending anywhere releases")
	expect(ended:listeners() == 0, "the release listener is dropped")

	gui.InputBegan:Fire(fakeInput(MOUSE_MOVEMENT))
	expect(pressed:Get() == false, "pointer movement never presses")
	pressed:Destroy()
end)

test("interact · press follows the first touch only", function()
	const env = fakeServices()
	const gui = fakeGui()
	const pressed = InteractSeam.PressWith(gui, env)

	const first, second = fakeInput(TOUCH), fakeInput(TOUCH)
	gui.InputBegan:Fire(first)
	gui.InputBegan:Fire(second)
	env.UserInputService.InputEnded:Fire(second)
	expect(pressed:Get() == true, "lifting another finger keeps the press")
	env.UserInputService.InputEnded:Fire(first)
	expect(pressed:Get() == false, "lifting the pressing finger releases")
	pressed:Destroy()
end)

test("interact · the native Roblox menu releases contact and keeps activation", function()
	const env = fakeServices()
	const gui = fakeGui()
	const pressed = InteractSeam.PressWith(gui, env)
	const input = fakeInput(MOUSE_BUTTON1)
	gui.InputBegan:Fire(input)
	expect.eq(pressed:Get(), true)
	env.GuiService.MenuIsOpen = true
	env.menuChanged:Fire()
	expect.eq(pressed:Get(), false, "opening the native menu releases an existing contact")
	gui.InputBegan:Fire(fakeInput(MOUSE_BUTTON1))
	expect.eq(pressed:Get(), false, "pointer presses cannot reach the control under the menu")
	env.GuiService.SelectedObject = gui
	env.UserInputService.InputBegan:Fire(fakeInput(GAMEPAD1, BUTTON_A))
	expect.eq(pressed:Get(), false, "the native menu keeps gamepad activation")
	env.GuiService.MenuIsOpen = false
	env.menuChanged:Fire()
	gui.InputBegan:Fire(input)
	expect.eq(pressed:Get(), true, "a new contact works once the menu closes")
	pressed:Destroy()
	expect.eq(env.menuChanged:listeners(), 0, "the native menu is watched only while a contact is held")
end)

test("interact · press activates the selected object via ButtonA and Return, not Space", function()
	const env = fakeServices()
	const gui = fakeGui()
	const pressed = InteractSeam.PressWith(gui, env)

	const buttonA = fakeInput(GAMEPAD1, BUTTON_A)
	env.UserInputService.InputBegan:Fire(buttonA)
	expect(pressed:Get() == false, "ButtonA does nothing unless the object is selected")

	env.GuiService.SelectedObject = gui
	env.UserInputService.InputBegan:Fire(fakeInput(GAMEPAD1, BUTTON_B))
	expect(pressed:Get() == false, "other buttons do not activate")
	env.UserInputService.InputBegan:Fire(buttonA)
	expect(pressed:Get() == true, "ButtonA presses the selected object")
	env.UserInputService.InputEnded:Fire(fakeInput(GAMEPAD1, BUTTON_A))
	expect(pressed:Get() == false, "releasing ButtonA releases, even on a fresh InputObject")

	env.UserInputService.InputBegan:Fire(fakeInput(KEYBOARD, KEY_SPACE))
	expect(pressed:Get() == false, "Space does not press the selected object")

	env.UserInputService.InputBegan:Fire(fakeInput(KEYBOARD, Enum.KeyCode.Return))
	expect(pressed:Get() == true, "Return presses the selected object")
	env.UserInputService.InputEnded:Fire(fakeInput(KEYBOARD, Enum.KeyCode.Return))
	expect(pressed:Get() == false, "releasing Return settles the press")

	env.UserInputService.FocusedTextBox = {}
	env.UserInputService.InputBegan:Fire(buttonA)
	expect(pressed:Get() == false, "while a text box has focus the key is its own, not the selected object's")
	env.UserInputService.FocusedTextBox = nil
	pressed:Destroy()
end)

test("interact · press ignores a press claimed by a gui above", function()
	const env = fakeServices()
	const gui = fakeGui(fakeCover())
	const pressed = InteractSeam.PressWith(gui, env)
	gui.InputBegan:Fire(fakeInput(MOUSE_BUTTON1))
	expect(pressed:Get() == false, "a covered object is not pressed")
	expect(env.UserInputService.InputEnded:listeners() == 0, "and no release is watched")
	pressed:Destroy()
end)

test("interact · selected follows GuiService.SelectedObject", function()
	const env = fakeServices()
	const a, b = fakeGui(), fakeGui()
	env.GuiService.SelectedObject = a
	const aSelected = InteractSeam.SelectedWith(a, env)
	const bSelected = InteractSeam.SelectedWith(b, env)
	expect(aSelected:Get() == true and bSelected:Get() == false, "seeded from the current selection")

	env.GuiService.SelectedObject = b
	env.selectionChanged:Fire()
	expect(aSelected:Get() == false and bSelected:Get() == true, "the selection moves between objects")
	aSelected:Destroy()
	bSelected:Destroy()
end)

test("interact · every press and selection share one engine listener each", function()
	const env = fakeServices()
	const a, b, c = fakeGui(), fakeGui(), fakeGui()
	const presses = {
		InteractSeam.PressWith(a, env),
		InteractSeam.PressWith(b, env),
		InteractSeam.PressWith(c, env),
	}
	const selections = {
		InteractSeam.SelectedWith(a, env),
		InteractSeam.SelectedWith(b, env),
		InteractSeam.SelectedWith(c, env),
	}
	env.GuiService.SelectedObject = b
	env.selectionChanged:Fire()
	env.UserInputService.InputBegan:Fire(fakeInput(GAMEPAD1, BUTTON_A))
	expect(presses[2]:Get() == true, "ButtonA presses the selected object")
	expect(presses[1]:Get() == false and presses[3]:Get() == false, "and nothing else")
	env.UserInputService.InputEnded:Fire(fakeInput(GAMEPAD1, BUTTON_A))

	env.GuiService.SelectedObject = c
	env.selectionChanged:Fire()
	expect(selections[2]:Get() == false and selections[3]:Get() == true, "a selection change flips the two it concerns")
	expect(selections[1]:Get() == false, "one it never touched stays as it was")

	presses[1]:Destroy()
	presses[2]:Destroy()
	env.UserInputService.InputBegan:Fire(fakeInput(GAMEPAD1, BUTTON_A))
	expect(presses[3]:Get() == true, "the listener stays while any press remains")
	env.UserInputService.InputEnded:Fire(fakeInput(GAMEPAD1, BUTTON_A))
	presses[3]:Destroy()
	expect(env.UserInputService.InputBegan:listeners() == 0, "the last press takes the InputBegan listener with it")
	for _, node in selections do
		node:Destroy()
	end
	expect(env.selectionChanged:listeners() == 0, "the last selection takes the SelectedObject listener with it")
end)

test("interact · two states on one object both hear it, and destroying one leaves the rest listening", function()
	const env = fakeServices()
	const gui = fakeGui()
	const first = InteractSeam.PressWith(gui, env)
	const second = InteractSeam.PressWith(gui, env)
	env.GuiService.SelectedObject = gui
	env.UserInputService.InputBegan:Fire(fakeInput(GAMEPAD1, BUTTON_A))
	expect(first:Get() == true and second:Get() == true, "a tooltip's press and the control's both press")
	env.UserInputService.InputEnded:Fire(fakeInput(GAMEPAD1, BUTTON_A))

	const a, b = fakeGui(), fakeGui()
	const aSelected = InteractSeam.SelectedWith(a, env)
	const bSelected = InteractSeam.SelectedWith(b, env)
	const reaction = Interfacer.Effect(function()
		if aSelected:Get() then
			bSelected:Destroy()
		end
	end)
	env.GuiService.SelectedObject = a
	env.selectionChanged:Fire()
	Interfacer.Flush()
	expect(aSelected:Get() == true and bSelected:Peek() == nil, "the selection lands and b's state is gone")
	env.GuiService.SelectedObject = b
	env.selectionChanged:Fire()
	expect(aSelected:Get() == false, "a still hears the selection leave it")
	reaction:Destroy()
	aSelected:Destroy()
	first:Destroy()
	second:Destroy()
end)

test("interact · hover, press and selected on one services table keep separate listeners", function()
	const world = hoverWorld()
	const env = world.Env
	const services = fakeServices()
	env.UserInputService.InputBegan = services.UserInputService.InputBegan
	env.UserInputService.GetFocusedTextBox = function()
		return nil
	end
	env.GuiService.GetPropertyChangedSignal = services.GuiService.GetPropertyChangedSignal
	const card = world.Gui()
	world.At = function()
		return { card }
	end
	const hovering = InteractSeam.HoverWith(card, env)
	const pressed = InteractSeam.PressWith(card, env)
	const isSelected = InteractSeam.SelectedWith(card, env)
	card.InputChanged:Fire(moveAt(5, 5))
	expect(hovering:Get() == true and world.listening() > 0, "the hover tracker runs")
	expect(env.UserInputService.InputBegan:listeners() > 0, "beside the activate listener")
	expect(services.selectionChanged:listeners() > 0, "and the selection listener")

	pressed:Destroy()
	expect(env.UserInputService.InputBegan:listeners() == 0, "dropping the press drops only the activate listener")
	expect(world.listening() > 0 and hovering:Get() == true, "the hover goes on")
	isSelected:Destroy()
	expect(services.selectionChanged:listeners() == 0, "dropping the selection drops its listener")
	hovering:Destroy()
	expect(world.listening() == 0, "and the last hover stops the tracker")
end)

test("interact · the hit test is asked once per input per point", function()
	local queries = 0
	const root = {}
	function root:GetGuiObjectsAtPosition()
		queries += 1
		return {}
	end
	const function guiUnder()
		const gui = fakeGui()
		function gui:FindFirstAncestorWhichIsA()
			return root
		end
		return gui
	end
	const outer, inner = guiUnder(), guiUnder()
	const outerHover = Interact.Hover(outer)
	const innerHover = Interact.Hover(inner)

	const move = fakeInput(MOUSE_MOVEMENT)
	move.Position = Vector2.new(5, 5)
	outer.InputChanged:Fire(move)
	inner.InputChanged:Fire(move)
	outer.InputChanged:Fire(move)
	expect(queries == 1, "three moves over nested objects at one point ask once")
	expect(outerHover:Get() == true and innerHover:Get() == true, "and both hover")

	move.Position = Vector2.new(6, 5)
	outer.InputChanged:Fire(move)
	expect(queries == 2, "a new point asks again")
	const another = fakeInput(MOUSE_MOVEMENT)
	another.Position = Vector2.new(6, 5)
	outer.InputChanged:Fire(another)
	expect(queries == 3, "and so does another input at the same point")
	outerHover:Destroy()
	innerHover:Destroy()
end)

test("interact · focused seeds from IsFocused and follows focus events", function()
	const box = fakeGui()
	function box:IsFocused()
		return true
	end
	const isFocused = Interact.Focused(box)
	expect(isFocused:Get() == true, "seeded from IsFocused")

	box.FocusLost:Fire(false)
	expect(isFocused:Get() == false, "FocusLost clears it")
	box.Focused:Fire()
	expect(isFocused:Get() == true, "Focused sets it")
	isFocused:Destroy()
end)

test("interact · states disconnect and destroy cleanly with their scope or their object", function()
	const env = fakeServices()
	const gui = fakeGui()
	const function listening()
		local count = env.UserInputService.InputBegan:listeners()
			+ env.UserInputService.InputEnded:listeners()
			+ env.selectionChanged:listeners()
		for _, name in { "InputBegan", "InputChanged", "InputEnded", "Destroying", "Focused", "FocusLost" } do
			count += gui[name]:listeners()
		end
		return count
	end

	local h, p, s, f
	const scope = Interfacer.Scope(function()
		h = Interact.Hover(gui)
		p = InteractSeam.PressWith(gui, env)
		s = InteractSeam.SelectedWith(gui, env)
		f = Interact.Focused(gui)
	end)
	gui.InputBegan:Fire(fakeInput(MOUSE_BUTTON1))
	expect(listening() > 0, "the states listen while their scope lives")
	scope:Destroy()
	expect(listening() == 0, "destroying the scope disconnects every listener, including a held press")
	expect(
		h:Peek() == nil and p:Peek() == nil and s:Peek() == nil and f:Peek() == nil,
		"scope cleanup destroys state nodes"
	)

	const hovering = Interact.Hover(gui)
	gui.InputBegan:Fire(fakeInput(MOUSE_MOVEMENT))
	expect(hovering:Get() == true, "an unowned state works too")
	gui.Destroying:Fire()
	expect(hovering:Get() == false, "destroying the object settles the state")
	expect(listening() == 0, "and disconnects it")
	hovering:Destroy()
end)

test("interact · Testing.reset clears overrides and active registries", function()
	const world = hoverWorld()
	InteractSeam.UseHoverServices(world.Env)
	const card = world.Gui()
	const hovering = Interact.Hover(card)
	card.InputBegan:Fire(moveAt(5, 5))
	Testing.Reset()
	expect.eq(hovering:Get(), false)
	hovering:Destroy()
end)

if not IS_ROBLOX then
	sert.model(
		"interact · hover, press, selected, focused, sunk and covered match geometric hit-testing and multi-touch isolation",
		{
			init = function()
				return {
					pointerTarget = 0,
					overlayActive = false,
					activeTouchSlot = { [1] = nil :: number?, [2] = nil :: number? },
					heldTouchHover = { [1] = nil :: number?, [2] = nil :: number? },
					heldPress = { [1] = nil :: string?, [2] = nil :: string? },
					selectedIdx = nil :: number?,
					MenuOpen = false,
					Focused = { false, false },
				}
			end,
			setup = function()
				const simEnv = sert.env.new({
					isClient = true,
					isStudio = true,
					signalBehavior = "Immediate",
					datatypes = Compat,
				})
				const services = simEnv.services
				const input = simEnv:input()
				const screen = simEnv.Instance.new("ScreenGui")
				screen.Parent = simEnv.LocalPlayer.PlayerGui

				const overlay = simEnv.Instance.new("Frame")
				overlay.Position = UDim2.fromOffset(0, 0)
				overlay.Size = UDim2.fromOffset(300, 100)
				overlay.InputSink = SINK_NONE
				overlay.ZIndex = 3
				overlay.Parent = screen

				const g1 = simEnv.Instance.new("TextBox")
				g1.Position = UDim2.fromOffset(20, 20)
				g1.Size = UDim2.fromOffset(80, 60)
				g1.InputSink = SINK_ACTIVATE
				g1.ZIndex = 2
				g1.Parent = screen

				const g2 = simEnv.Instance.new("TextBox")
				g2.Position = UDim2.fromOffset(140, 20)
				g2.Size = UDim2.fromOffset(80, 60)
				g2.InputSink = SINK_ACTIVATE
				g2.ZIndex = 2
				g2.Parent = screen

				const guis = { g1, g2 }
				const positions = {
					[0] = Vector2.new(260, 50),
					[1] = Vector2.new(60, 50),
					[2] = Vector2.new(180, 50),
				}
				input:move(positions[0])

				const prevHoverServices = InteractSeam.UseHoverServices(services)
				const hovered = {}
				const pressed = {}
				const selected = {}
				const focused = {}
				const scope = Interfacer.Scope(function()
					for i, gui in guis do
						hovered[i] = InteractSeam.HoverWith(gui, services)
						pressed[i] = InteractSeam.PressWith(gui, services)
						selected[i] = InteractSeam.SelectedWith(gui, services)
						focused[i] = Interact.Focused(gui)
					end
				end)
				return {
					simEnv = simEnv,
					services = services,
					Input = input,
					screen = screen,
					Overlay = overlay,
					guis = guis,
					positions = positions,
					pointerTarget = 0,
					activeTouches = {} :: { [number]: any },
					hovered = hovered,
					Pressed = pressed,
					Selected = selected,
					Focused = focused,
					Scope = scope,
					prevHoverServices = prevHoverServices,
				}
			end,
			teardown = function(sut)
				sut.services.GuiService.MenuIsOpen = false
				sut.services.GuiService.SelectedObject = nil
				InteractSeam.UseHoverServices(sut.prevHoverServices)
				sut.Scope:Destroy()
				sut.screen:Destroy()
				sut.simEnv:shutdown()
			end,
			commands = {
				Hover = {
					weight = 3,
					gen = function(_state, g)
						return g:int(0, 2)
					end,
					run = function(sut, target)
						const pos = sut.positions[target]
						const inset = sut.services.GuiService:GetGuiInset()
						sut.Input:move(pos)
						if sut.pointerTarget ~= 0 and sut.pointerTarget ~= target then
							sut.guis[sut.pointerTarget].MouseLeave:Fire(pos.X + inset.X, pos.Y + inset.Y)
						end
						if target ~= 0 then
							sut.guis[target].MouseEnter:Fire(pos.X + inset.X, pos.Y + inset.Y)
						end
						sut.pointerTarget = target
						sut.simEnv:step(1 / 60)
					end,
					next = function(state, target)
						state.pointerTarget = target
					end,
				},
				ToggleOverlay = {
					weight = 2,
					gen = function(_state, g)
						return g:bool()
					end,
					run = function(sut, active)
						sut.Overlay.InputSink = if active then SINK_ALL else SINK_NONE
						sut.simEnv:step(1 / 60)
					end,
					next = function(state, active)
						state.overlayActive = active
					end,
				},
				TouchPress = {
					weight = 3,
					gen = function(_state, g)
						return { idx = g:int(1, 2), Slot = g:int(1, 2) }
					end,
					run = function(sut, arg)
						if sut.activeTouches[arg.Slot] ~= nil then
							return
						end
						const pos = sut.positions[arg.idx]
						const t = { UserInputType = TOUCH, KeyCode = UNKNOWN_KEY, Position = pos }
						sut.activeTouches[arg.Slot] = t
						sut.guis[arg.idx].InputBegan:Fire(t)
					end,
					next = function(state, arg)
						if state.activeTouchSlot[arg.Slot] ~= nil then
							return
						end
						state.activeTouchSlot[arg.Slot] = arg.idx
						if not state.MenuOpen and not state.overlayActive then
							if state.heldTouchHover[arg.idx] == nil then
								state.heldTouchHover[arg.idx] = arg.Slot
							end
							if state.heldPress[arg.idx] == nil then
								state.heldPress[arg.idx] = `touch{arg.Slot}`
							end
						end
					end,
				},
				TouchRelease = {
					weight = 3,
					gen = function(_state, g)
						return g:int(1, 2)
					end,
					run = function(sut, slot)
						const t = sut.activeTouches[slot]
						if t == nil then
							return
						end
						sut.activeTouches[slot] = nil
						sut.services.UserInputService.InputEnded:Fire(t)
						sut.simEnv:step(1 / 60)
					end,
					next = function(state, slot)
						if state.activeTouchSlot[slot] == nil then
							return
						end
						state.activeTouchSlot[slot] = nil
						for i = 1, 2 do
							if state.heldTouchHover[i] == slot then
								state.heldTouchHover[i] = nil
							end
							if state.heldPress[i] == `touch{slot}` then
								state.heldPress[i] = nil
							end
						end
					end,
				},
				mouseDown = {
					weight = 3,
					gen = function(_state, g)
						return g:int(1, 2)
					end,
					run = function(sut, idx)
						const pos = sut.positions[idx]
						sut.guis[idx].InputBegan:Fire({
							UserInputType = MOUSE_BUTTON1,
							KeyCode = UNKNOWN_KEY,
							Position = pos,
						})
					end,
					next = function(state, idx)
						if not state.MenuOpen and not state.overlayActive and state.heldPress[idx] == nil then
							state.heldPress[idx] = "mouse"
						end
					end,
				},
				mouseUp = {
					weight = 3,
					run = function(sut)
						sut.services.UserInputService.InputEnded:Fire(fakeInput(MOUSE_BUTTON1))
					end,
					next = function(state)
						for i = 1, 2 do
							if state.heldPress[i] == "mouse" then
								state.heldPress[i] = nil
							end
						end
					end,
				},
				select = {
					weight = 3,
					gen = function(_state, g)
						return g:int(0, 2)
					end,
					run = function(sut, idx)
						sut.services.GuiService.SelectedObject = if idx == 0 then nil else sut.guis[idx]
					end,
					next = function(state, idx)
						state.selectedIdx = if idx == 0 then nil else idx
					end,
				},
				gamepadDown = {
					weight = 2,
					run = function(sut)
						sut.services.UserInputService.InputBegan:Fire(fakeInput(GAMEPAD1, BUTTON_A))
					end,
					next = function(state)
						const idx = state.selectedIdx
						if not state.MenuOpen and idx ~= nil and state.heldPress[idx] == nil then
							state.heldPress[idx] = "gamepad"
						end
					end,
				},
				gamepadUp = {
					weight = 2,
					run = function(sut)
						sut.services.UserInputService.InputEnded:Fire(fakeInput(GAMEPAD1, BUTTON_A))
					end,
					next = function(state)
						for i = 1, 2 do
							if state.heldPress[i] == "gamepad" then
								state.heldPress[i] = nil
							end
						end
					end,
				},
				menu = {
					weight = 2,
					gen = function(_state, g)
						return g:bool()
					end,
					run = function(sut, open)
						sut.services.GuiService.MenuIsOpen = open
						sut.simEnv:step(1 / 60)
					end,
					next = function(state, open)
						state.MenuOpen = open
						if open then
							state.heldPress = { nil, nil }
							state.heldTouchHover = { nil, nil }
						end
					end,
				},
				Focus = {
					weight = 2,
					gen = function(_state, g)
						return { idx = g:int(1, 2), gain = g:bool() }
					end,
					run = function(sut, arg)
						if arg.gain then
							sut.guis[arg.idx].Focused:Fire()
						else
							sut.guis[arg.idx].FocusLost:Fire()
						end
					end,
					next = function(state, arg)
						state.Focused[arg.idx] = arg.gain
					end,
				},
			},
			invariants = {
				neverPressedWhileMenuOpen = function(state, sut)
					expect(
						not (state.MenuOpen and (sut.Pressed[1]:Peek() or sut.Pressed[2]:Peek())),
						"never pressed while menu is open"
					)
				end,
				neverHoveredWhileMenuOpen = function(state, sut)
					expect(
						not (state.MenuOpen and (sut.hovered[1]:Peek() or sut.hovered[2]:Peek())),
						"never hovered while menu is open"
					)
				end,
				neverPointerHoveredWhileOverlaySinks = function(state, sut)
					const violated = state.overlayActive
						and (
							(state.heldTouchHover[1] == nil and sut.hovered[1]:Peek())
							or (state.heldTouchHover[2] == nil and sut.hovered[2]:Peek())
						)
					expect(not violated, "never pointer-hovered while overlay sinks input")
				end,
				hoverAndGeometryMatchReference = function(state, sut)
					const ptr = sut.positions[state.pointerTarget]
					const expectedClaimed = state.MenuOpen or state.overlayActive
					for i = 1, 2 do
						const center = sut.positions[i]
						sert.eq(
							Interact.PointIn(ptr.X, ptr.Y, sut.guis[i]),
							state.pointerTarget == i,
							`pointIn[{i}] at pointer`
						)
						sert.eq(Interact.Sunk(center.X, center.Y, sut.guis[i]), expectedClaimed, `sunk[{i}] at center`)
						sert.eq(
							Interact.Covered(center.X, center.Y, sut.guis[i]),
							expectedClaimed,
							`covered[{i}] at center`
						)
						const expectedHover = not state.MenuOpen
							and (
								state.heldTouchHover[i] ~= nil or (state.pointerTarget == i and not state.overlayActive)
							)
						sert.eq(sut.hovered[i]:Peek(), expectedHover, `hovered[{i}]`)
					end
				end,
				pressedMatchesActive = function(state, sut)
					for i = 1, 2 do
						sert.eq(sut.Pressed[i]:Peek(), state.heldPress[i] ~= nil, `pressed[{i}]`)
					end
				end,
				selectedMatchesGuiService = function(state, sut)
					for i = 1, 2 do
						sert.eq(sut.Selected[i]:Peek(), state.selectedIdx == i, `selected[{i}]`)
					end
				end,
				focusedMatchesTextBox = function(state, sut)
					for i = 1, 2 do
						sert.eq(sut.Focused[i]:Peek(), state.Focused[i], `focused[{i}]`)
					end
				end,
			},
		},
		{
			runs = 120,
			size = 16,
			length = 16,
			exhaustive = { size = 2 },
		}
	)
end

ptest("interact · selected and focused mirror a real player gui", function()
	const GuiService = game:GetService("GuiService")
	const player = game:GetService("Players").LocalPlayer
	const gui = Interfacer.New("ScreenGui")({ DisplayOrder = 1000, Parent = player:WaitForChild("PlayerGui") })
	const button = Interfacer.New("TextButton")({ Parent = gui, Size = UDim2.fromOffset(100, 40), Selectable = true })
	const box =
		Interfacer.New("TextBox")({ Parent = gui, Position = UDim2.fromOffset(0, 60), Size = UDim2.fromOffset(100, 40) })
	const isSelected = Interact.Selected(button)
	const isFocused = Interact.Focused(box)

	GuiService.SelectedObject = button
	stepEnv()
	expect(isSelected:Get() == true, "selecting the button sets selected")
	GuiService.SelectedObject = nil
	stepEnv()
	expect(isSelected:Get() == false, "clearing the selection clears it")

	box:CaptureFocus()
	stepEnv()
	expect(isFocused:Get() == true, "capturing focus sets focused")
	box:ReleaseFocus()
	stepEnv()
	expect(isFocused:Get() == false, "releasing focus clears it")

	isSelected:Destroy()
	isFocused:Destroy()
	gui:Destroy()
end)

test("interact · press, selected and focused on a sert.env engine", function()
	const simEnv = sert.env.new({
		isClient = true,
		isStudio = true,
		signalBehavior = "Immediate",
		datatypes = Compat,
	})
	const services = simEnv.services
	const gui = simEnv.Instance.new("ScreenGui")
	const button = simEnv.Instance.new("TextButton")
	button.Parent = gui
	const box = simEnv.Instance.new("TextBox")
	box.Parent = gui
	local pressed, isSelected, isFocused
	const scope = Interfacer.Scope(function()
		pressed = InteractSeam.PressWith(button, services)
		isSelected = InteractSeam.SelectedWith(button, services)
		isFocused = Interact.Focused(box)
	end)
	const click = fakeInput(MOUSE_BUTTON1)
	button.InputBegan:Fire(click)
	services.GuiService.SelectedObject = button
	box:CaptureFocus()
	stepEnv(simEnv)
	expect(pressed:Get() and isSelected:Get() and isFocused:Get(), "a click, the selection and focus each land")
	services.UserInputService.InputEnded:Fire(click)
	services.GuiService.SelectedObject = nil
	box:ReleaseFocus()
	stepEnv(simEnv)
	expect(not pressed:Get() and not isSelected:Get() and not isFocused:Get(), "and each ends")
	scope:Destroy()
	gui:Destroy()
	simEnv:shutdown()
end)

test("interact · sunk, covered, hover and press with PlayerGui hit testing and engine:input()", function()
	const simEnv = sert.env.new({
		isClient = true,
		isStudio = true,
		signalBehavior = "Immediate",
		datatypes = Compat,
	})
	const services = simEnv.services
	const playerGui = simEnv.LocalPlayer.PlayerGui
	const input = simEnv:input()

	const gui = simEnv.Instance.new("ScreenGui")
	gui.Parent = playerGui
	const over = simEnv.Instance.new("Frame")
	over.Parent = gui
	over.Position = UDim2.fromOffset(20, 20)
	over.Size = UDim2.fromOffset(100, 60)
	over.InputSink = SINK_ALL
	over.ZIndex = 3
	const button = simEnv.Instance.new("TextButton")
	button.Parent = gui
	button.Position = UDim2.fromOffset(20, 20)
	button.Size = UDim2.fromOffset(100, 60)
	button.InputSink = SINK_ACTIVATE
	button.ZIndex = 2
	const under = simEnv.Instance.new("Frame")
	under.Parent = gui
	under.Position = UDim2.fromOffset(20, 20)
	under.Size = UDim2.fromOffset(100, 60)
	under.ZIndex = 1

	const prevHover = InteractSeam.UseHoverServices(services)
	const x, y = 50, 40
	expect.eq(Interact.Sunk(x, y, button), true, "All overlay above sinks the button")
	expect.eq(Interact.Covered(x, y, under), true, "All overlay above covers the container")

	over.InputSink = SINK_NONE
	expect.eq(Interact.Sunk(x, y, button), false, "None overlay permits the underlying button")
	expect.eq(Interact.Sunk(x, y, under), true, "button with Activate above under sinks the point for under")
	expect.eq(Interact.Covered(x, y, button), false, "topmost active button is not covered when overlay is None")

	local hovering, pressed
	const scope = Interfacer.Scope(function()
		hovering = Interact.Hover(button)
		pressed = InteractSeam.PressWith(button, services)
	end)

	const inset = services.GuiService:GetGuiInset()
	input:move(Vector2.new(x, y))
	button.MouseEnter:Fire(x + inset.X, y + inset.Y)
	simEnv:step(1 / 60)
	expect.eq(hovering:Get(), true, "pointer over uncovered button hovers it")

	over.InputSink = SINK_ALL
	simEnv:step(1 / 60)
	expect.eq(hovering:Get(), false, "overlay claiming input unhovers button on next frame")

	over.InputSink = SINK_NONE
	simEnv:step(1 / 60)
	expect.eq(hovering:Get(), true, "clearing overlay input sink restores hover")

	input:move(Vector2.new(300, 300))
	button.MouseLeave:Fire(300 + inset.X, 300 + inset.Y)
	simEnv:step(1 / 60)
	expect.eq(hovering:Get(), false, "leaving button bounds drops hover")

	services.GuiService.SelectedObject = button
	input:press(KEY_RETURN)
	expect.eq(pressed:Get(), true, "engine:input():press(Return) activates selected button")
	input:release(KEY_RETURN)
	expect.eq(pressed:Get(), false, "engine:input():release(Return) settles press")

	local clicks = 0
	button.Activated:Connect(function()
		clicks += 1
	end)
	input:click(button)
	expect.eq(clicks, 1, "engine:input():click dispatches Activated on button")

	services.GuiService.SelectedObject = nil
	InteractSeam.UseHoverServices(prevHover)
	scope:Destroy()
	gui:Destroy()
	simEnv:shutdown()
end)

test("interact · multi-touch hover isolation and nil-services press/selected fallback", function()
	const gui = fakeGui()
	const hovering = Interact.Hover(gui)
	const touch1 = fakeInput(TOUCH)
	const touch2 = fakeInput(TOUCH)
	gui.InputBegan:Fire(touch1)
	expect(hovering:Get() == true, "first touch hovers")
	gui.InputEnded:Fire(touch2)
	expect(hovering:Get() == true, "unrelated second touch ending does not drop first touch's hover")
	gui.InputEnded:Fire(touch1)
	expect(hovering:Get() == false, "primary touch ending drops hover")
	hovering:Destroy()

	const btn = fakeGui()
	const pressed = InteractSeam.PressWith(btn :: any, nil)
	const sel = InteractSeam.SelectedWith(btn :: any, nil)
	expect(pressed:Get() == false and sel:Get() == false, "nil services start false")
	const tap = fakeInput(TOUCH)
	btn.InputBegan:Fire(tap)
	expect(pressed:Get() == true, "press without services tracks object.InputBegan")
	btn.InputEnded:Fire(tap)
	expect(pressed:Get() == false, "press without services releases on object.InputEnded")
	pressed:Destroy()
	sel:Destroy()
end)

test("interact · LayerCollector / PluginGui fallback isolates dock widget cursor from ScreenGui viewport", function()
	local cursor = Vector2.new(25, 35)
	const over = {
		Active = false,
		InputSink = SINK_NONE,
		IsA = function()
			return false
		end,
		IsDescendantOf = function()
			return false
		end,
	}
	const gui: any = {
		Active = true,
		InputSink = SINK_ACTIVATE,
		InputBegan = fakeSignal(),
		InputChanged = fakeSignal(),
		InputEnded = fakeSignal(),
		MouseEnter = fakeSignal(),
		MouseLeave = fakeSignal(),
		Destroying = fakeSignal(),
	}
	const dockWidget = {
		WindowFocusReleased = fakeSignal(),
		IsA = function(_, className: string)
			return className == "PluginGui" or className == "LayerCollector"
		end,
		GetRelativeMousePosition = function()
			return cursor
		end,
		GetGuiObjectsAtPosition = function(_, x: number, y: number)
			if (x == 25 and y == 35) or (x == 400 and y == 500) then
				return { over, gui }
			end
			return {}
		end,
	}
	function gui:FindFirstAncestorWhichIsA(className: string)
		if className == "BasePlayerGui" then
			return nil
		elseif className == "LayerCollector" then
			return dockWidget
		end
		return nil
	end
	expect.eq(Interact.Sunk(25, 35, gui), false, "uncovered dock widget control is not sunk")
	over.InputSink = SINK_ALL
	expect.eq(Interact.Sunk(25, 35, gui), true, "LayerCollector fallback detects claiming overlay in dock widget")
	over.InputSink = SINK_NONE

	const screenBtn: any = {
		Active = true,
		InputSink = SINK_ACTIVATE,
		InputBegan = fakeSignal(),
		InputChanged = fakeSignal(),
		InputEnded = fakeSignal(),
		MouseEnter = fakeSignal(),
		MouseLeave = fakeSignal(),
		Destroying = fakeSignal(),
	}
	const playerGui = {
		IsA = function(_, className: string)
			return className == "BasePlayerGui"
		end,
		GetGuiObjectsAtPosition = function(_, x: number, y: number)
			if x == 400 and y == 500 then
				return { screenBtn }
			end
			return {}
		end,
	}
	function screenBtn:FindFirstAncestorWhichIsA(className: string)
		return if className == "BasePlayerGui" then playerGui else nil
	end

	const heartbeat = fakeSignal()
	const services = {
		GuiService = {
			MenuIsOpen = false,
			GetGuiInset = function()
				return Vector2.new(0, 0)
			end,
		},
		UserInputService = {
			InputChanged = fakeSignal(),
			InputEnded = fakeSignal(),
			LastInputTypeChanged = fakeSignal(),
			WindowFocusReleased = fakeSignal(),
			GetLastInputType = function()
				return Enum.UserInputType.MouseMovement
			end,
			GetMouseLocation = function()
				return Vector2.new(400, 500)
			end,
		},
		RunService = { Heartbeat = heartbeat },
	}
	const hovering = InteractSeam.HoverWith(gui, services)
	const screenHovering = InteractSeam.HoverWith(screenBtn, services)

	gui.MouseEnter:Fire()
	gui.InputChanged:Fire({
		UserInputType = Enum.UserInputType.MouseMovement,
		Position = Vector2.new(25, 35),
	} :: any)
	screenBtn.MouseEnter:Fire()
	heartbeat:Fire()
	expect.eq(
		hovering:Get(),
		true,
		"PluginGui MouseEnter + GetRelativeMousePosition enables hover without BasePlayerGui"
	)
	expect.eq(
		screenHovering:Get(),
		true,
		"PluginGui local cursor does not contaminate concurrent ScreenGui viewport hit-testing"
	)

	over.InputSink = SINK_ALL
	heartbeat:Fire()
	expect.eq(hovering:Get(), false, "modal claiming input inside PluginGui clears hover")
	expect.eq(screenHovering:Get(), true, "PluginGui modal does not affect ScreenGui hover")

	over.InputSink = SINK_NONE
	heartbeat:Fire()
	expect.eq(hovering:Get(), true, "PluginGui hover returns once modal clears")

	cursor = nil :: any
	heartbeat:Fire()
	expect.eq(hovering:Get(), false, "nil PluginGui cursor clears active hover without falling back to viewport coords")

	cursor = Vector2.new(25, 35)
	heartbeat:Fire()
	expect.eq(hovering:Get(), true, "PluginGui hover resumes when cursor returns")

	expect.eq(dockWidget.WindowFocusReleased:listeners(), 1, "active PluginGui hover listens for WindowFocusReleased")
	dockWidget.WindowFocusReleased:Fire()
	expect.eq(hovering:Get(), false, "PluginGui WindowFocusReleased clears that PluginGui's hover")
	expect.eq(screenHovering:Get(), true, "PluginGui WindowFocusReleased leaves ScreenGui hover untouched")
	expect.eq(dockWidget.WindowFocusReleased:listeners(), 0, "WindowFocusReleased listener disconnects on leave")

	cursor = Vector2.new(25, 35)
	gui.MouseEnter:Fire()
	heartbeat:Fire()
	expect.eq(hovering:Get(), true, "re-entering PluginGui restores hover")

	cursor = Vector2.new(200, 200)
	heartbeat:Fire()
	expect.eq(hovering:Get(), false, "moving outside PluginGui control leaves tracker")
	hovering:Destroy()
	screenHovering:Destroy()
end)

test("interact · BillboardGui / SurfaceGuiBase excluded and dynamic root reparenting tracks focus", function()
	for _, className in { "BillboardGui", "SurfaceGuiBase" } do
		const over = {
			Active = true,
			InputSink = SINK_ALL,
			IsA = function()
				return false
			end,
			IsDescendantOf = function()
				return false
			end,
		}
		const worldRoot = {
			IsA = function(_, c: string)
				return c == "LayerCollector" or c == className
			end,
			GetGuiObjectsAtPosition = function()
				return { over }
			end,
		}
		const playerGui = {
			IsA = function(_, c: string)
				return c == "BasePlayerGui"
			end,
			GetGuiObjectsAtPosition = function()
				return { over }
			end,
		}
		const gui: any = {
			FindFirstAncestorWhichIsA = function(_, c: string)
				if c == "LayerCollector" then
					return worldRoot
				elseif c == "BasePlayerGui" then
					return playerGui
				end
				return nil
			end,
		}
		expect.eq(Interact.Sunk(10, 10, gui), false, `{className} is excluded from 2D LayerCollector hit-testing`)
	end

	const cursorA = Vector2.new(10, 10)
	const cursorB = Vector2.new(20, 20)
	local activeRoot: any = nil
	const btn: any = {
		Active = true,
		InputSink = SINK_ACTIVATE,
		InputBegan = fakeSignal(),
		InputChanged = fakeSignal(),
		InputEnded = fakeSignal(),
		MouseEnter = fakeSignal(),
		MouseLeave = fakeSignal(),
		Destroying = fakeSignal(),
	}
	const dockA = {
		WindowFocusReleased = fakeSignal(),
		IsA = function(_, c: string)
			return c == "PluginGui" or c == "LayerCollector"
		end,
		GetRelativeMousePosition = function()
			return cursorA
		end,
		GetGuiObjectsAtPosition = function(_, x: number, y: number)
			return if x == 10 and y == 10 then { btn } else {}
		end,
	}
	const dockB = {
		WindowFocusReleased = fakeSignal(),
		IsA = function(_, c: string)
			return c == "PluginGui" or c == "LayerCollector"
		end,
		GetRelativeMousePosition = function()
			return cursorB
		end,
		GetGuiObjectsAtPosition = function(_, x: number, y: number)
			return if x == 20 and y == 20 then { btn } else {}
		end,
	}
	activeRoot = dockA
	function btn:FindFirstAncestorWhichIsA(c: string)
		return if c == "LayerCollector" then activeRoot else nil
	end

	const heartbeat = fakeSignal()
	const services = {
		GuiService = { MenuIsOpen = false },
		UserInputService = {
			InputChanged = fakeSignal(),
			InputEnded = fakeSignal(),
			LastInputTypeChanged = fakeSignal(),
			WindowFocusReleased = fakeSignal(),
			GetLastInputType = function()
				return Enum.UserInputType.MouseMovement
			end,
		},
		RunService = { Heartbeat = heartbeat },
	}
	const hovering = InteractSeam.HoverWith(btn, services)
	btn.MouseEnter:Fire()
	heartbeat:Fire()
	expect.eq(hovering:Get(), true, "hover starts inside dockA")
	expect.eq(dockA.WindowFocusReleased:listeners(), 1, "dockA focus listener attached")

	activeRoot = dockB
	heartbeat:Fire()
	expect.eq(hovering:Get(), true, "reparenting from dockA to dockB re-queries dockB")
	expect.eq(dockA.WindowFocusReleased:listeners(), 0, "dockA focus listener detached on reparent")
	expect.eq(dockB.WindowFocusReleased:listeners(), 1, "dockB focus listener attached on reparent")

	activeRoot = nil
	heartbeat:Fire()
	expect.eq(hovering:Get(), false, "reparenting out to nil leaves tracker and clears hover")
	expect.eq(dockB.WindowFocusReleased:listeners(), 0, "dockB focus listener detached after leave")
	hovering:Destroy()
end)

test("interact · MouseEnter seeds inset-adjusted cursor coordinates on an idle tracker", function()
	const world = hoverWorld()
	const card = world.Gui()
	local queriedX, queriedY = nil, nil
	local mouseLocation = Vector2.new(999, 999)
	world.Env.GuiService.GetGuiInset = function()
		return Vector2.new(10, 60)
	end
	world.Env.UserInputService.GetMouseLocation = function()
		return mouseLocation
	end
	world.At = function(x, y)
		queriedX, queriedY = x, y
		return if x == 5 and y == 5 then { card } else {}
	end

	const hovering = InteractSeam.HoverWith(card, world.Env)
	card.MouseEnter:Fire(15, 65)
	world.Frame()
	expect.eq(queriedX, 5, "MouseEnter x subtracts gui inset when seeding idle tracker")
	expect.eq(queriedY, 5, "MouseEnter y subtracts gui inset when seeding idle tracker")
	expect.eq(hovering:Get(), true, "MouseEnter coordinates hover without waiting for GetMouseLocation")

	card.MouseLeave:Fire()
	expect.eq(hovering:Get(), false, "MouseLeave clears hover and drops tracker")

	queriedX, queriedY = nil, nil
	mouseLocation = Vector2.new(15, 65)
	card.MouseEnter:Fire()
	world.Frame()
	expect.eq(queriedX, 5, "nil MouseEnter x falls back to GetMouseLocation minus gui inset")
	expect.eq(queriedY, 5, "nil MouseEnter y falls back to GetMouseLocation minus gui inset")
	expect.eq(hovering:Get(), true, "fallback GetMouseLocation hovers on nil MouseEnter coordinates")
	hovering:Destroy()
end)

test(
	"interact · PluginGui stays active during MenuIsOpen and 3D collectors survive Heartbeat until MenuIsOpen or MouseLeave",
	function()
		const world = hoverWorld()
		const pluginRoot = {
			WindowFocusReleased = fakeSignal(),
			IsA = function(_, c)
				return c == "PluginGui"
			end,
			GetRelativeMousePosition = function()
				return Vector2.new(10, 10)
			end,
			GetGuiObjectsAtPosition = function()
				return {}
			end,
		}
		const pluginBtn = fakeGui()
		pluginBtn.MouseEnter = fakeSignal()
		pluginBtn.MouseLeave = fakeSignal()
		function pluginBtn:IsA()
			return false
		end
		function pluginBtn:FindFirstAncestorWhichIsA(cls)
			return if cls == "LayerCollector" or cls == "PluginGui" then pluginRoot else nil
		end
		pluginRoot.GetGuiObjectsAtPosition = function()
			return { pluginBtn }
		end

		const services: any = world.Env
		const baseServices = fakeServices()
		services.UserInputService.InputBegan = baseServices.UserInputService.InputBegan
		services.UserInputService.GetFocusedTextBox = function()
			return nil
		end
		services.GuiService.GetPropertyChangedSignal = baseServices.GuiService.GetPropertyChangedSignal
		const heartbeat = services.RunService.Heartbeat

		const pluginHover = InteractSeam.HoverWith(pluginBtn, services)
		const pluginPress = InteractSeam.PressWith(pluginBtn, services)
		services.GuiService.MenuIsOpen = true

		const moveIn = fakeInput(Enum.UserInputType.MouseMovement)
		moveIn.Position = Vector2.new(10, 10)
		pluginBtn.InputBegan:Fire(moveIn)
		heartbeat:Fire()
		expect.eq(pluginHover:Get(), true, "PluginGui hover remains active while MenuIsOpen is true")

		const pressIn = fakeInput(Enum.UserInputType.MouseButton1)
		pressIn.Position = Vector2.new(10, 10)
		pluginBtn.InputBegan:Fire(pressIn)
		expect.eq(pluginPress:Get(), true, "PluginGui press succeeds while MenuIsOpen is true")

		services.GuiService.MenuIsOpen = false
		pluginHover:Destroy()
		pluginPress:Destroy()

		const surfaceRoot = {
			IsA = function(_, c)
				return c == "SurfaceGuiBase"
			end,
		}
		const surfaceBtn = fakeGui()
		surfaceBtn.MouseEnter = fakeSignal()
		surfaceBtn.MouseLeave = fakeSignal()
		function surfaceBtn:IsA()
			return false
		end
		function surfaceBtn:FindFirstAncestorWhichIsA(cls)
			return if cls == "LayerCollector" then surfaceRoot else nil
		end

		const surfaceHover = InteractSeam.HoverWith(surfaceBtn, services)
		const surfMove = fakeInput(Enum.UserInputType.MouseMovement)
		surfMove.Position = Vector2.new(20, 20)
		surfaceBtn.InputBegan:Fire(surfMove)
		heartbeat:Fire()
		expect.eq(surfaceHover:Get(), true, "3D SurfaceGui hover survives Heartbeat")

		surfaceBtn.MouseLeave:Fire()
		expect.eq(surfaceHover:Get(), false, "3D SurfaceGui MouseLeave clears hover")

		surfaceBtn.InputBegan:Fire(surfMove)
		expect.eq(surfaceHover:Get(), true)
		services.GuiService.MenuIsOpen = true
		heartbeat:Fire()
		expect.eq(surfaceHover:Get(), false, "MenuIsOpen clears 3D SurfaceGui hover")
		surfaceHover:Destroy()
	end
)

test(
	"interact · PluginGui input end, WindowFocusReleased, InputState cancel, 3D visibility & deferred memo clear",
	function()
		const world = hoverWorld()
		const pluginRoot = {
			WindowFocusReleased = fakeSignal(),
			IsA = function(_, c)
				return c == "PluginGui" or c == "LayerCollector"
			end,
			GetRelativeMousePosition = function()
				return Vector2.new(10, 10)
			end,
			GetGuiObjectsAtPosition = function()
				return {}
			end,
		}
		const pluginBtn = fakeGui()
		pluginBtn.MouseEnter = fakeSignal()
		pluginBtn.MouseLeave = fakeSignal()
		function pluginBtn:IsA()
			return false
		end
		function pluginBtn:FindFirstAncestorWhichIsA(cls)
			return if cls == "LayerCollector" or cls == "PluginGui" then pluginRoot else nil
		end
		pluginRoot.GetGuiObjectsAtPosition = function()
			return { pluginBtn }
		end

		const services: any = world.Env
		const baseServices = fakeServices()
		services.UserInputService.InputBegan = baseServices.UserInputService.InputBegan
		services.UserInputService.GetFocusedTextBox = function()
			return nil
		end
		services.GuiService.GetPropertyChangedSignal = baseServices.GuiService.GetPropertyChangedSignal

		const pluginPress = InteractSeam.PressWith(pluginBtn, services)
		const p1 = fakeInput(Enum.UserInputType.MouseButton1)
		p1.Position = Vector2.new(10, 10)
		pluginBtn.InputBegan:Fire(p1)
		expect.eq(pluginPress:Get(), true, "PluginGui press starts")

		services.UserInputService.InputEnded:Fire(p1)
		expect.eq(pluginPress:Get(), false, "PluginGui press releases on UserInputService.InputEnded")

		const p2 = fakeInput(Enum.UserInputType.MouseButton1)
		p2.Position = Vector2.new(10, 10)
		pluginBtn.InputBegan:Fire(p2)
		expect.eq(pluginPress:Get(), true, "second PluginGui press starts")
		pluginRoot.WindowFocusReleased:Fire()
		expect.eq(pluginPress:Get(), false, "PluginGui WindowFocusReleased releases active press")

		const p3 = fakeInput(Enum.UserInputType.MouseButton1)
		p3.Position = Vector2.new(10, 10)
		const stateChangedSig = fakeSignal()
		p3.GetPropertyChangedSignal = function(_self, prop)
			return if prop == "UserInputState" then stateChangedSig else fakeSignal()
		end
		pluginBtn.InputBegan:Fire(p3)
		expect.eq(pluginPress:Get(), true, "third PluginGui press starts")
		p3.UserInputState = Enum.UserInputState.Cancel
		stateChangedSig:Fire()
		expect.eq(pluginPress:Get(), false, "UserInputState.Cancel releases active press")

		const p4 = fakeInput(Enum.UserInputType.MouseButton1)
		p4.Position = Vector2.new(10, 10)
		pluginBtn.InputBegan:Fire(p4)
		expect.eq(pluginPress:Get(), true, "fourth PluginGui press starts")
		services.UserInputService.WindowFocusReleased:Fire()
		expect.eq(pluginPress:Get(), false, "UserInputService.WindowFocusReleased releases PluginGui press")

		pluginPress:Destroy()

		const billboard = {
			Enabled = true,
			IsA = function(_, c)
				return c == "BillboardGui" or c == "SurfaceGuiBase"
			end,
		}
		const ancestorVisible: any = {
			Visible = true,
			Parent = billboard,
			IsA = function(_, c)
				return c == "GuiObject"
			end,
		}
		const card3D = fakeGui()
		card3D.Parent = ancestorVisible
		card3D.MouseEnter = fakeSignal()
		card3D.MouseLeave = fakeSignal()
		function card3D:IsA(c)
			return c == "GuiObject"
		end
		function card3D:FindFirstAncestorWhichIsA(cls)
			return if cls == "LayerCollector" or cls == "BillboardGui" then billboard else nil
		end

		const hover3D = InteractSeam.HoverWith(card3D, services)
		const move3D = fakeInput(Enum.UserInputType.MouseMovement)
		move3D.Position = Vector2.new(20, 20)
		card3D.InputBegan:Fire(move3D)
		services.RunService.Heartbeat:Fire()
		expect.eq(hover3D:Get(), true, "3D BillboardGui hover active while visible & enabled")

		billboard.Enabled = false
		services.RunService.Heartbeat:Fire()
		expect.eq(hover3D:Get(), false, "disabling BillboardGui clears 3D hover on Heartbeat")

		billboard.Enabled = true
		card3D.InputBegan:Fire(move3D)
		services.RunService.Heartbeat:Fire()
		expect.eq(hover3D:Get(), true, "3D BillboardGui hover restores when re-enabled")

		ancestorVisible.Visible = false
		services.RunService.Heartbeat:Fire()
		expect.eq(hover3D:Get(), false, "hiding ancestor clears 3D hover on Heartbeat")
		hover3D:Destroy()

		local queries = 0
		const tokenObj = {}
		const gui2D = {
			GetGuiObjectsAtPosition = function()
				queries += 1
				return {}
			end,
			IsA = function(_, c)
				return c == "ScreenGui" or c == "LayerCollector"
			end,
			Enabled = true,
		}
		const item = {
			Visible = true,
			Parent = gui2D,
			FindFirstAncestorWhichIsA = function(_, cls)
				return if cls == "LayerCollector" then gui2D else nil
			end,
		}
		expect.eq(Interact.Sunk(10, 10, item :: any, tokenObj), false, "sunk false on empty hit list")
		expect.eq(Interact.Covered(10, 10, item :: any, tokenObj), false, "covered reuses memoized query with token")
		expect.eq(queries, 1, "single GetGuiObjectsAtPosition call per memo token")
		stepEnv()
		expect.eq(Interact.Sunk(10, 10, item :: any, tokenObj), false, "memo cache clears after deferred turn")
		expect.eq(queries, 2, "memo cache re-queries after deferred turn")

		-- Multi-press PressHub, AncestryChanged invalidation, and Testing.reset() active cleanup.
		const btnA = fakeGui()
		const sigAnc = fakeSignal()
		btnA.AncestryChanged = sigAnc
		const btnB = fakeGui()
		const pressA = InteractSeam.PressWith(btnA, services)
		const pressB = InteractSeam.PressWith(btnB, services)

		const inA = fakeInput(Enum.UserInputType.MouseButton1)
		const inB = fakeInput(Enum.UserInputType.Touch)
		btnA.InputBegan:Fire(inA)
		btnB.InputBegan:Fire(inB)
		expect.eq(pressA:Get(), true)
		expect.eq(pressB:Get(), true)

		sigAnc:Fire()
		services.UserInputService.InputEnded:Fire(inB)
		expect.eq(pressA:Get(), true, "ending touch does not release mouse press")
		expect.eq(pressB:Get(), false, "ending matching input releases second press")

		const pluginPress2 = InteractSeam.PressWith(pluginBtn, services)
		pluginBtn.InputBegan:Fire(fakeInput(Enum.UserInputType.MouseButton1))

		ancestorVisible.Visible = true
		const hover3D2 = InteractSeam.HoverWith(card3D, services)
		card3D.InputBegan:Fire(move3D)
		expect.eq(hover3D2:Get(), true)

		const touchBtn = fakeGui()
		const hoverTouch = InteractSeam.HoverWith(touchBtn, services)
		const touchIn = fakeInput(Enum.UserInputType.Touch)
		touchIn.Position = Vector2.new(15, 15)
		touchBtn.InputBegan:Fire(touchIn)
		expect.eq(hoverTouch:Get(), true)

		Testing.Reset()
		expect.eq(pressA:Get(), false, "Testing.reset releases active non-plugin press")
		expect.eq(hover3D2:Get(), false, "Testing.reset clears active 3D hover")
		expect.eq(hoverTouch:Get(), false, "Testing.reset clears active touch hover")

		pressA:Destroy()
		pressB:Destroy()
		pluginPress2:Destroy()
		hover3D2:Destroy()
		hoverTouch:Destroy()
	end
)

test(
	"interact · singleton activate and selected Input listeners survive unmounting the first scoped caller",
	function()
		const simEnv = sert.env.new({
			isClient = true,
			isStudio = true,
			signalBehavior = "Immediate",
			datatypes = Compat,
		})
		const services = simEnv.services
		const gui = simEnv.Instance.new("ScreenGui")
		gui.Parent = simEnv.LocalPlayer.PlayerGui
		const btnA = simEnv.Instance.new("TextButton")
		btnA.Parent = gui
		const btnB = simEnv.Instance.new("TextButton")
		btnB.Parent = gui

		InteractSeam.UseEngine(services)

		local pressA: any, selA: any
		local pressB: any, selB: any
		const scopeA = Interfacer.Scope(function()
			pressA = Interact.Press(btnA)
			selA = Interact.Selected(btnA)
		end)
		const scopeB = Interfacer.Scope(function()
			pressB = Interact.Press(btnB)
			selB = Interact.Selected(btnB)
		end)
		expect.eq(pressA:Get(), false, "pressA starts false")
		expect.eq(selA:Get(), false, "selA starts false")

		-- Unmount the first caller whose scope hosted the hub 0 -> 1 transition.
		scopeA:Destroy()
		expect.eq(pressA:Peek(), nil, "pressA disposed with scopeA")
		expect.eq(selA:Peek(), nil, "selA disposed with scopeA")

		const InputSeam = Testing.Seam("Input")
		services.GuiService.SelectedObject = btnB
		InputSeam.SetSelected(btnB)
		expect.eq(selB:Get(), true, "Interact.selected keeps working for remaining caller after scopeA:Destroy()")

		InputSeam.DispatchBegan(
			{
				UserInputType = Enum.UserInputType.Keyboard,
				KeyCode = Enum.KeyCode.Return,
			} :: any,
			false
		)
		expect.eq(pressB:Get(), true, "Interact.press activate listener keeps working after scopeA:Destroy()")

		services.GuiService.SelectedObject = nil
		InputSeam.SetSelected(nil)
		expect.eq(selB:Get(), false, "Interact.selected clears cleanly after scopeA:Destroy()")

		scopeB:Destroy()
		gui:Destroy()
		Testing.Reset()
		simEnv:shutdown()
	end
)

test(
	"interact · hover.pluginFocus disconnects on reset, 3D MouseEnter avoids idle Heartbeat, and nil UserInputType never matches",
	function()
		const world = hoverWorld()
		const dock = {
			WindowFocusReleased = fakeSignal(),
			IsA = function(_, c)
				return c == "PluginGui" or c == "LayerCollector"
			end,
			GetRelativeMousePosition = function()
				return Vector2.new(10, 10)
			end,
			GetGuiObjectsAtPosition = function()
				return {}
			end,
		}
		const btn = fakeGui()
		function btn:IsA()
			return false
		end
		function btn:FindFirstAncestorWhichIsA(cls)
			return if cls == "LayerCollector" or cls == "PluginGui" then dock else nil
		end
		dock.GetGuiObjectsAtPosition = function()
			return { btn }
		end

		const hovering = InteractSeam.HoverWith(btn, world.Env)
		btn.InputBegan:Fire(moveAt(10, 10))
		expect.eq(dock.WindowFocusReleased:listeners(), 1, "hover retains PluginGui WindowFocusReleased")
		Testing.Reset()
		expect.eq(dock.WindowFocusReleased:listeners(), 0, "Testing.reset disconnects reg.hover.pluginFocus")
		hovering:Destroy()

		-- 3D collector MouseEnter without InputBegan must not spin an idle Heartbeat.
		const world3d = hoverWorld()
		const surfaceRoot = {
			Enabled = true,
			IsA = function(_, c)
				return c == "SurfaceGuiBase"
			end,
		}
		const card3D = fakeGui()
		card3D.MouseEnter = fakeSignal()
		card3D.MouseLeave = fakeSignal()
		function card3D:IsA()
			return false
		end
		function card3D:FindFirstAncestorWhichIsA(cls)
			return if cls == "LayerCollector" then surfaceRoot else nil
		end
		const hover3d = InteractSeam.HoverWith(card3D, world3d.Env)
		card3D.MouseEnter:Fire(10, 10)
		expect.eq(world3d.Env.RunService.Heartbeat:listeners(), 0, "3D MouseEnter alone starts no idle Heartbeat")
		expect.eq(hover3d:Get(), false)
		hover3d:Destroy()

		-- nil UserInputType never matches MOUSE_BUTTON1 or MOUSE_MOVEMENT.
		const env = fakeServices()
		const target = fakeGui()
		const pressed = InteractSeam.PressWith(target, env)
		target.InputBegan:Fire({ UserInputType = nil, Position = Vector2.new(0, 0) } :: any)
		expect.eq(pressed:Get(), false, "nil UserInputType never triggers press")
		pressed:Destroy()

		-- Default mode PluginGui press does not attach a duplicate WindowFocusReleased listener.
		const defaultEnv = fakeServices()
		InteractSeam.UseEngine(defaultEnv)
		const defaultDock: any = {
			WindowFocusReleased = fakeSignal(),
			ChildAdded = fakeSignal(),
			ChildRemoved = fakeSignal(),
			AncestryChanged = fakeSignal(),
			Destroying = fakeSignal(),
			IsA = function(_, c)
				return c == "PluginGui" or c == "LayerCollector"
			end,
			GetChildren = function()
				return {}
			end,
		}
		const dockBtn = fakeGui()
		dockBtn.FindFirstAncestorWhichIsA = function(_, cls)
			return if cls == "PluginGui" or cls == "LayerCollector" then defaultDock else nil
		end
		const dockPress = Interact.Press(dockBtn)
		expect.eq(defaultDock.WindowFocusReleased:listeners(), 1, "PluginHost.watch attaches single focus listener")
		dockBtn.InputBegan:Fire(fakeInput(MOUSE_BUTTON1))
		expect.eq(dockPress:Get(), true)
		expect.eq(
			defaultDock.WindowFocusReleased:listeners(),
			1,
			"holding press in default mode does not duplicate WindowFocusReleased"
		)
		defaultDock.WindowFocusReleased:Fire()
		expect.eq(dockPress:Get(), false, "PluginGui focus release via Input still releases press")
		dockPress:Destroy()
		Testing.Reset()
	end
)

test("interact · ObjectMux snapshots bExtra and aExtra when 3+ listeners dispose mid-dispatch", function()
	Testing.Reset()
	const env = fakeServices()
	InteractSeam.UseEngine(env)
	const target = fakeGui()
	target.AncestryChanged = fakeSignal()

	local p3: any = nil
	local p4: any = nil
	local mode: string? = nil
	local findCalls = 0
	local disposedMidBegan = false
	local disposedMidAncestry = false
	target.FindFirstAncestorWhichIsA = function()
		findCalls += 1
		if mode == "self" and findCalls == 3 and p3 ~= nil then
			disposedMidBegan = true
			const toKill = p3
			p3 = nil
			toKill:Destroy()
		elseif mode == "sibling" and findCalls == 3 and p4 ~= nil then
			disposedMidAncestry = true
			const toKill = p4
			p4 = nil
			toKill:Destroy()
		end
		return nil
	end

	-- Self-disposing 3rd listener during InputBegan must not crash or skip 4th listener.
	const p1 = Interact.Press(target)
	const p2 = Interact.Press(target)
	p3 = Interact.Press(target)
	p4 = Interact.Press(target)

	findCalls = 0
	mode = "self"
	const okBegan, errBegan = pcall(function()
		target.InputBegan:Fire(fakeInput(MOUSE_BUTTON1))
	end)
	expect.eq(okBegan, true, `InputBegan self-dispose did not throw: {tostring(errBegan)}`)
	expect.eq(disposedMidBegan, true, "3rd listener self-disposed mid-InputBegan")
	expect.eq(p1:Get(), true)
	expect.eq(p2:Get(), true)
	expect.eq(p4:Get(), true, "4th listener still ran after 3rd self-disposed")

	-- Re-attach p3 and test sibling disposal during AncestryChanged on aExtra.
	mode = nil
	p3 = Interact.Press(target)
	const p5 = Interact.Press(target)
	findCalls = 0
	mode = "sibling"
	const okAnc, errAnc = pcall(function()
		target.AncestryChanged:Fire()
	end)
	expect.eq(okAnc, true, `AncestryChanged sibling-dispose did not throw: {tostring(errAnc)}`)
	expect.eq(disposedMidAncestry, true, "sibling disposed mid-AncestryChanged")

	p1:Destroy()
	p2:Destroy()
	if p3 ~= nil then
		p3:Destroy()
	end
	if p4 ~= nil then
		p4:Destroy()
	end
	p5:Destroy()
	Testing.Reset()
end)

test("interact · hover ignores obscuring hit with Interactable == false on self or ancestor", function()
	const world = hoverWorld()
	const target = fakeGui()
	function target:FindFirstAncestorWhichIsA(cls)
		return if cls == "LayerCollector" or cls == "BasePlayerGui" then world.Root else nil
	end
	const overlay = fakeGui()
	overlay.Interactable = false
	overlay.Active = true
	overlay.InputSink = Enum.InputSink.Activate
	world.At = function()
		return { overlay, target }
	end

	const hovering = InteractSeam.HoverWith(target, world.Env)
	target.InputBegan:Fire(moveAt(10, 10))
	expect.eq(hovering:Get(), true, "overlay with Interactable == false does not block hover on target below")
	hovering:Destroy()

	-- Ancestor with Interactable == false also makes child non-claiming.
	const disabledAncestor: any = {
		Interactable = false,
		Parent = nil,
		IsA = function(_, cls: string)
			return cls == "GuiObject"
		end,
	}
	const childOverlay = fakeGui()
	childOverlay.Interactable = true
	childOverlay.Active = true
	childOverlay.Parent = disabledAncestor
	world.At = function()
		return { childOverlay, target }
	end

	const hovering2 = InteractSeam.HoverWith(target, world.Env)
	target.InputBegan:Fire(moveAt(10, 10))
	expect.eq(hovering2:Get(), true, "child under Interactable == false ancestor does not block hover")
	hovering2:Destroy()
	Testing.Reset()
end)

