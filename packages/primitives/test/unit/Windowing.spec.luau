--!nonstrict
local Helpers
if game ~= nil then
	Helpers =
		require(game:GetService("ReplicatedStorage"):WaitForChild("InterfacerPrimitives.unit"):WaitForChild("Helpers")) :: any
else
	Helpers = require("./Helpers")
end
const Testing = Helpers.Testing

const Compat = Helpers.Compat
const Interfacer = Helpers.Interfacer
const InterfacerPrimitives = Helpers.InterfacerPrimitives
const IS_ROBLOX = Helpers.IS_ROBLOX
const ctest = Helpers.ctest
const ptest = Helpers.ptest
const serverTest = if not Helpers.PLAYER then (if IS_ROBLOX then Helpers.ctest else Helpers.test) else Helpers.Skip
const expect = Helpers.expect
const mount = Helpers.Mount
const settle = Helpers.settle
const test = Helpers.test

const Vector2 = Compat.Vector2

const CoreGui = InterfacerPrimitives.CoreGui
const Drag = InterfacerPrimitives.Drag
const LayerHost = InterfacerPrimitives.LayerHost
const WindowManager = InterfacerPrimitives.WindowManager

test("drag · moves by its handle, stays in its area, and reports the edge it parks against", function()
	const scope, built = Interfacer.Scope(function()
		const position = Interfacer.Signal(Vector2.new(200, 200))
		const drag = Drag.New({
			Size = function(): Vector2
				return Vector2.new(80, 240)
			end,
			Area = function(): Vector2
				return Vector2.new(800, 600)
			end,
			Position = Interfacer.Model(position),
			Snap = 24,
			Margin = 8,
		})
		return { Drag = drag, Position = position }
	end)
	const drag = built.Drag

	expect.eq(drag.Dragging:Get(), false, "nothing is moving yet")
	expect.eq(drag.Edge:Get(), nil, "and it sits loose in the middle")

	Testing.Seam("Drag").Gesture(drag, Vector2.new(240, 260), Vector2.new(340, 300), false)
	expect.eq(drag.Dragging:Get(), true, "a gesture is under way")
	expect.eq(drag.Position:Get(), Vector2.new(300, 240), "it follows the pointer by the same delta")
	expect.eq(built.Position:Get(), Vector2.new(300, 240), "and writes through the model")

	Testing.Seam("Drag").Gesture(drag, Vector2.new(340, 300), Vector2.new(-400, 300))
	expect.eq(drag.Position:Get().X, 8, "the margin is as far left as it goes")
	expect.eq(drag.Edge:Get(), "left", "and that close counts as parked")

	drag.SetPosition(Vector2.new(10000, 10000))
	expect.eq(drag.Position:Get(), Vector2.new(712, 352), "the far corner, less its size and margin")
	expect.eq(drag.Edge:Get(), "right", "nearest the side it reached first")

	drag.SetPosition(Vector2.new(400, 300))
	expect.eq(drag.Edge:Get(), nil, "loose again")
	drag:Destroy()
	scope:Destroy()
end)

test("drag · holding an edge does not park or turn until release, and reversal remains continuous", function()
	const scope, drag = Interfacer.Scope(function()
		return Drag.New({
			Size = function()
				return Vector2.new(80, 60)
			end,
			Area = function()
				return Vector2.new(800, 600)
			end,
			DefaultPosition = Vector2.new(300, 200),
			Flush = true,
			Margin = 8,
		})
	end)
	Testing.Seam("Drag").Gesture(drag, Vector2.new(340, 230), Vector2.new(2, 230), false)
	expect.eq(drag.Position:Get(), Vector2.new(0, 200), "a held pointer clamps at the physical boundary")
	expect.eq(drag.Edge:Get(), nil, "crossing an edge while held does not change the parked layout")
	Testing.Seam("Drag").Gesture(drag, Vector2.new(2, 230), Vector2.new(122, 230), false)
	expect.eq(drag.Position:Get(), Vector2.new(120, 200), "reversal follows the complete pointer delta")
	expect.eq(drag.Edge:Get(), nil)
	Testing.Seam("Drag").Gesture(drag, Vector2.new(122, 230), Vector2.new(-100, 230))
	expect.eq(drag.Position:Get(), Vector2.new(0, 200), "release outside parks flush")
	expect.eq(drag.Edge:Get(), "left")
	Testing.Seam("Drag").Gesture(drag, Vector2.new(20, 230), Vector2.new(21, 230), false)
	expect.eq(drag.Position:Get().X, 1, "leaving a flush edge has no eight-pixel jump")
	drag:Destroy()
	scope:Destroy()
end)

test("drag · one local pointer candidate commits all boundaries and stable corner ties", function()
	const extent = Interfacer.Signal(Vector2.new(80, 60))
	const scope, drag = Interfacer.Scope(function()
		return Drag.New({
			Size = function()
				return extent:Get()
			end,
			Area = function()
				return Vector2.new(800, 600)
			end,
			Origin = function()
				return Vector2.new(100, 50)
			end,
			DefaultPosition = Vector2.new(300, 200),
			Flush = true,
		})
	end)
	for _, case in
		{
			{ "left", Vector2.new(102, 350) },
			{ "right", Vector2.new(898, 350) },
			{ "top", Vector2.new(500, 52) },
			{ "bottom", Vector2.new(500, 648) },
			{ "left", Vector2.new(100, 50) },
			{ "right", Vector2.new(900, 650) },
		}
	do
		drag.SetPosition(Vector2.new(300, 200))
		Testing.Seam("Drag").Gesture(drag, Vector2.new(440, 280), case[2], false)
		expect.eq(drag.SnapCandidate:Get(), case[1], "preview uses the pointer translated by its host origin")
		Testing.Seam("Drag").Gesture(drag, case[2], case[2])
		expect.eq(drag.Edge:Get(), case[1], "release commits the previewed edge, including ties")
		expect.eq(drag.SnapCandidate:Get(), nil, "the transient candidate retires after drop")
	end
	extent:Set(Vector2.new(120, 100))
	Interfacer.Flush()
	expect.eq(drag.Edge:Get(), "right", "packing extent changes preserve the committed candidate")
	expect.eq(drag.Position:Get().X, 680, "the new extent stays against its committed boundary")
	drag:Destroy()
	scope:Destroy()
end)

test("drag · a disabled drag never starts, and `false` snapping never parks", function()
	const scope, built = Interfacer.Scope(function()
		const disabled = Interfacer.Signal(true)
		const drag = Drag.New({
			Size = function(): Vector2
				return Vector2.new(100, 100)
			end,
			Area = function(): Vector2
				return Vector2.new(500, 500)
			end,
			DefaultPosition = Vector2.new(50, 50),
			Disabled = disabled,
			Snap = false,
		})
		return { Drag = drag, Disabled = disabled }
	end)
	const drag = built.Drag

	Testing.Seam("Drag").Gesture(drag, Vector2.new(60, 60), Vector2.new(200, 200))
	expect.eq(drag.Position:Get(), Vector2.new(50, 50), "a disabled drag doesn't move")
	expect.eq(drag.Dragging:Get(), false)

	built.Disabled:Set(false)
	Interfacer.Flush()
	Testing.Seam("Drag").Gesture(drag, Vector2.new(60, 60), Vector2.new(70, 70))
	expect.eq(drag.Position:Get(), Vector2.new(60, 60), "and moves once it is allowed")

	drag.SetPosition(Vector2.new(0, 0))
	expect.eq(drag.Edge:Get(), nil, "`snap = false` never reports an edge, however close it sits")
	drag:Destroy()
	scope:Destroy()
end)

test("window manager · stack ordering, overlays, minimized presenter, claims, and geometry store", function()
	WindowManager.Configure({
		Load = function(id)
			if id == "saved" then
				return { x = 10, y = 20, Width = 320, Height = 240 }
			end
			return nil
		end,
		Save = function() end,
	})
	expect.eq(WindowManager.Geometry("saved"), { x = 10, y = 20, Width = 320, Height = 240 })
	local saves = 0
	WindowManager.Configure({
		Save = function()
			saves += 1
		end,
	})
	const g = { x = 50, y = 60, Width = 400, Height = 300 }
	WindowManager.Remember("win.a", g)
	WindowManager.Remember("win.a", g)
	expect.eq(saves, 1, "identical geometry skips duplicate save")
	expect.eq(WindowManager.Geometry("win.a"), g)

	const function makeFakeWindow(name: string)
		const open = Interfacer.Signal(true)
		const minimized = Interfacer.Signal(false)
		const elem = Helpers.fakeElement(0, 0, 200, 150)
		const handle = name
		const function setMinimized(v: boolean)
			minimized:Set(v)
		end
		const function close()
			open:Set(false)
		end
		const entry = {
			Element = function()
				return elem
			end,
			Visible = function()
				return open:Peek()
			end,
			Close = close,
			Handle = handle,
			Minimized = function()
				return minimized:Peek()
			end,
			SetMinimized = setMinimized,
		}
		return {
			Name = name,
			Open = open,
			Minimized = minimized,
			SetMinimized = setMinimized,
			Close = close,
			Handle = handle,
		},
			entry,
			elem
	end

	const w1, e1 = makeFakeWindow("first")
	const w2, e2 = makeFakeWindow("second")
	const w3, e3 = makeFakeWindow("third")
	const overlayElem = Helpers.fakeElement(0, 0, 100, 100)
	const overlayEntry = {
		Element = function()
			return overlayElem
		end,
		Visible = function()
			return true
		end,
		Close = function() end,
		Handle = overlayElem,
		Overlay = function()
			return true
		end,
	}

	const u1 = WindowManager.Register(e1)
	const u2 = WindowManager.Register(e2)
	const u3 = WindowManager.Register(e3)
	const uo = WindowManager.Register(overlayEntry)

	expect.eq(WindowManager.Focused:Get(), w3.Handle)
	expect.eq(WindowManager.Depth(w1.Handle), 1)
	expect.eq(WindowManager.Depth(w3.Handle), 3)
	expect.eq(WindowManager.Depth(overlayElem), 0)
	expect.eq(WindowManager.Ceiling(), 4)
	expect.eq(WindowManager.Overlays(), { overlayElem })
	expect.eq(#WindowManager.Windows(), 4)
	expect.eq(#WindowManager.Others(w2.Handle), 3)

	WindowManager.Focus(w1.Handle)
	expect.eq(WindowManager.Focused:Get(), w1.Handle)
	expect.eq(WindowManager.Depth(w1.Handle), 3)

	w2.SetMinimized(true)
	const restore = WindowManager.MinimizeOthers(w3.Handle)
	expect.eq(w1.Minimized:Get(), true)
	expect.eq(w2.Minimized:Get(), true)
	expect.eq(w3.Minimized:Get(), false)
	restore()
	restore()
	expect.eq(w1.Minimized:Get(), false)
	expect.eq(w2.Minimized:Get(), true)

	WindowManager.CloseAll()
	expect.eq(w1.Open:Get(), false)
	expect.eq(WindowManager.Overlays(), { overlayElem })
	u1()
	u2()
	u3()
	uo()
end)

test("window manager · new() and provide() isolate focus, depths, geometry, and Input routing", function()
	const InputSeam = Testing.Seam("Input")
	const Enum = Compat.Enum
	const mgrA = WindowManager.New()
	const mgrB = WindowManager.New()

	WindowManager.Provide(mgrA, function()
		expect.eq(WindowManager.Current(), mgrA)
		WindowManager.Configure({
			Load = function(id)
				return if id == "panel" then { x = 11, y = 22, Width = 200, Height = 100 } else nil
			end,
		})
	end)
	WindowManager.Provide(mgrB, function()
		expect.eq(WindowManager.Current(), mgrB)
		WindowManager.Configure({
			Load = function(id)
				return if id == "panel" then { x = 33, y = 44, Width = 300, Height = 200 } else nil
			end,
		})
	end)
	expect.eq(mgrA.Geometry("panel").x, 11)
	expect.eq(mgrB.Geometry("panel").x, 33)
	expect.eq(WindowManager.Geometry("panel"), nil, "default manager stays separate")

	const a1Open = Interfacer.Signal(true)
	const a2Open = Interfacer.Signal(true)
	const b1Open = Interfacer.Signal(true)
	const a1Elem = Helpers.fakeElement(0, 0, 100, 100)
	const a2Elem = Helpers.fakeElement(200, 0, 100, 100)
	const b1Elem = Helpers.fakeElement(0, 0, 100, 100)

	const ua1 = WindowManager.Provide(mgrA, function()
		return WindowManager.Register({
			Element = function()
				return a1Elem
			end,
			Visible = function()
				return a1Open:Peek()
			end,
			Close = function()
				a1Open:Set(false)
			end,
			Handle = "a1",
		})
	end)
	const ua2 = WindowManager.Provide(mgrA, function()
		return WindowManager.Register({
			Element = function()
				return a2Elem
			end,
			Visible = function()
				return a2Open:Peek()
			end,
			Close = function()
				a2Open:Set(false)
			end,
			Handle = "a2",
		})
	end)
	const ub1 = WindowManager.Provide(mgrB, function()
		return WindowManager.Register({
			Element = function()
				return b1Elem
			end,
			Visible = function()
				return b1Open:Peek()
			end,
			Close = function()
				b1Open:Set(false)
			end,
			Handle = "b1",
		})
	end)

	expect.eq(mgrA.Focused:Get(), "a2")
	expect.eq(mgrB.Focused:Get(), "b1")
	expect.eq(WindowManager.Focused:Get(), nil)
	expect.eq(mgrA.Depth("a1"), 1)
	expect.eq(mgrA.Depth("a2"), 2)

	InputSeam.DispatchBegan(
		{
			UserInputType = Enum.UserInputType.MouseButton1,
			Position = Vector2.new(50, 50),
		} :: any,
		false,
		nil
	)
	expect.eq(mgrA.Focused:Get(), "a1", "click on a1 via Input focuses a1 in mgrA")
	expect.eq(mgrA.Depth("a1"), 2)
	expect.eq(mgrB.Focused:Get(), "b1")
	expect.eq(WindowManager.Focused:Get(), nil)

	WindowManager.Provide(mgrA, function()
		WindowManager.CloseAll()
	end)
	expect.eq(a1Open:Get(), false)
	expect.eq(a2Open:Get(), false)
	expect.eq(b1Open:Get(), true, "closeAll in mgrA leaves mgrB windows open")

	ua1()
	ua2()
	ub1()
	mgrA:Destroy()
	mgrB:Destroy()
	expect.eq(mgrA.Focused:Peek(), nil)
end)

serverTest("core gui · server leases stay synchronous, counted and scoped without native core scripts", function()
	CoreGui.ReleaseAll()
	const function synchronous(callback)
		const thread = coroutine.create(callback)
		const ok, message = coroutine.resume(thread)
		const completed = coroutine.status(thread) == "dead"
		if not completed then
			if task and task.cancel then
				task.cancel(thread)
			else
				coroutine.close(thread)
			end
		end
		expect.eq(ok, true, tostring(message))
		expect.eq(completed, true, "native core-script calls never suspend the server adapter")
	end
	local first
	synchronous(function()
		first = CoreGui.Hide({ All = true, Topbar = true, Chat = true, ResetButton = true, TouchControls = true })
	end)
	expect.eq(CoreGui.Hidden:Get(), true)
	for _, kind in Testing.Seam("CoreGui").Types do
		expect.eq(CoreGui.State:Get().Types[kind], true, "the logical type lease is counted")
	end
	expect.eq(CoreGui.State:Get().Topbar, true)
	expect.eq(CoreGui.State:Get().Chat, true)
	expect.eq(CoreGui.State:Get().ResetButton, true)
	expect.eq(CoreGui.State:Get().TouchControls, true)
	const second = CoreGui.Hide({ TouchControls = true })
	synchronous(CoreGui.Resync)
	synchronous(first)
	first()
	expect.eq(CoreGui.State:Get().Chat, false, "the first owner released its own request")
	expect.eq(CoreGui.State:Get().TouchControls, true, "the overlapping request remains")
	local scope
	synchronous(function()
		scope = Interfacer.Scope(function()
			CoreGui.Hide({ Chat = true })
		end)
	end)
	expect.eq(CoreGui.State:Get().Chat, true)
	scope:Destroy()
	expect.eq(CoreGui.State:Get().Chat, false, "scope teardown releases its request")
	synchronous(second)
	expect.eq(CoreGui.Hidden:Get(), false, "the final release retires the server lease")
	expect.eq(CoreGui.State:Get().TouchControls, false)
end)

ptest("core gui · a chat window the player had closed stays closed, and only its button comes back", function()
	const StarterGui = game:GetService("StarterGui")
	CoreGui.ReleaseAll()
	const readable = pcall(function()
		StarterGui:SetCore("ChatActive", false)
		return StarterGui:GetCore("ChatActive")
	end)
	if not readable then
		return
	end
	settle()
	const closed = StarterGui:GetCore("ChatActive")
	const release = CoreGui.Hide({ All = true, Chat = true })
	settle()
	release()
	settle(0.2)
	expect.eq(StarterGui:GetCore("ChatActive"), closed, "the window is as the player left it")
	expect.eq(StarterGui:GetCoreGuiEnabled(Enum.CoreGuiType.Chat), true, "and the chat's button is back")

	const other = CoreGui.Hide({ Types = { Enum.CoreGuiType.Backpack } })
	settle()
	other()
	settle(0.2)
	expect.eq(StarterGui:GetCore("ChatActive"), closed, "a request without the chat leaves the window alone")
	pcall(function()
		StarterGui:SetCore("ChatActive", true)
	end)
end)

ptest("core gui · requests are counted, and the last release puts everything back", function()
	const StarterGui = game:GetService("StarterGui")
	const types = Testing.Seam("CoreGui").Types
	CoreGui.ReleaseAll()
	for _, kind in types do
		pcall(function()
			StarterGui:SetCoreGuiEnabled(kind, true)
		end)
	end
	settle()

	expect.eq(CoreGui.Hidden:Get(), false, "nothing is held to begin with")

	const first = CoreGui.Hide({ All = true, Topbar = true, Chat = true })
	settle()
	expect.eq(CoreGui.Hidden:Get(), true)
	expect.eq(StarterGui:GetCoreGuiEnabled(Enum.CoreGuiType.PlayerList), false, "the player list went")
	expect.eq(StarterGui:GetCoreGuiEnabled(Enum.CoreGuiType.Backpack), false)
	expect.eq(CoreGui.State:Get().Chat, true, "and the state says the chat is hidden")
	expect.eq(CoreGui.State:Get().ResetButton, false, "the reset button is never taken unless asked")

	const second = CoreGui.Hide({ Types = { Enum.CoreGuiType.Chat } })
	settle()
	first()
	settle()
	expect.eq(CoreGui.Hidden:Get(), true, "the second owner still holds something")
	expect.eq(StarterGui:GetCoreGuiEnabled(Enum.CoreGuiType.PlayerList), true, "what only the first held came back")
	expect.eq(StarterGui:GetCoreGuiEnabled(Enum.CoreGuiType.Chat), false, "what the second holds did not")

	second()
	settle()
	expect.eq(CoreGui.Hidden:Get(), false)
	expect.eq(StarterGui:GetCoreGuiEnabled(Enum.CoreGuiType.Chat), true, "the last release puts it all back")
	expect.eq(CoreGui.State:Get().Topbar, false, "and nothing is left marked hidden")

	first()
	second()
	settle()
	expect.eq(CoreGui.Hidden:Get(), false)
end)

ptest("core gui · resync keeps what the game changed while something was held", function()
	const StarterGui = game:GetService("StarterGui")
	CoreGui.ReleaseAll()
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, true)
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Health, true)
	settle()

	const release = CoreGui.Hide({ Types = { Enum.CoreGuiType.Backpack } })
	settle()
	expect.eq(StarterGui:GetCoreGuiEnabled(Enum.CoreGuiType.Backpack), false)

	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Health, false)
	CoreGui.Resync()
	settle()
	release()
	settle()
	expect.eq(StarterGui:GetCoreGuiEnabled(Enum.CoreGuiType.Backpack), true, "what was held comes back")
	expect.eq(StarterGui:GetCoreGuiEnabled(Enum.CoreGuiType.Health), false, "and what the game turned off stays off")

	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Health, true)
	CoreGui.ReleaseAll()
end)

ctest("window manager · keepClear disposes property listeners on release and resets cleanly", function()
	mount(function()
		return {}
	end, { Area = Vector2.new(800, 600) })
	const host = LayerHost.Get("window")

	const dock = Instance.new("Frame")
	dock.Name = "DisposableDock"
	dock.Size = UDim2.fromOffset(60, 200)
	dock.Visible = true
	dock.Parent = host

	const release = WindowManager.KeepClear(dock)
	const entry = WindowManager.Clearing:Peek()[1]
	expect(entry ~= nil, "dock tracked in clearing")
	expect.eq(entry.Visible:Get(), true)

	dock.Visible = false
	settle()
	expect.eq(entry.Visible:Get(), false, "tracks Visible while active")
	dock.Visible = true
	settle()
	expect.eq(entry.Visible:Get(), true)

	release()
	expect.eq(#WindowManager.Clearing:Peek(), 0, "removed from clearing on release")
	dock.Visible = false
	settle()
	expect.eq(entry.Visible:Peek(), true, "released keepClear stops listening to Visible")

	dock.Visible = true
	WindowManager.KeepClear(dock)
	const second = WindowManager.Clearing:Peek()[1]
	expect(second ~= nil, "re-added to clearing")
	Testing.Seam("WindowManager").Reset()
	expect.eq(#WindowManager.Clearing:Peek(), 0, "Testing reset clears clearing")
	dock.Visible = false
	settle()
	expect.eq(second.Visible:Peek(), true, "Testing reset disposes active keepClear listeners")

	dock:Destroy()
end)

test("window manager · register and minimizeOthers auto-clean with Interfacer.GetOwner()", function()
	Testing.Reset()
	const mgr = WindowManager.New()
	const elemA: any = {
		Visible = true,
		Destroying = Helpers.fakeSignal(),
		AncestryChanged = Helpers.fakeSignal(),
		GetPropertyChangedSignal = function()
			return Helpers.fakeSignal()
		end,
		FindFirstAncestorWhichIsA = function()
			return nil
		end,
		IsA = function()
			return false
		end,
	}
	const entryA = {
		Element = function()
			return elemA
		end,
		Visible = function()
			return true
		end,
		Close = function() end,
		Handle = "winA",
		Minimized = function()
			return false
		end,
		SetMinimized = function() end,
	}
	local minimized = false
	const entryB = {
		Element = function()
			return nil
		end,
		Visible = function()
			return true
		end,
		Close = function() end,
		Handle = "winB",
		Minimized = function()
			return minimized
		end,
		SetMinimized = function(v: boolean)
			minimized = v
		end,
	}
	const unregB = mgr.Register(entryB)

	const regScope = Interfacer.Scope(function()
		mgr.Register(entryA)
		mgr.MinimizeOthers("winA")
	end)
	expect.eq(mgr.Windows(), { "winB", "winA" })
	expect.eq(minimized, true)

	regScope:Destroy()
	expect.eq(mgr.Windows(), { "winB" }, "scope teardown unregisters WindowManager.register")
	expect.eq(minimized, false, "scope teardown releases WindowManager.minimizeOthers")
	unregB()
	mgr:Destroy()
	Testing.Reset()
end)

ctest("window manager · keepClear auto-cleans with Interfacer.GetOwner()", function()
	mount(function()
		return {}
	end, { Area = Vector2.new(800, 600) })
	const host = LayerHost.Get("window")
	const dock = Instance.new("Frame")
	dock.Size = UDim2.fromOffset(60, 200)
	dock.Parent = host

	const clearScope = Interfacer.Scope(function()
		WindowManager.KeepClear(dock)
	end)
	expect.eq(#WindowManager.Clearing:Peek(), 1)
	clearScope:Destroy()
	expect.eq(#WindowManager.Clearing:Peek(), 0, "scope teardown releases WindowManager.keepClear")
	dock:Destroy()
end)

test("core gui · resetButton=true hides and request mutation cannot corrupt refcounts", function()
	CoreGui.ReleaseAll()
	const types = Testing.Seam("CoreGui").Types
	const anchor = CoreGui.Hide({ TouchControls = true })
	const reqTypes = { types[1] }
	const req = {
		Types = reqTypes,
		Topbar = true,
		ResetButton = true,
	}
	const release = CoreGui.Hide(req)
	expect.eq(CoreGui.State:Get().ResetButton, true, "resetButton = true hides the reset button")
	expect.eq(CoreGui.State:Get().Topbar, true)
	expect.eq(CoreGui.State:Get().Types[types[1]], true)

	-- Mutating caller's request table and types array after hide must not corrupt release refcounts.
	req.Topbar = false
	req.ResetButton = false
	req.Chat = true
	table.clear(reqTypes)

	release()
	expect.eq(CoreGui.Hidden:Get(), true, "overlapping anchor lease stays active")
	expect.eq(CoreGui.State:Get().Topbar, false, "mutated topbar refcount still decremented cleanly")
	expect.eq(CoreGui.State:Get().ResetButton, false, "mutated resetButton refcount still decremented cleanly")
	expect.eq(CoreGui.State:Get().Chat, false, "mutated chat field did not underflow or corrupt refcount")
	expect.eq(CoreGui.State:Get().Types[types[1]], false, "mutated types array did not leak held type refcount")
	expect.eq(CoreGui.State:Get().TouchControls, true)

	anchor()
	expect.eq(CoreGui.Hidden:Get(), false)
	expect.eq(CoreGui.State:Get().Types[types[1]], nil, "nothingHidden clears types map when no leases remain")

	-- Explicitly passing resetButton = false does NOT hide the reset button.
	const keepReset = CoreGui.Hide({ Topbar = true, ResetButton = false })
	expect.eq(CoreGui.State:Get().Topbar, true)
	expect.eq(CoreGui.State:Get().ResetButton, false, "resetButton = false leaves reset button enabled")
	keepReset()
end)

test("window manager · context-scoped focused/version/clearing and defaultManager Destroy safety", function()
	Testing.Reset()
	const custom = WindowManager.New()

	-- Default manager: calling Destroy() resets state without permanently bricking defaultManager.
	const defElem: any = {
		Visible = true,
		AbsolutePosition = Vector2.new(0, 0),
		AbsoluteSize = Vector2.new(100, 100),
		Destroying = Helpers.fakeSignal(),
		AncestryChanged = Helpers.fakeSignal(),
		GetPropertyChangedSignal = function()
			return Helpers.fakeSignal()
		end,
		FindFirstAncestorWhichIsA = function()
			return nil
		end,
		IsA = function()
			return false
		end,
	}
	WindowManager.Register({
		Element = function()
			return defElem
		end,
		Visible = function()
			return true
		end,
		Close = function() end,
		Handle = "def1",
	})
	expect.eq(WindowManager.Focused:Get(), "def1")
	WindowManager.Current():Destroy()
	expect.eq(WindowManager.Focused:Get(), nil, "defaultManager:Destroy() clears active entries")

	-- Default manager remains usable after Destroy()!
	const unregDef2 = WindowManager.Register({
		Element = function()
			return defElem
		end,
		Visible = function()
			return true
		end,
		Close = function() end,
		Handle = "def2",
	})
	expect.eq(WindowManager.Focused:Get(), "def2", "defaultManager is not bricked after Destroy()")

	-- Inside WindowManager.provide(custom, ...), WindowManager.focused/.version/.clearing forward to custom!
	const seenFocus = {}
	const seenVersion = {}
	const scope = WindowManager.Provide(custom, function()
		return Interfacer.Scope(function()
			expect.eq(WindowManager.Focused, custom.Focused, "WindowManager.focused resolves via ManagerContext")
			expect.eq(WindowManager.Version, custom.Version, "WindowManager.version resolves via ManagerContext")
			expect.eq(WindowManager.Clearing, custom.Clearing, "WindowManager.clearing resolves via ManagerContext")
			Interfacer.Effect(function()
				table.insert(seenFocus, WindowManager.Focused:Get() or "none")
			end)
			Interfacer.Effect(function()
				table.insert(seenVersion, WindowManager.Version:Get())
			end)
		end)
	end)
	Interfacer.Flush()
	expect.eq(seenFocus, { "none" })
	const initialVer = seenVersion[#seenVersion]

	const unregCustom = custom.Register({
		Element = function()
			return defElem
		end,
		Visible = function()
			return true
		end,
		Close = function() end,
		Handle = "custom1",
	})
	Interfacer.Flush()
	expect.eq(seenFocus[#seenFocus], "custom1", "reactive effect inside provide() tracks custom.focused")
	expect(seenVersion[#seenVersion] > initialVer, "reactive effect inside provide() tracks custom.version")
	expect.eq(WindowManager.Focused:Get(), "def2", "defaultManager.focused stays isolated outside provide()")

	unregCustom()
	unregDef2()
	scope:Destroy()
	custom:Destroy()
	Testing.Reset()
end)

test(
	"window manager · geometry clones prevent cache aliasing and minimizeOthers restore skips removed or destroyed entries",
	function()
		Testing.Reset()
		const mgr = WindowManager.New()
		const loadedSource = { x = 10, y = 20, Width = 300, Height = 200, Maximized = false }
		const saved: { { Id: string, Value: any } } = {}
		mgr.Configure({
			Load = function(id: string)
				return if id == "win1" then loadedSource else nil
			end,
			Save = function(id: string, value: any)
				table.insert(saved, { Id = id, Value = table.clone(value) })
				-- Mutating the table handed to config.save must not corrupt manager cache.
				value.x = -999
			end,
		})

		const g1 = mgr.Geometry("win1")
		expect(g1 ~= nil, "loaded geometry returned")
		loadedSource.x = 777
		expect.eq(mgr.Geometry("win1").x, 10, "mutating loader table does not mutate cached geometry")

		g1.x = 50
		expect.eq(mgr.Geometry("win1").x, 10, "mutating table returned by geometry() does not alias internal cache")
		mgr.Remember("win1", g1)
		expect.eq(#saved, 1, "remember() detects change after caller mutates table returned by geometry()")
		expect.eq(saved[1].Value.x, 50)
		expect.eq(mgr.Geometry("win1").x, 50, "mutating table inside config.save does not corrupt cached geometry")

		const g2 = mgr.Geometry("win1")
		g2.Width = 450
		mgr.Remember("win1", g2)
		expect.eq(#saved, 2, "subsequent mutation of returned geometry still triggers config.save")
		expect.eq(saved[2].Value.Width, 450)

		-- minimizeOthers restore skips unregistered windows.
		local minB, minC = false, false
		const callsB, callsC = {}, {}
		const unregA = mgr.Register({
			Element = function()
				return nil
			end,
			Visible = function()
				return true
			end,
			Close = function() end,
			Handle = "winA",
		})
		const unregB = mgr.Register({
			Element = function()
				return nil
			end,
			Visible = function()
				return true
			end,
			Close = function() end,
			Handle = "winB",
			Minimized = function()
				return minB
			end,
			SetMinimized = function(v: boolean)
				minB = v
				table.insert(callsB, v)
			end,
		})
		const unregC = mgr.Register({
			Element = function()
				return nil
			end,
			Visible = function()
				return true
			end,
			Close = function() end,
			Handle = "winC",
			Minimized = function()
				return minC
			end,
			SetMinimized = function(v: boolean)
				minC = v
				table.insert(callsC, v)
			end,
		})

		const restore = mgr.MinimizeOthers("winA")
		expect.eq(callsB, { true })
		expect.eq(callsC, { true })

		-- Unregister winC before restoring.
		unregC()
		restore()
		expect.eq(callsB, { true, false }, "registered window restores cleanly")
		expect.eq(callsC, { true }, "closed/unregistered window is skipped by restore()")

		unregA()
		unregB()
		mgr:Destroy()

		-- minimizeOthers restore skips all windows when manager is destroyed.
		const mgr2 = WindowManager.New()
		local minD = false
		const callsD = {}
		mgr2.Register({
			Element = function()
				return nil
			end,
			Visible = function()
				return true
			end,
			Close = function() end,
			Handle = "winD",
			Minimized = function()
				return minD
			end,
			SetMinimized = function(v: boolean)
				minD = v
				table.insert(callsD, v)
			end,
		})
		const restore2 = mgr2.MinimizeOthers("other")
		expect.eq(callsD, { true })
		mgr2:Destroy()
		restore2()
		expect.eq(callsD, { true }, "destroyed manager skips restore() callbacks")
		Testing.Reset()
	end
)

test("window manager · depth() tracks versionSignal reactively", function()
	const mgr = WindowManager.New()
	const w1, w2 = { Id = 1 }, { Id = 2 }
	const u1 = mgr.Register({
		Handle = w1,
		Element = function()
			return nil
		end,
		Visible = function()
			return true
		end,
		Close = function() end,
	})
	const u2 = mgr.Register({
		Handle = w2,
		Element = function()
			return nil
		end,
		Visible = function()
			return true
		end,
		Close = function() end,
	})
	const d1 = Interfacer.Computed(function(): number
		return mgr.Depth(w1)
	end)
	expect.eq(d1(), 1)
	mgr.Focus(w1)
	expect.eq(d1(), 2, "depth() computed reacts automatically on focus reorder")
	d1:Destroy()
	u1()
	u2()
	mgr:Destroy()
end)

test(
	"window manager · destroy skips reactive broadcasts, keepClear disconnects on Destroying, and hit respects clipRect",
	function()
		Testing.Reset()
		const mgr = WindowManager.New()
		const Vector2 = Helpers.Compat.Vector2
		const winElem = Helpers.fakeElement(0, 0, 100, 100)
		winElem.Visible = true
		winElem.IsA = function(_, cls: string)
			return cls == "Frame" or cls == "GuiObject"
		end

		mgr.Register({
			Handle = "w1",
			Element = function()
				return winElem
			end,
			Visible = function()
				return true
			end,
			Close = function() end,
		})

		-- keepClear uses Visible.new and disconnects directly on Destroying.
		const simEnv = Helpers.sert.env.new({
			isClient = true,
			signalBehavior = "Immediate",
			datatypes = Helpers.Compat,
		})
		const okClear, errClear = pcall(function()
			const clearObj = simEnv.Instance.new("Frame")
			clearObj.Visible = true
			clearObj.Position = Helpers.Compat.UDim2.fromOffset(10, 10)
			clearObj.Size = Helpers.Compat.UDim2.fromOffset(40, 40)
			const stopClear = mgr.KeepClear(clearObj :: any, "top")
			expect.eq(#mgr.Clearing:Get(), 1)
			clearObj:Destroy()
			expect.eq(#mgr.Clearing:Get(), 0, "keepClear removes entry when object Destroying fires")
			stopClear()
		end)
		simEnv:shutdown()
		if not okClear then
			error(errClear, 0)
		end

		-- hit() respects Visible.inClip: a window clipped by a parent with ClipsDescendants does not receive click focus outside clip.
		const InputSeam = Testing.Seam("Input")
		const w2Elem = Helpers.fakeElement(300, 300, 100, 100)
		w2Elem.Visible = true
		w2Elem.IsA = function(_, cls: string)
			return cls == "Frame" or cls == "GuiObject"
		end
		mgr.Register({
			Handle = "w2",
			Element = function()
				return w2Elem
			end,
			Visible = function()
				return true
			end,
			Close = function() end,
		})
		expect.eq(mgr.Focused:Get(), "w2")

		const clipParent: any = {
			Visible = true,
			ClipsDescendants = true,
			AbsolutePosition = Vector2.new(0, 0),
			AbsoluteSize = Vector2.new(50, 50),
			Parent = nil,
			IsA = function(_, cls: string)
				return cls == "Frame" or cls == "GuiObject"
			end,
		}
		winElem.AbsolutePosition = Vector2.new(0, 0)
		winElem.AbsoluteSize = Vector2.new(100, 100)
		winElem.Parent = clipParent
		InputSeam.DispatchBegan({
			UserInputType = Helpers.Compat.Enum.UserInputType.MouseButton1,
			Position = Vector2.new(75, 75),
		} :: any)
		expect.eq(mgr.Focused:Get(), "w2", "click outside ancestor clipRect does not hit or focus clipped window")
		InputSeam.DispatchBegan({
			UserInputType = Helpers.Compat.Enum.UserInputType.MouseButton1,
			Position = Vector2.new(25, 25),
		} :: any)
		expect.eq(mgr.Focused:Get(), "w1", "click inside clipped window rect hits and focuses w1")

		-- destroy() skips reactive broadcasts (effects observing focused/version/clearing do not re-run during Destroy).
		local focusRuns = 0
		local versionRuns = 0
		local clearingRuns = 0
		const scope = Interfacer.Scope(function()
			Interfacer.Effect(function()
				mgr.Focused:Get()
				focusRuns += 1
			end)
			Interfacer.Effect(function()
				mgr.Version:Get()
				versionRuns += 1
			end)
			Interfacer.Effect(function()
				mgr.Clearing:Get()
				clearingRuns += 1
			end)
		end)
		Interfacer.Flush()
		expect.eq(focusRuns, 1)
		expect.eq(versionRuns, 1)
		expect.eq(clearingRuns, 1)

		mgr:Destroy()
		Interfacer.Flush()
		expect.eq(focusRuns, 1, "Destroy skips focused reactive broadcast")
		expect.eq(versionRuns, 1, "Destroy skips version reactive broadcast")
		expect.eq(clearingRuns, 1, "Destroy skips clearing reactive broadcast")

		scope:Destroy()
		Testing.Reset()
	end
)
