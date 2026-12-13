--!nonstrict
const IS_ROBLOX = game ~= nil

local Interfacer
local Compat
local sert
local engine
local bridge: () -> () = nil :: any
if IS_ROBLOX then
	const ReplicatedStorage = game:GetService("ReplicatedStorage")
	Interfacer = require(ReplicatedStorage:WaitForChild("Interfacer")) :: any
	Compat = require(ReplicatedStorage.Interfacer:WaitForChild("Compat")) :: any
	sert = require(ReplicatedStorage:WaitForChild("sert")) :: any
else
	-- Headless: a sert.env engine on Interfacer's own manual clock, handed to Compat before Interfacer loads (Responsive reads
	-- the services at module load). Its Instances, services and RunService stand in for the engine's; its game is
	-- never the global `game`, so Interfacer keeps its headless Compat and Clock paths.
	sert = require("@sert") :: any
	sert.env.installGlobals()
	const HeadlessClock = require("../../src/Clock").Clock :: any
	Compat = require("../../src/Compat") :: any
	engine = sert.env.new({
		isClient = true,
		isStudio = true,
		strict = true,
		host = {
			clock = HeadlessClock.Now,
			spawn = Compat.Task.Spawn,
			defer = HeadlessClock.Defer,
			delay = HeadlessClock.Delay,
			wait = HeadlessClock.Wait,
			cancel = HeadlessClock.Cancel,
		},
	})
	engine:bindCompat(Compat)
	Compat.TypeOf = Compat.typeof
	Compat.services = engine.services
	-- The engine's RunService phases run in Interfacer's Heartbeat; Clock.reset drops subscribers, so env.reset re-bridges.
	function bridge()
		HeadlessClock.Connect("Heartbeat", function(dt: number)
			engine:step(dt)
		end)
	end
	bridge()
	Interfacer = require("../../src") :: any
end

const Clock = Interfacer.Clock

const env = {
	IS_ROBLOX = IS_ROBLOX,
	Interfacer = Interfacer,
	Compat = Compat,
	sert = sert,
	engine = engine,
	workspace = if IS_ROBLOX then workspace else engine.workspace,
	Instance = Compat.Instance,
	Color3 = Compat.Color3,
	UDim = Compat.UDim,
	UDim2 = Compat.UDim2,
	Vector2 = Compat.Vector2,
	ColorSequence = Compat.ColorSequence,
	NumberSequence = Compat.NumberSequence,
	Enum = Compat.Enum,
	Task = Compat.Task,
}

function env.settle()
	if IS_ROBLOX then
		task.Wait()
	else
		Clock.Drain()
	end
end

function env.Frame(dt: number?)
	if IS_ROBLOX then
		game:GetService("RunService").Heartbeat:Wait()
	else
		Clock.Step(dt or 1 / 60)
	end
end

function env.frames(done: () -> boolean, count: number?): boolean
	const limit = count or 60
	for _ = 1, limit do
		if done() then
			return true
		end
		env.Frame()
	end
	return done()
end

function env.mountUi(parent: any, viewport: Vector2): (any, () -> ())
	if IS_ROBLOX then
		return parent, function() end
	end
	const prevViewport = engine.workspace.CurrentCamera.ViewportSize
	engine:setViewport(viewport)
	const screen = engine.Instance.new("ScreenGui")
	screen.IgnoreGuiInset = true
	screen.Parent = engine.LocalPlayer.PlayerGui
	return screen, function()
		screen:Destroy()
		engine:setViewport(prevViewport)
	end
end

function env.expectSpacing(elements: { GuiObject }, axis: "X" | "Y", expectedGap: number, tolerance: number?)
	const rectOf = sert.roblox.Layout.geometry.rect
	const eps = tolerance or 1
	for i = 2, #elements do
		const prev = rectOf(elements[i - 1])
		const cur = rectOf(elements[i])
		const gap = if axis == "X" then cur.x - (prev.x + prev.w) else cur.y - (prev.y + prev.h)
		sert.near(gap, expectedGap, eps, `{elements[i - 1].Name} -> {elements[i].Name} {axis} spacing`)
	end
end

function env.warnings(fn: () -> ()): { string }
	assert(type(fn) == "function", "env.warnings expects a function")
	const messages = {}
	Compat.SetWarnHook(function(message: string)
		table.insert(messages, message)
	end)
	const ok, err = pcall(fn)
	Compat.SetWarnHook(nil)
	if not ok then
		error(err, 0)
	end
	return messages
end

local freshCount = 0
function env.fresh(prefix: string): string
	freshCount += 1
	return `{prefix}{freshCount}`
end

function env.Reset()
	if IS_ROBLOX then
		if Clock.IsManual() then
			Clock.Manual(false)
		end
	else
		if not Clock.IsManual() then
			Clock.Manual(true)
		else
			Clock.Reset()
		end
		if engine ~= nil then
			bridge()
		end
	end
	Compat.SetWarnHook(nil)
end

-- Probe helpers for global reactive state quiescence
function env.idle(targetFlux: any?, expectOpts: { contexts: { { Context: any, Default: any } }? }?): string?
	const F = targetFlux or Interfacer
	if F.GetOwner() ~= nil then
		return "an owner leaked: Interfacer.GetOwner() is not nil at top level"
	elseif F.IsTracking() then
		return "a reaction leaked: Interfacer.IsTracking() is true at top level"
	elseif pcall(F.Cleanup, function() end) then
		return "Interfacer.Cleanup accepted a value at top level (an owner leaked)"
	end
	if expectOpts and expectOpts.contexts then
		for _, entry in expectOpts.contexts do
			const value = entry.Context:Get()
			if value ~= entry.Default then
				return `a provided context leaked: it reads {value} at top level, expected its default {entry.Default}`
			end
		end
	end
	return nil
end

function env.drained(targetFlux: any?): string?
	const F = targetFlux or Interfacer
	local runs = 0
	const probe = F.Effect(function()
		runs += 1
	end)
	F.Flush()
	const first = runs
	F.Flush()
	probe:Destroy()
	if first ~= 1 then
		return `a fresh effect ran {first} times on flush, expected 1 (queue or flushing flag stuck)`
	elseif runs ~= first then
		return `a fresh effect ran again on a second flush ({runs - first} more runs)`
	end
	return nil
end

const defaultSnapshot: { [string]: { [string]: any } } = {}
for class, map in Interfacer.Defaults do
	defaultSnapshot[class] = table.clone(map)
end

const function copyShallow(value: any): any
	if type(value) ~= "table" then
		return value
	end
	const copy = {}
	for k, v in value do
		copy[k] = v
	end
	return copy
end

const responsiveConfig = Interfacer.Responsive.Configuration
const responsiveSnapshot: { [string]: any } = {}
for key, value in responsiveConfig do
	responsiveSnapshot[key] = copyShallow(value)
end

local hooksInstalled = false
function env.installHooks()
	if hooksInstalled then
		return
	end
	hooksInstalled = true
	sert.afterEach(function()
		const leak = env.idle(Interfacer)
		Interfacer.Flags.Defaults = true
		Interfacer.Flags.ReducedMotion = true
		table.clear(Interfacer.Defaults)
		for class, map in defaultSnapshot do
			Interfacer.Defaults[class] = table.clone(map)
		end
		for key in responsiveConfig do
			responsiveConfig[key] = nil
		end
		for key, value in responsiveSnapshot do
			responsiveConfig[key] = copyShallow(value)
		end
		Interfacer.Responsive.Viewport:Set(env.Vector2.new(1920, 1080))
		Interfacer.Responsive.ReducedMotion:Set(false)
		if engine ~= nil then
			engine:setViewport(env.Vector2.new(1920, 1080))
		end
		env.Reset()
		assert(not leak, leak)
	end)
end

if IS_ROBLOX then
	env.installHooks()
end

return table.freeze(env)
