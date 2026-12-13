--!strict
--!optimize 2
--[[
Deep reactive stores: `Interfacer.CreateStore(table)` returns a proxy whose fields track reads per key, with `Interfacer.Store` helpers
for arrays, snapshots, and teardown. Dormant or lazy computed reads of absent keys do not re-run when unrelated keys
change.

```luau
const state = Interfacer.CreateStore({ player = { hp = 100 } })
Interfacer.Effect(function()
	print(state.player.hp)
end)
state.player.hp = 90
```
]]

const Compat, Graph = require("./Compat"), require("./Graph")
const Gi = Graph._internal
const Cleanup: (any) -> any = Graph.Cleanup
const NewValue, IsTracking, GetOwner, Warn = Graph.Signal, Graph.IsTracking, Graph.GetOwner, Compat.Warn
const SignalMT: any = Gi.SignalMT
const Get, SetValue, DestroyNode = SignalMT.Get, SignalMT.Set, SignalMT.Destroy
const IsObserved, IsLiveTracking, IsObservedOrTracking, PruneWhenUnobserved, Register =
	Gi.IsObserved, Gi.IsLiveTracking, Gi.IsObservedOrTracking, Gi.PruneWhenUnobserved, Gi.Register
const RawSignal, RawSignalGet, WrapSignal, DisposeRawSignal =
	Gi.RawSignal, Gi.RawSignalGet, Gi.WrapSignal, Gi.DisposeRawSignal

type Meta = { [string]: any }
const WEAK_V, NAN_KEY: any = { __mode = "v" }, table.freeze({})
const ProxyCache: { [any]: any }, ProxyToRaw: { [any]: { [any]: any } }, PruneHooked: { [any]: () -> () } =
	setmetatable({}, WEAK_V), setmetatable({}, { __mode = "k" }), setmetatable({}, { __mode = "k" })
const SeenPool: { { [any]: boolean } }, KeyScratchPool: { any } = {}, {}
local SeenDepth, KeyScratchDepth = 0, 0
local Index: (any, any) -> any, Newindex: (any, any, any) -> (), Iter: (any) -> ...any, Length: (any) -> number

const function ToRaw(Value: any): any
	return if type(Value) == "table" then ProxyToRaw[Value] or Value else Value
end
const function IsPlainMutable(Value: any): boolean
	return type(Value) == "table" and getmetatable(Value) == nil and not table.isfrozen(Value)
end
const function IsArrayIdx(Key: any, Count: number): boolean
	return Count > 0 and type(Key) == "number" and Key >= 1 and Key <= Count and Key == math.floor(Key)
end
const function ClearScratch(Sc: any)
	table.clear(Sc.PreviousElements)
	table.clear(Sc.OldByKey)
	table.clear(Sc.Matched)
	table.clear(Sc.SeenKeys)
	table.clear(Sc.Retained)
end
const function DropNode(Count: any): nil
	if Count ~= nil then
		DestroyNode(Count)
	end
	return nil
end
const function DetachPrune(Count: any)
	const D = PruneHooked[Count]
	if D ~= nil then
		PruneHooked[Count] = nil
		D()
	end
end
const function PruneNode(Nodes: { [any]: any }, KeyLocal: any, Node: any)
	SetValue(Node, nil, true)
	Nodes[KeyLocal] = nil
	DestroyNode(Node)
end
const function NotifyTrackers(MetaLocal: Meta, IncludeLen: boolean)
	if MetaLocal.Tracker ~= nil then
		SetValue(MetaLocal.Tracker, MetaLocal.Target, true)
	end
	if IncludeLen and MetaLocal.LenTracker ~= nil then
		SetValue(MetaLocal.LenTracker, MetaLocal.Target, true)
	end
end
const function ReadMetaTracker(MetaLocal: Meta, Field: string): { [any]: any }
	const TLocal = MetaLocal[Field] or NewValue(MetaLocal.Target)
	MetaLocal[Field] = TLocal
	Get(TLocal)
	return MetaLocal.Target
end
const function ValidatePosition(Pos: any, Max: number): number
	if type(Pos) ~= "number" then
		error(`Position must be a number, got {typeof(Pos)}`, 3)
	elseif Pos ~= math.floor(Pos) or Pos < 1 or Pos > Max then
		error(`Position {Pos} out of range [1, {Max}]`, 3)
	end
	return Pos
end
const function IsRootReachable(StartProxy: any): boolean
	const MetaLocal = getmetatable(StartProxy) :: Meta?
	if MetaLocal == nil or (not MetaLocal.Root and (MetaLocal.Parents == nil or next(MetaLocal.Parents) == nil)) then
		return false
	elseif MetaLocal.Root then
		return true
	end
	const Seen: { [any]: boolean }, Stack: { any } = { [StartProxy] = true }, { StartProxy }
	local Top = 1
	while Top > 0 do
		const Cm = getmetatable(Stack[Top]) :: Meta?
		Stack[Top], Top = nil, Top - 1
		if Cm and Cm.Parents then
			for Pp in Cm.Parents do
				const Pm = if not Seen[Pp] then getmetatable(Pp) :: Meta? else nil
				if Pm then
					if Pm.Root then
						return true
					end
					Seen[Pp], Top, Stack[Top + 1] = true, Top + 1, Pp
				end
			end
		end
	end
	return false
end
const function LinkParent(Cp: any, Pp: any)
	const Cm, Pm =
		if Pp ~= nil and Cp ~= Pp then getmetatable(Cp) :: Meta? else nil,
		if Pp ~= nil then getmetatable(Pp) :: Meta? else nil
	if Cm ~= nil and Pm ~= nil then
		const Parents, Children = Cm.Parents or {}, Pm.Children or {}
		Cm.Parents, Parents[Pp], Pm.Children, Children[Cp] = Parents, true, Children, true
	end
end
const function LinkIfProxied(Rv: any, Pp: any)
	if type(Rv) == "table" and ProxyCache[Rv] ~= nil then
		LinkParent(ProxyCache[Rv], Pp)
	end
end
const function DestroyProxy(Proxy: any, Visited: { [any]: boolean }?)
	const Target, Seen = ProxyToRaw[Proxy], Visited or {}
	if Target == nil or Seen[Proxy] then
		return
	end
	Seen[Proxy] = true
	const MetaLocal = getmetatable(Proxy) :: Meta
	if ProxyCache[Target] == Proxy then
		ProxyCache[Target] = nil
	end
	ProxyToRaw[Proxy] = nil
	Register(Proxy, nil)
	setmetatable(Proxy, nil)
	if MetaLocal.Parents then
		for Pp in MetaLocal.Parents do
			const Pm = getmetatable(Pp) :: Meta?
			const PCh: any = if Pm ~= nil then Pm.Children else nil
			if PCh ~= nil then
				PCh[Proxy] = nil
			end
		end
		MetaLocal.Parents = nil
	end
	if MetaLocal.Children then
		const Ch = MetaLocal.Children
		MetaLocal.Children = nil
		for Cp in Ch do
			const Cm = getmetatable(Cp) :: Meta?
			if Cm then
				if Cm.Parents then
					Cm.Parents[Proxy] = nil
				end
				if not IsRootReachable(Cp) then
					DestroyProxy(Cp, Seen)
				end
			end
		end
	end
	for _, Count in MetaLocal.Nodes do
		DetachPrune(Count)
		DestroyNode(Count)
	end
	table.clear(MetaLocal.Nodes)
	if MetaLocal.Absent ~= nil then
		for _, Count in MetaLocal.Absent do
			DisposeRawSignal(Count)
		end
		table.clear(MetaLocal.Absent)
		MetaLocal.Absent = nil
	end
	MetaLocal.Tracker, MetaLocal.LenTracker = DropNode(MetaLocal.Tracker), DropNode(MetaLocal.LenTracker)
end
const function DestroyOrphan(Value: any)
	const P = if type(Value) == "table" then ProxyCache[Value] else nil
	if P ~= nil and not IsRootReachable(P) then
		DestroyProxy(P)
	end
end
const function HookUnobservedPrune(MetaLocal: Meta, KeyLocal: any, Node: any)
	const Nodes, Target = MetaLocal.Nodes, MetaLocal.Target
	PruneHooked[Node] = PruneWhenUnobserved(Node, function()
		DetachPrune(Node)
		if rawget(Target, KeyLocal) == nil and Nodes[KeyLocal] == Node then
			PruneNode(Nodes, KeyLocal, Node)
		end
	end)
end
const function CreateProxy<T>(Target: T, ParentProxy: any?): T
	const RawTarget: any = Target
	const Cached = ProxyCache[RawTarget]
	if Cached then
		if ParentProxy ~= nil then
			LinkParent(Cached, ParentProxy)
		else
			const Cm = getmetatable(Cached) :: Meta?
			if Cm ~= nil and not Cm.Root then
				Cm.Root = true
				if GetOwner() ~= nil then
					Cleanup(Cached)
				end
			end
		end
		return Cached
	end
	const MetaLocal: Meta = {
		__index = Index,
		__newindex = Newindex,
		__iter = Iter,
		__len = Length,
		Target = RawTarget,
		Nodes = {},
		Root = ParentProxy == nil,
	}
	const Proxy: any = setmetatable({}, MetaLocal)
	MetaLocal.Proxy, ProxyCache[RawTarget], ProxyToRaw[Proxy] = Proxy, Proxy, RawTarget
	Register(Proxy, DestroyProxy :: any)
	if ParentProxy ~= nil then
		LinkParent(Proxy, ParentProxy)
	elseif GetOwner() ~= nil then
		Cleanup(Proxy)
	end
	return Proxy
end
const function TeardownDisplaced(
	ParentProxy: any,
	Target: { [any]: any },
	Displaced: any,
	Retained: { [any]: boolean }?
)
	const Dp = if type(Displaced) == "table" then ProxyCache[Displaced] else nil
	if Dp == nil or (Retained ~= nil and Retained[Displaced]) then
		return
	elseif Retained == nil then
		for _, Value in Target do
			if Value == Displaced then
				return
			end
		end
	end
	const Pm, Cm = getmetatable(ParentProxy) :: Meta?, getmetatable(Dp) :: Meta?
	const PCh: any = if Pm ~= nil then Pm.Children else nil
	if PCh ~= nil then
		PCh[Dp] = nil
	end
	if Cm then
		if Cm.Parents then
			Cm.Parents[ParentProxy] = nil
		end
		if not IsRootReachable(Dp) then
			DestroyProxy(Dp)
		end
	end
end
const function SetKeyValue(MetaLocal: Meta, KeyLocal: any, ValueLocal: any)
	const Nodes = MetaLocal.Nodes
	local Node: any = Nodes[KeyLocal]
	if Node == nil then
		const Absent = MetaLocal.Absent
		if Absent == nil or ValueLocal == nil or Absent[KeyLocal] == nil then
			return
		end
		Node, Absent[KeyLocal] = WrapSignal(Absent[KeyLocal]), nil
		Nodes[KeyLocal] = Node
	end
	SetValue(Node, ValueLocal)
	if ValueLocal ~= nil or not IsObservedOrTracking(Node) then
		DetachPrune(Node)
		if ValueLocal == nil then
			PruneNode(Nodes, KeyLocal, Node)
		end
	elseif PruneHooked[Node] == nil then
		HookUnobservedPrune(MetaLocal, KeyLocal, Node)
	end
end
const function ResynchronizeIndices(MetaLocal: Meta, From: number, To: number, IncludeLen: boolean)
	const Nodes, Absent, Target = MetaLocal.Nodes, MetaLocal.Absent, MetaLocal.Target
	if next(Nodes) ~= nil or (Absent ~= nil and next(Absent) ~= nil) then
		for I = From, To do
			if Nodes[I] ~= nil or (Absent ~= nil and Absent[I] ~= nil) then
				SetKeyValue(MetaLocal, I, Target[I])
			end
		end
	end
	NotifyTrackers(MetaLocal, IncludeLen)
end

@native
function Index(Proxy: any, KeyLocal: any): any
	if KeyLocal == nil or KeyLocal ~= KeyLocal then
		return nil
	end
	const MetaLocal: Meta = getmetatable(Proxy)
	const ValueLocal = rawget(MetaLocal.Target, KeyLocal)
	if IsTracking() then
		const Nodes = MetaLocal.Nodes
		local Node: any = Nodes[KeyLocal]
		if Node == nil then
			const Absent = MetaLocal.Absent
			if ValueLocal == nil and not IsLiveTracking() then
				const Map: { [any]: any } = Absent or setmetatable({}, WEAK_V) :: any
				const Raw = Map[KeyLocal] or RawSignal(nil)
				MetaLocal.Absent, Map[KeyLocal] = Map, Raw
				RawSignalGet(Raw)
				return nil
			end
			Node = if Absent ~= nil and Absent[KeyLocal] ~= nil
				then WrapSignal(Absent[KeyLocal])
				else NewValue(ValueLocal)
			if Absent ~= nil then
				Absent[KeyLocal] = nil
			end
			Nodes[KeyLocal] = Node
		end
		if ValueLocal == nil and PruneHooked[Node] == nil and (IsObserved(Node) or IsLiveTracking()) then
			HookUnobservedPrune(MetaLocal, KeyLocal, Node)
		end
		Get(Node)
	end
	if IsPlainMutable(ValueLocal) then
		const Cached = ProxyCache[ValueLocal]
		if Cached ~= nil then
			if MetaLocal.Children == nil or not MetaLocal.Children[Cached] then
				LinkParent(Cached, Proxy)
			end
			return Cached
		end
		return CreateProxy(ValueLocal, Proxy)
	end
	return ValueLocal
end
@native
function Newindex(Proxy: any, KeyLocal: any, IncomingValue: any)
	const MetaLocal: Meta = getmetatable(Proxy)
	const Target, IsNewTable = MetaLocal.Target, type(IncomingValue) == "table"
	const RawValue, OldValue =
		if IsNewTable then ProxyToRaw[IncomingValue] or IncomingValue else IncomingValue, rawget(Target, KeyLocal)
	if OldValue == RawValue or (OldValue ~= OldValue and RawValue ~= RawValue) then
		return
	end
	const CheckLen = MetaLocal.LenTracker ~= nil
		and (OldValue == nil or RawValue == nil)
		and type(KeyLocal) == "number"
		and KeyLocal >= 1
		and KeyLocal % 1 == 0
	const PreviousLength = if CheckLen then #Target else 0
	rawset(Target, KeyLocal, RawValue)
	if IsNewTable then
		LinkIfProxied(RawValue, Proxy)
	end
	if type(OldValue) == "table" and OldValue ~= RawValue then
		TeardownDisplaced(Proxy, Target, OldValue)
	end
	SetKeyValue(MetaLocal, KeyLocal, RawValue)
	NotifyTrackers(MetaLocal, CheckLen and #Target ~= PreviousLength)
end
const function NextProxy(MetaLocal: Meta, Key: any): (any, any)
	const KeyLocal, ValueLocal = next(MetaLocal.Target, Key)
	return KeyLocal, if IsPlainMutable(ValueLocal) then CreateProxy(ValueLocal, MetaLocal.Proxy) else ValueLocal
end
function Iter(Proxy: any)
	const MetaLocal: Meta = getmetatable(Proxy)
	ReadMetaTracker(MetaLocal, "Tracker")
	return NextProxy, MetaLocal
end
function Length(Proxy: any): number
	return #ReadMetaTracker(getmetatable(Proxy), "LenTracker")
end

--[[
Array mutation (`insert`, `remove`, `move`), snapshot diffing (`reconcile`), unwrapping (`unwrap`), and teardown
(`Destroy`) for [`Interfacer.CreateStore`](https://flux.kohl.gg/guide/concepts/stores) proxies.
]]
const Store = {}
--[[
Tears down a store and all of its nested proxies. Disposes their per-key nodes via
[`Interfacer.Dispose`](https://flux.kohl.gg/api/Interfacer#dispose) and leaves the raw backing table intact.
]]
function Store.Destroy<T>(Proxy: T & {})
	DestroyProxy(Proxy)
end
--[[
Returns the raw, unproxied backing table of a store for untracked reads or serialization.
]]
function Store.Unwrap<T>(Proxy: T & {}): T
	return (ProxyToRaw[Proxy] or Proxy) :: T
end
--[[
Inserts a value into a store array (appending with 2 arguments, or inserting at `pos` with 3) and notifies length and
index observers.
]]
Store.Insert = (
	function(Proxy: any, ...: any)
		const Argc, Target = select("#", ...), ProxyToRaw[Proxy]
		if not Target then
			if Argc <= 1 then
				table.insert(Proxy, (...))
			else
				const P, Value = ...
				table.insert(Proxy, P, Value)
			end
			return
		end
		const PrevLen = #Target
		local Pos: number, Val: any = PrevLen + 1, ...
		if Argc > 1 then
			const P, Value = ...
			Pos, Val = ValidatePosition(P, PrevLen + 1), Value
		end
		const Rv = ToRaw(Val)
		table.insert(Target, Pos, Rv)
		LinkIfProxied(Rv, Proxy)
		ResynchronizeIndices(getmetatable(Proxy), Pos, math.max(#Target, PrevLen + 1), true)
	end
) :: (<T>(proxy: { T }, value: T) -> ()) & (<T>(proxy: { T }, pos: number, value: T) -> ())
--[[
Removes and returns the element at `pos` (defaults to the last element) from a store array and notifies length and
index observers.
]]
function Store.Remove<T>(Proxy: { T }, Pos: number?): T?
	const Target = ProxyToRaw[Proxy]
	if not Target then
		return table.remove(Proxy, Pos)
	end
	const LengthLocal = #Target
	if Pos ~= nil then
		ValidatePosition(Pos, LengthLocal)
	end
	if LengthLocal == 0 then
		return nil
	end
	const Idx = Pos or LengthLocal
	const Removed = table.remove(Target, Idx)
	TeardownDisplaced(Proxy, Target, Removed)
	ResynchronizeIndices(getmetatable(Proxy :: any), Idx, LengthLocal, true)
	return Removed
end
--[[
Moves the element at 1-based index `from` to `to` in one tracked step without tearing down nested item proxies.
]]
function Store.Move<T>(Proxy: { T }, From: number, To: number)
	const Target = ProxyToRaw[Proxy]
	if not Target then
		table.insert(Proxy, To, table.remove(Proxy, From) :: T)
		return
	end
	const LengthLocal = #Target
	ValidatePosition(From, LengthLocal)
	ValidatePosition(To, LengthLocal)
	if From ~= To then
		table.insert(Target, To, table.remove(Target, From))
		ResynchronizeIndices(getmetatable(Proxy :: any), math.min(From, To), math.max(From, To), false)
	end
end

local ReconcileTable: (any?, { [any]: any }, { [any]: any }, string?, { [any]: boolean }) -> ()
@native
const function ReconcileLeaf(
	Proxy: any?,
	MetaLocal: Meta?,
	Target: { [any]: any },
	KeyLocal: any,
	RawNew: any,
	Rk: string?,
	Seen: { [any]: boolean }
): boolean
	const OldValue = rawget(Target, KeyLocal)
	if OldValue == RawNew or (OldValue ~= OldValue and RawNew ~= RawNew) then
		return false
	elseif IsPlainMutable(OldValue) and IsPlainMutable(RawNew) then
		ReconcileTable(ProxyCache[OldValue], OldValue, RawNew, Rk, Seen)
		return false
	end
	rawset(Target, KeyLocal, RawNew)
	if Proxy ~= nil then
		if type(OldValue) == "table" then
			TeardownDisplaced(Proxy, Target, OldValue)
		end
		LinkIfProxied(RawNew, Proxy)
		SetKeyValue(MetaLocal :: Meta, KeyLocal, RawNew)
	else
		DestroyOrphan(OldValue)
	end
	return true
end
@native
const function ReconcilePrefixInPlace(
	Target: { [any]: any },
	NewData: { [any]: any },
	Rk: string,
	Span: number,
	SeenKeys: { [any]: boolean },
	Seen: { [any]: boolean }
): number
	for I = 1, Span do
		const OldEl, RawNew = rawget(Target, I), ToRaw(rawget(NewData, I))
		const SameRef = OldEl == RawNew
		const CanInPlace = not SameRef and IsPlainMutable(OldEl) and IsPlainMutable(RawNew)
		const Ko = if type(OldEl) == "table" then rawget(OldEl, Rk) else nil
		if not SameRef and not (CanInPlace and Ko ~= nil and Ko == rawget(RawNew, Rk)) then
			return I
		end
		if Ko ~= nil then
			const Ks = if Ko ~= Ko then NAN_KEY else Ko
			if SeenKeys[Ks] then
				return I
			end
			SeenKeys[Ks] = true
		end
		if CanInPlace then
			ReconcileTable(ProxyCache[OldEl], OldEl, RawNew, Rk, Seen)
		end
	end
	return Span + 1
end
@native
const function IndexOldElements(
	Target: { [any]: any },
	Rk: string,
	SplitAt: number,
	Span: number,
	PreviousElements: { [number]: any },
	OldByKey: { [any]: any },
	Matched: { [any]: boolean }
)
	for I = 1, Span do
		const El = rawget(Target, I)
		if I >= SplitAt and El ~= nil then
			PreviousElements[I] = El
		end
		if type(El) == "table" then
			if I < SplitAt then
				Matched[El] = true
			end
			const Key = rawget(El, Rk)
			if Key ~= nil then
				OldByKey[if Key ~= Key then NAN_KEY else Key] = El
			end
		end
	end
end
@native
const function TeardownUnmatched(
	Proxy: any?,
	Target: { [any]: any },
	SplitAt: number,
	Span: number,
	PreviousElements: { [number]: any },
	Matched: { [any]: boolean },
	Retained: { [any]: boolean }
)
	local HasRetained = false
	for I = SplitAt, Span do
		const El = PreviousElements[I]
		if type(El) ~= "table" or Matched[El] then
			continue
		end
		if Proxy == nil then
			DestroyOrphan(El)
			continue
		end
		if not HasRetained then
			HasRetained = true
			for _, Value in Target do
				if type(Value) == "table" then
					Retained[Value] = true
				end
			end
		end
		TeardownDisplaced(Proxy, Target, El, Retained)
	end
end
@native
const function ReconcileArrayKeyed(
	Proxy: any?,
	MetaLocal: Meta?,
	Target: { [any]: any },
	NewData: { [any]: any },
	Rk: string,
	Seen: { [any]: boolean }
): (number, boolean)
	const PreviousLength, UpdatedLength = #Target, #NewData
	const Span = if PreviousLength > UpdatedLength then PreviousLength else UpdatedLength
	KeyScratchDepth += 1
	const Sc = KeyScratchPool[KeyScratchDepth]
		or { PreviousElements = {}, OldByKey = {}, Matched = {}, SeenKeys = {}, Retained = {} }
	KeyScratchPool[KeyScratchDepth] = Sc
	const PreviousElements, OldByKey, Matched, SeenKeys, Retained =
		Sc.PreviousElements, Sc.OldByKey, Sc.Matched, Sc.SeenKeys, Sc.Retained
	local Structural = false
	const SplitAt = if PreviousLength == UpdatedLength
		then ReconcilePrefixInPlace(Target, NewData, Rk, Span, SeenKeys, Seen)
		else 1
	if SplitAt > Span then
		table.clear(SeenKeys)
		KeyScratchDepth -= 1
		return Span, false
	end
	IndexOldElements(Target, Rk, SplitAt, Span, PreviousElements, OldByKey, Matched)
	for I = SplitAt, Span do
		const RawNew = ToRaw(rawget(NewData, I))
		local Placed = RawNew
		if IsPlainMutable(RawNew) then
			const Key = rawget(RawNew, Rk)
			local Reuse: any = nil
			if Key ~= nil then
				const Ks = if Key ~= Key then NAN_KEY else Key
				if SeenKeys[Ks] then
					Warn(
						`[Interfacer] Store.reconcile: duplicate key "{tostring(Key)}" on field "{Rk}"; keys must be unique or the duplicate aliases one element`
					)
				else
					SeenKeys[Ks] = true
				end
				Reuse = OldByKey[Ks]
			elseif IsPlainMutable(PreviousElements[I]) and rawget(PreviousElements[I], Rk) == nil then
				Reuse = PreviousElements[I]
			end
			if Reuse ~= nil and IsPlainMutable(Reuse) then
				Matched[Reuse], Placed = true, Reuse
				if Reuse ~= RawNew then
					ReconcileTable(ProxyCache[Reuse], Reuse, RawNew, Rk, Seen)
				end
			end
		end
		if rawget(Target, I) ~= Placed then
			Structural = true
			rawset(Target, I, Placed)
			if Proxy ~= nil then
				if Placed == RawNew then
					LinkIfProxied(Placed, Proxy)
				end
				SetKeyValue(MetaLocal :: Meta, I, Placed)
			end
		end
	end
	TeardownUnmatched(Proxy, Target, SplitAt, Span, PreviousElements, Matched, Retained)
	ClearScratch(Sc)
	KeyScratchDepth -= 1
	return Span, Structural
end
@native
function ReconcileTable(
	Proxy: any?,
	Target: { [any]: any },
	NewData: { [any]: any },
	Rk: string?,
	Seen: { [any]: boolean }
)
	if Seen[Target] then
		return
	end
	Seen[Target] = true
	const MetaLocal: Meta? = if Proxy ~= nil then getmetatable(Proxy) :: Meta else nil
	const LenTracker = if MetaLocal ~= nil then MetaLocal.LenTracker else nil
	const PreviousLength = if LenTracker ~= nil then #Target else 0
	local Structural, ArrayLength = false, 0
	if rawget(Target, 1) ~= nil or rawget(NewData, 1) ~= nil then
		if Rk ~= nil then
			ArrayLength, Structural = ReconcileArrayKeyed(Proxy, MetaLocal, Target, NewData, Rk, Seen)
		elseif Proxy ~= nil then
			ArrayLength = math.max(#Target, #NewData)
			for I = 1, ArrayLength do
				Structural = ReconcileLeaf(Proxy, MetaLocal, Target, I, ToRaw(rawget(NewData, I)), nil, Seen)
					or Structural
			end
		end
	end
	for KeyLocal, IncomingValue in NewData do
		if not IsArrayIdx(KeyLocal, ArrayLength) and rawget(Target, KeyLocal) ~= IncomingValue then
			Structural = ReconcileLeaf(Proxy, MetaLocal, Target, KeyLocal, ToRaw(IncomingValue), Rk, Seen) or Structural
		end
	end
	for KeyLocal in Target do
		if not IsArrayIdx(KeyLocal, ArrayLength) and rawget(NewData, KeyLocal) == nil then
			Structural = true
			ReconcileLeaf(Proxy, MetaLocal, Target, KeyLocal, nil, Rk, Seen)
		end
	end
	if Structural and MetaLocal ~= nil then
		NotifyTrackers(MetaLocal, LenTracker ~= nil and #Target ~= PreviousLength)
	end
end
--[[
Diffs `newData` into `proxy` in place so only changed leaf nodes fire and unchanged nested proxies stay intact. Pass
`key` to match array elements by `element[key]` instead of array index.
]]
function Store.Reconcile<T>(Proxy: T & {}, NewData: T, KeyLocal: string?): T
	const Target = ProxyToRaw[Proxy]
	assert(Target ~= nil, "Store.reconcile expects a store proxy")
	assert(type(NewData) == "table", "Store.reconcile newData must be a table")
	SeenDepth += 1
	const Seen, PrevKeyDepth = SeenPool[SeenDepth] or {}, KeyScratchDepth
	SeenPool[SeenDepth] = Seen
	const Succeeded, Failure = (pcall :: (...any) -> (boolean, any))(
		ReconcileTable,
		Proxy,
		Target,
		ToRaw(NewData),
		KeyLocal,
		Seen
	)
	while KeyScratchDepth > PrevKeyDepth do
		ClearScratch(KeyScratchPool[KeyScratchDepth])
		KeyScratchDepth -= 1
	end
	table.clear(Seen)
	SeenDepth -= 1
	if not Succeeded then
		error(Failure, 0)
	end
	return Proxy
end
return table.freeze({
	Store = table.freeze(Store),
	--[[
	Wraps a plain table in a deep reactive proxy that tracks each read key, nested table, and array length
	independently. Values that already have a metatable (such as Interfacer nodes or class instances) stay untouched, and
	dormant or lazy computed reads of absent keys do not re-run on writes to unrelated keys.

	```luau
	const state = Interfacer.CreateStore({ player = { hp = 100 } })
	state.player.hp = 90
	```
	]]
	New = function<T>(InitialState: T & {}): T
		const State: any = InitialState
		assert(type(State) == "table", "Store initialState must be a table")
		return CreateProxy(ProxyToRaw[State] or State)
	end,
})
