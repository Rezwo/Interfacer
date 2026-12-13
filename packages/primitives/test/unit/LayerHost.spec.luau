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

const Controllable = InterfacerPrimitives.Controllable
const DismissableLayer = InterfacerPrimitives.DismissableLayer
const Drag = InterfacerPrimitives.Drag
const Focus = InterfacerPrimitives.Focus
const Geometry = InterfacerPrimitives.Geometry
const LayerHost = InterfacerPrimitives.LayerHost
const LayoutReady = InterfacerPrimitives.LayoutReady
const Pressable = InterfacerPrimitives.Pressable
const Swipe = InterfacerPrimitives.Swipe

const fakeElement = Helpers.fakeElement

test("layer host · LAYERS, provideBase/currentBase, Testing.provideDisplay, and singleton scope survival", function()
	expect.eq(LayerHost.LAYERS.base, 0)
	expect.eq(LayerHost.LAYERS.modal, 200)
	expect.eq(LayerHost.LAYERS.tooltip, 500)
	expect.eq(table.isfrozen(LayerHost.LAYERS), true)
	expect.eq(LayerHost.CurrentBase(), nil)
	const customBase = Interfacer.Signal(500)
	const seen = LayerHost.ProvideBase(customBase, function()
		expect.eq(LayerHost.CurrentBase(), customBase)
		const innerBase = Interfacer.Signal(900)
		LayerHost.ProvideBase(innerBase, function()
			expect.eq(LayerHost.CurrentBase(), innerBase)
		end)
		expect.eq(LayerHost.CurrentBase(), customBase)
		return 123
	end)
	expect.eq(seen, 123)
	expect.eq(LayerHost.CurrentBase(), nil)

	-- Testing.provideDisplay nests cleanly and is not exposed on LayerHost.
	expect.eq((LayerHost :: any).ProvideDisplay, nil, "provideDisplay moved to Testing")
	expect.eq(Testing.CurrentDisplay(), nil)
	const outerDisplay = { TopbarHeight = 58 }
	const innerDisplay = { TopbarHeight = 72 }
	Testing.ProvideDisplay(outerDisplay, function()
		expect.eq(Testing.CurrentDisplay(), outerDisplay)
		Testing.ProvideDisplay(innerDisplay, function()
			expect.eq(Testing.CurrentDisplay(), innerDisplay)
		end)
		expect.eq(Testing.CurrentDisplay(), outerDisplay)
	end)
	expect.eq(Testing.CurrentDisplay(), nil)

	-- LayerHost module singletons (root, insets, reserve) survive when read inside a disposed Interfacer.Scope.
	const tempScope = Interfacer.Scope(function()
		const insetsVal = LayerHost.Insets:Get()
		const reserveVal = LayerHost.Reserve:Get()
		expect.eq(insetsVal ~= nil and reserveVal ~= nil, true)
	end)
	tempScope:Destroy()
	LayerHost.Reserve:Set({ Top = 12, Bottom = 0, Left = 0, Right = 0 })
	expect.eq(LayerHost.Reserve:Get().Top, 12, "LayerHost singletons remain live after inner scope disposal")

	-- Custom GuiBase2d root sizing is preserved by LayerHost.viewport(nil).
	const simEnv = Helpers.sert.env.new({
		isClient = true,
		signalBehavior = "Immediate",
		datatypes = Compat,
	})
	const okVp, errVp = pcall(function()
		const customRoot = simEnv.Instance.new("Frame")
		customRoot.Size = Compat.UDim2.fromOffset(640, 360)
		LayerHost.Provide(customRoot :: any, function()
			const vp = LayerHost.Viewport(nil)
			expect.eq(
				vp:Get(),
				Compat.Vector2.new(640, 360),
				"LayerHost.viewport(nil) preserves custom-root GuiBase2d size"
			)
			vp:Destroy()
		end)
	end)
	simEnv:shutdown()
	if not okVp then
		error(errVp, 0)
	end
end)

test(
	"layer host · reset clears root, handles work with Interfacer.Cleanup/dispose, and Testing seams register cleanly",
	function()
		const fakeRoot = { Name = "CustomRoot" } :: any
		LayerHost.Root:Set(fakeRoot)
		expect.eq(LayerHost.Root:Get(), fakeRoot)
		Testing.Reset()
		expect.eq(LayerHost.Root:Get(), nil, "Testing.reset resets LayerHost.root to nil")

		const target = fakeElement(0, 0, 50, 50)
		const dLayer = DismissableLayer.New(target :: any, { OnDismiss = function() end })
		expect.eq(DismissableLayer.Depth(), 1)
		Interfacer.Dispose(dLayer)
		expect.eq(DismissableLayer.Depth(), 0, "Interfacer.Dispose calls DismissableLayer:Destroy()")
		dLayer:Destroy()

		const draft = Controllable.Draft({
			Format = function()
				return "x"
			end,
		})
		Interfacer.Dispose(draft)
		expect.eq(draft.Text:Peek(), nil, "Interfacer.Dispose calls Draft:Destroy() and disposes text")
		expect.eq((InterfacerPrimitives :: any).Testing, nil, "Testing is hidden from public InterfacerPrimitives barrel")
		expect.eq((Focus :: any).Pressed, nil, "Focus.pressed lives on Testing seam")
		expect.eq((LayerHost :: any).Measure, nil, "pruned redundant LayerHost.measure re-export")
		expect.eq((LayerHost :: any).Sync, nil, "pruned redundant LayerHost.sync re-export")
		expect.eq((Drag :: any).pointer, nil, "pruned redundant Drag.pointer re-export")
		expect.eq((Drag :: any).Follow, nil, "pruned redundant Drag.follow re-export")
		expect.eq((Drag :: any).SLOP, nil, "pruned redundant Drag.SLOP re-export")

		expect.eq(Testing.Has("Drag"), true)
		expect.eq(Testing.Has("NonexistentSeam"), false)
		expect.throws(function()
			Testing.Seam("NonexistentSeam")
		end, "NonexistentSeam")
		expect(
			Compat.Color3 ~= nil and Compat.UDim2 ~= nil and Compat.Vector2 ~= nil,
			"Compat exports engine datatypes"
		)
	end
)

test("testing · every stateful module registers a reset seam and Testing.reset runs cleanly", function()
	for _, name in
		{
			"CoreGui",
			"DismissableLayer",
			"Drag",
			"Focus",
			"Geometry",
			"Hotkeys",
			"Input",
			"Interact",
			"LayerHost",
			"LayoutReady",
			"Overlay",
			"Pointer",
			"Pressable",
			"Swipe",
			"TextMeasure",
			"Ticker",
			"TouchControls",
			"WindowManager",
		}
	do
		expect.eq(Testing.Has(name), true, `missing Testing registration for {name}`)
		expect.eq(type(Testing.Seam(name).Reset), "function", `missing reset seam for {name}`)
	end
	Testing.Reset()
end)

test("testing · production tracking off by default retains 0 entries across tracked modules", function()
	Testing.EnableTracking(false)
	expect.eq(Testing.IsTracking(), false)

	const fakeBtn = {
		Activated = Helpers.fakeSignal(),
		SecondaryActivated = Helpers.fakeSignal(),
		InputBegan = Helpers.fakeSignal(),
		InputChanged = Helpers.fakeSignal(),
		InputEnded = Helpers.fakeSignal(),
		Destroying = Helpers.fakeSignal(),
		AbsolutePosition = Compat.Vector2.new(0, 0),
		AbsoluteSize = Compat.Vector2.new(80, 30),
	} :: any

	const pressable = Pressable.New(fakeBtn, { Sound = false, Haptics = false })
	const stopSec = Pressable.Secondary(fakeBtn, { OnSecondary = function() end })
	const drag = Drag.New({
		Size = function()
			return Compat.Vector2.new(40, 40)
		end,
		Area = function()
			return Compat.Vector2.new(400, 300)
		end,
	})
	const roving = Focus.Roving(nil, {
		Items = function()
			return {}
		end,
	})
	const fs = Focus.Scope(nil :: any)
	const fw = Focus.Within(fakeBtn)
	const swipe = Swipe.New(fakeBtn, { Axis = "x", OnSwipe = function() end })
	const stopReady = LayoutReady.New(fakeBtn, function() end, {
		WaitFor = function()
			return true
		end,
	})

	expect.eq(Testing.Seam("Pressable").Tracked(), 0, "Pressable retains 0 entries when tracking disabled")
	expect.eq(Testing.Seam("Drag").Tracked(), 0, "Drag retains 0 entries when tracking disabled")
	expect.eq(Testing.Seam("Focus").Tracked(), 0, "Focus retains 0 entries when tracking disabled")
	expect.eq(Testing.Seam("LayoutReady").Tracked(), 0, "LayoutReady retains 0 entries when tracking disabled")
	expect.eq(Testing.Seam("Swipe").Tracked(), 0, "Swipe retains 0 entries when tracking disabled")

	pressable:Destroy()
	stopSec()
	drag:Destroy()
	roving:Destroy()
	fs:Destroy()
	fw:Destroy()
	swipe:Destroy()
	stopReady()
	Testing.EnableTracking(true)
end)

ptest("layer host · shared collectors order category frames and isolate native chrome", function()
	Testing.Seam("LayerHost").Reset()
	const baseSignal = Interfacer.Signal(1000)
	const scope, built = Interfacer.Scope(function()
		const tooltip = LayerHost.Get("tooltip", { Base = baseSignal })
		const modal = LayerHost.Get("modal", { Base = baseSignal })
		local frame: Frame
		LayerHost.ProvideBase(baseSignal, function()
			Interfacer.Cleanup(Interfacer.Mount(function()
				frame = Interfacer.New "Frame" { Name = "Portaled" } :: Frame
				return LayerHost.Portal("modal", frame)
			end))
		end)
		return { Tooltip = tooltip, modal = modal, Frame = frame }
	end)
	Interfacer.Flush()
	const tooltip, modal, frame = built.Tooltip, built.modal, built.Frame
	const tooltipGui, modalGui = tooltip.Parent, modal.Parent
	expect(tooltip:IsA("Frame") and tooltipGui:IsA("ScreenGui"), "a frame in a ScreenGui under the PlayerGui")
	expect.eq(tooltipGui.Parent, game:GetService("Players").LocalPlayer.PlayerGui)
	expect.eq(LayerHost.HostOf(frame), modal, "hostOf finds the host")
	expect.eq(tooltip.ZIndex, 1000 + LayerHost.LAYERS.tooltip)
	expect.eq(tooltipGui.ResetOnSpawn, false, "a respawn keeps the layers")
	expect.eq(modal.ZIndex, 1000 + LayerHost.LAYERS.modal)
	expect.eq(tooltipGui, modalGui, "overlay categories share one collector")
	expect(tooltip.ZIndex > modal.ZIndex, "a tooltip floats over a modal")
	expect.eq(LayerHost.Get("tooltip", { Base = baseSignal }), tooltip, "hosts are reused")
	expect.eq(LayerHost.Get("modal", { Base = 1000 }), modal, "numeric and reactive bases share one numeric host")
	const zeroDefault = LayerHost.Get("window")
	expect.eq(LayerHost.Get("window", { Base = 0 }), zeroDefault, "omitted and zero bases share default host")
	expect.eq(
		LayerHost.Get("window", { Base = Interfacer.Signal(0) }),
		zeroDefault,
		"reactive zero shares single default host without duplicates"
	)

	const chrome = LayerHost.Get("topbar", { Base = baseSignal })
	expect.eq(chrome.Parent.Name, "InterfacerPrimitives.topbar")
	expect.eq(chrome.Parent.ScreenInsets, Enum.ScreenInsets.TopbarSafeInsets)
	expect(chrome.Parent.DisplayOrder < modalGui.DisplayOrder, "modal scrims cover native chrome")

	const device = LayerHost.Get("window", { Base = baseSignal, Insets = Enum.ScreenInsets.DeviceSafeInsets })
	const ordinary = LayerHost.Get("window", { Base = baseSignal })
	expect.eq(ordinary.Parent.DisplayOrder, 1000)
	expect.eq(chrome.Parent.DisplayOrder, 1001)
	expect.eq(modalGui.DisplayOrder, 1002)
	expect(device ~= ordinary, "an explicit inset mode has its own host")
	expect.eq(device.Parent, ordinary.Parent, "fixed and ordinary content share a collector")
	expect.eq(device.Parent.ScreenInsets, Enum.ScreenInsets.None, "host frames apply their own safe geometry")
	expect.eq(
		LayerHost.Get("window", { Base = baseSignal, Insets = Enum.ScreenInsets.DeviceSafeInsets }),
		device,
		"the explicit host is cached"
	)

	const insetsBefore = LayerHost.Insets:Peek()
	LayerHost.Insets:Set(Enum.ScreenInsets.None)
	settle()
	expect.eq(device.Parent.ScreenInsets, Enum.ScreenInsets.None, "global changes never mutate the shared collector")
	expect.eq(
		ordinary.Parent.ScreenInsets,
		Enum.ScreenInsets.None,
		"collector stays full screen while host geometry follows global insets"
	)
	LayerHost.Insets:Set(insetsBefore)

	expect.eq(frame.Parent, modal, "a portal parents into the host")
	baseSignal:Set(2000)
	Interfacer.Flush()
	expect.eq(modal.ZIndex, 1000 + LayerHost.LAYERS.modal, "static 1000 host stays untouched for other callers")
	const movedHost = LayerHost.HostOf(frame) :: Frame
	expect(movedHost ~= nil and movedHost ~= modal, "portal re-targets onto new numeric base host")
	expect.eq(movedHost.ZIndex, 2000 + LayerHost.LAYERS.modal, "re-targeted portal host sits at new base")
	expect.eq(frame.Parent, movedHost)
	const movedGui = movedHost.Parent :: ScreenGui
	expect(movedGui.DisplayOrder >= 2000, "collector follows the new base")
	const numericShared = LayerHost.Get("popover", { Base = 2000 })
	expect.eq(numericShared.Parent, movedGui, "numeric literal shares collector with matching reactive base")
	scope:Destroy()
	expect.eq(frame.Parent, nil, "portaled instances die with their scope")
	expect(modal.Parent ~= nil, "hosts outlive scopes")

	const portalBase = Interfacer.Signal(3000)
	local portalChild: Frame
	const portalScope = Interfacer.Scope(function()
		Interfacer.Cleanup(Interfacer.Mount(function()
			portalChild = Interfacer.New "Frame" { Name = "PruneProbe" } :: Frame
			return LayerHost.Portal("popover", portalChild, { Base = portalBase })
		end))
	end)
	Interfacer.Flush()
	const host3000 = portalChild.Parent :: Frame
	const gui3000 = host3000.Parent :: ScreenGui
	expect(host3000 ~= nil and gui3000 ~= nil, "portal creates unpinned host for base 3000")
	portalBase:Set(4000)
	Helpers.Drain()
	expect.eq(host3000.Parent, nil, "abandoned portal host is pruned after reactive base shift")
	expect.eq(gui3000.Parent, nil, "and its empty collector is pruned too")
	const host4000 = portalChild.Parent :: Frame
	const gui4000 = host4000.Parent :: ScreenGui
	portalScope:Destroy()
	Helpers.Drain()
	expect.eq(host4000.Parent, nil, "unmounting portal prunes unpinned host")
	expect.eq(gui4000.Parent, nil, "and its empty collector")

	Testing.Seam("LayerHost").Reset()
end)

ptest("layer host · VR shares content and overlay collectors without replacing live hosts", function()
	LayerHost.Root:Set(nil)
	const retired, stale = Interfacer.Scope(function()
		const base = Interfacer.Signal(2000)
		return { window = LayerHost.Get("window", { Base = base }), Backdrop = LayerHost.Backdrop("window", base) }
	end)
	retired:Destroy()
	const base = Interfacer.Signal(1000)
	const scope, built = Interfacer.Scope(function()
		const backdrop = LayerHost.Backdrop("window", base)
		const window = LayerHost.Get("window", { Base = base })
		const popover = LayerHost.Get("popover", { Base = base })
		local child: Frame
		Interfacer.Cleanup(Interfacer.Mount(function()
			child = Interfacer.New "Frame" { Name = "VRPortaled" } :: Frame
			return LayerHost.Portal("popover", child, { Base = base })
		end))
		return { window = window, popover = popover, Backdrop = backdrop, Child = child }
	end)
	const contentGui, overlayGui = built.window.Parent, built.popover.Parent
	const custom = Instance.new("Frame")
	expect(stale.window.Parent ~= nil and stale.Backdrop.Parent ~= nil, "cached hosts outlive the retired page scope")
	expect(contentGui ~= overlayGui, "desktop keeps its distinct collectors")
	Interfacer.Responsive.Platform:Set("vr")
	Interfacer.Flush()
	expect.eq(built.window.Parent, overlayGui, "the existing content host moves to the overlay collector")
	expect.eq(built.popover.Parent, overlayGui, "the existing popup host keeps that collector")
	expect.eq(built.Backdrop.Parent, overlayGui, "the content backdrop follows the same projection")
	expect.eq(built.Child.Parent, built.popover, "a portaled child keeps its public host")
	expect.eq(LayerHost.Get("window", { Base = base }), built.window, "get preserves the live content handle")
	expect.eq(LayerHost.HostOf(built.Child), built.popover, "hostOf survives the move")
	expect(built.popover.ZIndex > built.window.ZIndex, "the popup paints above the window in one Sibling tree")
	expect.eq((contentGui :: ScreenGui).Enabled, false, "the empty old projection is disabled")
	expect.eq(contentGui.Parent, nil, "and pruned from the tree")
	LayerHost.Root:Set(custom)
	const customWindow = LayerHost.Get("window", { Base = base })
	const customPopover = LayerHost.Get("popover", { Base = base })
	expect.eq(customWindow.Parent, custom, "custom content roots stay caller-owned")
	expect.eq(customPopover.Parent, custom, "custom overlay roots keep their normal ordering")
	LayerHost.Root:Set(nil)
	Interfacer.Responsive.Platform:Set("pc")
	Interfacer.Flush()
	const returnedGui = built.window.Parent :: ScreenGui
	expect(
		returnedGui ~= nil and returnedGui ~= overlayGui and returnedGui:IsA("ScreenGui"),
		"the same host returns to a desktop content collector"
	)
	expect.eq(built.popover.Parent, overlayGui, "desktop overlay host remains stable")
	expect.eq(built.Backdrop.Parent, returnedGui, "its existing backdrop returns too")
	expect.eq(returnedGui.Enabled, true, "the returned projection is enabled")
	scope:Destroy()
	custom:Destroy()
end)

ptest("layer host · fixed insets retain modal ordering at high layer bases", function()
	const pg = game:GetService("Players").LocalPlayer.PlayerGui
	for _, reverse in { false, true } do
		Testing.Seam("LayerHost").Reset()
		const gui = Helpers.screen("InterfacerPrimitives.LayerOrderSpec")
		gui.ScreenInsets = Enum.ScreenInsets.None
		gui.DisplayOrder = 1000000000
		LayerHost.Root:Set(gui)
		const scope, built = Interfacer.Scope(function()
			const highBase = 999998100
			local modal = if reverse then LayerHost.Get("modal", { Base = highBase }) else nil
			const ordinary = LayerHost.Get("window", { Base = highBase })
			const fixed = LayerHost.Get("window", { Base = highBase, Insets = Enum.ScreenInsets.DeviceSafeInsets })
			modal = modal or LayerHost.Get("modal", { Base = highBase })
			const menu = LayerHost.Get("dropdown", { Base = highBase })
			const scrim = LayerHost.Backdrop("modal", highBase)
			const samples = {}
			for _, host in { ordinary, fixed, menu, modal } do
				table.insert(
					samples,
					Interfacer.New "Frame" {
						Name = "Sample",
						Parent = host,
						Position = UDim2.fromOffset(200, 200),
						Size = UDim2.fromOffset(60, 60),
						InputSink = Enum.InputSink.All,
					}
				)
			end
			return { hosts = { ordinary, fixed, menu, modal }, samples = samples, scrim = scrim }
		end)
		settle()
		const orders = {}
		const sample = built.samples[4]
		const at = sample.AbsolutePosition + sample.AbsoluteSize / 2
		for rank, hit in pg:GetGuiObjectsAtPosition(at.X, at.Y) do
			for index, own in built.samples do
				if hit == own then
					orders[index] = rank
				end
			end
		end
		for index = 1, 3 do
			expect(
				orders[index] ~= nil and orders[4] ~= nil and orders[4] < orders[index],
				"the modal draws above every window and menu regardless of creation order"
			)
		end
		expect.eq(built.hosts[1].ZIndex, built.hosts[2].ZIndex, "fixed and ordinary windows share their layer")
		expect(
			built.scrim.ZIndex > built.hosts[3].ZIndex and built.scrim.ZIndex < built.hosts[4].ZIndex,
			"the scrim dims lower layers"
		)
		scope:Destroy()
		Testing.Seam("LayerHost").Reset()
		gui:Destroy()
	end
end)

ctest("layer host · a root in a Global-ordered ScreenGui warns once, and a Sibling one not at all", function()
	const LogService = game:GetService("LogService")
	const warnings = {}
	const connection = LogService.MessageOut:Connect(function(message: string, kind: Enum.MessageType)
		if kind == Enum.MessageType.MessageWarning and string.find(message, "ZIndexBehavior is Global", 1, true) then
			table.insert(warnings, message)
		end
	end)
	const function host(behavior: Enum.ZIndexBehavior, name: string): ScreenGui
		const gui = Helpers.screen(name)
		gui.ZIndexBehavior = behavior
		const area = Instance.new("Frame")
		area.Name = "Area"
		area.Parent = gui
		Testing.Seam("LayerHost").Reset()
		LayerHost.Root:Set(area)
		Interfacer.Scope(function()
			LayerHost.Get("modal")
			LayerHost.Get("toast")
		end):Destroy()
		return gui
	end
	const global = host(Enum.ZIndexBehavior.Global, "InterfacerPrimitives.GlobalSpec")
	const sibling = host(Enum.ZIndexBehavior.Sibling, "InterfacerPrimitives.SiblingSpec")
	settle()
	settle()
	connection:Disconnect()
	global:Destroy()
	sibling:Destroy()
	expect.eq(
		#warnings,
		1,
		`one warning for two hosts in the Global one, none for the Sibling one: {table.concat(warnings, " | ")}`
	)
	expect(string.find(warnings[1] or "", "InterfacerPrimitives.GlobalSpec", 1, true) ~= nil, "it names the ScreenGui")
end)

ctest("layer host · scoped display topbars normalize offset roots once and keep standalone origins", function()
	const gui = Helpers.screen("InterfacerPrimitives.TopbarOriginSpec")
	const root = Instance.new("Frame")
	root.BackgroundTransparency = 1
	root.Position = UDim2.fromOffset(37, 91)
	root.Size = UDim2.fromOffset(640, 480)
	root.Parent = gui
	const band = Rect.new(164, 0, 640, 58)
	const display = Interfacer.Signal({ Topbar = band, TopbarHeight = 58 } :: any)
	Testing.ProvideDisplay(display, function()
		LayerHost.Provide(root, function()
			const scope, normalized = Interfacer.Scope(function()
				const corner = Geometry.Track(root, "AbsolutePosition")
				return Interfacer.Computed(function()
					const _, origin = LayerHost.Topbar()
					return corner:Get() + origin
				end)
			end)
			settle()
			const inset, origin = LayerHost.Topbar()
			expect.eq(inset, band, "the rectangle remains in root-local pixels")
			expect.eq(origin, -root.AbsolutePosition, "the native absolute origin is removed once")
			expect.eq(normalized:Get(), Vector2.zero, "a root's corner maps to its local zero")
			const before = root.AbsolutePosition
			root.Position = UDim2.fromOffset(83, 147)
			expect(
				Helpers.advanceUntil(function()
					return normalized:Get() == Vector2.zero and root.AbsolutePosition ~= before
				end),
				"tracked placement uses the moving root's current origin"
			)
			display:Set(nil)
			const noBar, standaloneOrigin = LayerHost.Topbar()
			expect.eq(noBar, nil)
			expect.eq(standaloneOrigin, Vector2.zero, "a plugin-style standalone root retains its origin")
			Interfacer.Responsive.Platform:Set("vr")
			display:Set({ TopbarHeight = 68 })
			const vrBar, vrOrigin = LayerHost.Topbar()
			expect.eq(vrBar, nil)
			expect.eq(vrOrigin, Vector2.zero, "VR displays without an in-panel topbar retain their origin")
			scope:Destroy()
		end)
	end)
	gui:Destroy()
end)

ptest("layer host · replaced empty collectors are destroyed and cannot be reparented", function()
	const pg = game:GetService("Players").LocalPlayer.PlayerGui
	Testing.Seam("LayerHost").Reset()
	LayerHost.Root:Set(nil)

	const base1 = Interfacer.Signal(1000)
	const scope, built = Interfacer.Scope(function()
		return {
			window = LayerHost.Get("window", { Base = base1 }),
			popover = LayerHost.Get("popover", { Base = base1 }),
		}
	end)
	Interfacer.Flush()

	const oldContentGui = built.window.Parent :: ScreenGui
	const overlayGui = built.popover.Parent :: ScreenGui
	expect(oldContentGui ~= overlayGui, "desktop starts with distinct content and overlay collectors")
	local contentDestroyed = false
	oldContentGui.Destroying:Once(function()
		contentDestroyed = true
	end)

	Interfacer.Responsive.Platform:Set("vr")
	Interfacer.Flush()
	Helpers.frames(1)
	expect.eq(built.window.Parent, overlayGui, "content host moved to overlay collector")
	expect.eq(contentDestroyed, true, "empty replaced content collector fired Destroying")
	expect.eq(oldContentGui.Enabled, false)
	expect.eq(oldContentGui.Parent, nil)
	const okReparent = pcall(function()
		oldContentGui.Parent = pg
	end)
	expect.eq(okReparent, false, "destroyed collector locks Parent against reparenting")

	const base2 = Interfacer.Signal(2000)
	const scope2, built2 = Interfacer.Scope(function()
		return {
			window = LayerHost.Get("window", { Base = base2 }),
		}
	end)
	Interfacer.Flush()
	const vrOverlayGui = built2.window.Parent :: ScreenGui
	expect(
		vrOverlayGui ~= nil and vrOverlayGui ~= overlayGui,
		"vr base at distinct offset has its own overlay collector"
	)
	local overlayDestroyed = false
	vrOverlayGui.Destroying:Once(function()
		overlayDestroyed = true
	end)
	Interfacer.Responsive.Platform:Set("pc")
	Interfacer.Flush()
	Helpers.frames(1)
	const desktopContentGui = built2.window.Parent :: ScreenGui
	expect(desktopContentGui ~= vrOverlayGui, "leaving vr moves content host back to desktop collector")
	expect.eq(overlayDestroyed, true, "empty replaced overlay collector fired Destroying")
	expect.eq(vrOverlayGui.Enabled, false)
	expect.eq(vrOverlayGui.Parent, nil)
	const okOverlayReparent = pcall(function()
		vrOverlayGui.Parent = pg
	end)
	expect.eq(okOverlayReparent, false, "destroyed overlay collector locks Parent")

	scope2:Destroy()
	scope:Destroy()
	Testing.Seam("LayerHost").Reset()
end)

test(
	"layer host · portal prunes unpinned hosts via mountPortal owner across unscope, early destroy, and re-target",
	function()
		const simEnv = Helpers.sert.env.new({
			isClient = true,
			signalBehavior = "Immediate",
			datatypes = Compat,
		})
		const fluxCompat = require("@interfacer/Compat") :: any
		const prevInst = fluxCompat.Instance
		fluxCompat.Instance = simEnv.Instance

		const ok, err = pcall(function()
			const customRoot = simEnv.Instance.new("Frame")
			customRoot.Name = "PortalRoot"
			LayerHost.Root:Set(customRoot)

			expect.eq(Interfacer.GetOwner(), nil, "test body has no Interfacer owner")
			const orphanChild = simEnv.Instance.new("Frame")
			orphanChild.Name = "OrphanChild"
			const orphanPortal = LayerHost.Portal("modal", orphanChild, { Base = 100 })
			const unmountOrphan = Interfacer.Mount(function()
				return orphanPortal
			end)
			Interfacer.Flush()
			const orphanHost = orphanChild.Parent
			expect(orphanHost ~= nil and orphanHost.Parent == customRoot, "orphan portal creates host under root")
			unmountOrphan()
			Helpers.Drain()
			expect.eq(orphanHost.Parent, nil, "unmounting portal created outside a scope prunes empty host")

			const open = Interfacer.Signal(true)
			local innerHost: Instance? = nil
			const outerScope = Interfacer.Scope(function()
				Interfacer.Cleanup(Interfacer.Mount(function()
					return Interfacer.Show(open, function()
						const child = simEnv.Instance.new("Frame")
						child.Name = "InnerChild"
						return LayerHost.Portal("popover", child, { Base = 200 })
					end)
				end))
			end)
			Interfacer.Flush()
			for _, child in customRoot:GetChildren() do
				if child.Name == "InterfacerPrimitives.popover" then
					innerHost = child
					break
				end
			end
			expect(innerHost ~= nil and innerHost.Parent == customRoot, "show branch mounts portal host")
			open:Set(false)
			Interfacer.Flush()
			Helpers.Drain()
			expect.eq(
				(innerHost :: Instance).Parent,
				nil,
				"closing show branch prunes unpinned host before outer scope disposes"
			)
			outerScope:Destroy()

			const baseSig = Interfacer.Signal(300)
			const tickSig = Interfacer.Signal(0)
			const showBody = Interfacer.Signal(true)
			local retargetChild: Instance? = nil
			const unmountRetarget = Interfacer.Mount(function()
				return LayerHost.Portal(
					"tooltip",
					Interfacer.Show(showBody, function()
						const child = simEnv.Instance.new("Frame")
						child.Name = "RetargetChild"
						retargetChild = child
						return child
					end),
					{
						Base = function()
							tickSig:Get()
							return baseSig:Get()
						end,
					}
				)
			end)
			Interfacer.Flush()
			const host300 = (retargetChild :: Instance).Parent :: Instance
			expect(host300 ~= nil and host300.Parent == customRoot, "base 300 host mounted")

			baseSig:Set(400)
			Interfacer.Flush()
			Helpers.Drain()
			const host400 = (retargetChild :: Instance).Parent :: Instance
			expect(host400 ~= nil and host400 ~= host300 and host400.Parent == customRoot, "moved to base 400 host")
			expect.eq(host300.Parent, nil, "old base 300 host pruned after reactive re-target")

			showBody:Set(false)
			Interfacer.Flush()
			tickSig:Set(1)
			Interfacer.Flush()
			Helpers.Drain()
			expect.eq(host400.Parent, customRoot, "same-host re-evaluation does not prune live mounted portal host")

			unmountRetarget()
			Helpers.Drain()
			expect.eq(host400.Parent, nil, "unmounting portal prunes host400")

			Testing.Seam("LayerHost").Reset()
		end)

		fluxCompat.Instance = prevInst
		simEnv:shutdown()
		if not ok then
			error(err, 0)
		end
	end
)

test("layer host · prunes custom-root plugin watches on pruneHost and backdrop Destroy", function()
	const fluxCompat = require("@interfacer/Compat") :: any
	const prevInst = fluxCompat.Instance
	const prevTypeof = fluxCompat.TypeOf
	const pluginGui: any = {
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
	const function makeFakeInstance(className: string): any
		const children: { any } = {}
		local parent: any = nil
		const inst: any = {
			ClassName = className,
			Name = className,
			ZIndex = 1,
			Visible = true,
			BackgroundTransparency = 0,
			BorderSizePixel = 0,
			Size = Compat.UDim2.new(),
			Position = Compat.UDim2.new(),
			AncestryChanged = Helpers.fakeSignal(),
			Destroying = Helpers.fakeSignal(),
			IsA = function(_, cls: string)
				return cls == className or cls == "GuiObject" or cls == "Instance"
			end,
			FindFirstAncestorWhichIsA = function(_, cls: string)
				local cur = parent
				while cur ~= nil do
					if type(cur.IsA) == "function" and cur:IsA(cls) then
						return cur
					end
					cur = cur.Parent
				end
				return nil
			end,
			GetChildren = function()
				return table.clone(children)
			end,
			GetFullName = function(self)
				return self.Name
			end,
		}
		function inst:Destroy()
			inst.Destroying:Fire()
			if parent ~= nil and type(parent._removeChild) == "function" then
				parent:_removeChild(inst)
			end
			parent = nil
			for _, child in table.clone(children) do
				child:Destroy()
			end
		end
		function inst:_addChild(child: any)
			table.insert(children, child)
		end
		function inst:_removeChild(child: any)
			const idx = table.find(children, child)
			if idx ~= nil then
				table.remove(children, idx)
			end
		end
		return setmetatable(inst, {
			__index = function(_, key: string)
				if key == "Parent" then
					return parent
				end
				return nil
			end,
			__newindex = function(self, key: string, value: any)
				if key == "Parent" then
					if parent ~= nil and type(parent._removeChild) == "function" then
						parent:_removeChild(self)
					end
					parent = value
					if value ~= nil and type(value._addChild) == "function" then
						value:_addChild(self)
					end
				else
					rawset(self, key, value)
				end
			end,
		})
	end
	fluxCompat.Instance = {
		new = function(className: string)
			return makeFakeInstance(className)
		end,
	}
	fluxCompat.TypeOf = function(value: any): string
		if type(value) == "table" and type(value.IsA) == "function" then
			return "Instance"
		end
		return prevTypeof(value)
	end

	const ok, err = pcall(function()
		const customRoot = makeFakeInstance("Frame")
		customRoot.Name = "PluginRoot"
		customRoot.Parent = pluginGui
		const customAncestry = customRoot.AncestryChanged
		LayerHost.Root:Set(customRoot)

		const child = makeFakeInstance("Frame")
		const unmountPortal = Interfacer.Mount(function()
			return LayerHost.Portal("modal", child, { Base = 100 })
		end)
		Interfacer.Flush()
		expect.eq(pluginGui.WindowFocusReleased:listeners(), 1, "portal under PluginGui customRoot starts watch")
		expect.eq(customAncestry:listeners(), 1, "watchCustomRoot connects AncestryChanged")

		unmountPortal()
		Helpers.Drain()
		expect.eq(
			pluginGui.WindowFocusReleased:listeners(),
			0,
			"pruneHost stops PluginHost.watch after last host leaves"
		)
		expect.eq(customAncestry:listeners(), 0, "pruneHost disconnects customRoot AncestryChanged")

		const backdrop = LayerHost.Backdrop("modal", 100)
		expect.eq(pluginGui.WindowFocusReleased:listeners(), 1, "backdrop starts PluginHost.watch")
		expect.eq(customAncestry:listeners(), 1, "backdrop connects AncestryChanged")

		backdrop:Destroy()
		expect.eq(pluginGui.WindowFocusReleased:listeners(), 0, "backdrop Destroy stops PluginHost.watch")
		expect.eq(customAncestry:listeners(), 0, "backdrop Destroy disconnects AncestryChanged")

		const pinnedHost = LayerHost.Get("window", { Base = 100 })
		expect.eq(pluginGui.WindowFocusReleased:listeners(), 1, "LayerHost.get starts PluginHost.watch")
		expect.eq(customAncestry:listeners(), 1, "LayerHost.get connects AncestryChanged")

		pinnedHost:Destroy()
		expect.eq(pluginGui.WindowFocusReleased:listeners(), 0, "pinned host Destroy stops PluginHost.watch")
		expect.eq(customAncestry:listeners(), 0, "pinned host Destroy disconnects AncestryChanged")

		const restrictedRoot: any = setmetatable({
			Name = "RestrictedRoot",
			Destroying = Helpers.fakeSignal(),
			IsA = function()
				return false
			end,
			FindFirstAncestorWhichIsA = function()
				return nil
			end,
			GetFullName = function()
				return "RestrictedRoot"
			end,
		}, {
			__index = function(_, key: string)
				if key == "AncestryChanged" then
					error("AncestryChanged restricted", 0)
				end
				return nil
			end,
		})
		LayerHost.Root:Set(restrictedRoot)
		const restrictedBackdrop = LayerHost.Backdrop("modal", 200)
		expect(restrictedBackdrop ~= nil, "backdrop on restricted custom root succeeds without throwing")
		restrictedBackdrop:Destroy()

		Testing.Seam("LayerHost").Reset()
	end)

	fluxCompat.Instance = prevInst
	fluxCompat.TypeOf = prevTypeof
	if not ok then
		error(err, 0)
	end
end)
