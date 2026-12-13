--!nonstrict
--[[
	Dual-runtime test scaffolding for InterfacerInspect: turns on Interfacer's manual clock, exposes `test` / `ctest` / `ptest` /
	`expect`, and resets `Testing`, `Interfacer.Clock`, and reactive scopes in `afterEach`.
]]

const IS_ROBLOX = game ~= nil

local Compat
local Interfacer
local InterfacerInspect
local Testing
local sert
if IS_ROBLOX then
	const ReplicatedStorage = game:GetService("ReplicatedStorage")
	Interfacer = require(ReplicatedStorage:WaitForChild("Interfacer")) :: any
	Interfacer.Clock.Manual(true)
	InterfacerInspect = require(ReplicatedStorage:WaitForChild("Interfacer"):WaitForChild("Inspect")) :: any
	Compat = Interfacer.Compat
	Testing = require(ReplicatedStorage:WaitForChild("Interfacer"):WaitForChild("Inspect"):WaitForChild("Testing")) :: any
	sert = require(ReplicatedStorage:WaitForChild("sert")) :: any
else
	sert = require("@sert") :: any
	const fluxCompat = require("@interfacer/Compat") :: any
	const env = sert.env.new()
	env:bindCompat(fluxCompat)
	fluxCompat.TypeOf = fluxCompat.typeof
	fluxCompat.Services = fluxCompat.services
	Interfacer = require("@interfacer") :: any
	Interfacer.Clock.Manual(true)
	Testing = require("../../../../src/Inspect/Testing") :: any
	Testing.Register("Globals", env)
	InterfacerInspect = require("../../../../src/Inspect") :: any
	Compat = Interfacer.Compat
end

const PLAYER = IS_ROBLOX and game:GetService("Players").LocalPlayer ~= nil

const Helpers = {
	IS_ROBLOX = IS_ROBLOX,
	PLAYER = PLAYER,
	Compat = Compat,
	Interfacer = Interfacer,
	InterfacerInspect = InterfacerInspect,
	Testing = Testing,
	Clock = Interfacer.Clock,
	sert = sert,
	expect = sert,
	test = if IS_ROBLOX then function() end else sert.test,
	Skip = sert.test.skip,
	ctest = if PLAYER then sert.test.client else sert.test.roblox,
	ptest = sert.test.client,
}

local stage: Instance? = nil
function Helpers.stage(): Instance
	if PLAYER then
		return game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")
	end
	if stage == nil or stage.Parent == nil then
		const folder = Instance.new("Folder")
		folder.Name = "InterfacerInspect.Stage"
		folder.Parent = workspace
		stage = folder
	end
	return stage :: Instance
end

const Clock = Interfacer.Clock
const RunService: RunService? = if IS_ROBLOX then game:GetService("RunService") else nil
const FRAME = 1 / 60

const function engineFrame()
	const service = RunService :: RunService
	if service:IsClient() then
		service.RenderStepped:Wait()
	else
		task.defer(coroutine.running())
		coroutine.yield()
	end
	service.Heartbeat:Wait()
end

function Helpers.advance(seconds: number, frame: number?)
	Interfacer.Flush()
	if Clock.IsManual() then
		Clock.Step(seconds, frame)
	else
		Interfacer.Motion.Step(seconds)
	end
	Interfacer.Flush()
end

function Helpers.frames(count: number?)
	for _ = 1, count or 1 do
		Helpers.advance(FRAME)
		if IS_ROBLOX then
			engineFrame()
			Interfacer.Flush()
		end
	end
end

function Helpers.settle(seconds: number?)
	const step = seconds or 0
	const frame = if step > FRAME then step else nil
	Helpers.advance(step, frame)
	Helpers.frames(1)
	Helpers.advance(step, frame)
end

function Helpers.advanceUntil(predicate: () -> boolean, seconds: number?): boolean
	Interfacer.Flush()
	if predicate() then
		return true
	end
	const limit = seconds or 1
	local elapsed, rounds = 0, 0
	while elapsed < limit or (IS_ROBLOX and rounds < 10) do
		Helpers.frames(1)
		elapsed += FRAME
		const step = math.min(0.05, limit - elapsed)
		if step > 0 then
			Helpers.advance(step, math.max(step, FRAME))
			elapsed += step
		end
		rounds += 1
		if predicate() then
			return true
		end
	end
	return false
end

const hooks = {
	afterEach = function()
		Testing.Reset()
		Interfacer.Clock.Reset()
		Interfacer.Flush()
		const left = {}
		if Interfacer.GetOwner() ~= nil then
			table.insert(left, "leaked active Interfacer owner scope")
		end
		if Interfacer.IsTracking() then
			table.insert(left, "leaked active Interfacer reactive context")
		end
		if #left > 0 then
			error(`left behind: {table.concat(left, "; ")}`, 0)
		end
	end,
}
Helpers.Hooks = hooks
sert.setup(hooks)

return Helpers
