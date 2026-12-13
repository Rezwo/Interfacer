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
const ctest = Helpers.ctest
const ptest = Helpers.ptest
const expect = Helpers.expect
const settle = Helpers.settle

const CoreGui = InterfacerPrimitives.CoreGui
const Input = InterfacerPrimitives.Input
const LayerHost = InterfacerPrimitives.LayerHost
const Overlay = InterfacerPrimitives.Overlay
const Testing = Helpers.Testing
const TouchControls = InterfacerPrimitives.TouchControls

const function guiService()
	return game:GetService("GuiService")
end

test("touch controls · scoped display override, caller ownership, and synchronous Now helpers", function()
	const Vector2 = Helpers.Compat.Vector2
	const root = {
		IsA = function(_, className: string): boolean
			return className == "GuiBase2d"
		end,
		AbsolutePosition = Vector2.new(10, 20),
	} :: any
	const globalAreas = TouchControls.Areas()
	const globalKeyboard = TouchControls.Keyboard()
	expect.eq(Input.FocusedTextBox:Get(), nil)

	const displaySignal = Interfacer.Signal({
		TouchAreas = { { Left = 700, Top = 300, Right = 770, Bottom = 370 } },
		Keyboard = { Left = 0, Top = 200, Right = 844, Bottom = 390 },
	} :: any)

	local scopedAreas, scopedAreasOther, scopedKeyboard, scopedKeyboardOther
	Testing.ProvideDisplay(displaySignal, function()
		LayerHost.Provide(root, function()
			scopedAreas = TouchControls.Areas()
			scopedAreasOther = TouchControls.Areas()
			scopedKeyboard = TouchControls.Keyboard()
			scopedKeyboardOther = TouchControls.Keyboard()
			expect.eq(TouchControls.Origin(), Vector2.new(-10, -20))
			expect.eq(#scopedAreas:Get(), 1)
			expect.eq(scopedAreas:Get()[1].Left, 700)
			expect.eq(scopedKeyboard:Get(), { Left = 0, Top = 200, Right = 844, Bottom = 390 })
			expect.eq(#TouchControls.AreasNow(), 1)
			expect.eq(TouchControls.AreasNow()[1].Left, 700)
			expect.eq(TouchControls.KeyboardNow(), { Left = 0, Top = 200, Right = 844, Bottom = 390 })
		end)
	end)

	-- Scoped nodes retain their captured root and display source, while caller ownership isolates destroys.
	expect.eq(#scopedAreas:Get(), 1, "scoped areas remain bound to provide display after return")
	expect.eq(scopedKeyboard:Get(), { Left = 0, Top = 200, Right = 844, Bottom = 390 })
	expect.eq(globalAreas:Get(), {}, "unscoped global areas stay isolated from scoped display")
	expect.eq(globalKeyboard:Get(), nil)
	expect.eq(TouchControls.AreasNow(), {})
	expect.eq(TouchControls.KeyboardNow(), nil)
	expect.eq(TouchControls.Origin(root), Vector2.new(-10, -20))

	scopedAreasOther:Destroy()
	scopedKeyboardOther:Destroy()
	expect.eq(scopedAreasOther:Peek(), nil)
	expect.eq(scopedKeyboardOther:Peek(), nil)
	expect.eq(#scopedAreas:Get(), 1, "destroying one caller node leaves sibling caller nodes intact")
	expect.eq(scopedKeyboard:Get(), { Left = 0, Top = 200, Right = 844, Bottom = 390 })

	displaySignal:Set(nil)
	expect.eq(scopedAreas:Get(), {})
	expect.eq(scopedKeyboard:Get(), nil)
	globalAreas:Destroy()
	globalKeyboard:Destroy()
	scopedAreas:Destroy()
	scopedKeyboard:Destroy()
end)

ptest("touch controls · held while asked for, then put back as they were, off as well as on", function()
	const GuiService = guiService()
	CoreGui.ReleaseAll()
	for _, before in { true, false } do
		GuiService.TouchControlsEnabled = before
		const first = CoreGui.Hide({ TouchControls = true })
		const second = CoreGui.Hide({ TouchControls = true })
		settle()
		expect.eq(GuiService.TouchControlsEnabled, false, `held ({before})`)
		expect.eq(
			CoreGui.State:Get().TouchControls,
			before,
			`the state says they are held where they showed ({before})`
		)
		first()
		settle()
		expect.eq(GuiService.TouchControlsEnabled, false, `still held by the second ({before})`)
		second()
		settle()
		expect.eq(GuiService.TouchControlsEnabled, before, `put back as they were ({before})`)
		expect.eq(CoreGui.Hidden:Get(), false, `nothing held ({before})`)
	end
	GuiService.TouchControlsEnabled = true
	const other = CoreGui.Hide({ Chat = true })
	settle()
	expect.eq(GuiService.TouchControlsEnabled, true, "hiding the chat leaves the touch controls")
	other()
end)

ptest("touch controls · an overlay modal holds them while active", function()
	const GuiService = guiService()
	CoreGui.ReleaseAll()
	const gui = Helpers.screen("InterfacerPrimitives.TouchModalSpec")
	const card = Instance.new("Frame")
	card.Size = UDim2.fromOffset(200, 120)
	card.Parent = gui
	const release = Overlay.CountModal(card)
	settle()
	expect.eq(GuiService.TouchControlsEnabled, false, "held under active modal")
	release()
	settle()
	expect.eq(GuiService.TouchControlsEnabled, true, "restored once modal ends")
	gui:Destroy()
end)

ctest("touch controls · areas report empty when TouchControlsEnabled is false", function()
	const GuiService = guiService()
	const m = Helpers.Mount(function(target)
		return Interfacer.New("Frame")({ Size = UDim2.fromOffset(800, 400), BackgroundTransparency = 1, Parent = target })
	end, { Area = Vector2.new(844, 390) })
	Testing.ProvideDisplay({
		TouchAreas = { { Left = 700, Top = 300, Right = 770, Bottom = 370 } },
	}, function()
		LayerHost.Provide(m.Target, function()
			const areas = TouchControls.Areas()
			expect.eq(#areas:Get(), 1)
			GuiService.TouchControlsEnabled = false
			settle()
			expect.eq(areas:Get(), {})
			areas:Destroy()
		end)
	end)
	GuiService.TouchControlsEnabled = true
end)

ptest("touch controls · reparented InputBinding reacts to newly attached InputContext.Enabled toggles", function()
	const okCtx, inputCtx = pcall(Instance.new, "InputContext" :: any)
	const okAct, inputAct = pcall(Instance.new, "InputAction" :: any)
	const okBind, binding = pcall(Instance.new, "InputBinding" :: any)
	if not (okCtx and okAct and okBind) then
		if okCtx and inputCtx then
			inputCtx:Destroy()
		end
		if okAct and inputAct then
			inputAct:Destroy()
		end
		if okBind and binding then
			binding:Destroy()
		end
		return
	end

	const stage = Helpers.stage()
	const gui = Helpers.screen("InterfacerPrimitives.TouchIASReparentSpec")
	const btn = Instance.new("TextButton")
	btn.Position = UDim2.fromOffset(40, 40)
	btn.Size = UDim2.fromOffset(60, 60)
	btn.Parent = gui

	const okAssign = pcall(function()
		(binding :: any).UIButton = btn
	end)
	if not okAssign then
		binding:Destroy()
		inputAct:Destroy()
		inputCtx:Destroy()
		gui:Destroy()
		return
	end

	-- Mount InputAction -> InputBinding under stage first, then reparent under InputContext after initial followBinding.
	(inputAct :: any).Enabled = true
	(inputCtx :: any).Enabled = true
	binding.Parent = inputAct
	inputAct.Parent = stage
	const areas = TouchControls.Areas()
	settle()
	expect(#areas:Get() >= 1, "initial mounted InputBinding UIButton is discovered")

	inputCtx.Parent = stage
	inputAct.Parent = inputCtx
	settle()
	expect(#areas:Get() >= 1, "reparented InputBinding stays discovered while InputContext.Enabled = true");
	(inputCtx :: any).Enabled = false
	settle()
	expect.eq(#areas:Get(), 0, "toggling newly attached InputContext.Enabled = false hides UIButton area");
	(inputCtx :: any).Enabled = true
	settle()
	expect(#areas:Get() >= 1, "re-enabling InputContext restores UIButton area")

	areas:Destroy()
	binding:Destroy()
	inputAct:Destroy()
	inputCtx:Destroy()
	gui:Destroy()
end)
