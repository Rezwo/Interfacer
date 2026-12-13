--!strict
--!optimize 2
--[[
Control flow, list mapping, and keyed selection helpers (`show`, `showKeyed`, `switch`, `presence`, `pick`, `fallback`,
`forValue`, `forKey`, `forIndex`, `selector`).

```luau
Interfacer.Show(loggedIn, function()
    return Profile {}
end, function()
    return SignIn {}
end)
```
]]

const Compat, Graph = require("./Compat"), require("./Graph")
const Type = require("./Type")
const Warn, Gi = Compat.Warn, Graph._internal
const Computed, Dispose, Effect, NewValue, Raw, Read, Untrack, Scope, WithOwner, IsTracking =
	Graph.Computed,
	Graph.Dispose,
	Graph.Effect,
	Graph.Signal,
	Graph.Raw,
	Graph.Read,
	Graph.Untrack,
	Graph.Scope,
	Graph.WithOwner,
	Graph.IsTracking
const Set, NodePeek, DestroyNode, SignalGet, SignalSet, IsSignal, IsRawStale, GetCtx, Isolate, KindOf, IsStale, IsObserved =
	Gi.Node.Set,
	Gi.Node.Peek,
	Gi.Node.Destroy,
	Gi.SignalGet,
	Gi.SignalSet,
	Gi.IsSignal,
	Gi.IsRawStale,
	Gi.GetCtx,
	Gi.Isolate,
	Gi.KindOf,
	Gi.IsStale,
	Gi.IsObserved
--- @ignore
type Node<T> = Graph.Node<T>
--- @ignore
type function listEntry(Source: type, WantKey: boolean): type
	const Fallback = if WantKey then types.number else types.unknown
	const Parts: { type } = {}
	const function Add(X: type)
		if X:is("union") then
			for _, CLocal in X:components() do
				Add(CLocal)
			end
		elseif not table.find(Parts, X) then
			table.insert(Parts, X)
		end
	end
	const function RetOf(Callback: type): type
		const H = Callback:returns().head
		return if H and H[1] then H[1] else types.singleton(nil)
	end
	const function UnwrapNode(TLocal: type): type?
		const G = if TLocal:is("table") then TLocal:readproperty(types.singleton("Get")) else nil
		return if G and G:is("function") and TLocal:readproperty(types.singleton("Peek")) then RetOf(G) else nil
	end
	const function Collect(Cur: type)
		if Cur:is("any") then
			Add(types.any)
		elseif Cur:is("nil") then
			return
		elseif Cur:is("function") then
			Collect(RetOf(Cur))
		elseif Cur:is("union") then
			for _, CLocal in Cur:components() do
				Collect(CLocal)
			end
		elseif Cur:is("intersection") then
			for _, CLocal in Cur:components() do
				const Count = UnwrapNode(CLocal)
				if Count then
					Collect(Count)
					return
				end
			end
			for _, CLocal in Cur:components() do
				Collect(CLocal)
			end
		elseif Cur:is("table") then
			const Count = UnwrapNode(Cur)
			if Count then
				Collect(Count)
				return
			end
			const Index = Cur:indexer()
			if Index then
				Add(if WantKey then Index.index else Index.readresult)
			end
			for Key, Property in Cur:properties() do
				if WantKey then
					Add(Key)
				else
					const Value = Property.read or Property.write
					if Value then
						Add(Value)
					end
				end
			end
		end
	end
	Collect(Source)
	if #Parts == 0 then
		return Fallback
	elseif #Parts == 1 then
		return Parts[1]
	end
	return types.unionof(table.unpack(Parts))
end
--- @ignore
type function ListKey(Source: type): type
	return listEntry(Source, true)
end
--- @ignore
type function ListItem(Source: type): type
	return listEntry(Source, false)
end
--- @ignore
type MapperRow = { Node: Node<any>, Item: Node<any>?, Mapped: any, Gen: number, Held: any, Val: any }
--- @ignore
type SelectorData = { [string]: any }
--[[
Unique sentinel key type of `Interfacer.Otherwise` used for catch-all branches in `Interfacer.Switch`.
]]
export type Otherwise = { read __fluxOtherwise: true }
const OTHERWISE: Otherwise, UNSET, NAN_KEY: any, NIL_KEY: any, SWEEP_MIN, SWEEP_REQUESTED =
	table.freeze({ __fluxOtherwise = true :: true }),
	table.freeze({}),
	table.freeze({ Type = "NaNKey" }),
	table.freeze({ Type = "NilKey" }),
	32,
	math.huge
const ITER_PROXY_MT = {
	__iter = function(self: any)
		return self[1], self[2], self[3]
	end,
}

const function DropNode(Count: any): nil
	if Count ~= nil then
		DestroyNode(Count)
	end
	return nil
end
const function DisposeExtra(Item: any)
	if KindOf(Item) == "Instance" then
		Dispose(Item)
	end
end
const function MountBranch(Callback: any, ALocal: any?, BLocal: any?, CLocal: any?): (boolean, any, any)
	const Succeeded, Branch, Result = (pcall :: (...any) -> (boolean, any, any))(Isolate, Scope, function(): any
		return Callback(ALocal, BLocal, CLocal)
	end)
	return Succeeded, Branch, if Succeeded then Result else nil
end
const function ShowSelect(Value: any, CLocal: any, FLocal: any, KeyedLocal: any): (any, any)
	return (if KeyedLocal then Value else not not Value), if Value then CLocal else FLocal
end
const function SwitchSelect(Value: any, Map: { [any]: any }): (any, any)
	const FLocal = Map[Value]
	return if FLocal == nil and Map[OTHERWISE] ~= nil then OTHERWISE else Value,
		if FLocal == nil then Map[OTHERWISE] else FLocal
end
const function DestroyRow(Row: MapperRow)
	DestroyNode(Row.Node)
	DropNode(Row.Item)
	DisposeExtra(Row.Mapped)
end
@native
const function KeyToSlot(Key: any): any
	return if Key == nil then NIL_KEY elseif Key ~= Key then NAN_KEY else Key
end
const function WireDriver(Output: Node<any>, Driver: Node<any>, OnClean: () -> (), LabelLocal: string): Node<any>
	Output:OnDestroy(function()
		Driver:Destroy()
		OnClean()
	end)
	if Graph.GetOwner() ~= nil then
		Graph.Cleanup(Output)
	end
	const OkPeek, PeekErr = (pcall :: (any, any) -> (boolean, any))(NodePeek, Driver)
	if not OkPeek then
		Warn(`[Interfacer] {LabelLocal} branch error: {tostring(PeekErr)}`)
	end
	return Output
end
const function Mount(
	SourceLocal: any,
	SelectBranch: (any, any, any, any) -> (any, any),
	ArgA: any,
	ArgB: any,
	ArgC: any
): Node<any>
	local ActiveKey: any, ActiveBranch: Node<any>?, LastValid: any, Destroyed = UNSET, nil, nil, false
	local PendingKey: any, PendingValue: any, PendingFactory: any = nil, nil, nil
	const Output = NewValue(nil :: any)
	const function ValueOf()
		const Cur = Read(SourceLocal)
		const KeyLocal = SelectBranch(Cur, ArgA, ArgB, ArgC)
		if KeyLocal == ActiveKey or (KeyLocal ~= KeyLocal and ActiveKey ~= ActiveKey) then
			LastValid = Cur
			return Cur
		end
		return LastValid
	end
	const function SwitchBranch()
		ActiveBranch = DropNode(ActiveBranch)
		if Destroyed then
			return
		end
		ActiveKey, LastValid = PendingKey, PendingValue
		if PendingFactory == nil then
			Set(Output, nil)
			return
		end
		const Succeeded, Branch, Result = MountBranch(PendingFactory, ValueOf)
		if Destroyed then
			if Succeeded then
				DropNode(Branch)
			end
		elseif Succeeded then
			ActiveBranch = Branch
			Set(Output, Result)
		else
			Set(Output, nil)
			ActiveKey = UNSET
			error(Branch, 0)
		end
	end
	const Driver = Effect(function()
		const ValueLocal = Read(SourceLocal)
		const KeyLocal, Factory = SelectBranch(ValueLocal, ArgA, ArgB, ArgC)
		if KeyLocal == ActiveKey or (KeyLocal ~= KeyLocal and ActiveKey ~= ActiveKey) then
			LastValid = ValueLocal
			return
		end
		PendingKey, PendingValue, PendingFactory = KeyLocal, ValueLocal, Factory
		Untrack(SwitchBranch)
	end)
	return WireDriver(Output, Driver, function()
		Destroyed, ActiveBranch = true, DropNode(ActiveBranch)
	end, "conditional")
end
--- @ignore
type function SwitchReturn(Map: type, KeyType: type): type
	if not Map:is("table") then
		error("Interfacer.Switch expects a table of branch functions")
	end
	const function IsOtherwiseKey(Key: type): boolean
		return Key:is("table") and Key:readproperty(types.singleton("__fluxOtherwise")) ~= nil
	end
	const function IsExternSubtype(Subscription: type, Base: type): boolean
		if not Subscription:is("extern") or not Base:is("extern") then
			return false
		end
		local Cur: type? = Subscription
		while Cur and Cur:is("extern") do
			if Cur == Base then
				return true
			end
			Cur = Cur:readparent()
		end
		return false
	end
	const function IsBooleanSingleton(TLocal: type): boolean
		if not TLocal:is("singleton") then
			return false
		end
		const Value = TLocal:value()
		return Value == true or Value == false
	end
	const function IsStringSingleton(TLocal: type): boolean
		if not TLocal:is("singleton") then
			return false
		end
		const Value = TLocal:value()
		return Value ~= nil and Value ~= true and Value ~= false
	end
	const function MatchesTarget(Key: type, Target: type): boolean
		return Key == Target
			or (Target:is("string") and IsStringSingleton(Key))
			or (Target:is("boolean") and IsBooleanSingleton(Key))
			or IsExternSubtype(Key, Target)
	end
	const function IsSubtype(Subscription: type, Sup: type): boolean
		if
			Sup:is("any")
			or Sup:is("unknown")
			or Subscription:is("any")
			or Subscription:is("never")
			or Subscription == Sup
		then
			return true
		elseif Subscription:is("union") then
			for _, CLocal in Subscription:components() do
				if not IsSubtype(CLocal, Sup) then
					return false
				end
			end
			return true
		elseif Sup:is("union") then
			for _, CLocal in Sup:components() do
				if IsSubtype(Subscription, CLocal) then
					return true
				end
			end
			return false
		end
		return MatchesTarget(Subscription, Sup)
	end
	const function IsGetterParamCompatible(P: type, ExpectedVal: type): boolean
		if P:is("any") or P:is("unknown") or P:is("generic") then
			return true
		elseif P:is("union") then
			for _, CLocal in P:components() do
				if IsGetterParamCompatible(CLocal, ExpectedVal) then
					return true
				end
			end
			return false
		elseif P:is("function") then
			const Rh = P:returns().head
			const Returned = if Rh and Rh[1] then Rh[1] else types.singleton(nil)
			return Returned:is("generic") or IsSubtype(ExpectedVal, Returned)
		end
		return false
	end
	const function KeyAllowed(Key: type): boolean
		if KeyType:is("any") or KeyType:is("unknown") then
			return true
		elseif IsOtherwiseKey(Key) or MatchesTarget(Key, KeyType) then
			return true
		elseif KeyType:is("union") then
			for _, P in KeyType:components() do
				if MatchesTarget(Key, P) then
					return true
				end
			end
		end
		return false
	end
	const Parts: { type } = {}
	local HasOtherwise = false
	const function AddRet(Callback: type, ExpectedVal: type)
		if Callback:is("function") then
			const Ph = Callback:parameters().head
			if Ph and Ph[1] and not IsGetterParamCompatible(Ph[1], ExpectedVal) then
				error("Interfacer.Switch branch parameter must accept () -> source value")
			end
			const H = Callback:returns().head
			const R = if H and H[1] then H[1] else types.singleton(nil)
			if not table.find(Parts, R) then
				table.insert(Parts, R)
			end
		elseif Callback:is("union") then
			for _, P in Callback:components() do
				AddRet(P, ExpectedVal)
			end
		elseif Callback:is("any") then
			if not table.find(Parts, types.any) then
				table.insert(Parts, types.any)
			end
		else
			error("Interfacer.Switch branch must be a function")
		end
	end
	for Key, Property in Map:properties() do
		if not KeyAllowed(Key) then
			error("Interfacer.Switch key '" .. tostring(Key:value()) .. "' is not a valid case for source type")
		end
		const Value = Property.read or Property.write
		if Value then
			AddRet(Value, Key)
		end
	end
	const Index = Map:indexer()
	if Index then
		const Ik = Index.index
		if IsOtherwiseKey(Ik) then
			HasOtherwise = true
		elseif Ik:is("union") then
			for _, P in Ik:components() do
				if IsOtherwiseKey(P) then
					HasOtherwise = true
				elseif not KeyAllowed(P) then
					error("Interfacer.Switch indexer key is not a valid case for source type")
				end
			end
		elseif not KeyAllowed(Ik) then
			error("Interfacer.Switch indexer key is not a valid case for source type")
		end
		AddRet(Index.readresult, KeyType)
	end
	if #Parts == 0 then
		return types.singleton(nil)
	end
	local Exhaustive = HasOtherwise
	if not Exhaustive then
		const Arms = if KeyType:is("union") then KeyType:components() else { KeyType }
		if #Arms > 0 then
			Exhaustive = true
			for _, Arm in Arms do
				if not (IsStringSingleton(Arm) and Map:readproperty(Arm) ~= nil) then
					Exhaustive = false
					break
				end
			end
		end
	end
	const Out = if #Parts == 1 then Parts[1] else types.unionof(table.unpack(Parts))
	return if Exhaustive then Out else types.optional(Out)
end

--[[
Mounts the branch factory matching `source`'s current value in its own child
[scope](https://flux.kohl.gg/guide/concepts/scopes). Use `[Interfacer.Otherwise]` in `map` as a catch-all branch for
unmatched values. Only `Interfacer.New` and scope-owned instances are destroyed automatically when branches switch, so
borrowed instances stay intact; register raw `Instance.new` returns with `Interfacer.Cleanup` or create them with `Interfacer.New`.
]]
const function Switch<S>(SourceLocal: S)
	return function<M>(Map: M): Node<SwitchReturn<M, Graph.Unwrap<S>>>
		return Mount(SourceLocal, SwitchSelect, Map, nil, nil) :: any
	end
end

--[[
Mounts `component(exiting, done, value)` while `condition` is truthy and keeps it mounted while `exiting()` is `true`
until `done()` runs. `value()` returns the latest truthy value of `condition` and holds the last truthy value while
exiting. If `condition` turns truthy again before `done()` runs, `exiting` flips back to `false` without remounting.
Only `Interfacer.New` and scope-owned instances are destroyed automatically on unmount; register raw `Instance.new` returns
with `Interfacer.Cleanup` or create them with `Interfacer.New`.
]]
const function Presence<C, T>(
	Condition: C,
	Component: (
		exiting: Node<boolean>,
		done: () -> (),
		value: () -> Type.Truthy<Graph.Unwrap<C>>
	) -> T
): Node<T?>
	const Output: any, Finished = NewValue(nil), NewValue(0)
	local Branch: Node<any>?, Exiting: Graph.State<boolean>?, LastValid: any = nil, nil, nil
	local Handled, Destroyed, PendingPresent, PendingFinishes = 0, false, nil :: any, 0
	const function ValueOf(): any
		const Cur = Read(Condition)
		if Cur then
			LastValid = Cur
			return Cur
		end
		return LastValid
	end
	const function StepPresence()
		const Present, Finishes, Current, Leaving = PendingPresent, PendingFinishes, Branch, Exiting
		if Present then
			LastValid, Handled = Present, Finishes
			if Current == nil then
				const Exit = NewValue(false)
				const Succeeded, Mounted, Result = MountBranch(Component, Exit, function()
					if Exiting == Exit and Exit:Peek() then
						Set(Finished, Finished:Peek() + 1)
					end
				end, ValueOf)
				if Destroyed or not Succeeded then
					DestroyNode(Exit)
					if Destroyed then
						if Succeeded then
							DropNode(Mounted)
						end
						return
					end
					Set(Output, nil)
					error(Mounted, 0)
				end
				Branch, Exiting = Mounted, Exit
				Set(Output, Result)
			elseif Leaving ~= nil and Leaving:Peek() then
				Set(Leaving, false)
			end
		elseif Current ~= nil and Leaving ~= nil then
			if not Leaving:Peek() then
				Handled = Finishes
				Set(Leaving, true)
			elseif Finishes ~= Handled then
				Branch, Exiting, LastValid = nil, nil, nil
				DestroyNode(Current)
				DestroyNode(Leaving)
				Set(Output, nil)
			end
		end
	end
	const Driver = Effect(function()
		const Present, Finishes = Read(Condition), SignalGet(Finished)
		if Present and Branch ~= nil and (Exiting == nil or not Exiting:Peek()) then
			LastValid, Handled = Present, Finishes
			return
		elseif not Present and (Branch == nil or Exiting == nil) then
			return
		end
		PendingPresent, PendingFinishes = Present, Finishes
		Untrack(StepPresence)
	end)
	return WireDriver(Output, Driver, function()
		Destroyed, LastValid, Exiting, Branch = true, nil, DropNode(Exiting), DropNode(Branch)
		DestroyNode(Finished)
	end, "presence")
end
--[[
Derives a [node](https://flux.kohl.gg/guide/concepts/signals) that returns `whenTrue` while `condition` is truthy and
`whenFalse` otherwise. Reads only the active branch and creates no branch scope.
]]
const Pick = function(Condition: unknown, WhenTrue: any, WhenFalse: any?): Node<any>
	return Computed(function(): any
		return if Read(Condition) then Read(WhenTrue) else Read(WhenFalse)
	end)
end :: (<A, B>(condition: unknown, whenTrue: A, whenFalse: B) -> Node<Graph.Unwrap<A> | Graph.Unwrap<B>>) & (<A>(condition: unknown, whenTrue: A) -> Node<Graph.Unwrap<A>?>)

--[[
Derives a [node](https://flux.kohl.gg/guide/concepts/signals) that returns `value` when non-`nil`, or `default` when
`value` is `nil`. Preserves `false` instead of replacing it like `or`.
]]
const function Fallback<V, D>(ValueLocal: V, Default: D): Node<Type.NonNil<Graph.Unwrap<V>> | Graph.Unwrap<D>>
	return Computed(function(): any
		const CLocal = Read(ValueLocal)
		return if CLocal == nil then Read(Default) else CLocal
	end)
end
const function CreateMapper(
	List: any,
	MapFn: any,
	KeyedByValue: boolean,
	KeyOf: ((any) -> any)?,
	FallbackFn: any?
): Node<any>
	const Map: (any, any) -> any = MapFn
	assert(type(MapFn) == "function", "mapFn must be a function")
	assert(FallbackFn == nil or type(FallbackFn) == "function", "fallback must be a function")
	const EmptyFn: (() -> any)?, HasItems, Rows: { [any]: MapperRow } = FallbackFn, KeyOf ~= nil, {}
	local Gen, CacheCount, RebuildAborted, Destroyed = 0, 0, false, false
	local FallbackOwner: Node<any>?, FallbackItem: any, FallbackOut: { any }? = nil, nil, nil
	local LastOut: { any }?, LastOutCount, FirstCachedRow: any, SecondCachedRow: any = nil, -1, nil, nil
	local CurList: any, CurOut: { any }?, CurMatched, CurSeen, CurAdded, CurLen = nil, nil, 0, 0, 0, 0
	const function Build()
		const ALocal, BLocal = FirstCachedRow, SecondCachedRow
		FirstCachedRow, SecondCachedRow = nil, nil
		return Map(ALocal, BLocal)
	end
	const function ClearFallback()
		if FallbackOwner ~= nil then
			const OLocal, It = FallbackOwner, FallbackItem
			FallbackOwner, FallbackItem, FallbackOut = nil, nil, nil
			DestroyNode(OLocal)
			DisposeExtra(It)
		end
	end
	const function RenderFallback(): { any }
		LastOut, LastOutCount = nil, -1
		if FallbackOwner == nil then
			const Succeeded, Branch, Mapped = MountBranch(EmptyFn)
			if Destroyed then
				if Succeeded then
					DropNode(Branch)
					DisposeExtra(Mapped)
				end
				return {}
			elseif not Succeeded then
				error(Branch, 0)
			end
			FallbackOwner, FallbackItem, FallbackOut = Branch, Mapped, if Mapped == nil then {} else { Mapped }
		end
		return FallbackOut :: { any }
	end
	const function MountNewRow(
		KeyLocal: any,
		IndexLocal: any,
		ValueLocal: any,
		Held: any,
		CurGen: number
	): (boolean, any)
		const NodeLocal, ActiveCtx = NewValue(Held), GetCtx()
		if ActiveCtx ~= nil then
			rawget(NodeLocal :: any, 1).Ctx = ActiveCtx
		end
		const ItemNode: Node<any>? = if HasItems then NewValue(ValueLocal) else nil
		FirstCachedRow, SecondCachedRow =
			if HasItems then NodeLocal elseif KeyedByValue then NodeLocal else IndexLocal,
			if HasItems then ItemNode elseif KeyedByValue then ValueLocal else NodeLocal
		const Succeeded, Mapped = pcall(WithOwner, NodeLocal, Build)
		if Destroyed or not Succeeded then
			FirstCachedRow, SecondCachedRow = nil, nil
			DestroyNode(NodeLocal)
			DropNode(ItemNode)
			if Destroyed then
				if Succeeded then
					DisposeExtra(Mapped)
				end
				return true, nil
			end
			error(Mapped, 0)
		end
		Rows[KeyLocal], CurAdded =
			{ Node = NodeLocal, Item = ItemNode, Mapped = Mapped, Gen = CurGen, Held = Held, Val = ValueLocal },
			CurAdded + 1
		return false, Mapped
	end
	@native
	const function BuildLoop(): boolean
		const Current, CurGen, Previous, PrevCount, Length =
			CurList :: { [any]: any }, Gen, LastOut, LastOutCount, CurLen
		local MatchedPrefix, Seen, Out = 0, 0, nil :: { any }?
		for IndexLocal, ValueLocal in Current do
			if Destroyed then
				CurMatched, CurSeen, CurOut = MatchedPrefix, Seen, Out
				return true
			end
			local KeyLocal: any, Held: any = IndexLocal, ValueLocal
			if KeyedByValue then
				if ValueLocal == nil then
					Warn(
						`[Interfacer] Interfacer.{if KeyOf then "forKey" else "forValue"}: nil item skipped; use Interfacer.ForIndex for sparse lists`
					)
					continue
				end
				const Rk = if KeyOf ~= nil then (KeyOf :: (any) -> any)(ValueLocal) else ValueLocal
				if KeyOf ~= nil and Rk ~= Rk then
					Warn("[Interfacer] Interfacer.ForKey: NaN key fell back to item identity; keys must not be NaN")
					KeyLocal = ValueLocal
				else
					KeyLocal = if Rk == nil then ValueLocal else Rk
				end
				KeyLocal, Held = if KeyLocal ~= KeyLocal then NAN_KEY else KeyLocal, IndexLocal
			end
			const Row = Rows[KeyLocal]
			local Mapped: any
			if Row ~= nil then
				if KeyedByValue and Row.Gen == CurGen then
					Warn(
						if KeyOf
							then "[Interfacer] Interfacer.ForKey: duplicate keys share one mapped instance; keys must be unique"
							else "[Interfacer] Interfacer.ForValue: duplicate values share one mapped instance (the value is the cache key); use Interfacer.ForIndex"
					)
				else
					Row.Gen, Seen = CurGen, Seen + 1
				end
				if Row.Held ~= Held and (Row.Held == Row.Held or Held == Held) then
					Row.Held = Held
					SignalSet(Row.Node, Held)
				end
				if HasItems and Row.Val ~= ValueLocal and (Row.Val == Row.Val or ValueLocal == ValueLocal) then
					Row.Val = ValueLocal
					SignalSet(Row.Item, ValueLocal)
				end
				Mapped = Row.Mapped
			else
				Seen += 1
				const Aborted, Built = MountNewRow(KeyLocal, IndexLocal, ValueLocal, Held, CurGen)
				if Aborted then
					CurMatched, CurSeen, CurOut = MatchedPrefix, Seen, Out
					return true
				end
				Mapped = Built
			end
			if Out == nil then
				if
					Previous ~= nil
					and IndexLocal == MatchedPrefix + 1
					and IndexLocal <= PrevCount
					and Previous[IndexLocal] == Mapped
				then
					MatchedPrefix = IndexLocal
				else
					const Created: { any } = table.create(Length)
					if MatchedPrefix > 0 and Previous ~= nil then
						table.move(Previous, 1, MatchedPrefix, 1, Created)
					end
					Created[IndexLocal], Out = Mapped, Created
				end
			else
				(Out :: { any })[IndexLocal] = Mapped
			end
		end
		CurMatched, CurSeen, CurOut = MatchedPrefix, Seen, Out
		return false
	end
	const function RunRebuild(): { any }
		const MustScan = RebuildAborted
		RebuildAborted, CurOut, CurMatched, CurSeen, CurAdded = true, nil, 0, 0, 0
		const OkLoop, AbortedOrErr = pcall(BuildLoop)
		const Out, MatchedPrefix, Seen, Added, Previous, PrevCount =
			CurOut, CurMatched, CurSeen, CurAdded, LastOut, LastOutCount
		CurList, CurOut = nil, nil
		if not OkLoop then
			error(AbortedOrErr, 0)
		elseif AbortedOrErr then
			return {}
		end
		RebuildAborted = false
		if MustScan or Seen ~= CacheCount + Added then
			local LiveCount = 0
			for Key, R in Rows do
				if R.Gen ~= Gen then
					Rows[Key] = nil
					DestroyRow(R)
				else
					LiveCount += 1
				end
			end
			CacheCount = LiveCount
		else
			CacheCount += Added
		end
		if Seen == 0 and EmptyFn ~= nil then
			return RenderFallback()
		end
		ClearFallback()
		if Out == nil then
			if Previous ~= nil and MatchedPrefix == PrevCount and Seen == PrevCount then
				return Previous
			end
			const Shrunk: { any } = table.create(MatchedPrefix)
			if MatchedPrefix > 0 and Previous ~= nil then
				table.move(Previous, 1, MatchedPrefix, 1, Shrunk)
			end
			LastOut, LastOutCount = Shrunk, MatchedPrefix
			return Shrunk
		end
		LastOut, LastOutCount = Out, Seen
		return Out
	end
	const function ClearRowsUntracked()
		for _, R in Rows do
			DestroyRow(R)
		end
		table.clear(Rows)
		CacheCount, RebuildAborted = 0, false
	end
	const self = Computed(function()
		const Current = Read(List) :: { any }
		if type(Current) ~= "table" then
			LastOut, LastOutCount = nil, -1
			if CacheCount > 0 or RebuildAborted or next(Rows) ~= nil then
				Untrack(ClearRowsUntracked)
			end
			if EmptyFn ~= nil then
				return Untrack(RenderFallback)
			elseif FallbackOwner ~= nil then
				Untrack(ClearFallback)
			end
			return {}
		end
		Gen += 1
		CurLen = #Current
		const Metatable: any = getmetatable(Current)
		const IterFn: any = if type(Metatable) == "table" then Metatable.__iter else nil
		CurList = if type(IterFn) == "function"
			then setmetatable({ (IterFn :: (any) -> (any, any, any))(Current) }, ITER_PROXY_MT)
			else Current
		return Untrack(RunRebuild)
	end)
	self:OnDestroy(function()
		Destroyed, LastOut, LastOutCount, CurList = true, nil, -1, nil
		ClearFallback()
		ClearRowsUntracked()
	end)
	return self
end
--[[
Maps `list` by key or numeric index, running `mapFn(index, item)` once per slot and updating `item` in place when the
value changes. Clears deleted entries on rebuild, including sparse or dictionary keys past `#prev`. When `fallback` is
provided, mounts `fallback()` in a child [scope](https://flux.kohl.gg/guide/concepts/scopes) while `list` is empty.
]]
const function ForIndex(List: any, MapFn: any, FallbackFn: any?): Node<any>
	return CreateMapper(List, MapFn, false, nil, FallbackFn)
end

--[[
Maps `list` by item identity, running `mapFn(index, value)` once per unique value and updating `index` when an item
moves. Values must be unique (use `Interfacer.ForIndex` for primitive or duplicate values). When `fallback` is provided,
mounts `fallback()` in a child [scope](https://flux.kohl.gg/guide/concepts/scopes) while `list` is empty.
]]
const function ForValue(List: any, MapFn: any, FallbackFn: any?): Node<any>
	return CreateMapper(List, MapFn, true, nil, FallbackFn)
end

--[[
Maps `list` by `keyOf(item)`, running `mapFn(index, item)` once per unique key and updating both `index` and `item` in
place when entries move or rebuild. Entries whose key is `nil` fall back to item identity, and keys must be unique.
Clears deleted entries on rebuild, including sparse or dictionary keys past `#prev`. If `mapFn` throws mid-rebuild,
already-created rows stay cached until the next successful update or non-table reset. When `fallback` is provided,
mounts `fallback()` in a child [scope](https://flux.kohl.gg/guide/concepts/scopes) while `list` is empty.
]]
const function ForKey(List: any, KeyOf: any, MapFn: any, FallbackFn: any?): Node<any>
	assert(type(KeyOf) == "function", "keyOf must be a function")
	return CreateMapper(List, MapFn, true, KeyOf, FallbackFn)
end

--[[
Keyed O(1) reactive selector returned by `Interfacer.Selector`. Call `selector(key)` or `selector:Get(key)` to track whether
`key` matches the source value.
]]
export type Selector<K> = setmetatable<{
	--[[
	Reactively reads whether `key` matches the selector's source.
	]]
	Get: (self: unknown, key: K) -> boolean,
	--[[
	Destroys the selector and disposes its internal watcher and per-key nodes.
	]]
	Destroy: (self: unknown) -> (),
}, { __call: (self: unknown, key: K) -> boolean }>

--[[
Keyed O(1) reactive selection handle returned by `Interfacer.Selector`. Notifies only keys whose selected status changes.



@class Selector
]]
const SelectorMT = {}
SelectorMT.__index = SelectorMT

--[[
Reactively reads whether `key` matches the selector's source.
]]
@native
function SelectorMT.Get(self: SelectorData, KeyLocal: any): boolean
	const Watcher = self._watcher
	if Watcher == nil then
		error("Cannot read a destroyed selector", 2)
	elseif if self._isSignal then IsRawStale(self._watcherInner) else IsStale(Watcher) then
		Raw(Watcher)
	end
	const Equals: ((any, any) -> boolean)? = self._equals
	if not IsTracking() and Equals == nil then
		return self._active ~= UNSET and self._active == KeyLocal
	end
	const Nodes, Slot = self._nodes, KeyToSlot(KeyLocal)
	local NodeLocal = Nodes[Slot]
	if NodeLocal ~= nil then
		return SignalGet(NodeLocal)
	end
	const Selected = if self._active == UNSET
		then false
		elseif Equals ~= nil then Equals(self._active, KeyLocal)
		else self._active == KeyLocal
	if not IsTracking() then
		return Selected
	end
	if self._count >= self._sweepAt then
		self._sweepAt = SWEEP_REQUESTED
		SignalSet(self._sweepSignal, true, true)
	end
	NodeLocal = NewValue(Selected)
	Nodes[Slot], self._count = NodeLocal, self._count + 1
	return SignalGet(NodeLocal)
end
SelectorMT.__call = SelectorMT.Get
--[[
Destroys the selector and disposes its internal watcher and per-key nodes.
]]
function SelectorMT.Destroy(self: SelectorData)
	DropNode(self._watcher)
end

--[[
Creates a keyed selector that tracks which key matches `source` in O(1) time (or O(observed keys) with a custom
`equals` comparator).
]]
const function SelectorLocal<S, K>(SourceLocal: S, Equals: ((sourceValue: Graph.Unwrap<S>, key: K) -> boolean)?): Selector<K>
	const SweepSignal, Nodes: { [any]: Graph.Node<boolean> }, SourceIsSignal =
		NewValue(false), {}, IsSignal(SourceLocal)
	const self: any = setmetatable({
		_nodes = Nodes,
		_count = 0,
		_sweepAt = SWEEP_MIN,
		_equals = Equals,
		_active = UNSET,
		_isSignal = SourceIsSignal,
		_sweepSignal = SweepSignal,
	}, SelectorMT)
	local PendingPrev: any, PendingVal: any = nil, nil
	const function NotifyKeys()
		const Previous, ValueLocal = PendingPrev, PendingVal
		if Equals == nil then
			const Pn = if Previous ~= UNSET and Previous == Previous then Nodes[KeyToSlot(Previous)] else nil
			if Pn ~= nil then
				SignalSet(Pn, false)
			end
			const Nn = if ValueLocal == ValueLocal then Nodes[KeyToSlot(ValueLocal)] else nil
			if Nn ~= nil then
				SignalSet(Nn, true)
			end
		else
			for Key, NodeLocal in Nodes do
				SignalSet(
					NodeLocal,
					Equals(ValueLocal, if Key == NIL_KEY then nil elseif Key == NAN_KEY then 0 / 0 else Key)
				)
			end
		end
	end
	const Watcher = Effect(function()
		const ValueLocal, Previous = if SourceIsSignal then SignalGet(SourceLocal) else Read(SourceLocal), self._active
		if Equals == nil and (Previous == ValueLocal or (Previous ~= Previous and ValueLocal ~= ValueLocal)) then
			return
		end
		self._active = ValueLocal
		if self._count > 0 then
			PendingPrev, PendingVal = Previous, ValueLocal
			Untrack(NotifyKeys)
		end
	end)
	self._watcher, self._watcherInner = Watcher, rawget(Watcher :: any, 1)
	const Sweeper = Effect(function()
		SignalGet(SweepSignal)
		if self._sweepAt == SWEEP_REQUESTED then
			local CountLocal = 0
			for Key, NodeLocal in Nodes do
				if IsObserved(NodeLocal) then
					CountLocal += 1
				else
					Nodes[Key] = nil
					DestroyNode(NodeLocal)
				end
			end
			self._count, self._sweepAt = CountLocal, math.max(SWEEP_MIN, 2 * CountLocal)
		end
	end)
	Watcher:OnDestroy(function()
		for _, Count in Nodes do
			DestroyNode(Count)
		end
		Sweeper:Destroy()
		DestroyNode(SweepSignal)
		table.clear(self)
	end)
	return self
end
--- @ignore
type function NonUnknown(TLocal: type): type
	return if TLocal:is("unknown") or TLocal:is("never") then types.never else TLocal
end

return table.freeze({
	--[[
	Catch-all branch key for [`Interfacer.Switch`](https://flux.kohl.gg/guide/concepts/conditionals#a-catch-all-branch) maps
	when `source` matches no explicit key.

	```luau
	Interfacer.Switch(state) {
		loading = function()
    return Spinner {}
end,
		[Interfacer.Otherwise] = function(value)
    return Label { text = value }
end,
	}
	```
	]]
	Otherwise = OTHERWISE,
	--[[
	Mounts `component` while `condition` is truthy, or `fallback` when falsy, in its own child
	[scope](https://flux.kohl.gg/guide/concepts/scopes). Rebuilds only when truthiness flips (use
	[`Interfacer.ShowKeyed`](https://flux.kohl.gg/guide/concepts/conditionals#keyed-show) to rebuild on every identity change).
	Only `Interfacer.New` and scope-owned instances are destroyed automatically when branches switch, so borrowed instances
	stay intact; register raw `Instance.new` returns with `Interfacer.Cleanup` or create them with `Interfacer.New`.
	]]
	Show = (
			function(CLocal: unknown, Computation: any, Fb: any?)
				return Mount(CLocal, ShowSelect, Computation, Fb, false)
			end
		) :: (<S, T>(condition: S, component: (value: () -> Type.Truthy<Graph.Unwrap<S>>) -> T) -> Node<T?>) & (<S, T, F>(
			condition: S,
			component: (value: () -> Type.Truthy<Graph.Unwrap<S>>) -> T,
			fallback: (value: () -> Graph.Unwrap<S>) -> F
		) -> Node<T | F>),
	--[[
	Mounts `component` while `condition` is truthy (or `fallback` when falsy) and remounts in a fresh
	[scope](https://flux.kohl.gg/guide/concepts/scopes) whenever `condition` changes identity. Only `Interfacer.New` and
	scope-owned instances are destroyed automatically when branches remount, so borrowed instances stay intact; register
	raw `Instance.new` returns with `Interfacer.Cleanup` or create them with `Interfacer.New`.
	]]
	ShowKeyed = (
			function(CLocal: unknown, Computation: any, Fb: any?)
				return Mount(CLocal, ShowSelect, Computation, Fb, true)
			end
		) :: (<S, T>(condition: S, component: (value: () -> Type.Truthy<Graph.Unwrap<S>>) -> T) -> Node<T?>) & (<S, T, F>(
			condition: S,
			component: (value: () -> Type.Truthy<Graph.Unwrap<S>>) -> T,
			fallback: (value: () -> Graph.Unwrap<S>) -> F
		) -> Node<T | F>),
	Switch = Switch,
	Presence = Presence,
	Pick = Pick,
	Fallback = Fallback,
	ForIndex = ForIndex :: <L, U, F>(
		list: L,
		mapFn: (index: ListKey<L>, item: Node<ListItem<L>>) -> U,
		fallback: (() -> F)?
	) -> Node<{ [ListKey<L>]: U | NonUnknown<F> }>,
	ForValue = ForValue :: <L, U, F>(
		list: L,
		mapFn: (index: Node<ListKey<L>>, value: ListItem<L>) -> U,
		fallback: (() -> F)?
	) -> Node<{ [ListKey<L>]: U | NonUnknown<F> }>,
	ForKey = ForKey :: <L, U, F>(
		list: L,
		keyOf: (item: ListItem<L>) -> unknown,
		mapFn: (index: Node<ListKey<L>>, item: Node<ListItem<L>>) -> U,
		fallback: (() -> F)?
	) -> Node<{ [ListKey<L>]: U | NonUnknown<F> }>,
	Selector = SelectorLocal :: (<S>(source: S) -> Selector<Graph.Unwrap<S>>) & (<S, K>(source: S, equals: (sourceValue: Graph.Unwrap<S>, key: K) -> boolean) -> Selector<K>),
})
