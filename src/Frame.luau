--!strict
--!optimize 2
--[[ @ignore
Frame scheduler wiring connecting `RunService` (`PreRender` on client, `Heartbeat` on server), `Clock` manual-mode
hooks, and lazy wakeups for `Graph`, `Motion`, and `Sync`.
]]

const ClockModule = require("./Clock")
const Compat = require("./Compat")
const Graph = require("./Graph")
const MotionModule = require("./Motion")
const Sync = require("./Sync")

const IsManual, StepMotion = ClockModule.Clock.IsManual, MotionModule.Motion.Step
const HasActiveMotion, FlushGraph = MotionModule._internal.HasActive, Graph.Flush
const SyncStep, HasPendingSync, HasPendingGraph =
	Sync._internal.FlushAll, Sync._internal.HasPending, Graph._internal.HasPending

const RunServiceLocal: any = if Compat.IsRoblox then Compat.GetService("RunService") else nil
local FrameSignal: any = if RunServiceLocal ~= nil
	then (if RunServiceLocal:IsClient() then RunServiceLocal.PreRender else RunServiceLocal.Heartbeat)
	else nil
local FrameConnection: RBXScriptConnection?, Initialized = nil, false
local WakeFrame: () -> ()

const function HasPending(): boolean
	return HasActiveMotion() or HasPendingGraph() or HasPendingSync()
end
const function StepFrame(DeltaTime: number)
	StepMotion(DeltaTime)
	FlushGraph()
	SyncStep()
end
const function DisconnectFrame()
	if FrameConnection ~= nil then
		FrameConnection:Disconnect()
		FrameConnection = nil
	end
end
const function ArmWake(Enabled: boolean)
	const H: (() -> ())? = if Enabled then WakeFrame else nil
	Graph._internal.SetWake(H)
	MotionModule._internal.SetWake(H)
	Sync._internal.SetWake(H)
end

const function OnFrame(DeltaTime: number)
	if not IsManual() then
		StepFrame(DeltaTime)
	end
	if IsManual() or not HasPending() then
		DisconnectFrame()
		if not IsManual() then
			ArmWake(true)
		end
	end
end
function WakeFrame()
	if FrameConnection == nil and FrameSignal ~= nil and not IsManual() then
		ArmWake(false)
		FrameConnection = FrameSignal:Connect(OnFrame)
	end
end
const function SyncScheduler()
	if FrameSignal == nil or IsManual() then
		DisconnectFrame()
		ArmWake(false)
	elseif HasPending() then
		WakeFrame()
	elseif FrameConnection == nil then
		ArmWake(true)
	end
end
const function Init()
	if not Initialized then
		Initialized = true
		ClockModule._internal.SetManualHook(SyncScheduler)
		SyncScheduler()
		ClockModule._internal.SetFrame(StepFrame)
	end
end
const function BindFrameSignal(SignalValue: any)
	DisconnectFrame()
	ArmWake(false)
	FrameSignal = SignalValue
	SyncScheduler()
end

return table.freeze({
	--- @ignore
	Init = Init,
	--- @ignore
	_internal = table.freeze({
		SetSignal = BindFrameSignal,
		IsConnected = function(): boolean
			return FrameConnection ~= nil
		end,
	}),
})
