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
const expect = Helpers.expect

const Drag = InterfacerPrimitives.Drag
const Pointer = InterfacerPrimitives.Pointer

test(
	"drag · Destroy suppresses callbacks, post-destroy methods are no-ops, and callbacks capture Interfacer.BindContext",
	function()
		Testing.Reset()
		const Ctx = Interfacer.Context("default")
		const events = {}
		local seenCtx = ""
		local drag: any

		drag = Ctx:Provide("dragCtx", function()
			return Drag.New({
				Size = function()
					return Compat.Vector2.new(40, 40)
				end,
				Area = function()
					return Compat.Vector2.new(300, 200)
				end,
				Snap = 24,
				OnDragStart = function()
					table.insert(events, "start")
					seenCtx = Ctx:Get()
				end,
				OnPositionChange = function()
					table.insert(events, "pos")
				end,
				OnDragEnd = function()
					table.insert(events, "end")
				end,
			})
		end)

		-- Active gesture runs callbacks inside captured context.
		Testing.Seam("Drag").Gesture(drag, Compat.Vector2.new(10, 10), Compat.Vector2.new(80, 40), false)
		expect.eq(seenCtx, "dragCtx", "Drag callbacks run inside captured Interfacer context")
		expect.eq(drag.Dragging:Get(), true)

		-- Destroying mid-gesture suppresses onPositionChange and onDragEnd; post-destroy methods are safe no-ops.
		const countBeforeDestroy = #events
		drag:Destroy()
		expect.eq(#events, countBeforeDestroy, "Destroy() does not fire onDragEnd or onPositionChange")
		drag.SetPosition(Compat.Vector2.new(100, 100))
		expect.eq(#events, countBeforeDestroy, "post-destroy setPosition suppresses callbacks cleanly")
		Testing.Reset()
	end
)

test("pointer · isPrimary and headless follow returns safe noop", function()
	Testing.Reset()
	expect.eq(Pointer.IsPrimary({ UserInputType = Compat.Enum.UserInputType.MouseButton1 } :: any), true)
	expect.eq(Pointer.IsPrimary({ UserInputType = Compat.Enum.UserInputType.Touch } :: any), true)
	expect.eq(Pointer.IsPrimary({ UserInputType = Compat.Enum.UserInputType.Keyboard } :: any), false)
	const stop = Pointer.Follow(
		{
			UserInputType = Compat.Enum.UserInputType.MouseButton1,
			UserInputState = Compat.Enum.UserInputState.End,
			Position = Compat.Vector2.new(10, 10),
		} :: any,
		function() end,
		function() end
	)
	stop()
	Testing.Reset()
end)

ctest(
	"pointer · follow cancels early-ended deferred onEnd on scope destroy and cancels on WindowFocusReleased",
	function()
		Testing.Reset()
		const InputSeam = Testing.Seam("Input")

		local endCalls = 0
		const endedInput: any = {
			UserInputType = Compat.Enum.UserInputType.MouseButton1,
			UserInputState = Compat.Enum.UserInputState.End,
			Position = Compat.Vector2.new(10, 10),
		}
		const earlyScope = Interfacer.Scope(function()
			Pointer.Follow(endedInput, function() end, function()
				endCalls += 1
			end)
		end)
		earlyScope:Destroy()
		Helpers.Drain()
		expect.eq(endCalls, 0, "early-ended Pointer.follow cancels deferred onEnd when owning scope disposes")

		local cancelledOnBlur: boolean? = nil
		const liveInput: any = {
			UserInputType = Compat.Enum.UserInputType.MouseButton1,
			UserInputState = Compat.Enum.UserInputState.Begin,
			Position = Compat.Vector2.new(10, 10),
		}
		const stopFollow = Pointer.Follow(liveInput, function() end, function(cancelled)
			cancelledOnBlur = cancelled
		end)
		InputSeam.DispatchFocusReleased(nil)
		expect.eq(cancelledOnBlur, true, "main-viewport Pointer.follow cancels gesture on WindowFocusReleased")
		stopFollow()
		Testing.Reset()
	end
)

ctest("drag · works under non-PlayerGui LayerCollectors and snaps to edge", function()
	const hostFolder = Instance.new("Folder")
	hostFolder.Name = "DragLayerCollectorHost"
	const surfaceGui = Instance.new("SurfaceGui")
	surfaceGui.Name = "NonPlayerDragLayer"
	surfaceGui.Parent = hostFolder

	const holder = Instance.new("Frame")
	holder.Name = "Branch"
	holder.Size = UDim2.fromOffset(300, 200)
	holder.Parent = surfaceGui

	const scope, built = Interfacer.Scope(function()
		const scroller = Interfacer.New("ScrollingFrame")({
			Name = "DragScroll",
			Size = UDim2.fromOffset(240, 160),
			CanvasSize = UDim2.fromOffset(240, 400),
			Parent = holder,
		})
		const handle = Interfacer.New("Frame")({
			Name = "DragHandle",
			Size = UDim2.fromOffset(48, 48),
			Parent = scroller,
		})
		const drag = Drag.New({
			Size = function()
				return Vector2.new(48, 48)
			end,
			Area = function()
				return Vector2.new(240, 160)
			end,
			Snap = 24,
			Flush = true,
		})
		const detach = drag.Attach(handle)
		return { Drag = drag, Detach = detach }
	end)

	Testing.Seam("Drag").Gesture(built.Drag, Vector2.new(10, 10), Vector2.new(220, 20), false)
	expect.eq(built.Drag.Dragging:Get(), true)
	expect.eq(built.Drag.SnapCandidate:Get(), "right", "tracks edge snap candidate during gesture")
	Testing.Seam("Drag").Gesture(built.Drag, Vector2.new(10, 10), Vector2.new(220, 20), true)
	expect.eq(built.Drag.Dragging:Get(), false)
	expect.eq(built.Drag.Edge:Get(), "right", "parks against edge on release")

	built.Detach()
	built.Drag:Destroy()
	scope:Destroy()
	hostFolder:Destroy()
end)

ctest(
	"pointer · follow restores ancestor ScrollingFrame ScrollingEnabled when target or scope is destroyed",
	function()
		const PointerSeam = Testing.Seam("Pointer")
		const gui = Helpers.screen("InterfacerPrimitives.PointerFollowSpec")
		const scroller = Interfacer.New "ScrollingFrame" {
			Size = UDim2.fromOffset(200, 200),
			CanvasSize = UDim2.fromOffset(400, 400),
			ScrollingEnabled = true,
			Parent = gui,
		} :: ScrollingFrame
		const target1 = Interfacer.New "Frame" { Size = UDim2.fromOffset(120, 40), Parent = scroller }
		const fakeTouch1: any = {
			UserInputType = Compat.Enum.UserInputType.Touch,
			Position = { X = 10, Y = 10 },
		}
		Pointer.Follow(fakeTouch1, function() end, nil, { Target = target1, Axis = "x" })
		fakeTouch1.Position = { X = 40, Y = 10 }
		PointerSeam.DispatchMove(fakeTouch1)
		expect.eq(scroller.ScrollingEnabled, false, "claim disables ancestor ScrollingEnabled")
		target1:Destroy()
		Helpers.frames(1)
		expect.eq(scroller.ScrollingEnabled, true, "target Destroying restores ancestor ScrollingEnabled")

		const target2 = Interfacer.New "Frame" { Size = UDim2.fromOffset(120, 40), Parent = scroller }
		const fakeTouch2: any = {
			UserInputType = Compat.Enum.UserInputType.Touch,
			Position = { X = 10, Y = 10 },
		}
		const followScope = Interfacer.Scope(function()
			Pointer.Follow(fakeTouch2, function() end, nil, { Target = target2, Axis = "x" })
		end)
		fakeTouch2.Position = { X = 40, Y = 10 }
		PointerSeam.DispatchMove(fakeTouch2)
		expect.eq(scroller.ScrollingEnabled, false, "second claim disables ancestor ScrollingEnabled")
		followScope:Destroy()
		expect.eq(scroller.ScrollingEnabled, true, "owning scope teardown restores ancestor ScrollingEnabled")
		gui:Destroy()
	end
)
