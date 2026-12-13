--!nonstrict
local Helpers
local Input
local PluginHost
if game ~= nil then
	const ReplicatedStorage = game:GetService("ReplicatedStorage")
	Helpers = require(ReplicatedStorage:WaitForChild("InterfacerPrimitives.unit"):WaitForChild("Helpers")) :: any
	const FP = ReplicatedStorage:WaitForChild("Interfacer"):WaitForChild("Primitives")
	Input = require(FP:WaitForChild("Input")) :: any
	PluginHost = require(FP:WaitForChild("PluginHost")) :: any
else
	Helpers = require("./Helpers")
	Input = require("../../../../src/Primitives/Input") :: any
	PluginHost = require("../../../../src/Primitives/PluginHost") :: any
end

const Testing = Helpers.Testing
const test = Helpers.test
const ctest = Helpers.ctest
const expect = Helpers.expect

const function makeMockPluginGui()
	const gui: any = {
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
	return gui
end

test("pluginHost · of returns nil safely for primitives, nil, and non-PluginGui mocks", function()
	expect.eq(PluginHost.Of(nil), nil)
	expect.eq(PluginHost.Of(42), nil)
	expect.eq(PluginHost.Of(true), nil)
	expect.eq(PluginHost.Of(false), nil)
	expect.eq(PluginHost.Of("PluginGui"), nil)
	expect.eq(PluginHost.Of(function() end), nil)
	expect.eq(PluginHost.Of({}), nil)
	expect.eq(PluginHost.Of({ IsA = true }), nil)
	expect.eq(
		PluginHost.Of({
			IsA = function()
				error("boom")
			end,
		}),
		nil
	)
	expect.eq(
		PluginHost.Of({
			IsA = function()
				return false
			end,
			FindFirstAncestorWhichIsA = function()
				error("ancestor boom")
			end,
		}),
		nil
	)

	const dock = makeMockPluginGui()
	expect.eq(PluginHost.Of(dock), dock, "PluginGui mock resolves to itself")

	const notDock = {
		IsA = function()
			return false
		end,
	}
	const badChild = {
		IsA = function()
			return false
		end,
		FindFirstAncestorWhichIsA = function()
			return notDock
		end,
	}
	expect.eq(PluginHost.Of(badChild), nil, "non-PluginGui ancestor returns nil")

	const child = {
		IsA = function()
			return false
		end,
		FindFirstAncestorWhichIsA = function(_, cls: string)
			return if cls == "PluginGui" then dock else nil
		end,
	}
	expect.eq(PluginHost.Of(child), dock, "child resolves to ancestor PluginGui")
end)

test("pluginHost · watch tracks reparenting between PluginGui hosts and cleans up on stop", function()
	Testing.Reset()
	const dockA = makeMockPluginGui()
	const dockB = makeMockPluginGui()
	local host: any = nil
	const target = {
		IsA = function()
			return false
		end,
		FindFirstAncestorWhichIsA = function(_, cls: string)
			return if cls == "PluginGui" then host else nil
		end,
	}

	const sync, stop = PluginHost.Watch(target)
	expect.eq(dockA.WindowFocusReleased:listeners(), 0)
	expect.eq(dockB.WindowFocusReleased:listeners(), 0)

	host = dockA
	sync()
	expect.eq(dockA.WindowFocusReleased:listeners(), 1, "reparenting into dockA attaches watch")

	sync()
	expect.eq(dockA.WindowFocusReleased:listeners(), 1, "redundant sync keeps single watch")

	host = dockB
	sync()
	expect.eq(dockA.WindowFocusReleased:listeners(), 0, "moving to dockB detaches dockA")
	expect.eq(dockB.WindowFocusReleased:listeners(), 1, "moving to dockB attaches dockB")

	host = nil
	sync()
	expect.eq(dockB.WindowFocusReleased:listeners(), 0, "detaching stops dockB watch")

	host = dockA
	sync()
	expect.eq(dockA.WindowFocusReleased:listeners(), 1)
	stop()
	expect.eq(dockA.WindowFocusReleased:listeners(), 0, "stop disconnects active watch")
	stop()
	expect.eq(dockA.WindowFocusReleased:listeners(), 0, "stop is idempotent")
	Testing.Reset()
end)

test("pluginHost · selectionChangedSignal and headless canSelect guards", function()
	const sig = Helpers.fakeSignal()
	expect.eq(PluginHost.SelectionChangedSignal(nil), nil)
	expect.eq(PluginHost.SelectionChangedSignal(123), nil)
	expect.eq(PluginHost.SelectionChangedSignal("x"), nil)
	expect.eq(PluginHost.SelectionChangedSignal({}), nil)
	expect.eq(PluginHost.SelectionChangedSignal({ SelectionChanged = sig }), sig)

	expect.eq(PluginHost.CanSelectHost({} :: any), false)
	expect.eq(PluginHost.CanSelect({} :: any), false)
	expect(Input ~= nil)
end)

ctest("pluginHost · canSelectHost and canSelect evaluate mounted Roblox GuiObjects", function()
	const gui = Helpers.screen("InterfacerPrimitives.PluginHostSpec")
	const clip = Instance.new("Frame")
	clip.Size = UDim2.fromOffset(100, 100)
	clip.Position = UDim2.fromOffset(20, 20)
	clip.ClipsDescendants = true
	clip.Parent = gui

	const btn = Instance.new("TextButton")
	btn.Size = UDim2.fromOffset(40, 30)
	btn.Position = UDim2.fromOffset(10, 10)
	btn.Selectable = true
	btn.Interactable = true
	btn.Visible = true
	btn.Parent = clip

	const detached = Instance.new("TextButton")
	detached.Size = UDim2.fromOffset(40, 30)
	detached.Selectable = true

	Helpers.advance(0.05)

	const ok, err = pcall(function()
		expect.eq(PluginHost.Of(btn), nil, "ScreenGui child has no PluginGui host")
		expect.eq(PluginHost.CanSelectHost(detached), false, "unparented instance cannot host selection")
		expect.eq(PluginHost.CanSelectHost(btn), true, "PlayerGui ScreenGui hosts selection")
		expect.eq(PluginHost.CanSelect(detached), false, "detached button is not selectable")
		expect.eq(PluginHost.CanSelect(btn), true, "visible mounted button is selectable")

		btn.Visible = false
		expect.eq(PluginHost.CanSelect(btn), false, "invisible button is not selectable")
		btn.Visible = true

		btn.Selectable = false
		expect.eq(PluginHost.CanSelect(btn), false, "non-selectable button is rejected")
		btn.Selectable = true

		btn.Interactable = false
		expect.eq(PluginHost.CanSelect(btn), false, "non-interactable button is rejected")
		btn.Interactable = true

		gui.Enabled = false
		expect.eq(PluginHost.CanSelect(btn), false, "disabled ScreenGui rejects selection")
		gui.Enabled = true

		btn.Position = UDim2.fromOffset(500, 500)
		Helpers.advance(0.05)
		expect.eq(PluginHost.CanSelect(btn), false, "button clipped outside ClipsDescendants parent is rejected")

		expect(PluginHost.SelectionChangedSignal(btn) ~= nil, "GuiBase2d button returns SelectionChanged signal")
		expect(
			PluginHost.SelectionChangedSignal(gui) ~= nil,
			"ScreenGui inherits GuiBase2d and returns SelectionChanged"
		)
		const folder = Instance.new("Folder")
		expect.eq(PluginHost.SelectionChangedSignal(folder), nil, "Folder is not a GuiBase2d")
		folder:Destroy()
	end)

	detached:Destroy()
	gui:Destroy()
	if not ok then
		error(err, 0)
	end
end)

test("pluginHost · isPluginGui, isDescendantOrSelf, and watchAncestry reparenting", function()
	Testing.Reset()
	const dockA = makeMockPluginGui()
	const dockB = makeMockPluginGui()
	expect.eq(PluginHost.IsPluginGui(nil), false)
	expect.eq(PluginHost.IsPluginGui(42), false)
	expect.eq(PluginHost.IsPluginGui({}), false)
	expect.eq(PluginHost.IsPluginGui(dockA), true)

	const anc = { Name = "Anc" } :: any
	const desc = {
		IsDescendantOf = function(_, target: any)
			return target == anc
		end,
	} :: any
	expect.eq(PluginHost.IsDescendantOrSelf(anc, anc), true)
	expect.eq(PluginHost.IsDescendantOrSelf(desc, anc), true)
	expect.eq(PluginHost.IsDescendantOrSelf({} :: any, anc), false)

	local host: any = dockA
	const ancestry = Helpers.fakeSignal()
	const node = {
		AncestryChanged = ancestry,
		IsA = function()
			return false
		end,
		FindFirstAncestorWhichIsA = function(_, cls: string)
			return if cls == "PluginGui" then host else nil
		end,
	}
	const stop = PluginHost.WatchAncestry(node)
	expect.eq(dockA.WindowFocusReleased:listeners(), 1)
	expect.eq(ancestry:listeners(), 1)

	host = dockB
	ancestry:Fire()
	expect.eq(dockA.WindowFocusReleased:listeners(), 0)
	expect.eq(dockB.WindowFocusReleased:listeners(), 1)

	stop()
	stop()
	expect.eq(dockB.WindowFocusReleased:listeners(), 0)
	expect.eq(ancestry:listeners(), 0)
	Testing.Reset()
end)
