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

const Adjust = InterfacerPrimitives.Adjust

test(
	"adjust · headless-safe drag/keys handles, scope cleanup, area.Destroying, and processed=true with SelectedObject",
	function()
		Testing.Reset()
		const dragging, stopDrag = Adjust.Drag({
			Targets = {},
			Area = nil :: any,
			OnMove = function() end,
		})
		expect.eq(dragging:Get(), false)
		const selected = Interfacer.Signal(true)
		const stopKeys = Adjust.Keys(selected, function() end)
		stopDrag()
		stopDrag()
		stopKeys()
		stopKeys()
		expect.eq(dragging:Peek(), nil)

		-- Scope cleanup disposes dragging signal and detaches on area.Destroying.
		const area: any = {
			AbsolutePosition = Compat.Vector2.zero,
			AbsoluteSize = Compat.Vector2.new(100, 100),
			Destroying = Helpers.fakeSignal(),
		}
		local dragSignal: any
		const adjScope = Interfacer.Scope(function()
			dragSignal = Adjust.Drag({
				Targets = {},
				Area = area,
				OnMove = function() end,
			})
			Adjust.Keys(false, function() end)
		end)
		expect.eq(dragSignal:Peek(), false)
		adjScope:Destroy()
		expect.eq(dragSignal:Peek(), nil, "Adjust scope teardown disposes dragging signal")
		const drag2, stop2 = Adjust.Drag({
			Targets = {},
			Area = area,
			OnMove = function() end,
		})
		area.Destroying:Fire()
		expect.eq(drag2:Peek(), nil, "area.Destroying cleans up Adjust drag")
		stop2()

		-- Adjust.keys accepts Interfacer.Reactive<boolean>, wraps callback with Interfacer.BindContext,
		-- and accepts processed = true when GuiService.SelectedObject is active (not typing).
		const InputSeam = Testing.Seam("Input")
		InputSeam.SetTyping(false)
		const Ctx = Interfacer.Context("default")
		const steps = {}
		local seenCtx = ""
		const activeSig = Interfacer.Signal(true)
		const stopAdj = Ctx:Provide("sliderCtx", function()
			return Adjust.Keys(activeSig, function(dx, dy)
				table.insert(steps, { dx, dy })
				seenCtx = Ctx:Get()
			end)
		end)
		Interfacer.Flush()

		-- Normal unprocessed Right arrow steps (+1, 0).
		InputSeam.DispatchBegan(
			{ UserInputType = Compat.Enum.UserInputType.Keyboard, KeyCode = Compat.Enum.KeyCode.Right },
			false
		)
		expect.eq(steps, { { 1, 0 } })
		expect.eq(seenCtx, "sliderCtx", "Adjust.keys callback runs inside captured Interfacer context")

		-- Processed Right arrow while SelectedObject is set (gamepad/UI selection) still steps!
		InputSeam.SetSelected({ Name = "SliderThumb" } :: any)
		InputSeam.DispatchBegan(
			{ UserInputType = Compat.Enum.UserInputType.Keyboard, KeyCode = Compat.Enum.KeyCode.Right },
			true
		)
		expect.eq(#steps, 2, "Adjust.keys accepts processed=true when SelectedObject is active")

		-- Reactive boolean = false blocks stepping.
		activeSig:Set(false)
		Interfacer.Flush()
		InputSeam.DispatchBegan(
			{ UserInputType = Compat.Enum.UserInputType.Keyboard, KeyCode = Compat.Enum.KeyCode.Left },
			false
		)
		expect.eq(#steps, 2, "inactive reactive gate blocks Adjust.keys")

		stopAdj()
		InputSeam.SetSelected(nil)
		InputSeam.SetTyping(nil)
		Testing.Reset()
	end
)

ctest("adjust · drag re-entrant destroy in onStart suppresses onMove and onEnd", function()
	const gui = Helpers.screen("InterfacerPrimitives.AdjustReentrantSpec")
	const area = Interfacer.New "Frame" {
		Size = Compat.UDim2.fromOffset(120, 120),
		Parent = gui,
	} :: Frame
	const target = {
		InputBegan = Helpers.fakeSignal(),
		Destroying = Helpers.fakeSignal(),
	} :: any
	Helpers.sert.defer(function()
		gui:Destroy()
	end)

	local moves, ends = 0, 0
	local stopReentrant: () -> () = nil :: any
	local dragging: any
	dragging, stopReentrant = Adjust.Drag({
		Targets = { target },
		Area = area,
		Sound = false,
		Haptics = false,
		OnStart = function()
			stopReentrant()
		end,
		OnMove = function()
			moves += 1
		end,
		OnEnd = function()
			ends += 1
		end,
	})
	target.InputBegan:Fire({
		UserInputType = Compat.Enum.UserInputType.MouseButton1,
		Position = Compat.Vector2.new(10, 10),
		UserInputState = Compat.Enum.UserInputState.Begin,
	})
	expect.eq(moves, 0, "re-entrant destroy inside onStart suppresses onMove")
	expect.eq(ends, 0, "re-entrant destroy inside onStart suppresses onEnd")
	expect.eq(dragging:Peek(), nil, "re-entrant destroy disposes dragging signal")
	gui:Destroy()
	Testing.Reset()
end)
