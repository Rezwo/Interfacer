--!strict
--[[
Holds a newly mounted surface hidden until its first layout settles (including nested automatic sizes and layouts),
preventing single-frame flicker before bounds stabilize. `LayoutReady.Reveal` returns a reactive boolean node driven by
`open` and layout stability, while `LayoutReady.New` invokes a one-shot callback.

```luau
local ready = LayoutReady.Reveal(panel, open) -- bind `Visible = ready`
LayoutReady.New(frame, function() ready:Set(true) end) -- one-shot form
```

Waits time out after `options.Timeout` seconds (default `0.5` on `Interfacer.Clock`) so zero-size layers or edit-mode plugins
still appear. External async readiness gates (such as font loading) can register via `LayoutReady.RegisterGate` or pass
`options.WaitFor`; both remain bounded by `timeout`.
]]

const Interfacer = require("../Core")
const Handles = require("./Handles")
const Testing = require("./Testing")

const IS_ROBLOX = game ~= nil
const TIMEOUT = 0.5

--[[
Configuration passed to `LayoutReady.New` and `LayoutReady.Reveal`.
]]
export type Options = {
	--[[
	Runs every frame before layout metrics are read, for surfaces that size themselves from measurements.
	]]
	Measure: (() -> ())?,
	--[[
	Maximum seconds before revealing anyway (defaults to `0.5`).
	]]
	Timeout: number?,
	--[[
	Consecutive frames layout metrics must stay unchanged before revealing (defaults to `2`). Pass `0` to reveal on the
	first `PreRender` after `measure`.
	]]
	Stable: number?,
	--[[
	Per-call readiness predicate; waits while it returns `true`, bounded by `timeout`.
	]]
	WaitFor: (() -> boolean)?,
}

const Gates: { [() -> boolean]: true } = {}
const ActiveStops: { [() -> ()]: true } = {}

const function AnyGatePending(WaitFor: (() -> boolean)?): boolean
	if WaitFor ~= nil and WaitFor() then
		return true
	end
	for Gate in Gates do
		if Gate() then
			return true
		end
	end
	return false
end

const function LayoutReadyLocal(Element: GuiObject, OnReady: () -> (), OptionsLocal: Options?): () -> ()
	const WaitFor = if OptionsLocal then OptionsLocal.WaitFor else nil
	const Timeout = if OptionsLocal and OptionsLocal.Timeout then OptionsLocal.Timeout else TIMEOUT
	if not IS_ROBLOX and not AnyGatePending(WaitFor) then
		OnReady()
		return function() end
	end

	local Stopped = false
	const Disconnects: { () -> () } = {}
	const Watched: { [Instance]: Vector2 } = {}
	const TimerSlot = Interfacer.WithOwner(nil, function()
		return Interfacer.Clock.Slot()
	end)

	const function Stop()
		if Stopped then
			return
		end
		Stopped = true
		ActiveStops[Stop] = nil
		TimerSlot.Cancel()
		for _, DisconnectLocal in Disconnects do
			DisconnectLocal()
		end
		table.clear(Disconnects)
		table.clear(Watched)
	end

	const function Ready()
		if Stopped then
			return
		end
		Stop()
		OnReady()
		Interfacer.Flush()
	end

	if not IS_ROBLOX then
		table.insert(
			Disconnects,
			Interfacer.Clock.Connect("Heartbeat", function()
				if not Stopped and not AnyGatePending(WaitFor) then
					Ready()
				end
			end)
		)
	else
		const Measure = if OptionsLocal then OptionsLocal.Measure else nil
		const Need = if OptionsLocal and OptionsLocal.Stable then OptionsLocal.Stable else 2
		local Stable = 0
		local PreviousSize: Vector2? = nil
		local PreviousPosition: Vector2? = nil
		local PreviousView: Vector2? = nil

		const function Track(Connection: RBXScriptConnection)
			table.insert(Disconnects, function()
				Connection:Disconnect()
			end)
		end

		const function Watch(Child: Instance)
			if
				Child:IsA("UIGridStyleLayout")
				or (Child:IsA("GuiObject") and Child.AutomaticSize ~= Enum.AutomaticSize.None)
			then
				Watched[Child] = Vector2.new(-1, -1)
				Stable = 0
			end
		end
		for _, Child in Element:GetDescendants() do
			Watch(Child)
		end

		Track(Element.DescendantAdded:Connect(Watch))
		Track(Element.DescendantRemoving:Connect(function(Child: Instance)
			Watched[Child] = nil
			Stable = 0
		end))
		table.insert(Disconnects, Handles.OnDestroying(Element, Stop))

		-- A server (the Open Cloud runner) never renders, so it steps on the Heartbeat.
		const RunService = game:GetService("RunService")
		-- layout frame: the layout is read on the engine's frames, which a manual clock can't stand in for.
		const function OnFrame()
			if Stopped then
				return
			end
			if Measure then
				Measure()
			end
			Interfacer.Flush()
			-- The flush can run what stops this wait (`reveal`'s `open` turned false meanwhile).
			if Stopped then
				return
			end
			const Pending = AnyGatePending(WaitFor)
			if Need <= 0 then
				if not Pending then
					Ready()
				end
				return
			end
			const Collector = Element:FindFirstAncestorWhichIsA("LayerCollector")
			const View = if Collector then (Collector :: LayerCollector).AbsoluteSize else Vector2.zero
			const Size, Position = Element.AbsoluteSize, Element.AbsolutePosition
			local Same = Size == PreviousSize and Position == PreviousPosition and View == PreviousView
			for Child, Previous in Watched do
				const Current = if Child:IsA("UIGridStyleLayout")
					then Child.AbsoluteContentSize
					else (Child :: GuiObject).AbsoluteSize
				if Current ~= Previous then
					Same = false
					Watched[Child] = Current
				end
			end
			PreviousSize, PreviousPosition, PreviousView = Size, Position, View
			if Pending then
				Same = false
			end
			Stable = if Same and Size.X > 0 and Size.Y > 0 and View.X > 0 and View.Y > 0 then Stable + 1 else 0
			if Stable >= Need then
				Ready()
			end
		end
		if RunService:IsClient() then
			Track(RunService.PreRender:Connect(OnFrame))
		else
			Track(RunService.Heartbeat:Connect(OnFrame))
		end
	end

	if Testing.IsTracking() then
		ActiveStops[Stop] = true
	end
	TimerSlot.Delay(Timeout, function()
		if not Stopped then
			Ready()
		end
	end)
	if Interfacer.GetOwner() ~= nil then
		Interfacer.Cleanup(Stop)
	end
	return Stop
end

const LayoutReady = {}

--[[
Registers a global readiness gate (`isPending()` returning `true` holds layouts until `false` or `timeout`), returning
the unregister callback (automatically cleaned up with the caller's scope if present).
]]
function LayoutReady.RegisterGate(IsPending: () -> boolean): () -> ()
	Gates[IsPending] = true
	local Active = true
	const function Unregister()
		if Active then
			Active = false
			Gates[IsPending] = nil
		end
	end
	if Interfacer.GetOwner() ~= nil then
		Interfacer.Cleanup(Unregister)
	end
	return Unregister
end

--[[
Returns a caller-owned boolean node that becomes `true` once `open` is `true` (defaulting to `true` when omitted) and
`element`'s layout settles, resetting to `false` whenever `open` turns `false`.
]]
function LayoutReady.Reveal(
	Element: GuiObject,
	OpenLocal: Interfacer.Reactive<boolean>?,
	OptionsLocal: Options?
): Interfacer.Node<boolean>
	const Ready = Interfacer.Signal(false)
	const Watch = Interfacer.Effect(function()
		Ready:Set(false)
		if OpenLocal == nil or Interfacer.Read(OpenLocal) then
			LayoutReadyLocal(Element, function()
				Ready:Set(true)
			end, OptionsLocal)
		end
	end)
	Ready:OnDestroy(function()
		Watch:Destroy()
	end)
	return Ready
end

const function Reset()
	table.clear(Gates)
	for Stop in table.clone(ActiveStops) do
		Stop()
	end
	table.clear(ActiveStops)
end

--[[
Waits for `element`'s first layout to settle and invokes `onReady` once, returning a stop handle (also registered on the
caller's scope if present).
]]
LayoutReady.New = LayoutReadyLocal

Testing.Register("LayoutReady", {
	Reset = Reset,
	Tracked = function(): number
		local Count = 0
		for _ in ActiveStops do
			Count += 1
		end
		return Count
	end,
})

return table.freeze(LayoutReady)
