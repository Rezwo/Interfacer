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
const ptest = Helpers.ptest
const expect = Helpers.expect
const settle = Helpers.settle

const CoreGui = InterfacerPrimitives.CoreGui

test("coregui · refcounts requests, freezes snapshot and types, and singletons survive scope disposal", function()
	CoreGui.ReleaseAll()
	const initial = CoreGui.State:Get()
	expect.eq(table.isfrozen(initial), true, "initial snapshot is frozen")
	expect.eq(table.isfrozen(initial.Types), true, "initial snapshot.types is frozen")
	expect.eq(CoreGui.Hidden:Get(), false)

	-- Exercise inside a short-lived scope to verify module singletons survive scope disposal.
	const temp = Interfacer.Scope(function()
		const rel = CoreGui.Hide({ Chat = true, Topbar = true, Types = { Compat.Enum.CoreGuiType.Backpack } })
		expect.eq(CoreGui.Hidden:Get(), true)
		const snap = CoreGui.State:Get()
		expect.eq(table.isfrozen(snap), true, "active snapshot is frozen")
		expect.eq(table.isfrozen(snap.Types), true, "active snapshot.types is frozen")
		expect.eq(snap.Chat, true)
		expect.eq(snap.Topbar, true)
		expect.eq(snap.Types[Compat.Enum.CoreGuiType.Backpack], true)
		rel()
	end)
	temp:Destroy()

	-- Refcounting across overlapping hides works cleanly after temp scope disposal.
	const r1 = CoreGui.Hide({ Chat = true, ResetButton = true })
	const r2 = CoreGui.Hide({ Chat = true })
	expect.eq(CoreGui.Hidden:Get(), true)
	expect.eq(CoreGui.State:Get().Chat, true)
	expect.eq(CoreGui.State:Get().ResetButton, true)

	r1()
	r1() -- idempotent double release
	expect.eq(CoreGui.State:Get().Chat, true, "chat stays hidden until second holder releases")
	expect.eq(CoreGui.State:Get().ResetButton, false, "resetButton released cleanly")

	r2()
	expect.eq(CoreGui.Hidden:Get(), false)
	expect.eq(CoreGui.State:Get().Chat, false)
	expect.eq(table.isfrozen(CoreGui.State:Get().Types), true)

	-- releaseAll clears all active requests.
	CoreGui.Hide({ All = true, TouchControls = true })
	expect.eq(CoreGui.Hidden:Get(), true)
	CoreGui.ReleaseAll()
	expect.eq(CoreGui.Hidden:Get(), false)
	Testing.Seam("CoreGui").Reset()
end)

ptest("coregui · chat hide uses TextChatService Window & InputBar Enabled and restores prior state", function()
	CoreGui.ReleaseAll()
	const okSvc, tcs = pcall(game.GetService, game, "TextChatService")
	if not okSvc or tcs == nil then
		return
	end
	const win = tcs:FindFirstChildOfClass("ChatWindowConfiguration")
	const bar = tcs:FindFirstChildOfClass("ChatInputBarConfiguration")
	if win == nil and bar == nil then
		return
	end
	const prevWin = if win ~= nil then win.Enabled else nil
	const prevBar = if bar ~= nil then bar.Enabled else nil

	if win ~= nil then
		win.Enabled = true
	end
	if bar ~= nil then
		bar.Enabled = true
	end

	const release = CoreGui.Hide({ Chat = true })
	settle()
	if win ~= nil then
		expect.eq(win.Enabled, false, "ChatWindowConfiguration.Enabled disabled while chat hidden")
	end
	if bar ~= nil then
		expect.eq(bar.Enabled, false, "ChatInputBarConfiguration.Enabled disabled while chat hidden")
	end
	release()
	settle()
	if win ~= nil then
		expect.eq(win.Enabled, true, "ChatWindowConfiguration.Enabled restored on release")
		win.Enabled = prevWin :: boolean
	end
	if bar ~= nil then
		expect.eq(bar.Enabled, true, "ChatInputBarConfiguration.Enabled restored on release")
		bar.Enabled = prevBar :: boolean
	end
end)
