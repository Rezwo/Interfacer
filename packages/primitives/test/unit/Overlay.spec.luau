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
const Overlay = InterfacerPrimitives.Overlay
const DismissableLayer = InterfacerPrimitives.DismissableLayer

const test = Helpers.test
const ctest = Helpers.ctest
const expect = Helpers.expect
const settle = Helpers.settle

test("overlay · hold, modal counting, openStamp, whenGone, and group lifecycle", function()
	local released = 0
	const scope, exiting = Interfacer.Scope(function()
		const ex = Interfacer.Signal(false)
		Overlay.Hold(ex, function()
			return function()
				released += 1
			end
		end)
		return ex
	end)
	expect.eq(released, 0)
	exiting:Set(true)
	Interfacer.Flush()
	expect.eq(released, 1, "exiting releases attach once")
	scope:Destroy()
	expect.eq(released, 1, "cleanup does not double-release")

	const firstSurface = Helpers.fakeElement(0, 0, 200, 120)
	const secondSurface = Helpers.fakeElement(0, 0, 200, 120)
	const uncount1 = Overlay.CountModal(firstSurface)
	expect.eq(Overlay.ModalOpen:Get(), true)
	expect.eq(Overlay.ForemostModal:Get(), firstSurface)

	const uncount2 = Overlay.CountModal(secondSurface)
	expect.eq(Overlay.ForemostModal:Get(), secondSurface)

	uncount2()
	uncount2()
	expect.eq(Overlay.ForemostModal:Get(), firstSurface)
	uncount1()
	expect.eq(Overlay.ModalOpen:Get(), false)
	expect.eq(Overlay.ForemostModal:Get(), nil)

	const s1 = Overlay.OpenStamp()
	const s2 = Overlay.OpenStamp()
	expect(s2 > s1, "openStamp increases strictly")

	local goneCalls = 0
	const elem = Interfacer.Signal(nil :: any)
	const goneScope = Interfacer.Scope(function()
		return Overlay.WhenGone(elem, function()
			goneCalls += 1
		end)
	end)
	elem:Set({ ok = true })
	Interfacer.Flush()
	expect.eq(goneCalls, 0)
	elem:Set(nil)
	Helpers.Drain()
	expect.eq(goneCalls, 1, "whenGone fires once one deferred tick after element clears")
	goneScope:Destroy()

	local cancelledCalls = 0
	const cancelElem = Interfacer.Signal("shown" :: any)
	const cancelScope = Interfacer.Scope(function()
		return Overlay.WhenGone(cancelElem, function()
			cancelledCalls += 1
		end)
	end)
	cancelElem:Set(nil)
	Interfacer.Flush()
	cancelScope:Destroy()
	Helpers.Drain()
	expect.eq(cancelledCalls, 0, "destroying watch scope before drain cancels pending callback")

	const group = Overlay.Group()
	const closed = {}
	expect.eq(Overlay.CurrentGroup(), nil)
	const leaveOutside = Overlay.JoinGroup(function()
		table.insert(closed, "outside")
	end)
	const leaves = Overlay.ProvideGroup(group, function()
		expect.eq(Overlay.CurrentGroup(), group)
		const first = Overlay.JoinGroup(function()
			table.insert(closed, "first")
		end)
		const second = Overlay.JoinGroup(function()
			table.insert(closed, "second")
		end)
		return { first, second }
	end)
	expect.eq(group.Count(), 2)
	leaveOutside()
	leaves[1]()
	leaves[1]()
	expect.eq(group.Count(), 1, "idempotent leave drops only once")
	Overlay.JoinGroup(function()
		error("fails to close")
	end, group)
	const third = Overlay.JoinGroup(function()
		table.insert(closed, "third")
	end, group)
	const ok = pcall(group.CloseAll)
	expect(ok, "failing closeAll member does not halt remaining closes")
	expect.eq(closed, { "third", "second" }, "closes newest first without leaking outside group")
	third()
	leaves[2]()
end)

test("overlay · closeFloats respects tooltipsOnly and open stamps", function()
	const owner = Helpers.fakeElement(0, 0, 100, 100)
	const other = Helpers.fakeElement(0, 0, 100, 100)
	function other:IsDescendantOf()
		return false
	end
	function owner:IsDescendantOf(target)
		return target == owner
	end
	const log = {}
	local stopTip1: () -> ()
	local stopMenu: () -> ()
	local stopTip2: () -> ()
	stopTip1 = Overlay.Float(function()
		return other
	end, function()
		table.insert(log, "tip1")
		stopTip1()
	end, true, 10)
	stopMenu = Overlay.Float(function()
		return other
	end, function()
		table.insert(log, "menu")
		stopMenu()
	end, false, 15)
	stopTip2 = Overlay.Float(function()
		return other
	end, function()
		table.insert(log, "tip2")
		stopTip2()
	end, true, 25)

	Overlay.CloseFloats(owner :: any, true, 20)
	expect.eq(log, { "tip1" }, "tooltipsOnly=true leaves non-tooltips and newer stamps open")

	Overlay.CloseFloats(owner :: any, false, 20)
	expect.eq(log, { "tip1", "menu" }, "non-tooltip <= stamp closes; newer stamp stays")

	stopTip1()
	stopMenu()
	stopTip2()

	Helpers.Testing.Seam("Overlay").Reset()
	expect.eq(Overlay.ModalOpen:Get(), false)
end)

ctest("overlay · closeFloats keeps floats owned by over itself or its descendants", function()
	const closed = { false, false, false, false }
	const built = Helpers.Mount(function(gui)
		const ownerFrame = Interfacer.New "Frame" { Name = "Owner", Parent = gui, Size = UDim2.fromOffset(80, 80) }
		const childFrame = Interfacer.New "Frame" { Name = "Child", Parent = ownerFrame, Size = UDim2.fromOffset(40, 40) }
		const siblingFrame = Interfacer.New "Frame" { Name = "Sibling", Parent = gui, Size = UDim2.fromOffset(80, 80) }
		return { Owner = ownerFrame, Child = childFrame, sibling = siblingFrame }
	end).built

	const stopExact = Overlay.Float(function()
		return built.Owner
	end, function()
		closed[1] = true
	end)
	const stopChild = Overlay.Float(function()
		return built.Child
	end, function()
		closed[2] = true
	end)
	Overlay.Float(function()
		return built.sibling
	end, function()
		closed[3] = true
	end)
	Overlay.Float(function()
		return nil
	end, function()
		closed[4] = true
	end)

	Overlay.CloseFloats(built.Owner)
	expect.eq(closed[1], false, "float whose owner equals over stays open")
	expect.eq(closed[2], false, "float whose owner is a descendant of over stays open")
	expect.eq(closed[3], true, "float owned by an unrelated sibling closes")
	expect.eq(closed[4], true, "float with nil owner closes")

	stopExact()
	stopChild()
end)

ctest("overlay · holdModal stacks DismissableLayer, counts modal, joins Overlay group, and dismisses", function()
	const m = Helpers.Mount(function(gui)
		const exiting = Interfacer.Signal(false)
		const surface = Interfacer.New "Frame" {
			Name = "DialogCard",
			Size = UDim2.fromOffset(220, 140),
			Parent = gui,
		} :: Frame
		const group = Overlay.Group()
		local closed = 0
		Overlay.HoldModal(exiting, surface, {
			Group = group,
			Close = function()
				closed += 1
				exiting:Set(true)
			end,
		})
		return {
			exiting = exiting,
			surface = surface,
			Group = group,
			getClosed = function()
				return closed
			end,
		}
	end)
	const built = m.built
	expect.eq(Overlay.ModalOpen:Get(), true)
	expect.eq(Overlay.ForemostModal:Get(), built.surface)
	expect.eq(built.Group.Count(), 1)
	expect(Helpers.catcher(m.Gui) ~= nil, "non-passthrough catcher active")

	expect.eq(DismissableLayer.DismissTop(), true)
	settle()
	expect.eq(built.getClosed(), 1)
	expect.eq(Overlay.ModalOpen:Get(), false)
	expect.eq(Helpers.catcher(m.Gui), nil)
	expect.eq(built.Group.Count(), 0)
end)

test("overlay · reactive exiting getters, pre-exiting skip, mock closeFloats, and owner auto-cleanup", function()
	Helpers.Testing.Reset()
	const exited = Interfacer.Signal(true)
	local attached = 0
	const holdScope = Interfacer.Scope(function()
		Overlay.Hold(exited, function()
			attached += 1
			return function() end
		end)
	end)
	expect.eq(attached, 0, "pre-exiting hold skips attach")
	holdScope:Destroy()

	const flag = Interfacer.Signal(false)
	local released = 0
	const getterScope = Interfacer.Scope(function()
		Overlay.Hold(function()
			return flag:Get()
		end, function()
			attached += 1
			return function()
				released += 1
			end
		end)
	end)
	expect.eq(attached, 1)
	flag:Set(true)
	Interfacer.Flush()
	expect.eq(released, 1, "reactive getter exiting triggers release once")
	getterScope:Destroy()
	expect.eq(released, 1)

	-- Owner auto-cleanup on float, countModal, and joinGroup.
	const group = Overlay.Group()
	const surface = Helpers.fakeElement(0, 0, 100, 100)
	local closed = 0
	const scoped = Interfacer.Scope(function()
		Overlay.CountModal(surface)
		Overlay.Float(function()
			return surface :: any
		end, function()
			closed += 1
		end)
		Overlay.JoinGroup(function()
			closed += 1
		end, group)
	end)
	expect.eq(Overlay.ModalOpen:Get(), true)
	expect.eq(group.Count(), 1)
	scoped:Destroy()
	expect.eq(Overlay.ModalOpen:Get(), false, "scope teardown releases countModal")
	expect.eq(group.Count(), 0, "scope teardown removes group entry")
	group.CloseAll()
	Overlay.CloseFloats(nil)
	expect.eq(closed, 0, "auto-cleaned float and group entry do not fire after scope teardown")

	-- closeFloats tolerates mock owners lacking IsDescendantOf and closed float handles.
	const mockOver: any = {}
	local floatClosed = 0
	Overlay.Float(function()
		return mockOver
	end, function()
		floatClosed += 1
	end)
	Overlay.CloseFloats(mockOver)
	expect.eq(floatClosed, 0, "identical mock owner stays open")
	Overlay.CloseFloats({} :: any)
	expect.eq(floatClosed, 1, "distinct mock owner without IsDescendantOf closes")
end)

test("Overlay.holdModal coordinates float closing, group membership, and modal counting", function()
	const exiting = Interfacer.Signal(false)
	const group = Overlay.Group()
	local floatClosed = 0
	local modalClosed = 0
	const surface: any = {
		IsDescendantOf = function()
			return false
		end,
	}
	const stopFloat = Overlay.Float(function()
		return {} :: any
	end, function()
		floatClosed += 1
	end)
	const scoped = Interfacer.Scope(function()
		Overlay.HoldModal(exiting, surface, {
			Close = function()
				modalClosed += 1
			end,
			Group = group,
			Dismissable = true,
		})
	end)
	Interfacer.Flush()
	expect.eq(floatClosed, 1, "holdModal closes open floats on mount")
	expect.eq(Overlay.ModalOpen:Get(), true, "holdModal increments modal count while open")
	expect.eq(group.Count(), 1, "holdModal joins provided overlay group")

	group.CloseAll()
	expect.eq(modalClosed, 1, "group.closeAll invokes holdModal close callback")

	exiting:Set(true)
	Interfacer.Flush()
	expect.eq(Overlay.ModalOpen:Get(), false, "holdModal releases modal count on exit")
	expect.eq(group.Count(), 0, "holdModal leaves group on exit")

	scoped:Destroy()
	stopFloat()
end)

test("overlay · hold does not track exiting in caller scope and whenGone cancels on same-frame remount", function()
	const exiting = Interfacer.Signal(false)
	local outerRuns = 0
	local released = 0
	const scope = Interfacer.Scope(function()
		Interfacer.Effect(function()
			outerRuns += 1
			Overlay.Hold(exiting, function()
				return function()
					released += 1
				end
			end)
		end)
	end)
	Interfacer.Flush()
	expect.eq(outerRuns, 1)
	exiting:Set(true)
	Interfacer.Flush()
	expect.eq(outerRuns, 1, "Overlay.hold must not subscribe outer reaction to exiting")
	expect.eq(released, 1, "Overlay.hold releases once on exit")
	scope:Destroy()

	const el = Interfacer.Signal("mounted" :: string?)
	local goneCalls = 0
	const w = Overlay.WhenGone(el, function()
		goneCalls += 1
	end)
	Interfacer.Flush()
	el:Set(nil)
	Interfacer.Flush()
	el:Set("remounted")
	Interfacer.Flush()
	Helpers.Clock.Drain()
	expect.eq(goneCalls, 0, "whenGone does not fire when element remounts before deferred callback")
	w:Destroy()
end)

test("overlay · module singletons survive when Overlay is exercised inside a disposed Interfacer.Scope", function()
	const surface = Helpers.fakeElement(0, 0, 100, 100)
	const s1 = Interfacer.Scope(function()
		const release = Overlay.CountModal(surface)
		expect.eq(Overlay.ModalOpen:Get(), true)
		expect.eq(Overlay.ForemostModal:Get(), surface)
		release()
	end)
	s1:Destroy()

	-- After s1 is destroyed, Overlay.modalOpen and foremostModal must still update cleanly.
	const r2 = Overlay.CountModal(surface)
	expect.eq(Overlay.ModalOpen:Get(), true, "Overlay.modalOpen survives outer scope disposal")
	expect.eq(Overlay.ForemostModal:Get(), surface, "Overlay.foremostModal survives outer scope disposal")
	r2()
	expect.eq(Overlay.ModalOpen:Get(), false)
	expect.eq(Overlay.ForemostModal:Get(), nil)
end)

test("overlay · whenGone fires once after element clears and cancels on teardown", function()
	local cleaned = 0
	const elem = Interfacer.Signal(nil :: any)
	const caller = Interfacer.Scope(function()
		Overlay.WhenGone(elem, function()
			cleaned += 1
		end)
	end)
	expect.eq(cleaned, 0)
	elem:Set({ ok = true })
	Interfacer.Flush()
	expect.eq(cleaned, 0, "kept while element is non-nil")
	elem:Set(nil)
	Helpers.Drain()
	expect.eq(cleaned, 1, "fired one deferred tick after element returned to nil")
	elem:Set({ ok = true })
	Interfacer.Flush()
	elem:Set(nil)
	Helpers.Drain()
	expect.eq(cleaned, 1, "fires only once")
	caller:Destroy()

	const lateElem = Interfacer.Signal("shown" :: any)
	local firedLate = 0
	const lateScope = Interfacer.Scope(function()
		return Overlay.WhenGone(lateElem, function()
			firedLate += 1
		end)
	end)
	lateElem:Set(nil)
	Interfacer.Flush()
	lateScope:Destroy()
	Helpers.Drain()
	expect.eq(firedLate, 0, "cancelled deferred finish never fires")
end)

test("overlay group · what opened inside it joins, and closing it closes them, newest first", function()
	const group = Overlay.Group()
	const closed = {}
	expect.eq(Overlay.CurrentGroup(), nil, "no group outside a provide")
	const leaveNone = Overlay.JoinGroup(function()
		table.insert(closed, "outside")
	end)
	const leaves = Overlay.ProvideGroup(group, function()
		expect.eq(Overlay.CurrentGroup(), group, "the group inside it")
		const first = Overlay.JoinGroup(function()
			table.insert(closed, "first")
		end)
		const second = Overlay.JoinGroup(function()
			table.insert(closed, "second")
		end)
		return { first, second }
	end)
	expect.eq(group.Count(), 2, "two joined")
	leaveNone()
	leaves[1]()
	leaves[1]()
	expect.eq(group.Count(), 1, "one left (twice is once)")
	Overlay.JoinGroup(function()
		error("this one fails to close")
	end, group)
	const third = Overlay.JoinGroup(function()
		table.insert(closed, "third")
	end, group)
	const ok = pcall(group.CloseAll)
	expect(ok, "a failing close doesn't stop the rest")
	expect.eq(closed, { "third", "second" }, "newest first, and nothing outside the group")
	third()
	leaves[2]()
end)
