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
const test = Helpers.test
const ctest = Helpers.ctest
const expect = Helpers.expect
const settle = Helpers.settle

const Visible = InterfacerPrimitives.Visible

test("visible · clipRect, inClip, clipped, and once with Destroying + Interfacer.BindContext", function()
	expect.eq(Visible.Now(nil :: any), true, "headless nil is treated as visible")

	const Vector2 = Compat.Vector2
	const parentPosSig = Helpers.fakeSignal()
	const parentSizeSig = Helpers.fakeSignal()
	const parentClipsSig = Helpers.fakeSignal()
	const childPosSig = Helpers.fakeSignal()
	const childVisSig = Helpers.fakeSignal()

	const clipParent: any = {
		Visible = true,
		ClipsDescendants = true,
		AbsolutePosition = Vector2.new(10, 20),
		AbsoluteSize = Vector2.new(100, 80),
		Parent = nil,
		AncestryChanged = Helpers.fakeSignal(),
		Destroying = Helpers.fakeSignal(),
		IsA = function(_, cls: string)
			return cls == "Frame" or cls == "GuiObject"
		end,
		GetPropertyChangedSignal = function(_, prop: string)
			if prop == "AbsolutePosition" then
				return parentPosSig
			elseif prop == "AbsoluteSize" then
				return parentSizeSig
			elseif prop == "ClipsDescendants" then
				return parentClipsSig
			end
			return Helpers.fakeSignal()
		end,
	}
	const child: any = {
		Visible = true,
		AbsolutePosition = Vector2.new(50, 40),
		AbsoluteSize = Vector2.new(100, 100),
		Parent = clipParent,
		AncestryChanged = Helpers.fakeSignal(),
		Destroying = Helpers.fakeSignal(),
		IsA = function(_, cls: string)
			return cls == "Frame" or cls == "GuiObject"
		end,
		GetPropertyChangedSignal = function(_, prop: string)
			if prop == "AbsolutePosition" then
				return childPosSig
			elseif prop == "Visible" then
				return childVisSig
			end
			return Helpers.fakeSignal()
		end,
	}

	-- clipRect intersects child [50..150, 40..140] with parent [10..110, 20..100] -> [50..110, 40..100].
	const lo, hi = Visible.ClipRect(child)
	expect.eq(lo, Vector2.new(50, 40))
	expect.eq(hi, Vector2.new(110, 100))
	expect.eq(Visible.InClip(child, Vector2.new(80, 70)), true, "point inside clipped intersection")
	expect.eq(Visible.InClip(child, Vector2.new(120, 70)), false, "point outside parent clip fails inClip")

	-- Clipped reactive node reacts to position & Visible changes.
	const clippedNode = Visible.Clipped(child)
	expect.eq(clippedNode:Get(), true, "clipped node starts true while intersecting parent")

	child.AbsolutePosition = Vector2.new(200, 40)
	childPosSig:Fire()
	const loOut, hiOut = Visible.ClipRect(child)
	expect.eq(loOut, nil, "fully clipped child returns nil, nil")
	expect.eq(hiOut, nil)
	expect.eq(clippedNode:Get(), false, "clipped node updates to false when moved outside clip")

	child.AbsolutePosition = Vector2.new(50, 40)
	childPosSig:Fire()
	expect.eq(clippedNode:Get(), true, "clipped node returns to true when moved back into clip")

	child.Visible = false
	childVisSig:Fire()
	expect.eq(clippedNode:Get(), false, "clipped node becomes false when Visible = false")
	clippedNode:Destroy()

	-- Visible.once: immediate when already visible and preserves Interfacer.BindContext.
	const Ctx = Interfacer.Context("default")
	local immediateCalls = 0
	local seenCtx = ""
	const stopImm = Ctx:Provide("onceCtx", function()
		return Visible.Once(Helpers.fakeElement(0, 0, 10, 10) :: any, function()
			immediateCalls += 1
			seenCtx = Ctx:Get()
		end)
	end)
	expect.eq(immediateCalls, 1, "Visible.once fires immediately when already visible")
	expect.eq(seenCtx, "onceCtx", "Visible.once preserves captured Interfacer context")
	stopImm()
end)

ctest(
	"visible · Visible.once defers until visible, preserves Interfacer.BindContext, and auto-cancels on Destroying",
	function()
		const gui = Helpers.screen("InterfacerPrimitives.VisibleOnceSpec")
		const Ctx = Interfacer.Context("default")
		local deferredCalls = 0
		local seenCtx = ""
		const hiddenChild = Interfacer.New "Frame" { Visible = false, Size = UDim2.fromOffset(40, 40), Parent = gui }
		Ctx:Provide("onceCtx", function()
			Visible.Once(hiddenChild, function()
				deferredCalls += 1
				seenCtx = Ctx:Get()
			end)
		end)
		expect.eq(deferredCalls, 0, "does not fire while hidden")
		hiddenChild.Visible = true
		Interfacer.Flush()
		expect.eq(deferredCalls, 1, "fires once when becoming visible")
		expect.eq(seenCtx, "onceCtx", "Visible.once preserves captured Interfacer context")
		hiddenChild.Visible = false
		hiddenChild.Visible = true
		Interfacer.Flush()
		expect.eq(deferredCalls, 1, "never fires a second time")

		const doomed = Interfacer.New "Frame" { Visible = false, Size = UDim2.fromOffset(40, 40), Parent = gui }
		local doomedCalls = 0
		Visible.Once(doomed, function()
			doomedCalls += 1
		end)
		doomed:Destroy()
		Interfacer.Flush()
		expect.eq(doomedCalls, 0, "Destroying cancels pending Visible.once")
		gui:Destroy()
	end
)

ctest("visible · onScreen cuts an object down by the scrolling and clipping frames above it", function()
	const gui = Helpers.screen("InterfacerPrimitives.OnScreenSpec")
	const list = Interfacer.New "ScrollingFrame" {
		Size = UDim2.fromOffset(200, 100),
		CanvasSize = UDim2.fromOffset(0, 500),
		Parent = gui,
	}
	const row = Interfacer.New "Frame" { Position = UDim2.fromOffset(0, 20), Size = UDim2.fromOffset(200, 30), Parent = list }
	const clip = Interfacer.New "Frame" {
		Position = UDim2.fromOffset(300, 0),
		Size = UDim2.fromOffset(50, 50),
		ClipsDescendants = true, -- clip: spec frame clipping bounds test
		Parent = gui,
	}
	const spill =
		Interfacer.New "Frame" { Position = UDim2.fromOffset(60, 0), Size = UDim2.fromOffset(20, 20), Parent = clip }
	settle()
	expect.eq(Visible.OnScreen(row), true, "a row in view")
	expect.eq(Visible.OnScreen(spill), false, "past its clipping frame's edge")
	expect.eq(Visible.Now(spill), true, "though it is shown")
	list.CanvasPosition = Vector2.new(0, 40)
	settle()
	expect.eq(Visible.OnScreen(row), true, "a row half out still shows")
	list.CanvasPosition = Vector2.new(0, 200)
	settle()
	expect.eq(Visible.OnScreen(row), false, "scrolled out of the list")
	expect.eq(Visible.OnScreen(row, row.Parent), false, "within the list too")
	gui:Destroy()
end)

ctest("visible · Visible.new sets shown to false when root is destroyed", function()
	const gui = Helpers.screen("InterfacerPrimitives.VisibleDestroySpec")
	const frame = Interfacer.New "Frame" { Size = UDim2.fromOffset(40, 40), Parent = gui }
	const scope, shown = Interfacer.Scope(function()
		return Visible.New(frame)
	end)
	expect.eq(shown:Get(), true)
	frame:Destroy()
	Interfacer.Flush()
	expect.eq(shown:Get(), false)
	scope:Destroy()
	gui:Destroy()
end)
