--!nonstrict
local Helpers
if game ~= nil then
	Helpers =
		require(game:GetService("ReplicatedStorage"):WaitForChild("InterfacerPrimitives.unit"):WaitForChild("Helpers")) :: any
else
	Helpers = require("./Helpers")
end
const Testing = Helpers.Testing

const Interfacer = Helpers.Interfacer
const Compat = Helpers.Compat
const Swipe = Helpers.InterfacerPrimitives.Swipe

const test = Helpers.test
const ptest = Helpers.ptest
const expect = Helpers.expect
const settle = Helpers.settle

const Enum = Compat.Enum
const Vector2 = Compat.Vector2
const swipeSeam = Testing.Seam("Swipe")

const function nextGesture()
	Helpers.advance(0.26)
end

const fakeSignal = Helpers.fakeSignal

const function fakeElement()
	return Helpers.fakeElement(0, 0, 100, 100, { "InputBegan", "InputChanged", "TouchSwipe" })
end

const function fakeInput(kind, startPos, endPos)
	const changed = fakeSignal()
	const state = Enum.UserInputState.Begin
	const input = {
		UserInputType = kind,
		Position = startPos,
		UserInputState = state,
		GetPropertyChangedSignal = function(_, prop)
			if prop == "UserInputState" then
				return changed
			end
			return fakeSignal()
		end,
	}
	const function move(newPos)
		input.Position = newPos
		changed:Fire()
	end
	const function finish()
		input.Position = endPos
		input.UserInputState = Enum.UserInputState.End
		changed:Fire()
	end
	return input, finish, move
end

test("swipe · recognizes the directions its axis allows, and debounces", function()
	for _, case in
		{
			{ Axis = "x", swipes = { "up", "down", "left", "right" }, heard = { "left" } },
			{ Axis = "y", swipes = { "left", "right", "down" }, heard = { "down" } },
			{ Axis = "both", swipes = { "up" }, heard = { "up" } },
		}
	do
		const target = fakeElement()
		const received = {}
		const handle = Swipe.New(target :: any, {
			Axis = case.Axis,
			OnSwipe = function(dir)
				table.insert(received, dir)
			end,
		})
		expect.eq(Swipe.Of(target :: any), handle, "the target is registered")
		for _, direction in case.swipes do
			swipeSeam.Swipe(handle, direction)
		end
		expect.eq(received, case.heard, `axis {case.Axis}`)
		handle:Destroy()
		expect.eq(Swipe.Of(target :: any), nil, "unregistered on destroy")
	end
end)

test("swipe · disabled reactive state suppresses callbacks", function()
	const target = fakeElement()
	const disabled = Interfacer.Signal(true)
	const received = {}
	const handle = Swipe.New(target :: any, {
		Axis = "x",
		Disabled = disabled,
		OnSwipe = function(dir)
			table.insert(received, dir)
		end,
	})

	swipeSeam.Swipe(handle, "left")
	expect.eq(received, {}, "no swipe while disabled")

	disabled:Set(false)
	swipeSeam.Swipe(handle, "left")
	expect.eq(received, { "left" }, "swipe triggered once enabled")

	handle:Destroy()
end)

test("swipe · pointer drag tracking recognizes swipes via InputBegan", function()
	const target = fakeElement()
	const received = {}
	const handle = Swipe.New(target :: any, {
		Axis = "x",
		MinDistance = 25,
		MaxDuration = 0.5,
		OnSwipe = function(dir)
			table.insert(received, dir)
		end,
	})

	const input, finish = fakeInput(Enum.UserInputType.Touch, Vector2.new(100, 50), Vector2.new(50, 50))
	target.InputBegan:Fire(input)
	finish()
	expect.eq(received, { "left" }, "touch drag recognized as swipe left")

	handle:Destroy()
end)

test("swipe · small movement or vertical drag does not trigger horizontal swipe", function()
	const target = fakeElement()
	const received = {}
	const handle = Swipe.New(target :: any, {
		Axis = "x",
		MinDistance = 30,
		OnSwipe = function(dir)
			table.insert(received, dir)
		end,
	})

	const inputSmall, finishSmall = fakeInput(Enum.UserInputType.Touch, Vector2.new(50, 50), Vector2.new(60, 50))
	target.InputBegan:Fire(inputSmall)
	finishSmall()
	expect.eq(received, {}, "small motion ignored")

	const inputVert, finishVert = fakeInput(Enum.UserInputType.Touch, Vector2.new(50, 50), Vector2.new(55, 120))
	target.InputBegan:Fire(inputVert)
	finishVert()
	expect.eq(received, {}, "vertical movement ignored for horizontal axis")

	handle:Destroy()
end)

test("swipe · native TouchSwipe event deduplicates with pointer tracking", function()
	const target = fakeElement()
	const received = {}
	local releases = 0
	const handle = Swipe.New(target :: any, {
		Axis = "x",
		MinDistance = 25,
		OnRelease = function()
			releases += 1
		end,
		OnSwipe = function(dir)
			table.insert(received, dir)
		end,
	})

	const input, finish = fakeInput(Enum.UserInputType.Touch, Vector2.new(100, 50), Vector2.new(30, 50))
	target.InputBegan:Fire(input)

	target.TouchSwipe:Fire(Enum.SwipeDirection.Left, 1)
	expect.eq(received, { "left" }, "TouchSwipe fired once")

	finish()
	expect.eq(#received, 1, "finger lift did not double-trigger swipe")
	expect.eq(releases, 1, "native recognition still releases direct manipulation")
	target.TouchSwipe:Fire(Enum.SwipeDirection.Left, 1)
	expect.eq(#received, 1, "a native event without a tracked gesture is ignored")

	handle:Destroy()
end)

test("swipe · a held pointer keeps a second finger from starting another gesture", function()
	const target = fakeElement()
	const received = {}
	const handle = Swipe.New(target, {
		Debounce = 0,
		OnSwipe = function(dir)
			table.insert(received, dir)
		end,
	})
	const first, releaseFirst = fakeInput(Enum.UserInputType.Touch, Vector2.new(80, 50), Vector2.new(20, 50))
	const second, releaseSecond = fakeInput(Enum.UserInputType.Touch, Vector2.new(20, 50), Vector2.new(80, 50))
	target.InputBegan:Fire(first)
	target.InputBegan:Fire(second)
	releaseSecond()
	expect.eq(#received, 0, "the second finger cannot release the first gesture")
	releaseFirst()
	expect.eq(received, { "left" }, "only the first pointer navigates")
	handle:Destroy()
end)

test("swipe · cancellation releases once and teardown disconnects a held gesture", function()
	const target = fakeElement()
	local swipes, releases, moves = 0, 0, 0
	const handle = Swipe.New(target, {
		OnSwipe = function()
			swipes += 1
		end,
		OnDrag = function()
			moves += 1
		end,
		OnRelease = function(velocity, delta)
			releases += 1
			expect.eq(velocity, Vector2.zero)
			expect.eq(delta, Vector2.zero)
		end,
	})
	const input, finish, changed = fakeInput(Enum.UserInputType.Touch, Vector2.new(50, 50), Vector2.new(150, 50))
	target.InputBegan:Fire(input)
	input.UserInputState = Enum.UserInputState.Cancel
	changed(Vector2.new(80, 50))
	finish()
	expect.eq(releases, 1, "queued release after cancellation does not run twice")
	expect.eq(swipes, 0, "a cancelled gesture never navigates")
	const held = fakeInput(Enum.UserInputType.Touch, Vector2.new(50, 50), Vector2.new(150, 50))
	target.InputBegan:Fire(held)
	handle:Destroy()
	target.InputChanged:Fire(held)
	expect.eq(moves, 0, "teardown disconnects movement while a pointer is held")
end)

test("swipe · mouse movement tracking with allowMouse works via InputChanged", function()
	const target = fakeElement()
	const received = {}
	const handle = Swipe.New(target :: any, {
		Axis = "x",
		AllowMouse = true,
		MinDistance = 25,
		OnSwipe = function(dir)
			table.insert(received, dir)
		end,
	})

	const mouseBtn, finishMouse = fakeInput(Enum.UserInputType.MouseButton1, Vector2.new(100, 50), Vector2.new(100, 50))
	target.InputBegan:Fire(mouseBtn)

	const mouseMove = {
		UserInputType = Enum.UserInputType.MouseMovement,
		Position = Vector2.new(200, 50),
	}
	target.InputChanged:Fire(mouseMove)

	finishMouse()
	expect.eq(received, { "right" }, "mouse drag recognized as swipe right")

	handle:Destroy()
end)

ptest("swipe · LayerCollector descendant hit paths and global UserInputService cleanup", function()
	const LogService = game:GetService("LogService")
	const errors = {}
	const connection = LogService.MessageOut:Connect(function(message, kind)
		if kind == Enum.MessageType.MessageError then
			table.insert(errors, message)
		end
	end)

	const gui = Helpers.screen("InterfacerPrimitives.SwipeLayerSpec")
	const part = Instance.new("Part")
	part.Name = "SwipeSurfaceHost"
	part.Parent = workspace
	const surfaceGui = Instance.new("SurfaceGui")
	surfaceGui.Name = "SwipeSurface"
	surfaceGui.Parent = part

	const parentSwipes, nestedSwipes = {}, {}
	const scope, built = Interfacer.Scope(function()
		const container = Interfacer.New("Frame")({
			Name = "Container",
			Position = UDim2.fromOffset(20, 20),
			Size = UDim2.fromOffset(320, 220),
			Parent = gui,
		})
		const childButton = Interfacer.New("TextButton")({
			Name = "ChildButton",
			Position = UDim2.fromOffset(120, 10),
			Size = UDim2.fromOffset(90, 40),
			Text = "Tap",
			Parent = container,
		})
		const scroller = Interfacer.New("ScrollingFrame")({
			Name = "HorizontalScroller",
			Position = UDim2.fromOffset(0, 110),
			Size = UDim2.fromOffset(140, 80),
			CanvasSize = UDim2.fromOffset(400, 80),
			ScrollingDirection = Enum.ScrollingDirection.X,
			Parent = container,
		})
		const nestedCard = Interfacer.New("Frame")({
			Name = "NestedCard",
			Position = UDim2.fromOffset(160, 110),
			Size = UDim2.fromOffset(140, 80),
			Parent = container,
		})
		const parentSwipe = Swipe.New(container, {
			Axis = "x",
			OnSwipe = function(dir)
				table.insert(parentSwipes, dir)
			end,
		})
		const nestedSwipe = Swipe.New(nestedCard, {
			Axis = "x",
			OnSwipe = function(dir)
				table.insert(nestedSwipes, dir)
			end,
		})
		return {
			container = container,
			childButton = childButton,
			scroller = scroller,
			nestedCard = nestedCard,
			parentSwipe = parentSwipe,
			nestedSwipe = nestedSwipe,
		}
	end)

	settle()
	expect.eq(built.container:FindFirstAncestorWhichIsA("LayerCollector"), gui, "container sits in ScreenGui")
	expect.eq(Swipe.Of(built.container), built.parentSwipe, "parent Swipe registered")
	expect.eq(Swipe.Of(built.nestedCard), built.nestedSwipe, "nested Swipe registered")

	const btnCenter = built.childButton.AbsolutePosition + built.childButton.AbsoluteSize / 2
	const okHits, btnHits = pcall(gui.GetGuiObjectsAtPosition, gui, btnCenter.X, btnCenter.Y)
	if okHits and #btnHits > 0 then
		const btnIdx, containerIdx = table.find(btnHits, built.childButton), table.find(btnHits, built.container)
		expect(
			btnIdx ~= nil and containerIdx ~= nil and btnIdx < containerIdx,
			"child button hits before swipe container"
		)
	end

	swipeSeam.Swipe(built.parentSwipe, "left")
	swipeSeam.Swipe(built.nestedSwipe, "right")
	expect.eq(parentSwipes, { "left" })
	expect.eq(nestedSwipes, { "right" })

	built.container.Parent = surfaceGui
	settle()
	expect.eq(built.container:FindFirstAncestorWhichIsA("LayerCollector"), surfaceGui)
	expect.eq(Swipe.Of(built.container), built.parentSwipe)
	nextGesture()
	swipeSeam.Swipe(built.parentSwipe, "right")
	expect.eq(parentSwipes, { "left", "right" })

	scope:Destroy()
	expect.eq(Swipe.Of(built.container), nil, "parent Swipe unregisters on scope teardown")
	expect.eq(Swipe.Of(built.nestedCard), nil, "nested Swipe unregisters on scope teardown")

	connection:Disconnect()
	gui:Destroy()
	part:Destroy()
	expect.eq(errors, {}, "zero runtime errors across LayerCollector hit-testing and teardown")
end)

test("swipe · descendantClaims queries BasePlayerGui over ScreenGui and guards InputSink reads", function()
	local queriedOn: any = nil
	const fakeScreenGui = {
		GetGuiObjectsAtPosition = function()
			queriedOn = "ScreenGui"
			error("ScreenGui has no GetGuiObjectsAtPosition", 0)
		end,
	}
	local hitList: { any } = {}
	const fakePlayerGui = {
		GetGuiObjectsAtPosition = function()
			queriedOn = "BasePlayerGui"
			return hitList
		end,
	}
	const target: any = {
		FindFirstAncestorWhichIsA = function(_, cls: string)
			if cls == "LayerCollector" then
				return fakeScreenGui
			elseif cls == "BasePlayerGui" then
				return fakePlayerGui
			end
			return nil
		end,
		IsA = function(_, cls: string)
			return cls == "GuiObject"
		end,
	}
	const childBtn: any = {
		InputSink = Enum.InputSink.Activate,
		IsA = function(_, cls: string)
			return cls == "GuiObject" or cls == "GuiButton"
		end,
		IsDescendantOf = function(_, anc: any)
			return anc == target
		end,
	}
	hitList = { childBtn, target }
	const input1: any = { Position = Vector2.new(10, 10) }
	expect.eq(
		swipeSeam.DescendantClaims(target, input1, "x"),
		true,
		"queries BasePlayerGui and detects descendant GuiButton with non-None InputSink"
	)
	expect.eq(queriedOn, "BasePlayerGui")

	-- Throwing InputSink getter is guarded with pcall rather than crashing.
	const throwingBtn: any = setmetatable({
		IsA = function(_, cls: string)
			return cls == "GuiObject" or cls == "GuiButton"
		end,
		IsDescendantOf = function(_, anc: any)
			return anc == target
		end,
	}, {
		__index = function(_, k: string)
			if k == "InputSink" then
				error("InputSink not supported", 0)
			end
			return nil
		end,
	})
	hitList = { throwingBtn, target }
	const input2: any = { Position = Vector2.new(12, 12) }
	expect.eq(swipeSeam.DescendantClaims(target, input2, "x"), false, "pcall guards throwing InputSink reads safely")
end)

test(
	"swipe · descendantClaims returns false when target omitted, honors Active/InputSink on non-buttons, and preserves ScrollingFrame axes",
	function()
		local hitList: { any } = {}
		const fakePlayerGui = {
			GetGuiObjectsAtPosition = function()
				return hitList
			end,
		}
		const target: any = {
			FindFirstAncestorWhichIsA = function(_, cls: string)
				if cls == "LayerCollector" or cls == "BasePlayerGui" then
					return fakePlayerGui
				end
				return nil
			end,
			IsA = function(_, cls: string)
				return cls == "GuiObject"
			end,
		}
		const function makeChild(opts: {
			Active: boolean?,
			sink: any?,
			isScrollingFrame: boolean?,
			scrollingEnabled: boolean?,
			scrollingDir: any?,
		}): any
			return {
				Active = opts.Active,
				InputSink = opts.sink,
				ScrollingEnabled = opts.scrollingEnabled,
				ScrollingDirection = opts.scrollingDir,
				IsA = function(_, cls: string)
					if opts.isScrollingFrame and cls == "ScrollingFrame" then
						return true
					end
					return cls == "GuiObject"
				end,
				IsDescendantOf = function(_, anc: any)
					return anc == target
				end,
			}
		end

		-- Missing target in hitList must not invent a claim.
		hitList = {}
		expect.eq(
			swipeSeam.DescendantClaims(target, { Position = Vector2.new(1, 1) }, "x"),
			false,
			"empty GetGuiObjectsAtPosition returns false"
		)
		const sibling = makeChild({ Active = false, sink = Enum.InputSink.None })
		sibling.IsDescendantOf = function()
			return false
		end
		hitList = { sibling }
		expect.eq(
			swipeSeam.DescendantClaims(target, { Position = Vector2.new(2, 2) }, "x"),
			false,
			"target absent after non-claiming hits returns false"
		)

		-- Non-GuiButton descendants with Active = true or non-None InputSink claim the point.
		const activeFrame = makeChild({ Active = true, sink = Enum.InputSink.None })
		hitList = { activeFrame, target }
		expect.eq(
			swipeSeam.DescendantClaims(target, { Position = Vector2.new(3, 3) }, "x"),
			true,
			"Active = true non-button Frame claims swipe"
		)

		const sinkFrame = makeChild({ Active = false, sink = Enum.InputSink.Activate })
		hitList = { sinkFrame, target }
		expect.eq(
			swipeSeam.DescendantClaims(target, { Position = Vector2.new(4, 4) }, "x"),
			true,
			"non-None InputSink on non-button Frame claims swipe"
		)

		const passiveFrame = makeChild({ Active = false, sink = Enum.InputSink.None })
		hitList = { passiveFrame, target }
		expect.eq(
			swipeSeam.DescendantClaims(target, { Position = Vector2.new(5, 5) }, "x"),
			false,
			"passive Frame with Active = false and InputSink.None does not claim"
		)

		-- ScrollingFrame defaults to Active = true in Roblox, so perpendicular ScrollingDirection must not block.
		const vertScroller = makeChild({
			Active = true,
			isScrollingFrame = true,
			scrollingEnabled = true,
			scrollingDir = Enum.ScrollingDirection.Y,
		})
		hitList = { vertScroller, target }
		expect.eq(
			swipeSeam.DescendantClaims(target, { Position = Vector2.new(6, 6) }, "x"),
			false,
			"vertical ScrollingFrame with Active = true allows horizontal swipe"
		)
		expect.eq(
			swipeSeam.DescendantClaims(target, { Position = Vector2.new(7, 7) }, "y"),
			true,
			"vertical ScrollingFrame claims vertical swipe"
		)
	end
)

test("swipe · descendantClaims ignores Interactable == false on self or ancestor", function()
	local hitList: { any } = {}
	const fakePlayerGui = {
		GetGuiObjectsAtPosition = function()
			return hitList
		end,
	}
	const target: any = {
		FindFirstAncestorWhichIsA = function(_, cls: string)
			if cls == "LayerCollector" or cls == "BasePlayerGui" then
				return fakePlayerGui
			end
			return nil
		end,
		IsA = function(_, cls: string)
			return cls == "GuiObject"
		end,
	}
	const nonInteractableBtn: any = {
		Interactable = false,
		InputSink = Enum.InputSink.Activate,
		IsA = function(_, cls: string)
			return cls == "GuiObject" or cls == "GuiButton"
		end,
		IsDescendantOf = function(_, anc: any)
			return anc == target
		end,
	}
	hitList = { nonInteractableBtn, target }
	expect.eq(
		swipeSeam.DescendantClaims(target, { Position = Vector2.new(10, 10) }, "x"),
		false,
		"descendant with Interactable == false does not claim swipe"
	)

	const disabledGroup: any = {
		Interactable = false,
		Parent = target,
		IsA = function(_, cls: string)
			return cls == "GuiObject"
		end,
	}
	const childUnderDisabled: any = {
		Interactable = true,
		InputSink = Enum.InputSink.Activate,
		Parent = disabledGroup,
		IsA = function(_, cls: string)
			return cls == "GuiObject" or cls == "GuiButton"
		end,
		IsDescendantOf = function(_, anc: any)
			return anc == target
		end,
	}
	hitList = { childUnderDisabled, target }
	expect.eq(
		swipeSeam.DescendantClaims(target, { Position = Vector2.new(11, 11) }, "x"),
		false,
		"descendant under Interactable == false ancestor does not claim swipe"
	)
end)
