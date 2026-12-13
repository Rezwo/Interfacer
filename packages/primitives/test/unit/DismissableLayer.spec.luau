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

const DismissableLayer = InterfacerPrimitives.DismissableLayer
const fakeSignal, fakeElement = Helpers.fakeSignal, Helpers.fakeElement

const function press(x, y, kind)
	return {
		UserInputType = kind or Compat.Enum.UserInputType.MouseButton1,
		Position = { X = x, Y = y },
	}
end

test(
	"dismissable layer · closes on outside press, topmost first, partitions by PluginGui, respects clipRect, and captures Interfacer.BindContext",
	function()
		const InputSeam = Testing.Seam("Input")
		const Ctx = Interfacer.Context("default")
		const dismissed = {}
		local seenCtx = ""
		const menu = fakeElement(100, 100, 200, 100)
		const anchor = fakeElement(100, 60, 80, 40)
		const layer = Ctx:Provide("menuCtx", function()
			return DismissableLayer.New(menu, {
				OnDismiss = function()
					table.insert(dismissed, "menu")
					seenCtx = Ctx:Get()
				end,
				Inside = { anchor },
			})
		end)
		expect.eq(DismissableLayer.Depth(), 1)
		expect.eq(layer.Active:Get(), true)

		InputSeam.DispatchBegan(press(150, 150))
		expect.eq(dismissed, {}, "a press inside does nothing")
		InputSeam.DispatchBegan(press(120, 70))
		expect.eq(dismissed, {}, "nor one on the anchor")
		InputSeam.DispatchBegan(press(500, 500, Compat.Enum.UserInputType.MouseMovement))
		expect.eq(dismissed, {}, "movement is not a press")
		InputSeam.DispatchBegan(press(500, 500))
		expect.eq(dismissed, { "menu" }, "an outside press dismisses")
		expect.eq(seenCtx, "menuCtx", "onDismiss runs inside captured Interfacer context")

		const submenu = fakeElement(300, 100, 200, 100)
		const sub = DismissableLayer.New(submenu, {
			OnDismiss = function()
				table.insert(dismissed, "submenu")
			end,
		})
		expect.eq(DismissableLayer.Depth(), 2)
		expect.eq(layer.Active:Get(), false, "the menu is no longer topmost")
		expect.eq(sub.Active:Get(), true)
		InputSeam.DispatchBegan(press(150, 150))
		expect.eq(dismissed, { "menu", "submenu" }, "a press on the menu is outside the submenu; only the top responds")
		sub.Dismiss()
		expect.eq(dismissed, { "menu", "submenu", "submenu" })
		sub:Destroy()
		expect.eq(DismissableLayer.Depth(), 1)
		expect.eq(layer.Active:Get(), true, "the menu is topmost again")
		sub:Destroy()
		expect.eq(DismissableLayer.Depth(), 1, "a second destroy is harmless")

		-- Clipped element: point inside raw AbsoluteSize but outside clipping ancestor counts as outside press!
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
		const clippedElem = fakeElement(0, 0, 200, 200)
		clippedElem.Visible = true
		clippedElem.AbsolutePosition = Compat.Vector2.new(0, 0)
		clippedElem.AbsoluteSize = Compat.Vector2.new(200, 200)
		clippedElem.Parent = clipParent
		clippedElem.IsA = function(_, cls: string)
			return cls == "Frame" or cls == "GuiObject"
		end
		local clipDismissed = 0
		const clipLayer = DismissableLayer.New(clippedElem, {
			OnDismiss = function()
				clipDismissed += 1
			end,
		})
		InputSeam.DispatchBegan(press(25, 25))
		expect.eq(clipDismissed, 0, "press inside clipped intersection stays inside")
		InputSeam.DispatchBegan(press(120, 120))
		expect.eq(clipDismissed, 1, "press outside ancestor clipRect dismisses")
		clipLayer:Destroy()

		-- PluginGui stack partitioning isolates floating widget dismissal from the main screen stack.
		const fakeGui = {
			WindowFocusReleased = fakeSignal(),
			ChildAdded = fakeSignal(),
			ChildRemoved = fakeSignal(),
			AncestryChanged = fakeSignal(),
			Destroying = fakeSignal(),
			IsA = function(_, cls: string)
				return cls == "PluginGui" or cls == "LayerCollector"
			end,
			GetChildren = function()
				return {}
			end,
		} :: any
		const pluginElem = fakeElement(10, 10, 80, 80)
		pluginElem.FindFirstAncestorWhichIsA = function(_, cls: string)
			return if cls == "PluginGui" then fakeGui else nil
		end
		const pluginReasons = {}
		const pluginLayer = DismissableLayer.New(pluginElem, {
			OnDismiss = function(reason)
				table.insert(pluginReasons, reason)
			end,
		})
		expect.eq(DismissableLayer.Depth(), 1, "main stack depth stays 1")
		expect.eq(DismissableLayer.Depth(fakeGui), 1, "PluginGui has its own stack")
		expect.eq(layer.Active:Get(), true, "main top stays active")
		expect.eq(pluginLayer.Active:Get(), true, "PluginGui top is independently active")
		InputSeam.DispatchBegan(press(300, 300), false, fakeGui)
		expect.eq(pluginReasons, { "outside" }, "PluginGui outside press dismisses only PluginGui top")
		InputSeam.DispatchBegan(
			{ UserInputType = Compat.Enum.UserInputType.Keyboard, KeyCode = Compat.Enum.KeyCode.Escape } :: any,
			false,
			fakeGui
		)
		expect.eq(pluginReasons, { "outside", "escape" }, "PluginGui Escape dismisses PluginGui top")
		InputSeam.DispatchFocusReleased(fakeGui)
		expect.eq(pluginReasons, { "outside", "escape", "outside" }, "PluginGui blur dismisses top outside")
		expect.eq(DismissableLayer.DismissTop(fakeGui), true)
		expect.eq(pluginReasons, { "outside", "escape", "outside", "escape" })
		pluginLayer:Destroy()
		expect.eq(DismissableLayer.Depth(fakeGui), 0)

		const quiet = DismissableLayer.New(fakeElement(0, 0, 10, 10), {
			OnDismiss = function()
				table.insert(dismissed, "quiet")
			end,
			OutsidePress = false,
		})
		InputSeam.DispatchBegan(press(500, 500))
		expect.eq(dismissed, { "menu", "submenu", "submenu" }, "outsidePress = false ignores presses")
		quiet:Destroy()

		menu.Destroying:Fire()
		expect.eq(DismissableLayer.Depth(), 0, "an element's destruction removes its layer")
	end
)

test("dismissable layer · ButtonB + escape='gamepad' in headless PluginGui mock", function()
	Testing.Reset()
	const InputSeam = Testing.Seam("Input")
	const pg: any = {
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
	const layerElem: any = {
		Visible = true,
		AbsolutePosition = Compat.Vector2.zero,
		AbsoluteSize = Compat.Vector2.new(100, 100),
		Parent = pg,
		AncestryChanged = Helpers.fakeSignal(),
		Destroying = Helpers.fakeSignal(),
		IsA = function(_, cls: string)
			return cls == "Frame" or cls == "GuiObject"
		end,
		FindFirstAncestorWhichIsA = function(_, cls: string)
			return if cls == "PluginGui" or cls == "LayerCollector" then pg else nil
		end,
		GetPropertyChangedSignal = function()
			return Helpers.fakeSignal()
		end,
		FindFirstChildWhichIsA = function()
			return nil
		end,
	}
	const reasons: { string } = {}
	const dLayer = DismissableLayer.New(layerElem, {
		Escape = "gamepad",
		OnDismiss = function(r)
			table.insert(reasons, r)
		end,
	})
	InputSeam.DispatchBegan(
		{
			UserInputType = Compat.Enum.UserInputType.Gamepad1,
			KeyCode = Compat.Enum.KeyCode.ButtonB,
		} :: any,
		false,
		pg
	)
	expect.eq(reasons, { "escape" }, "gamepad ButtonB dismisses PluginGui layer when escape='gamepad'")
	dLayer:Destroy()
	pg.Destroying:Fire()
	Testing.Reset()
end)

test("dismissable layer · main stack Escape via Input.onInputBegan dismisses and deduplicates against CAS", function()
	Testing.Reset()
	const InputSeam = Testing.Seam("Input")
	const triggerAction = Testing.Seam("DismissableLayer").TriggerAction
	const reasons: { string } = {}
	const topElem = fakeElement(0, 0, 100, 100)
	const lowerElem = fakeElement(0, 0, 100, 100)
	const lower = DismissableLayer.New(lowerElem, {
		OnDismiss = function(r)
			table.insert(reasons, `lower:{r}`)
		end,
	})
	const upper = DismissableLayer.New(topElem, {
		OnDismiss = function(r)
			table.insert(reasons, `upper:{r}`)
		end,
	})
	const escInput: any = {
		UserInputType = Compat.Enum.UserInputType.Keyboard,
		KeyCode = Compat.Enum.KeyCode.Escape,
	}
	-- Even when CoreGui consumes Escape (processed = true) and CAS never fires, InputBegan dismisses topmost layer.
	InputSeam.DispatchBegan(escInput, true, nil)
	expect.eq(reasons, { "upper:escape" }, "main stack Escape via InputBegan dismisses topmost layer")
	-- Same InputObject arriving via CAS does not double-dismiss into lower layer.
	triggerAction("InterfacerPrimitives.dismiss", Enum.UserInputState.Begin, escInput)
	expect.eq(reasons, { "upper:escape" }, "deduplicates same InputObject between InputBegan and CAS")

	upper:Destroy()
	-- Distinct Escape press dismisses lower layer.
	const escInput2: any = {
		UserInputType = Compat.Enum.UserInputType.Keyboard,
		KeyCode = Compat.Enum.KeyCode.Escape,
	}
	triggerAction("InterfacerPrimitives.dismiss", Enum.UserInputState.Begin, escInput2)
	InputSeam.DispatchBegan(escInput2, false, nil)
	expect.eq(reasons, { "upper:escape", "lower:escape" }, "CAS-first Escape deduplicates against InputBegan")

	lower:Destroy()
	Testing.Reset()
end)

test("dismissable layer · catcher sits strictly above ZIndex=1 siblings and restores branch ZIndex", function()
	const simEnv = Helpers.sert.env.new({
		isClient = true,
		signalBehavior = "Immediate",
		datatypes = Compat,
	})
	const fluxCompat = require("@interfacer/Compat") :: any
	const prevInst = fluxCompat.Instance
	fluxCompat.Instance = simEnv.Instance

	const ok, err = pcall(function()
		const layer = simEnv.Instance.new("ScreenGui")
		layer.Parent = simEnv.LocalPlayer.PlayerGui
		const sibling = simEnv.Instance.new("Frame")
		sibling.Name = "SiblingOverlay"
		sibling.ZIndex = 1
		sibling.Parent = layer
		const branch = simEnv.Instance.new("Frame")
		branch.Name = "Drawer"
		branch.ZIndex = 1
		branch.Parent = layer

		const catcher, scope = Testing.Seam("DismissableLayer").Catch(branch, layer)
		expect.eq(catcher.Active, true, "DismissCatcher sets Active = true alongside InputSink.All")
		expect(
			catcher.ZIndex > sibling.ZIndex,
			`catcher ZIndex ({catcher.ZIndex}) sits above sibling ({sibling.ZIndex})`
		)
		expect(branch.ZIndex > catcher.ZIndex, `branch ZIndex ({branch.ZIndex}) sits above catcher ({catcher.ZIndex})`)

		scope:Destroy()
		expect.eq(branch.ZIndex, 1, "teardown restores bumped branch.ZIndex")

		sibling.ZIndex = 5
		branch.ZIndex = 1
		const catcher2, scope2 = Testing.Seam("DismissableLayer").Catch(branch, layer)
		expect.eq(branch.ZIndex, 7, "branch bumped above sibling (5) + catcher (6)")
		expect.eq(catcher2.ZIndex, 6, "catcher initially sits at branch.ZIndex - 1")

		branch.ZIndex = 2
		Interfacer.Flush()
		expect.eq(catcher2.ZIndex, 1, "lowering branch.ZIndex keeps DismissCatcher.ZIndex == branch.ZIndex - 1")

		branch.ZIndex = 1
		Interfacer.Flush()
		expect.eq(catcher2.ZIndex, 0, "lowering branch.ZIndex to 1 keeps DismissCatcher.ZIndex strictly below branch")

		scope2:Destroy()
		expect.eq(branch.ZIndex, 1, "teardown does not clobber externally lowered branch.ZIndex")
		layer:Destroy()
	end)

	fluxCompat.Instance = prevInst
	simEnv:shutdown()
	if not ok then
		error(err, 0)
	end
end)

ctest("dismissable layer · passes outside press through unless told to catch it", function()
	const gui = Helpers.screen("InterfacerPrimitives.CatchSpec")
	const root = Interfacer.New "Frame" { Name = "Root", ZIndex = 3, Size = UDim2.fromOffset(200, 200), Parent = gui }
	const element = Interfacer.New "Frame" { Size = UDim2.fromOffset(100, 100), Parent = root }
	const passing = DismissableLayer.New(element, { OnDismiss = function() end })
	expect.eq(Helpers.catcher(gui), nil, "a menu's press reaches what is under it")
	passing:Destroy()
	const blocking = DismissableLayer.New(element, { OnDismiss = function() end, PassThrough = false })
	const catcher = Helpers.catcher(gui)
	expect(catcher ~= nil, "a dialog's catcher, across the layer")
	expect.eq(catcher.Active, true)
	expect.eq(catcher.InputSink, Enum.InputSink.All)
	expect.eq(catcher.BackgroundTransparency, 1, "unseen")
	expect.eq(catcher.Size, UDim2.fromScale(1, 1))
	expect.eq(catcher.ZIndex, 2, "just under the element's branch")
	root.ZIndex = 9
	Helpers.frames(1)
	expect.eq(catcher.ZIndex, 8, "catcher ZIndex follows branch ZIndex reactively")
	blocking:Destroy()
	expect.eq(Helpers.catcher(gui), nil, "gone with the layer")
	gui:Destroy()
end)

ptest("dismissable layer · with focus moves selection in once it shows and gives it back", function()
	const GuiService = game:GetService("GuiService")
	const Responsive = Interfacer.Responsive
	const gui = Helpers.screen("InterfacerPrimitives.LayerFocusSpec")
	const opener = Interfacer.New "TextButton" { Name = "Navigation", Size = UDim2.fromOffset(40, 40), Parent = gui }
	const drawer = Interfacer.New "Frame" { Visible = false, Size = UDim2.fromOffset(200, 300), Parent = gui }
	const first = Interfacer.New "TextButton" { Name = "First", Size = UDim2.fromOffset(100, 30), Parent = drawer }
	settle()
	Responsive.Input:Set("gamepad")
	GuiService.SelectedObject = opener
	const layer = DismissableLayer.New(drawer, { OnDismiss = function() end, Focus = true })
	expect.eq(GuiService.SelectedObject, opener, "nothing hidden takes selection")
	drawer.Visible = true
	settle()
	expect.eq(GuiService.SelectedObject, first, "it moves in once the drawer shows")
	expect.eq(drawer.SelectionGroup, true, "and stays inside")
	layer:Destroy()
	expect.eq(GuiService.SelectedObject, opener, "and goes back to the button that opened it")
	gui:Destroy()
end)

ptest("dismissable layer · focus waits for ready and takes selection back after a gap", function()
	const GuiService = game:GetService("GuiService")
	const Responsive = Interfacer.Responsive
	const gui = Helpers.screen("InterfacerPrimitives.LayerReadySpec")
	const opener = Interfacer.New "TextButton" { Name = "Navigation", Size = UDim2.fromOffset(40, 40), Parent = gui }
	const ready = Interfacer.Signal(false)
	const dialog = Interfacer.New "Frame" { Size = UDim2.fromOffset(200, 300), Parent = gui }
	const content = Interfacer.New "Frame" { Size = UDim2.fromScale(1, 1), Visible = ready, Parent = dialog }
	const first = Interfacer.New "TextButton" { Name = "First", Size = UDim2.fromOffset(100, 30), Parent = content }
	const header = Interfacer.New "TextButton" {
		Name = "Header",
		Position = UDim2.fromOffset(0, 260),
		Size = UDim2.fromOffset(100, 30),
		LayoutOrder = 1,
		Parent = dialog,
	}
	settle()
	Responsive.Input:Set("gamepad")
	GuiService.SelectedObject = opener
	const layer = DismissableLayer.New(dialog, { OnDismiss = function() end, Focus = { Ready = ready } })
	settle()
	expect.eq(GuiService.SelectedObject, opener, "the dialog shows, but not its content: selection waits")
	ready:Set(true)
	settle()
	expect.eq(GuiService.SelectedObject, first, "it moves in once the content shows")
	GuiService.SelectedObject = header
	ready:Set(false)
	settle()
	ready:Set(true)
	settle()
	expect.eq(GuiService.SelectedObject, header, "a selection still inside after a gap is left where it is")
	ready:Set(false)
	settle()
	GuiService.SelectedObject = opener
	ready:Set(true)
	settle()
	expect.eq(GuiService.SelectedObject, first, "one that left during the gap is taken back")
	layer:Destroy()
	expect.eq(GuiService.SelectedObject, opener, "and the button that opened it gets it back")
	gui:Destroy()
end)

ptest("dismissable layer · takes only gamepad B and leaves Escape to the game", function()
	const triggerAction = Testing.Seam("DismissableLayer").TriggerAction
	local dismissed = 0
	const scope, layer = Interfacer.Scope(function()
		const gui = Helpers.screen("InterfacerPrimitives.GamepadDismissSpec")
		Interfacer.Cleanup(gui)
		const frame = Instance.new("Frame")
		frame.Parent = gui
		return DismissableLayer.New(frame, {
			OnDismiss = function()
				dismissed += 1
			end,
			OutsidePress = false,
			Escape = "gamepad",
		})
	end)
	const escape = triggerAction("InterfacerPrimitives.dismiss", Enum.UserInputState.Begin, { KeyCode = Enum.KeyCode.Escape })
	expect.eq(escape, Enum.ContextActionResult.Pass, "Escape passes")
	expect.eq(dismissed, 0)
	const b = triggerAction("InterfacerPrimitives.dismiss", Enum.UserInputState.Begin, { KeyCode = Enum.KeyCode.ButtonB })
	expect.eq(b, Enum.ContextActionResult.Sink, "B is taken")
	expect.eq(dismissed, 1, "and dismisses")
	layer:Destroy()
	scope:Destroy()
end)

ctest("dismissable layer · works under non-PlayerGui LayerCollectors without PluginGui.InputBegan", function()
	const hostFolder = Instance.new("Folder")
	hostFolder.Name = "LayerCollectorHost"
	const surfaceGui = Instance.new("SurfaceGui")
	surfaceGui.Name = "NonPlayerLayer"
	surfaceGui.Parent = hostFolder

	const holder = Instance.new("Frame")
	holder.Name = "Branch"
	holder.ZIndex = 4
	holder.Size = UDim2.fromOffset(300, 200)
	holder.Parent = surfaceGui

	const dismissed = {}
	const scope, built = Interfacer.Scope(function()
		const element = Interfacer.New("Frame")({
			Name = "Panel",
			Size = UDim2.fromOffset(120, 80),
		})
		const layer = DismissableLayer.New(element, {
			OnDismiss = function(reason)
				table.insert(dismissed, reason)
			end,
			PassThrough = false,
		})
		return { Element = element, Layer = layer }
	end)

	expect.eq(Helpers.catcher(surfaceGui), nil, "no catcher while unparented")
	built.Element.Parent = holder
	settle()
	const catcher = Helpers.catcher(surfaceGui)
	expect(catcher ~= nil, "AncestryChanged into non-PlayerGui LayerCollector mounts DismissCatcher")
	expect.eq(catcher.Parent, surfaceGui)
	expect.eq(catcher.InputSink, Enum.InputSink.All)
	expect.eq(catcher.ZIndex, 3, "placed just under holder branch in LayerCollector")

	expect.eq(DismissableLayer.DismissTop(), true)
	expect.eq(dismissed, { "escape" })

	built.Layer:Destroy()
	expect.eq(Helpers.catcher(surfaceGui), nil, "catcher removed on destroy")
	scope:Destroy()
	hostFolder:Destroy()
end)
