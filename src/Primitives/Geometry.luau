--!strict
--[[
Scaled UI geometry measurement and synchronous refresh coordinator. Reads `UIScale` multipliers, tracks absolute
properties synchronously, and returns consistently caller-owned `measure` and `viewport` nodes.
]]

const Interfacer = require("../Core")
const Testing = require("./Testing")

const Warn: (string) -> () = (warn :: any) or print
const Vector2 = Interfacer.Compat.Vector2

--- @ignore
type Tracked = { Object: Instance, Property: string? }

const TrackedLocal: { [any]: Tracked } = setmetatable({}, { __mode = "k" }) :: any
const Syncs: { [() -> ()]: true } = {}
local ScaleNode: Interfacer.Node<number>? = nil
const ScratchNodes: { any } = {}
const ScratchValues: { any } = {}
const ScratchCallbacks: { () -> () } = {}
local Syncing = false

const Geometry = {}

--[[
Returns the combined `UIScale` multiplier on `object` and its ancestors up to its enclosing `LayerCollector` (or `1` off-Roblox).
]]
function Geometry.ScaleOf(Object: Instance): number
	if game == nil or Object:IsA("LayerCollector") then
		return 1
	end
	const UiScale = Object:FindFirstChildWhichIsA("UIScale")
	local ScaleLocal = 1
	if UiScale then
		ScaleLocal *= (UiScale :: UIScale).Scale
	end
	const ParentLocal = Object.Parent
	if ParentLocal == nil or ParentLocal:IsA("LayerCollector") then
		return ScaleLocal
	end
	const FindAncestor = (ParentLocal :: any).FindFirstAncestorWhichIsA
	if type(FindAncestor) == "function" then
		const Collector = ParentLocal:FindFirstAncestorWhichIsA("LayerCollector")
		local Current: Instance? = ParentLocal
		while Current ~= nil and Current ~= Collector do
			const ChildScale = Current:FindFirstChildWhichIsA("UIScale")
			if ChildScale then
				ScaleLocal *= (ChildScale :: UIScale).Scale
			end
			Current = Current.Parent
		end
		return ScaleLocal
	end
	local Current: Instance? = ParentLocal
	while Current ~= nil and not Current:IsA("LayerCollector") do
		const ChildScale = Current:FindFirstChildWhichIsA("UIScale")
		if ChildScale then
			ScaleLocal *= (ChildScale :: UIScale).Scale
		end
		Current = Current.Parent
	end
	return ScaleLocal
end

--[[
Registers the host scale node that scaled `measure` computeds react to.
]]
function Geometry.BindScale(NodeLocal: Interfacer.Node<number>?)
	ScaleNode = NodeLocal
end

const function ReadTracked(Entry: Tracked): any
	const Property = Entry.Property
	return if Property then (Entry.Object :: any)[Property] else Geometry.ScaleOf(Entry.Object)
end

const function RunSync()
	const Nodes = if Syncing then {} else ScratchNodes
	const Values = if Syncing then {} else ScratchValues
	const Callbacks = if Syncing then {} else ScratchCallbacks
	local Count = 0
	for NodeLocal, Entry in TrackedLocal do
		const Succeeded, Value = pcall(ReadTracked, Entry)
		if Succeeded then
			Count += 1
			Nodes[Count] = NodeLocal
			Values[Count] = Value
		end
	end
	for Index = 1, Count do
		pcall(Nodes[Index].Set, Nodes[Index], Values[Index])
		Nodes[Index] = nil
		Values[Index] = nil
	end
	local CbCount = 0
	for Callback in Syncs do
		CbCount += 1
		Callbacks[CbCount] = Callback
	end
	for Index = 1, CbCount do
		const Callback = Callbacks[Index]
		if Syncs[Callback] then
			const Call: any = Callback
			const Succeeded, Problem = pcall(Call)
			if not Succeeded then
				Warn(`[InterfacerPrimitives] Geometry.onSync callback failed: {Problem}`)
			end
		end
	end
end

--[[
Re-reads every tracked property node and runs every `Geometry.onSync` callback synchronously.
]]
function Geometry.Sync()
	const WasSyncing = Syncing
	Syncing = true
	const OkRun: boolean, ErrRun: any = pcall(RunSync)
	if not WasSyncing then
		table.clear(ScratchNodes)
		table.clear(ScratchValues)
		table.clear(ScratchCallbacks)
	end
	Syncing = WasSyncing
	if not OkRun then
		error(ErrRun, 0)
	end
end

--[[
Subscribes `callback` to run synchronously whenever `Geometry.sync()` runs, returning an unsubscribe callback (also
cleaned up with the caller's scope if present).
]]
function Geometry.OnSync(Callback: () -> ()): () -> ()
	Syncs[Callback] = true
	local Active = true
	const function Remove()
		if not Active then
			return
		end
		Active = false
		Syncs[Callback] = nil
	end
	if Interfacer.GetOwner() ~= nil then
		Interfacer.Cleanup(Remove)
	end
	return Remove
end

const function Track(Object: Instance, Property: string): Interfacer.Node<unknown>
	const NodeLocal = Interfacer.Property(Object, Property)
	if game ~= nil then
		TrackedLocal[NodeLocal] = { Object = Object, Property = Property }
	end
	NodeLocal:OnDestroy(function()
		TrackedLocal[NodeLocal] = nil
	end)
	if Interfacer.GetOwner() ~= nil then
		Interfacer.Cleanup(NodeLocal)
	end
	return NodeLocal
end

--[[
Returns a caller-owned node tracking `object[property]`, refreshed synchronously when `Geometry.sync()` runs.
]]
Geometry.Track = (Track :: any) :: typeof(Interfacer.Property)

const function WatchScales(Object: Instance, OnScaleChange: () -> ()): () -> ()
	if game == nil or Object:IsA("LayerCollector") then
		return function() end
	end
	const ScaleConns: { RBXScriptConnection } = {}
	local Stopped = false
	const function ClearScaleConns()
		for _, Connection in ScaleConns do
			Connection:Disconnect()
		end
		table.clear(ScaleConns)
	end
	local Rewatch: () -> ()
	Rewatch = function()
		ClearScaleConns()
		if Stopped then
			return
		end
		local Current: Instance? = Object
		while Current ~= nil and not Current:IsA("LayerCollector") do
			const Ancestor = Current
			table.insert(
				ScaleConns,
				Ancestor.ChildAdded:Connect(function(Child: Instance)
					if not Stopped and Child:IsA("UIScale") then
						Rewatch()
						OnScaleChange()
					end
				end)
			)
			table.insert(
				ScaleConns,
				Ancestor.ChildRemoved:Connect(function(Child: Instance)
					if not Stopped and Child:IsA("UIScale") then
						Rewatch()
						OnScaleChange()
					end
				end)
			)
			for _, Child in Ancestor:GetChildren() do
				if Child:IsA("UIScale") then
					table.insert(ScaleConns, Child:GetPropertyChangedSignal("Scale"):Connect(OnScaleChange))
				end
			end
			Current = Ancestor.Parent
		end
	end
	Rewatch()
	local AncestryConn: RBXScriptConnection? = nil
	const AncestrySig = (Object :: any).AncestryChanged
	if AncestrySig ~= nil then
		AncestryConn = (
			AncestrySig:Connect(function()
				if not Stopped then
					Rewatch()
					OnScaleChange()
				end
			end) :: any
		) :: RBXScriptConnection
	end
	return function()
		if Stopped then
			return
		end
		Stopped = true
		if AncestryConn ~= nil then
			AncestryConn:Disconnect()
			AncestryConn = nil
		end
		ClearScaleConns()
	end
end

--[[
Returns a caller-owned node tracking `object`'s `AbsoluteSize` (or `property`) divided by its active `UIScale`
multiplier into inner offset units.
]]
function Geometry.Measure(Object: Instance, Property: string?): Interfacer.Node<Vector2>
	const PropName: string = Property or "AbsoluteSize"
	const Absolute: Interfacer.Node<Vector2>, CommittedUnit: Interfacer.State<number>, StopScaleWatch: () -> () = Interfacer.WithOwner(
		nil,
		function(): (Interfacer.Node<Vector2>, Interfacer.State<number>, () -> ())
			const Abs = Interfacer.Property(Object, PropName) :: Interfacer.Node<Vector2>
			const Unit = Interfacer.Signal(Geometry.ScaleOf(Object))
			local StopWatch: () -> () = function() end
			if game ~= nil then
				TrackedLocal[Abs] = { Object = Object, Property = PropName }
				TrackedLocal[Unit] = { Object = Object }
				StopWatch = WatchScales(Object, function()
					Unit:Set(Geometry.ScaleOf(Object))
				end)
			end
			Abs:OnDestroy(function()
				TrackedLocal[Abs] = nil
			end)
			Unit:OnDestroy(function()
				TrackedLocal[Unit] = nil
			end)
			return Abs, Unit, StopWatch
		end
	)
	const Measured = Interfacer.Computed(function(): Vector2
		if ScaleNode ~= nil then
			ScaleNode:Get()
		end
		CommittedUnit:Get()
		const Size = Absolute:Get()
		const RawScale = Geometry.ScaleOf(Object)
		const ScaleLocal = if RawScale > 0 then RawScale else 1
		return if ScaleLocal == 1 then Size else Size / ScaleLocal
	end)
	Measured:OnDestroy(function()
		StopScaleWatch()
		Absolute:Destroy()
		CommittedUnit:Destroy()
	end)
	return Measured
end

const function CollectorOf(Target: Instance?): LayerCollector?
	if Target == nil then
		return nil
	end
	const IsALocal = (Target :: any).IsA
	if type(IsALocal) ~= "function" then
		return nil
	end
	if Target:IsA("LayerCollector") then
		return Target :: LayerCollector
	end
	const FindAncestor = (Target :: any).FindFirstAncestorWhichIsA
	if type(FindAncestor) == "function" then
		return Target:FindFirstAncestorWhichIsA("LayerCollector")
	end
	return nil
end

--[[
Returns a caller-owned node tracking the unscaled viewport size of `target`'s enclosing `LayerCollector` (or
`Interfacer.Responsive.viewport` when `target` is `nil` or has no enclosing `LayerCollector`).
]]
function Geometry.Viewport(Target: Instance?): Interfacer.Node<Vector2>
	const Collector = CollectorOf(Target)
	if Collector ~= nil then
		return Geometry.Measure(Collector)
	end
	return Interfacer.Computed(function(): Vector2
		return Interfacer.Responsive.Viewport:Get()
	end)
end

--[[
Reads and returns the current unscaled viewport size of `target`'s enclosing `LayerCollector` (or
`Interfacer.Responsive.viewport:peek()`) synchronously without allocating nodes.
]]
function Geometry.ViewportNow(Target: Instance?): Vector2
	const Collector = CollectorOf(Target)
	if Collector ~= nil then
		const Size = (Collector :: any).AbsoluteSize
		if Size ~= nil then
			const RawScale = Geometry.ScaleOf(Collector)
			const ScaleLocal = if RawScale > 0 then RawScale else 1
			return if ScaleLocal == 1 then Size else Size / ScaleLocal
		end
	end
	return Interfacer.Responsive.Viewport:Peek() or Vector2.zero
end

const function Reset()
	table.clear(TrackedLocal)
	table.clear(Syncs)
	ScaleNode = nil
end

Testing.Register("Geometry", {
	Reset = Reset,
})

return table.freeze(Geometry)
