--!strict
--[[
Shared `Interfacer.Clock.Connect` coordinator for continuous animations, pulses, and periodic updates. Keeps a single frame
connection per phase only while active subscribers exist, and skips subscribers whose `anchor` is off-screen or whose
`Ticker.Active` context node is `false`.

```luau
local stop = Ticker.Frame(frame, function(step) spin(step) end)
```
]]

const Interfacer = require("../Core")
const Testing = require("./Testing")
const Visible = require("./Visible")

const Warn: (string) -> () = (warn :: any) or print

--[[
Cleanup function returned by `Ticker` subscription methods; disconnects and unregisters the subscriber idempotently.
]]
export type Stop = () -> ()

--- @ignore
type Subscriber = {
	Fn: (number, number) -> (),
	Anchor: Instance?,
	Active: Interfacer.Node<boolean>?,
	Shown: boolean,
	CheckedAt: number,
	-- `every` subscribers: the interval and timer state.
	Period: number?,
	Due: number,
	Slot: Interfacer.ClockSlot?,
	Elapsed: number?,
	Remaining: number?,
	StartedAt: number?,
	Stopped: boolean?,
	Ancestry: any?,
	Destroying: any?,
	UnlistenActive: (() -> ())?,
	VisNode: Interfacer.Node<boolean>?,
	UnlistenVis: (() -> ())?,
	GeomConns: { any }?,
}

const IS_ROBLOX = game ~= nil
-- How often a shown anchor's visibility is re-read from inside the tick.
const SHOWN_INTERVAL = 0.25

const Ticker = {}

--[[
Context holding an optional `Interfacer.Node<boolean>` that gates whether subscriptions created inside it tick.
`Window` provides `"open and not minimized"` so minimized windows pause animations automatically.
]]
Ticker.Active = Interfacer.Context(nil :: Interfacer.Node<boolean>?)

--- @ignore
type Phase = {
	Signal: "Heartbeat" | "PreRender",
	Subscribers: { [Subscriber]: true },
	Scratch: { Subscriber },
	Count: number,
	Disconnect: (() -> ())?,
	-- Seconds of ticks so far: the clock `every` schedules against, and visibility re-reads are paced by.
	Clock: number,
}

const function PhaseLocal(Signal: "Heartbeat" | "PreRender"): Phase
	return { Signal = Signal, Subscribers = {}, Scratch = {}, Count = 0, Disconnect = nil, Clock = 0 }
end
const CAN_RENDER = not IS_ROBLOX or game:GetService("RunService"):IsClient()
const HeartbeatLocal = PhaseLocal("Heartbeat")
const Render = PhaseLocal(if CAN_RENDER then "PreRender" else "Heartbeat")
const TimerSubscribers: { [Subscriber]: true } = {}
local TimerCount = 0

const function Noop() end

const function Shows(Anchor: Instance): boolean
	if not IS_ROBLOX then
		return true
	end
	return if Anchor:IsA("GuiObject") then Visible.OnScreen(Anchor) else Visible.Now(Anchor)
end

const function SubscriberRunnable(SubscriberLocal: Subscriber): boolean
	if not SubscriberLocal.Shown then
		return false
	end
	const Active = SubscriberLocal.Active
	return Active == nil or Active:Peek() == true
end

const function Release(SubscriberLocal: Subscriber)
	SubscriberLocal.Stopped = true
	if SubscriberLocal.Slot ~= nil then
		SubscriberLocal.Slot:Destroy()
		SubscriberLocal.Slot = nil
	end
	SubscriberLocal.StartedAt = nil
	const Ancestry, DestroyingLocal = SubscriberLocal.Ancestry, SubscriberLocal.Destroying
	if Ancestry ~= nil then
		Ancestry:Disconnect()
		SubscriberLocal.Ancestry = nil
	end
	if DestroyingLocal ~= nil then
		DestroyingLocal:Disconnect()
		SubscriberLocal.Destroying = nil
	end
	if SubscriberLocal.UnlistenActive ~= nil then
		SubscriberLocal.UnlistenActive()
		SubscriberLocal.UnlistenActive = nil
	end
	if SubscriberLocal.UnlistenVis ~= nil then
		SubscriberLocal.UnlistenVis()
		SubscriberLocal.UnlistenVis = nil
	end
	if SubscriberLocal.VisNode ~= nil then
		SubscriberLocal.VisNode:Destroy()
		SubscriberLocal.VisNode = nil
	end
	if SubscriberLocal.GeomConns ~= nil then
		for _, Connection in SubscriberLocal.GeomConns do
			Connection:Disconnect()
		end
		table.clear(SubscriberLocal.GeomConns)
		SubscriberLocal.GeomConns = nil
	end
end

const function DisconnectLocal(On: Phase)
	const Current = On.Disconnect
	On.Disconnect = nil
	if Current ~= nil then
		Current()
	end
end

local SyncPhase: (on: Phase) -> ()

const function Tick(On: Phase, Step: number)
	On.Clock += Step
	const ClockLocal = On.Clock
	const Scratch = On.Scratch
	local Count = 0
	for SubscriberLocal in On.Subscribers do
		Count += 1
		Scratch[Count] = SubscriberLocal
	end
	local NeedsSync = false
	for Index = 1, Count do
		const SubscriberLocal = Scratch[Index]
		Scratch[Index] = nil :: any
		if On.Subscribers[SubscriberLocal] == nil then
			continue
		end
		const Active = SubscriberLocal.Active
		if Active ~= nil and not Active:Peek() then
			continue
		end
		const Anchor = SubscriberLocal.Anchor
		if Anchor ~= nil then
			if ClockLocal - SubscriberLocal.CheckedAt >= SHOWN_INTERVAL then
				const NextShown = Shows(Anchor)
				if NextShown ~= SubscriberLocal.Shown then
					SubscriberLocal.Shown = NextShown
					NeedsSync = true
				end
				SubscriberLocal.CheckedAt = ClockLocal
			end
			if not SubscriberLocal.Shown then
				continue
			end
		end
		const Period = SubscriberLocal.Period
		if Period ~= nil then
			if ClockLocal >= SubscriberLocal.Due then
				SubscriberLocal.Due = ClockLocal + Period
				const Succeeded, Failure = pcall(SubscriberLocal.Fn, ClockLocal, Step)
				if not Succeeded then
					Warn(`[InterfacerPrimitives] Ticker subscriber failed: {Failure}`)
				end
			end
		else
			const Succeeded, Failure = pcall(SubscriberLocal.Fn, Step, ClockLocal)
			if not Succeeded then
				Warn(`[InterfacerPrimitives] Ticker subscriber failed: {Failure}`)
			end
		end
	end
	for Index = Count + 1, #Scratch do
		Scratch[Index] = nil :: any
	end
	if NeedsSync then
		SyncPhase(On)
	end
end

SyncPhase = function(On: Phase)
	local AnyRunnable = false
	for SubscriberLocal in On.Subscribers do
		if SubscriberRunnable(SubscriberLocal) then
			AnyRunnable = true
			break
		end
	end
	if AnyRunnable then
		if On.Disconnect == nil then
			On.Disconnect = Interfacer.Clock.Connect(On.Signal, function(Step: number)
				Tick(On, Step)
			end)
		end
	else
		DisconnectLocal(On)
	end
end

const function WatchAnchorGeometry(SubscriberLocal: Subscriber, Refresh: () -> ())
	const Conns = SubscriberLocal.GeomConns
	if Conns ~= nil then
		for _, Connection in Conns do
			Connection:Disconnect()
		end
		table.clear(Conns)
	end
	const Anchor = SubscriberLocal.Anchor
	if not IS_ROBLOX or Anchor == nil or not Anchor:IsA("GuiObject") then
		return
	end
	const List = Conns or {}
	SubscriberLocal.GeomConns = List
	table.insert(List, Anchor:GetPropertyChangedSignal("AbsolutePosition"):Connect(Refresh))
	table.insert(List, Anchor:GetPropertyChangedSignal("AbsoluteSize"):Connect(Refresh))
	local Current: Instance? = Anchor.Parent
	while Current ~= nil and not Current:IsA("LayerCollector") do
		if Current:IsA("ScrollingFrame") then
			table.insert(List, Current:GetPropertyChangedSignal("AbsolutePosition"):Connect(Refresh))
			table.insert(List, Current:GetPropertyChangedSignal("AbsoluteWindowSize"):Connect(Refresh))
		elseif Current:IsA("GuiObject") then
			table.insert(
				List,
				Current:GetPropertyChangedSignal("ClipsDescendants"):Connect(function()
					if not SubscriberLocal.Stopped then
						WatchAnchorGeometry(SubscriberLocal, Refresh)
						Refresh()
					end
				end)
			)
			if Current.ClipsDescendants or Current:IsA("CanvasGroup") then
				table.insert(List, Current:GetPropertyChangedSignal("AbsolutePosition"):Connect(Refresh))
				table.insert(List, Current:GetPropertyChangedSignal("AbsoluteSize"):Connect(Refresh))
			end
		end
		Current = Current.Parent
	end
	if Current ~= nil and Current:IsA("LayerCollector") then
		table.insert(List, Current:GetPropertyChangedSignal("AbsolutePosition"):Connect(Refresh))
		table.insert(List, Current:GetPropertyChangedSignal("AbsoluteSize"):Connect(Refresh))
	end
end

const function AttachWatchers(
	SubscriberLocal: Subscriber,
	OnActiveChange: () -> (),
	RefreshShown: () -> (),
	StopLocal: () -> ()
)
	const ActiveNode = SubscriberLocal.Active
	if ActiveNode ~= nil then
		SubscriberLocal.UnlistenActive = Interfacer.WithOwner(nil, function()
			return Interfacer.Listen(ActiveNode, function()
				OnActiveChange()
			end)
		end)
	end
	const Anchor = SubscriberLocal.Anchor
	if Anchor ~= nil then
		if IS_ROBLOX then
			const VisNode = Interfacer.WithOwner(nil, function()
				return Visible.New(Anchor)
			end)
			SubscriberLocal.VisNode = VisNode
			SubscriberLocal.UnlistenVis = Interfacer.WithOwner(nil, function()
				return Interfacer.Listen(VisNode, function()
					RefreshShown()
				end)
			end)
			WatchAnchorGeometry(SubscriberLocal, RefreshShown)
		end
		if (Anchor :: any).AncestryChanged ~= nil then
			SubscriberLocal.Ancestry = Anchor.AncestryChanged:Connect(function()
				WatchAnchorGeometry(SubscriberLocal, RefreshShown)
				RefreshShown()
			end)
		end
		if (Anchor :: any).Destroying ~= nil then
			const DestroySig = (Anchor :: any).Destroying
			const OnceFn = DestroySig.Once
			SubscriberLocal.Destroying = if type(OnceFn) == "function"
				then (OnceFn :: (any, () -> ()) -> any)(DestroySig, StopLocal)
				else DestroySig:Connect(StopLocal)
		end
	end
	if Interfacer.GetOwner() then
		Interfacer.Cleanup(StopLocal)
	end
end

const function Subscribe(On: Phase, Anchor: Instance?, Callback: (number, number) -> (), Period: number?): Stop
	const ActiveNode = Ticker.Active:Get()
	const SubscriberLocal: Subscriber = {
		Fn = Callback,
		Anchor = Anchor,
		Active = ActiveNode,
		Shown = if Anchor ~= nil then Shows(Anchor) else true,
		CheckedAt = On.Clock,
		Period = Period,
		Due = On.Clock + (Period or 0),
	}
	On.Subscribers[SubscriberLocal] = true
	On.Count += 1
	const function OnActiveChange()
		SyncPhase(On)
	end
	const function RefreshShown()
		if Anchor ~= nil and On.Subscribers[SubscriberLocal] ~= nil then
			SubscriberLocal.Shown = Shows(Anchor)
			SubscriberLocal.CheckedAt = On.Clock
			SyncPhase(On)
		end
	end
	const function StopLocal()
		-- Once, and not at all after a spec's reset forgot it.
		if On.Subscribers[SubscriberLocal] == nil then
			return
		end
		On.Subscribers[SubscriberLocal] = nil
		On.Count -= 1
		Release(SubscriberLocal)
		SyncPhase(On)
	end
	AttachWatchers(SubscriberLocal, OnActiveChange, RefreshShown, StopLocal)
	SyncPhase(On)
	return StopLocal
end

--[[
Calls `fn(step, now)` on `Heartbeat` each frame `anchor` is visible and `Ticker.Active` permits (or every frame when
`anchor` is `nil`). Returns a `Stop` callback that unregisters on call, on `anchor.Destroying`, or on active scope teardown.
]]
function Ticker.Frame(Anchor: Instance?, Callback: (step: number, now: number) -> ()): Stop
	return Subscribe(HeartbeatLocal, Anchor, Callback)
end

--[[
Calls `fn(step, now)` on `PreRender` (falling back to `Heartbeat` on servers) each frame `anchor` is visible and
`Ticker.Active` permits. Intended for camera or pointer-following updates before the frame draws.
]]
function Ticker.Render(Anchor: Instance?, Callback: (step: number, now: number) -> ()): Stop
	return Subscribe(Render, Anchor, Callback)
end

const function SubscribeEveryTimer(Anchor: Instance?, Period: number, Callback: (now: number) -> ()): Stop
	const ActiveNode = Ticker.Active:Get()
	const Slot = Interfacer.WithOwner(nil, Interfacer.Clock.Slot)
	const SubscriberLocal: Subscriber = {
		Fn = Callback :: any,
		Anchor = Anchor,
		Active = ActiveNode,
		Shown = if Anchor ~= nil then Shows(Anchor) else true,
		CheckedAt = 0,
		Period = Period,
		Due = 0,
		Slot = Slot,
		Elapsed = 0,
		Remaining = Period,
		StartedAt = nil,
		Stopped = false,
	}
	TimerSubscribers[SubscriberLocal] = true
	TimerCount += 1

	local SyncTimer: () -> ()
	const function OnFire()
		if SubscriberLocal.Stopped or TimerSubscribers[SubscriberLocal] == nil then
			return
		end
		const Now = Interfacer.Clock.Now()
		const StartedAt = SubscriberLocal.StartedAt
		const Delta = if StartedAt ~= nil then math.max(0, Now - StartedAt) else 0
		SubscriberLocal.StartedAt = nil
		if Anchor ~= nil then
			SubscriberLocal.Shown = Shows(Anchor)
		end
		if not SubscriberRunnable(SubscriberLocal) then
			SubscriberLocal.Remaining = math.max(0, (SubscriberLocal.Remaining or Period) - Delta)
			return
		end
		const TotalElapsed = (SubscriberLocal.Elapsed or 0) + Delta
		SubscriberLocal.Elapsed = TotalElapsed
		SubscriberLocal.Remaining = Period
		const Succeeded, Failure = pcall(Callback, TotalElapsed)
		if not Succeeded then
			Warn(`[InterfacerPrimitives] Ticker subscriber failed: {Failure}`)
		end
		if not SubscriberLocal.Stopped and TimerSubscribers[SubscriberLocal] ~= nil then
			SyncTimer()
		end
	end

	SyncTimer = function()
		if SubscriberLocal.Stopped then
			return
		end
		if SubscriberRunnable(SubscriberLocal) then
			if SubscriberLocal.StartedAt == nil then
				SubscriberLocal.StartedAt = Interfacer.Clock.Now()
				const Delay = SubscriberLocal.Remaining or Period
				Slot.Delay(if Delay > 0 then Delay else Period, OnFire)
			end
		elseif SubscriberLocal.StartedAt ~= nil then
			const Spent = math.max(0, Interfacer.Clock.Now() - SubscriberLocal.StartedAt)
			SubscriberLocal.Elapsed = (SubscriberLocal.Elapsed or 0) + Spent
			SubscriberLocal.Remaining = math.max(0, (SubscriberLocal.Remaining or Period) - Spent)
			SubscriberLocal.StartedAt = nil
			Slot.Cancel()
		end
	end

	const function RefreshShown()
		if Anchor ~= nil and TimerSubscribers[SubscriberLocal] ~= nil then
			SubscriberLocal.Shown = Shows(Anchor)
			SyncTimer()
		end
	end
	const function StopLocal()
		if TimerSubscribers[SubscriberLocal] == nil then
			return
		end
		TimerSubscribers[SubscriberLocal] = nil
		TimerCount -= 1
		Release(SubscriberLocal)
	end
	AttachWatchers(SubscriberLocal, SyncTimer, RefreshShown, StopLocal)
	SyncTimer()
	return StopLocal
end

--[[
Calls `fn(now)` every `seconds` while `anchor` is visible and `Ticker.Active` permits, starting one period after
subscription. Positive finite intervals run on a `Interfacer.Clock.Slot()` timer (zero Heartbeat overhead while waiting) and
pause/resume their remaining duration cleanly; non-positive or `NaN` intervals fall back to every `Heartbeat`; infinite
intervals return a no-op stop without registering a subscriber.
]]
function Ticker.Every(Anchor: Instance?, SecondsLocal: number, Callback: (now: number) -> ()): Stop
	if math.isnan(SecondsLocal) or SecondsLocal <= 0 then
		return Subscribe(HeartbeatLocal, Anchor, Callback :: any, 0)
	elseif not math.isfinite(SecondsLocal) then
		return Noop
	end
	return SubscribeEveryTimer(Anchor, SecondsLocal, Callback)
end

Testing.Register("Ticker", {
	-- Forgets every subscriber and the frame connection, as `Interfacer.Clock.reset` drops a manual clock's subscribers.
	Reset = function()
		for _, On in { HeartbeatLocal, Render } do
			for SubscriberLocal in On.Subscribers do
				Release(SubscriberLocal)
			end
			table.clear(On.Subscribers)
			table.clear(On.Scratch)
			On.Count = 0
			On.Clock = 0
			DisconnectLocal(On)
		end
		for SubscriberLocal in TimerSubscribers do
			Release(SubscriberLocal)
		end
		table.clear(TimerSubscribers)
		TimerCount = 0
	end,
	-- How many subscribers there are.
	Count = function(): number
		return HeartbeatLocal.Count + Render.Count + TimerCount
	end,
	-- Whether the clock's frames are listened to.
	Connected = function(): boolean
		return HeartbeatLocal.Disconnect ~= nil or Render.Disconnect ~= nil
	end,
})

return table.freeze(Ticker)
