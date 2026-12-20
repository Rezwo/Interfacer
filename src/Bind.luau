--!strict
--!optimize 2
--[[
Instance property, attribute, tag, child, event, and two-way `model` bindings (`property`, `collection`, `fromSignal`,
`on`, `listen`, `model`, `isModel`, `modelNode`, `portal`). Reactive child collection guards against cyclic child
tables to prevent stack overflow.
]]

const Clean, Compat, Graph = require("./Clean"), require("./Compat"), require("./Graph")
const Type = require("./Type")
const CompatTask, IS_ROBLOX, CompatTypeof, Warn, Gi =
	Compat.Task, Compat.IsRoblox, Compat.TypeOf, Compat.Warn, Graph._internal
const BindContext, Cleanup, Dispose, Effect, GetOwner, Signal, Raw, Read, Untrack, IsNode =
	Graph.BindContext,
	Graph.Cleanup,
	Clean._internal.Clean,
	Graph.Effect,
	Graph.GetOwner,
	Graph.Signal,
	Graph.Raw,
	Graph.Read,
	Graph.Untrack,
	Graph.IsNode
const Get, NodePeek, Isolate, Suspend, Restore, KindOf, New =
	Gi.Node.Get, Gi.Node.Peek, Gi.Isolate, Gi.Suspend, Gi.Restore, Gi.KindOf, Gi.New
const IsSignal, IsComputed, IsStale, SignalGet, ComputedGet, SyncEffect, DisposeRaw, OffDestroy, NodeVersion =
	Gi.IsSignal,
	Gi.IsComputed,
	Gi.IsStale,
	Gi.SignalGet,
	Gi.ComputedGet,
	Gi.SyncEffect,
	Gi.DisposeRaw,
	Gi.OffDestroy,
	Gi.Version
const MODEL_SYMBOL: any, PORTAL_SYMBOL: any, UNMOUNTED, NO_VALUE: any, NOOP =
	table.freeze({ Type = "Model" }), table.freeze({ Type = "Portal" }), table.freeze({}), nil, function() end
const EMPTY_PORTALS: { any } = table.freeze({}) :: any
--- @ignore
export type Portal = Type.Portal
--- @ignore
type ListenerEntry = { Fn: ((value: any) -> ())?, SkipVer: number? }
--- @ignore
type BindEntry = { Inst: Instance?, Prop: string, Attribute: boolean, Skip: number? }
--- @ignore
type ChildrenState = { [string]: any }
--- @ignore
type ParentSlotList = {
	Slots: { { Child: Instance?, Bind: ChildrenState?, Offset: number? } },
	tail: number,
	Dirty: boolean,
	RemConn: RBXScriptConnection?,
}
--- @ignore
type BindData = { [string]: any }
--- @ignore
type Claim = (() -> ()) | Graph.Node<any> | { (() -> ()) | Graph.Node<any> } | number
const WEAK_V: any, BIND_DATA_KEY: any = table.freeze({ __mode = "v" }), table.freeze({})
const function Wk(Mode: string?): any
	return setmetatable({}, { __mode = Mode or "k" })
end
const BindDataFallback: { [Graph.Node<any>]: BindData }, Claims: { [Instance]: { [string]: Claim } } = Wk(), Wk()
const PinnedOrder: { [Instance]: boolean }, AutoOrder: { [Instance]: number }, AutoOrderFloor: { [Instance]: number }, StaticOrder: { [Instance]: number } =
	Wk(), Wk(), Wk(), Wk()
const ParentSlots: { [Instance]: ParentSlotList }, ChildSlotParent: { [Instance]: Instance }, WatchedParents: { [Instance]: boolean } =
	Wk(), Wk("kv"), Wk()
local BindGeneration, WriteIdx = 0, 0
local MountPortal: (portal: any) -> () -> ()

const function GetBindData(NodeLocal: Graph.Node<any>): BindData?
	if type(NodeLocal) == "table" and not table.isfrozen(NodeLocal) then
		return rawget(NodeLocal :: any, BIND_DATA_KEY)
	end
	return BindDataFallback[NodeLocal]
end
const function SetBindData(NodeLocal: Graph.Node<any>, Data: BindData?)
	if type(NodeLocal) == "table" and not table.isfrozen(NodeLocal) then
		rawset(NodeLocal :: any, BIND_DATA_KEY, Data)
	else
		BindDataFallback[NodeLocal] = Data :: any
	end
end
const function ChildParent(Ch: ChildrenState): Instance?
	const Ref = Ch.ParentRef
	return if Ref ~= nil then Ref[1] else nil
end

const function DropConn(C: RBXScriptConnection?): nil
	if C ~= nil then
		C:Disconnect()
	end
	return nil
end
const function DropNode(Count: any): nil
	if Count ~= nil then
		Count:Destroy()
	end
	return nil
end
const function AddCleanup(Callback: () -> ())
	if GetOwner() ~= nil then
		Cleanup(Callback)
	end
end
const function RemoveFrom(List: { any }, Item: any)
	const Index = table.find(List, Item)
	if Index ~= nil then
		table.remove(List, Index)
	end
end
const function IsInstance(Value: any): boolean
	return KindOf(Value) == "Instance"
end
const function IsPortal(Value: unknown): boolean
	return type(Value) == "table" and rawget(Value :: any, 1) == PORTAL_SYMBOL
end
const function SetAttributeLocal(TargetInstance: Instance, Attribute: string, Value: any)
	TargetInstance:SetAttribute(Attribute, Value)
end
const function SetProperty(TargetInstance: Instance, Property: string, Value: any)
	(TargetInstance :: any)[Property] = Value
end
const function GetProp(Object: any, Key: string): any
	return Object[Key]
end
const function WarnWrite(IsAttr: boolean, Property: string, TargetInstance: Instance, Failure: any)
	Warn(
		`[Interfacer] failed to set {if IsAttr then "attribute" else "property"} "{Property}" of {TargetInstance:GetFullName()}: {Failure}`
	)
end
const function ClaimKey(Property: string, IsAttr: boolean?): string
	return if IsAttr then "$" .. Property else Property
end
const function ClearClaim(TargetInstance: Instance, Key: string, Expected: any, MatchFirst: boolean?)
	const Cur = Claims[TargetInstance]
	const E = Cur and Cur[Key]
	if Cur ~= nil and (E == Expected or (MatchFirst and type(E) == "table" and (E :: { any })[1] == Expected)) then
		Cur[Key] = nil
		Claims[TargetInstance] = if next(Cur) == nil then nil else Cur
	end
end
const function SetParent(ChildLocal: Instance, ParentLocal: Instance?): boolean
	if not IS_ROBLOX then
		ChildLocal.Parent = ParentLocal
		return true
	end
	const Succeeded, Failure: any = pcall(SetProperty, ChildLocal, "Parent", ParentLocal)
	if not Succeeded and not (type(Failure) == "string" and string.find(Failure, "is locked", 1, true) ~= nil) then
		error(Failure, 0)
	end
	return Succeeded
end
const function TryMethod(Object: any, NameLocal: string, ...: any): (boolean, any)
	const Callback = if Object ~= nil then Object[NameLocal] else nil
	if type(Callback) == "function" then
		return Isolate(pcall, Callback, Object, ...)
	end
	return false, nil
end
const function IsDescendantSafe(TargetInstance: Instance, Ancestor: any): boolean
	const Succeeded, Result = TryMethod(TargetInstance, "IsDescendantOf", Ancestor)
	return Succeeded and Result == true
end
const function CallWithContext(Callback: (...any) -> ...any, ...: any): ...any
	return Callback(...)
end
const function DispatchListener(E: ListenerEntry, ValueLocal: any, Ver: number?)
	const Callback, Sv = E.Fn, E.SkipVer
	E.SkipVer = nil
	if Callback ~= nil and (Sv == nil or Ver ~= Sv) then
		CompatTask.Spawn(Callback, ValueLocal)
	end
end
const function WriteOneSafe(TargetInstance: Instance, Property: string, IsAttr: boolean, Val: any, WarnOnErr: boolean)
	const Sa, S1, S2, S3, S4, S5, S6 = Suspend()
	const Succeeded, Failure: any = (pcall :: any)(
		if IsAttr then SetAttributeLocal else SetProperty,
		TargetInstance,
		Property,
		Val
	)
	Restore(Sa, S1, S2, S3, S4, S5, S6)
	if not Succeeded and WarnOnErr then
		WarnWrite(IsAttr, Property, TargetInstance, Failure)
	elseif not Succeeded then
		error(Failure, 0)
	end
end
const function CommitClaim(
	AfterOwned: { [string]: Claim },
	InstanceLocal: Instance,
	Key: string,
	OnUnbind: () -> ()
): () -> ()
	AfterOwned[Key] = OnUnbind
	return function()
		ClearClaim(InstanceLocal, Key, OnUnbind, true)
		OnUnbind()
	end
end
const function Release(TargetInstance: Instance, Property: string, IsAttr: boolean?)
	const Owned, Key = Claims[TargetInstance], ClaimKey(Property, IsAttr)
	const ClaimLocal = Owned and Owned[Key]
	if Owned == nil or ClaimLocal == nil then
		return
	end
	Owned[Key] = nil
	Claims[TargetInstance] = if next(Owned) == nil then nil else Owned
	if type(ClaimLocal) == "function" then
		ClaimLocal()
	elseif type(ClaimLocal) == "table" then
		for _, RLocal in ClaimLocal :: { any } do
			if type(RLocal) == "function" then
				(RLocal :: any)()
			else
				Dispose(RLocal)
			end
		end
	end
end

const function WatchParent(ParentLocal: Instance)
	const DLocal = if WatchedParents[ParentLocal] == nil then (ParentLocal :: any).Destroying else nil
	if DLocal ~= nil then
		WatchedParents[ParentLocal] = true
		DLocal:Once(function()
			WatchedParents[ParentLocal], StaticOrder[ParentLocal], PinnedOrder[ParentLocal], AutoOrder[ParentLocal], AutoOrderFloor[ParentLocal] =
				nil, nil, nil, nil, nil
			const L = ParentSlots[ParentLocal]
			if L ~= nil then
				L.RemConn, ParentSlots[ParentLocal] = DropConn(L.RemConn), nil
			end
		end)
	end
end
const function EnsureParentSlots(ParentLocal: Instance): ParentSlotList
	WatchParent(ParentLocal)
	const Existing = ParentSlots[ParentLocal]
	if Existing ~= nil then
		return Existing
	end
	const Cr = (ParentLocal :: any).ChildRemoved
	const Created: ParentSlotList =
		{ Slots = {}, tail = (StaticOrder[ParentLocal] or 0) + 1, Dirty = Cr == nil, RemConn = nil }
	Created.RemConn = if Cr ~= nil
		then Cr:Connect(function()
			Created.Dirty = true
		end)
		else nil
	ParentSlots[ParentLocal] = Created
	return Created
end
@native
const function ApplyLayoutOrder(ChildLocal: Instance, Order: number): number
	const PrevAuto = AutoOrder[ChildLocal]
	if PinnedOrder[ChildLocal] or (PrevAuto == nil and not ChildLocal:IsA("GuiObject")) then
		return Order
	end
	const Gui = ChildLocal :: GuiObject
	const Cur = Gui.LayoutOrder
	if Cur ~= 0 and Cur ~= PrevAuto then
		return Order
	elseif Cur ~= Order then
		Gui.LayoutOrder = Order
	end
	AutoOrder[ChildLocal] = Order
	return Order + 1
end
const function ApplySingleOrder(ChildLocal: Instance, Order: number, Floor: number?): (number, number)
	const Cur = if Floor ~= nil
			and Order < Floor
			and not PinnedOrder[ChildLocal]
		then (ChildLocal :: GuiObject).LayoutOrder
		else -1
	const EffectNode = if Cur == 0 or AutoOrder[ChildLocal] == Cur then Floor :: number else Order
	return EffectNode, ApplyLayoutOrder(ChildLocal, EffectNode)
end
const function CompactOrderSlots(
	ParentLocal: Instance,
	Sl: ParentSlotList,
	StartIdx: number,
	StartOrder: number,
	SkipChild: Instance?,
	SkipBind: ChildrenState?
): number
	const Slots = Sl.Slots
	local W, Order = StartIdx, StartOrder
	for RLocal = StartIdx, #Slots do
		const Slot = Slots[RLocal]
		const C, Bs = Slot.Child, Slot.Bind
		if C ~= nil and C ~= SkipChild and C.Parent == ParentLocal then
			const _, No = ApplySingleOrder(C, Order, Slot.Offset)
			Slots[W], W, Order = Slot, W + 1, No
		elseif Bs ~= nil and Bs ~= SkipBind and ChildParent(Bs) == ParentLocal then
			local EffectNode = if Slot.Offset ~= nil and Order < Slot.Offset then Slot.Offset else Order
			Bs.Order = EffectNode
			for _, Ch in Bs.List do
				EffectNode = if Ch.Parent == ParentLocal then ApplyLayoutOrder(Ch, EffectNode) else EffectNode
			end
			Bs.LastEndOrder, Slots[W], W, Order = EffectNode, Slot, W + 1, EffectNode
		end
	end
	for ILocal = W, #Slots do
		Slots[ILocal] = nil
	end
	Sl.tail, Sl.Dirty = Order, if StartIdx == 1 and Sl.RemConn ~= nil then false else Sl.Dirty
	return Order
end
const function RefreshParentSlots(ParentLocal: Instance)
	const Sl = ParentSlots[ParentLocal]
	if Sl ~= nil then
		CompactOrderSlots(ParentLocal, Sl, 1, (StaticOrder[ParentLocal] or 0) + 1, nil, nil)
		if #Sl.Slots == 0 then
			Sl.RemConn, ParentSlots[ParentLocal] = DropConn(Sl.RemConn), nil
		end
	end
end
const function NextSlotOrder(
	ParentLocal: Instance,
	Sl: ParentSlotList,
	IsNew: boolean,
	SkipC: Instance?,
	SkipB: ChildrenState?
): number
	return if not Sl.Dirty and IsNew
		then Sl.tail
		else CompactOrderSlots(ParentLocal, Sl, 1, (StaticOrder[ParentLocal] or 0) + 1, SkipC, SkipB)
end
const function AttachChildrenSlot(ParentLocal: Instance, BindState: ChildrenState, Offset: number?): number
	const Sl = EnsureParentSlots(ParentLocal)
	const Base = NextSlotOrder(ParentLocal, Sl, ChildParent(BindState) ~= ParentLocal, nil, BindState)
	const Order = if Offset ~= nil and Base < Offset then Offset else Base
	Sl.tail, Sl.Slots[#Sl.Slots + 1] = Order, { Bind = BindState, Offset = Offset }
	return Order
end
const function PlaceChildOrder(ParentLocal: Instance, ChildLocal: Instance)
	if AutoOrder[ChildLocal] == nil and not ChildLocal:IsA("GuiObject") then
		return
	end
	WatchParent(ParentLocal)
	const Floor, Sl = AutoOrderFloor[ChildLocal], ParentSlots[ParentLocal]
	if Sl == nil then
		const EffectNode, After = ApplySingleOrder(ChildLocal, (StaticOrder[ParentLocal] or 0) + 1, Floor)
		StaticOrder[ParentLocal] = if After > EffectNode then EffectNode else StaticOrder[ParentLocal]
		return
	end
	const _, NextOrder = ApplySingleOrder(
		ChildLocal,
		NextSlotOrder(ParentLocal, Sl, ChildSlotParent[ChildLocal] ~= ParentLocal, ChildLocal, nil),
		Floor
	)
	Sl.tail, ChildSlotParent[ChildLocal], Sl.Slots[#Sl.Slots + 1] =
		NextOrder, ParentLocal, { Child = ChildLocal, Offset = Floor }
end
const function UpdateChildrenSlot(ParentLocal: Instance?, BindState: ChildrenState, EndOrder: number?)
	const Sl = if ParentLocal ~= nil then ParentSlots[ParentLocal] else nil
	if Sl == nil then
		return
	elseif EndOrder ~= nil and Sl.Dirty then
		RefreshParentSlots(ParentLocal :: Instance)
		return
	end
	const Slots, Count = Sl.Slots, #Sl.Slots
	if EndOrder ~= nil and Count > 0 and Slots[Count].Bind == BindState then
		Sl.tail = EndOrder
		return
	end
	for ILocal = 1, Count do
		if Slots[ILocal].Bind == BindState then
			if EndOrder == nil then
				table.remove(Slots, ILocal)
				RefreshParentSlots(ParentLocal :: Instance)
			elseif Slots[ILocal + 1] ~= nil then
				CompactOrderSlots(ParentLocal :: Instance, Sl, ILocal + 1, EndOrder, nil, nil)
			else
				Sl.tail = EndOrder
			end
			return
		end
	end
end

@native
const function CollectChildren(
	ValueLocal: any,
	Into: { Instance },
	Portals: { any },
	Seen: { [any]: true }?
): { Instance }
	if IsInstance(ValueLocal) then
		Into[#Into + 1] = ValueLocal
	elseif IsNode(ValueLocal) then
		CollectChildren(Get(ValueLocal), Into, Portals, Seen)
	elseif IsPortal(ValueLocal) then
		Portals[#Portals + 1] = ValueLocal
	elseif type(ValueLocal) == "table" and not (Seen ~= nil and Seen[ValueLocal]) then
		local NextSeen, Count = Seen, #Into
		for _, ChildLocal in ValueLocal do
			if IsInstance(ChildLocal) then
				Count += 1
				Into[Count] = ChildLocal
			else
				NextSeen = NextSeen or {}
				(NextSeen :: { [any]: true })[ValueLocal] = true
				CollectChildren(ChildLocal, Into, Portals, NextSeen)
				Count = #Into
			end
		end
	end
	return Into
end
const function SyncPortals(Data: any, Portals: { any }, CountLocal: number)
	const Old = Data.Portals
	if CountLocal == 0 then
		for ILocal = 1, if Old ~= nil then #Old else 0 do
			Old[ILocal].Stop()
		end
		if Old ~= nil then
			table.clear(Old)
		end
		return
	end
	const MountedLocal, NOld = Data.NextPortals or {}, if Old ~= nil then #Old else 0
	Data.NextPortals = nil
	table.clear(MountedLocal)
	for ILocal = 1, CountLocal do
		local Matched: any = nil
		for Cursor = 1, NOld do
			if Old[Cursor] and Old[Cursor].Spec == Portals[ILocal] then
				Matched, Old[Cursor] = Old[Cursor], false
				break
			end
		end
		MountedLocal[ILocal] = Matched or { Spec = Portals[ILocal], Stop = NOOP }
	end
	for Cursor = 1, NOld do
		if Old[Cursor] then
			Old[Cursor].Stop()
		end
	end
	if Old ~= nil then
		table.clear(Old)
	end
	Data.Portals, Data.NextPortals = MountedLocal, Old
	for ILocal = 1, CountLocal do
		MountedLocal[ILocal].Stop = if MountedLocal[ILocal].Stop == NOOP
			then Isolate(MountPortal, MountedLocal[ILocal].Spec)
			else MountedLocal[ILocal].Stop
	end
end
@native
const function CommitDom(
	BindLocal: BindData,
	Data: ChildrenState,
	ParentLocal: Instance,
	ChildList: { Instance },
	PortalList: { any }
)
	const List, OldN, NewN = Data.List, #Data.List, #ChildList
	local LayoutOrderLocal, Prefix = Data.Order or 1, 0
	if OldN > 0 then
		const MinN = if OldN < NewN then OldN else NewN
		while Prefix < MinN and List[Prefix + 1] == ChildList[Prefix + 1] do
			Prefix += 1
		end
		local Suffix = 0
		const RemMin = MinN - Prefix
		while Suffix < RemMin and List[OldN - Suffix] == ChildList[NewN - Suffix] do
			Suffix += 1
		end
		const OldMidEnd, NewMidEnd = OldN - Suffix, NewN - Suffix
		if Prefix < OldMidEnd then
			const Inc: { [Instance]: true } = BindLocal.ScratchIncoming or {}
			BindLocal.ScratchIncoming = nil
			for ILocal = Prefix + 1, NewMidEnd do
				Inc[ChildList[ILocal]] = true
			end
			for ILocal = Prefix + 1, OldMidEnd do
				if List[ILocal].Parent == ParentLocal and Inc[List[ILocal]] == nil then
					SetParent(List[ILocal], nil)
				end
			end
			table.clear(Inc)
			BindLocal.ScratchIncoming = Inc
		end
		for ILocal = NewN + 1, OldN do
			List[ILocal] = nil
		end
	end
	for ILocal = 1, NewN do
		const ChildLocal = ChildList[ILocal]
		LayoutOrderLocal = ApplyLayoutOrder(ChildLocal, LayoutOrderLocal)
		if ILocal > Prefix then
			List[ILocal] = ChildLocal
		end
		if ChildLocal.Parent ~= ParentLocal then
			SetParent(ChildLocal, ParentLocal)
		end
	end
	SyncPortals(Data, PortalList, #PortalList)
	table.clear(ChildList)
	table.clear(PortalList)
	BindLocal.ScratchChildren, BindLocal.ScratchPortals, Data.LastEndOrder = ChildList, PortalList, LayoutOrderLocal
	UpdateChildrenSlot(ParentLocal, Data, LayoutOrderLocal)
end
const function ApplyChildren(BindLocal: BindData, ValueLocal: any)
	const Data = BindLocal.Children
	const ParentLocal = if Data ~= nil then ChildParent(Data) else nil
	if Data == nil or ParentLocal == nil then
		return
	end
	while IsNode(ValueLocal) do
		ValueLocal = Get(ValueLocal)
	end
	const ChildrenLocal: { Instance }, Portals: { any } =
		BindLocal.ScratchChildren or {}, BindLocal.ScratchPortals or {}
	BindLocal.ScratchChildren, BindLocal.ScratchPortals = nil, nil
	if IsPortal(ValueLocal) then
		Portals[1] = ValueLocal
	elseif IsInstance(ValueLocal) then
		ChildrenLocal[1] = ValueLocal
	elseif type(ValueLocal) == "table" then
		CollectChildren(ValueLocal, ChildrenLocal, Portals, nil)
	end
	Isolate(CommitDom, BindLocal, Data, ParentLocal, ChildrenLocal, Portals)
end

const function OnTagChanged(InstanceLocal: Instance, TagLocal: string, Callback: (boolean) -> ()): () -> ()
	const Cs = Compat.GetService("CollectionService")
	if Cs == nil then
		return NOOP
	end
	local Last = InstanceLocal:HasTag(TagLocal)
	const function Check(TargetInstance: Instance)
		const Cur = if TargetInstance == InstanceLocal then InstanceLocal:HasTag(TagLocal) else Last
		if Cur ~= Last then
			Last = Cur
			Callback(Cur)
		end
	end
	const Conns: { RBXScriptConnection } = {
		Cs:GetInstanceAddedSignal(TagLocal):Connect(Check),
		Cs:GetInstanceRemovedSignal(TagLocal):Connect(Check),
		InstanceLocal.AncestryChanged:Connect(function()
			Check(InstanceLocal)
		end),
	}
	const function DisconnectLocal()
		for _, C in Conns do
			C:Disconnect()
		end
	end
	Conns[4] = InstanceLocal.Destroying:Connect(DisconnectLocal)
	return DisconnectLocal
end
const function MakeGeoSync(InstanceLocal: Instance, NameLocal: string, Callback: (any) -> ()): () -> ()
	const RawInst: any = InstanceLocal
	local Active = false
	return function()
		if Active or not InstanceLocal:IsDescendantOf(game) then
			return
		end
		Active = true
		const Succeeded, Failure: any = pcall(Callback, RawInst[NameLocal])
		Active = false
		if not Succeeded then
			error(Failure, 0)
		end
	end
end
const function OnChanged(
	InstanceLocal: Instance,
	NameLocal: string,
	IsAttr: boolean?,
	Callback: (any) -> ()
): RBXScriptConnection
	if IsAttr then
		return InstanceLocal:GetAttributeChangedSignal(NameLocal):Connect(function()
			Callback(InstanceLocal:GetAttribute(NameLocal))
		end)
	elseif IS_ROBLOX and (NameLocal == "AbsoluteSize" or NameLocal == "AbsolutePosition") then
		return InstanceLocal:GetPropertyChangedSignal(NameLocal)
			:Connect(MakeGeoSync(InstanceLocal, NameLocal, Callback))
	end
	const RawInst: any = InstanceLocal
	return InstanceLocal:GetPropertyChangedSignal(NameLocal):Connect(function()
		Callback(RawInst[NameLocal])
	end)
end

const function WriteEntry(E: BindEntry, ValueLocal: any, Ver: number?, Safe: boolean)
	const TargetInstance, Sv = E.Inst, E.Skip
	E.Skip = nil
	if TargetInstance == nil or (Sv ~= nil and Sv == Ver) then
		return
	end
	const Callback: any = if E.Attribute then SetAttributeLocal else SetProperty
	if not Safe then
		Callback(TargetInstance, E.Prop, ValueLocal)
		return
	end
	const Succeeded, Failure = pcall(Callback, TargetInstance, E.Prop, ValueLocal)
	if not Succeeded then
		WarnWrite(E.Attribute, E.Prop, TargetInstance, Failure)
	end
end
const function WriteBatch(List: { BindEntry }, Count: number, ValueLocal: any, Ver: number?)
	for ILocal = 1, Count do
		WriteIdx = ILocal
		WriteEntry(List[ILocal], ValueLocal, Ver, false)
	end
end
const function WriteBinds(Data: BindData, ValueLocal: any, Ver: number?)
	const Binds: { BindEntry }? = Data.Binds
	const Count = if Binds ~= nil then #Binds else 0
	if Count == 1 and Binds ~= nil then
		WriteEntry(Binds[1], ValueLocal, Ver, true)
	elseif Count > 1 and Binds ~= nil then
		const List, PrevIdx = table.move(Binds, 1, Count, 1, table.create(Count) :: { BindEntry }), WriteIdx
		WriteIdx = 1
		const Succeeded = pcall(WriteBatch, List, Count, ValueLocal, Ver)
		const FailAt = WriteIdx
		WriteIdx = PrevIdx
		if not Succeeded then
			for ILocal = FailAt, Count do
				WriteEntry(List[ILocal], ValueLocal, Ver, true)
			end
		end
	end
end

const function ReleaseSignalEffectIfIdle<T>(NodeLocal: Graph.Node<T>, Data: BindData)
	if Data.Pin ~= nil or (Data.Fn ~= nil and #Data.Fn > 0) or (Data.Binds ~= nil and #Data.Binds > 0) then
		return
	end
	Data.Eff, Data.Flushed, Data.Value = DropNode(Data.Eff), false, nil
	if GetBindData(NodeLocal) == Data and Data.Children == nil then
		const Callback = Data.DestroyCleanup
		SetBindData(NodeLocal, nil)
		Data.DestroyCleanup = nil
		if Callback ~= nil then
			OffDestroy(NodeLocal, Callback)
		end
	end
end
const function CleanupChildrenBind<T>(NodeLocal: Graph.Node<T>, ParentLocal: Instance?)
	const Data = GetBindData(NodeLocal)
	const Ch = if Data ~= nil then Data.Children else nil
	if Data == nil or Ch == nil then
		return
	end
	Ch.CleanupConnection, Ch.Eff = DropConn(Ch.CleanupConnection), DropNode(Ch.Eff)
	UpdateChildrenSlot(ParentLocal or ChildParent(Ch), Ch, nil)
	SyncPortals(Ch, EMPTY_PORTALS, 0)
	for _, ChildLocal in Ch.List do
		if ChildLocal and ChildLocal.Parent ~= nil and (ParentLocal == nil or ChildLocal.Parent == ParentLocal) then
			SetParent(ChildLocal, nil)
		end
	end
	table.clear(Ch.List)
	table.clear(Ch)
	Data.Children = nil
	ReleaseSignalEffectIfIdle(NodeLocal, Data)
end
const function StartBindEffect(NodeLocal: Graph.Node<any>, Data: BindData): Graph.Node<any>
	Data.Flushed = false
	const NodeGet: (any) -> any = if IsSignal(NodeLocal)
		then SignalGet
		elseif IsComputed(NodeLocal) then ComputedGet
		else Read
	@native
	const function RunBind()
		const Notify, Binds: { BindEntry }?, Fns: { ListenerEntry }? = Data.Flushed, Data.Binds, Data.Fn
		Data.Flushed = true
		const ValueLocal, Ver = NodeGet(NodeLocal), NodeVersion(NodeLocal)
		Data.Value, Data.Ver = ValueLocal, Ver
		local HasFn = Fns ~= nil and #Fns > 0
		if HasFn and not Notify then
			HasFn = false
			for _, E in Fns :: { ListenerEntry } do
				if E.SkipVer ~= nil and E.SkipVer ~= Ver then
					HasFn = true
				elseif not HasFn and E.SkipVer == Ver then
					E.SkipVer = nil
				end
			end
		end
		const Nb = if Binds ~= nil then #Binds else 0
		if not HasFn and Nb == 1 and Binds ~= nil and Binds[1].Skip ~= nil then
			const Sv = Binds[1].Skip
			Binds[1].Skip = nil
			if Sv == Ver then
				return
			end
		end
		if HasFn or Nb > 0 then
			const Sa, S1, S2, S3, S4, S5, S6 = Suspend()
			if HasFn and Fns ~= nil then
				const Count = #Fns
				if Count == 1 then
					DispatchListener(Fns[1], ValueLocal, Ver)
				else
					for _, E in table.move(Fns, 1, Count, 1, table.create(Count) :: { ListenerEntry }) do
						DispatchListener(E, ValueLocal, Ver)
					end
				end
			end
			WriteBinds(Data, ValueLocal, Ver)
			Restore(Sa, S1, S2, S3, S4, S5, S6)
		end
	end
	return Isolate(Effect, RunBind)
end
const function BindDestroy(NodeLocal: Graph.Node<any>, DisconnectLocal: () -> ()): () -> ()
	local Done, DestroyingNode = false, false
	local DisconnectOnce: () -> ()
	const function OnNodeDestroy()
		DestroyingNode = true
		DisconnectOnce()
	end
	function DisconnectOnce()
		if Done then
			return
		end
		Done = true
		if not DestroyingNode then
			OffDestroy(NodeLocal, OnNodeDestroy)
		end
		DisconnectLocal()
	end
	NodeLocal:OnDestroy(OnNodeDestroy)
	return DisconnectOnce
end
const function EnsureBindData<T>(NodeLocal: Graph.Node<T>): BindData
	const Existing = GetBindData(NodeLocal)
	if Existing ~= nil then
		return Existing
	end
	const Data: BindData = { Flushed = false }
	SetBindData(NodeLocal, Data)
	const function OnNodeDestroy()
		if GetBindData(NodeLocal) ~= Data then
			return
		end
		Data.DestroyCleanup, Data.Eff = nil, DropNode(Data.Eff)
		const Fns: { ListenerEntry }?, Binds: { BindEntry }? = Data.Fn, Data.Binds
		if Fns ~= nil then
			for _, E in Fns do
				E.Fn = nil
			end
			table.clear(Fns)
		end
		if Binds ~= nil then
			for _, E in Binds do
				E.Inst = nil
			end
			table.clear(Binds)
		end
		if Data.Children ~= nil then
			CleanupChildrenBind(NodeLocal)
		end
		SetBindData(NodeLocal, nil)
	end
	Data.DestroyCleanup = OnNodeDestroy
	NodeLocal:OnDestroy(OnNodeDestroy)
	return Data
end

const Bind = {
	--- @ignore
	PinOrder = function(TargetInstance: Instance)
		PinnedOrder[TargetInstance], AutoOrder[TargetInstance], AutoOrderFloor[TargetInstance] = true, nil, nil
	end,
	--- @ignore
	SetAutoOrder = function(TargetInstance: Instance, Order: number)
		if not TargetInstance:IsA("GuiObject") or PinnedOrder[TargetInstance] then
			return
		end
		const Gui = TargetInstance :: GuiObject
		if Gui.LayoutOrder ~= 0 and AutoOrder[TargetInstance] ~= Gui.LayoutOrder then
			return
		end
		Gui.LayoutOrder = Order
		PinnedOrder[TargetInstance] = if Order == 0 then true else PinnedOrder[TargetInstance]
		AutoOrder[TargetInstance], AutoOrderFloor[TargetInstance] =
			if Order > 0 then Order else nil, if Order > 0 then Order else nil
	end,
	--- @ignore
	PlaceChildOrder = PlaceChildOrder,
	--- @ignore
	ApplyLayoutOrder = ApplyLayoutOrder,
	--- @ignore
	SetAttribute = SetAttributeLocal,
	--- @ignore
	SetProperty = SetProperty,
	--- @ignore
	OnChanged = OnChanged,
	--- @ignore
	OnTagChanged = OnTagChanged,
	--- @ignore
	SyncPortals = SyncPortals,
	--- @ignore
	BindDestroy = BindDestroy,
	--- @ignore
	Release = Release,
	-- Revoke every prior claim before a row cleanup can issue reentrant writes.
	RevokeInstance = function(Target: Instance)
		local Previous = Claims[Target]
		if Previous then
			for Key in table.clone(Previous) do
				if Claims[Target] == Previous then
					Release(Target, Key)
				end
			end
		end
	end,
	--- @ignore
	IsPortal = IsPortal,
}

--[[
Wraps a writable reactive [node](https://flux.kohl.gg/guide/concepts/signals) for two-way binding on an
[`Instance`](https://create.roblox.com/docs/reference/engine/classes/Instance) property, `Interfacer.Attribute` attribute, or
`Interfacer.Tag` entry. Updates the instance from `node` and writes changes back to `node` when the instance fires its changed
signal.
]]
function Bind.Model<T>(NodeLocal: {
	read Get: (unknown) -> T,
	read Peek: (unknown) -> T,
	read Set: (unknown, T, boolean?) -> unknown,
}): Type.Model<T>
	if not IsNode(NodeLocal) then
		error("Interfacer.Model expects a reactive node", 2)
	end
	return table.freeze({ MODEL_SYMBOL, NodeLocal }) :: any
end

--[[
Returns `true` when `v` is a [`Interfacer.Model`](https://flux.kohl.gg/guide/roblox/creation#flux-model-two-way-binding-in-one-key)
wrapper.
]]
function Bind.IsModel(Value: unknown): boolean
	return type(Value) == "table" and rawget(Value :: any, 1) == MODEL_SYMBOL
end

--[[
Returns the underlying node from a
[`Interfacer.Model`](https://flux.kohl.gg/guide/roblox/creation#flux-model-two-way-binding-in-one-key) wrapper, or `nil` if
`v` is not a model.

```luau
const node = Interfacer.ModelNode(props.Value)
if node then
	node:Set(text)
end
```
]]
Bind.ModelNode = (
	function(Value: unknown): Graph.State<unknown>?
		return if Bind.IsModel(Value) then (Value :: any)[2] else nil
	end
) :: <T>(v: T) -> Graph.State<Type.ModelValue<T>>?

--- @ignore
function Bind.Children<T>(NodeLocal: Graph.Node<T>, ParentLocal: Instance, LayoutOrderLocal: number?): () -> ()
	BindGeneration += 1
	const Data, Token = EnsureBindData(NodeLocal), BindGeneration
	const ParentRef: { Instance? } = setmetatable({ ParentLocal }, WEAK_V) :: any
	const function DisconnectBind()
		if Data.Children ~= nil and Data.Children.Token == Token then
			CleanupChildrenBind(NodeLocal, ParentRef[1])
		end
	end
	const Ch: ChildrenState = Data.Children or { List = {} }
	if Data.Children ~= nil then
		Ch.CleanupConnection, Ch.Eff = DropConn(Ch.CleanupConnection), DropNode(Ch.Eff)
		const PrevParent = ChildParent(Ch)
		if PrevParent ~= nil and PrevParent ~= ParentLocal then
			UpdateChildrenSlot(PrevParent, Ch, nil)
			for _, ChildLocal in Ch.List do
				if ChildLocal and ChildLocal.Parent == PrevParent then
					SetParent(ChildLocal, nil)
				end
			end
			table.clear(Ch.List)
		end
	end
	Data.Children = Ch
	const Order = AttachChildrenSlot(ParentLocal, Ch, LayoutOrderLocal)
	Ch.CleanupConnection, Ch.Offset, Ch.Order, Ch.LastEndOrder, Ch.ParentRef, Ch.Token =
		ParentLocal.Destroying:Once(DisconnectBind), LayoutOrderLocal, Order, Order, ParentRef, Token
	const ChildEff = Isolate(Effect, function()
		ApplyChildren(Data, Get(NodeLocal))
	end)
	Ch.Eff = ChildEff
	const Succeeded, Failure: any = pcall(NodePeek, ChildEff)
	if not Succeeded then
		if Data.Children == Ch and Ch.Token == Token then
			CleanupChildrenBind(NodeLocal, ParentLocal)
		else
			ChildEff:Destroy()
		end
		error(Failure, 0)
	end
	return DisconnectBind
end

--[[
Subscribes `fn` to updates of `node` with
[`RBXScriptSignal:Connect`](https://create.roblox.com/docs/reference/engine/datatypes/RBXScriptSignal#Connect) semantics
and returns an unsubscribe function. Fires on each flush after `node` changes and spawns `fn(value)` on its own thread
via [`task.spawn`](https://create.roblox.com/docs/reference/engine/libraries/task#spawn) so callbacks can yield freely.
]]
function Bind.Listen<T>(NodeLocal: Graph.Node<T>, Callback: (value: T) -> ()): () -> ()
	if not IsNode(NodeLocal) then
		error(`Interfacer.Listen expects a reactive node, got {CompatTypeof(NodeLocal)}`, 2)
	elseif type(Callback) ~= "function" then
		error(`Interfacer.Listen expects a function, got {CompatTypeof(Callback)}`, 2)
	end
	const Data = EnsureBindData(NodeLocal)
	const EffectNode = Data.Eff or StartBindEffect(NodeLocal, Data)
	Data.Eff = EffectNode
	const Entry: ListenerEntry = { Fn = Callback }
	local Succeeded: boolean, Failure: any
	if not Data.Flushed and not (Data.Binds ~= nil and #Data.Binds > 0) then
		Succeeded, Failure = pcall(NodePeek, EffectNode)
	else
		Succeeded, Failure = pcall(Raw, NodeLocal)
		Entry.SkipVer = if Succeeded and (not Data.Flushed or IsStale(EffectNode)) then NodeVersion(NodeLocal) else nil
	end
	if not Succeeded then
		ReleaseSignalEffectIfIdle(NodeLocal, Data)
		error(Failure, 0)
	elseif GetBindData(NodeLocal) ~= Data then
		return NOOP
	end
	const FnData = Data.Fn or {}
	Data.Fn, FnData[#FnData + 1] = FnData, Entry
	const function DisconnectLocal()
		if Entry.Fn ~= nil then
			Entry.Fn, Entry.SkipVer = nil, nil
			RemoveFrom(FnData, Entry)
			ReleaseSignalEffectIfIdle(NodeLocal, Data)
		end
	end
	AddCleanup(DisconnectLocal)
	return DisconnectLocal
end

--- @ignore
function Bind.From<T>(
	NodeLocal: Graph.Node<T>,
	InstanceLocal: Instance,
	NameLocal: string,
	IsAttribute: boolean?,
	IsTag: boolean?
)
	const AttributeLocal = IsAttribute == true
	const RawNode: any, RawInst: any = NodeLocal, InstanceLocal
	const function ApplyValue(Value: any)
		RawNode:Set(Value)
	end
	local DisconnectLocal: () -> ()
	if IsTag then
		RawNode:Set(InstanceLocal:HasTag(NameLocal))
		DisconnectLocal = OnTagChanged(InstanceLocal, NameLocal, ApplyValue)
	else
		RawNode:Set(if AttributeLocal then InstanceLocal:GetAttribute(NameLocal) else RawInst[NameLocal])
		const Connection = OnChanged(InstanceLocal, NameLocal, AttributeLocal, ApplyValue)
		if IS_ROBLOX and not AttributeLocal and (NameLocal == "AbsoluteSize" or NameLocal == "AbsolutePosition") then
			const Rs, GeoSync = Compat.GetService("RunService"), MakeGeoSync(InstanceLocal, NameLocal, ApplyValue)
			local Stopped, PostLayout: RBXScriptConnection? = false, nil
			const Ancestry = InstanceLocal.AncestryChanged:Connect(function()
				PostLayout = DropConn(PostLayout)
				if Stopped or not InstanceLocal:IsDescendantOf(game) then
					return
				end
				GeoSync()
				PostLayout = if not Stopped
						and PostLayout == nil
						and Rs ~= nil
					then Rs.Heartbeat:Once(function()
						PostLayout = nil
						if not Stopped then
							GeoSync()
						end
					end)
					else PostLayout
			end)
			DisconnectLocal = function()
				Stopped, PostLayout = true, DropConn(PostLayout)
				Connection:Disconnect()
				Ancestry:Disconnect()
			end
		else
			DisconnectLocal = function()
				Connection:Disconnect()
			end
		end
	end
	local DestroyConn: RBXScriptConnection? = nil
	const Stop = BindDestroy(NodeLocal, function()
		DestroyConn = DropConn(DestroyConn)
		DisconnectLocal()
	end)
	DestroyConn = InstanceLocal.Destroying:Once(Stop)
	AddCleanup(Stop)
	return NodeLocal, Stop
end

const function GetSignalConnector(Object: any): ((any, (any) -> ()) -> any)?
	const TLocal = type(Object)
	if IsNode(Object) or IsInstance(Object) or (TLocal ~= "table" and TLocal ~= "userdata") then
		return nil
	elseif KindOf(Object) == "RBXScriptSignal" then
		return Object.Connect
	end
	const Plain = TLocal == "table" and getmetatable(Object) == nil
	for _, KLocal in { "Connect", "connect" } do
		if Plain then
			const C = rawget(Object, KLocal)
			if type(C) == "function" then
				return C
			end
		else
			const Succeeded, C = Isolate(pcall, GetProp, Object, KLocal)
			if Succeeded and type(C) == "function" then
				return C
			end
		end
	end
	return nil
end
const function FromSignal(SignalValue: any, Initial: any): Graph.Node<any>
	const ConnectLocal = GetSignalConnector(SignalValue)
	if ConnectLocal == nil then
		error(
			`Interfacer.FromSignal expects an RBXScriptSignal or signal with :Connect(), got {CompatTypeof(SignalValue)}`,
			2
		)
	end
	const NodeLocal = Signal(Initial)
	local Destroyed, Connection: any = false, nil
	const Stop = BindDestroy(NodeLocal, function()
		const ALocal = Connection
		Destroyed, Connection = true, nil
		if ALocal ~= nil then
			Dispose(ALocal)
		end
	end)
	const Succeeded, Connected = Isolate(pcall, ConnectLocal, SignalValue, function(Value: any)
		if not Destroyed then
			NodeLocal:Set(Value)
		end
	end)
	if not Succeeded then
		NodeLocal:Destroy()
		error(Connected, 0)
	elseif Destroyed then
		Dispose(Connected)
	else
		Connection = Connected
		AddCleanup(Stop)
	end
	return NodeLocal
end
--[[
Creates a [node](https://flux.kohl.gg/guide/concepts/signals#bridging-signals) updated from the first argument of an
[`RBXScriptSignal`](https://create.roblox.com/docs/reference/engine/datatypes/RBXScriptSignal) or signal table with
`:Connect()` / `:connect()`. Seeds from `initial`, deduplicates equal values, and disconnects automatically when the
node or its owning scope is destroyed.
]]
Bind.FromSignal = FromSignal :: (<S>(
	signal: S & (RBXScriptSignal | { read Connect: unknown } | { read Connect: unknown })
) -> Graph.Node<Type.SignalPayload<S>?>) & (<S, I>(
	signal: S & (RBXScriptSignal | { read Connect: unknown } | { read Connect: unknown }),
	initial: I
) -> Graph.Node<Type.SignalPayload<S> | I>)

--[[
Creates a [node](https://flux.kohl.gg/guide/concepts/signals) mirroring an
[`Instance`](https://create.roblox.com/docs/reference/engine/classes/Instance) property. Disconnects automatically when
`instance`, the node, or its owning scope is destroyed.

```luau
const text = Interfacer.Property(textBox, "Text")
const health = Interfacer.Attribute(character, "Health")
const isEnemy = Interfacer.Tag(character, "Enemy")
```
]]
function Bind.Property<I, K>(
	InstanceLocal: I & Instance,
	PropertyLocal: K | Type.PropKeys<I> | "Name"
): Graph.Node<Type.PropertyType<I, K>>
	if not IsInstance(InstanceLocal) then
		error(`Interfacer.Property expects an Instance, got {CompatTypeof(InstanceLocal)}`, 2)
	elseif type(PropertyLocal) ~= "string" then
		error(`Interfacer.Property expects a property name, got {CompatTypeof(PropertyLocal)}`, 2)
	end
	return (Bind.From(Signal(NO_VALUE), InstanceLocal, PropertyLocal, false, false))
end

--- @ignore
function Bind.AttrNode(InstanceLocal: Instance, NameLocal: string): Graph.Node<any>
	if type(NameLocal) ~= "string" then
		error(`Interfacer.Attribute expects an attribute name string, got {CompatTypeof(NameLocal)}`, 3)
	elseif NameLocal == "" then
		error("Interfacer.Attribute attribute name cannot be empty", 3)
	end
	return (Bind.From(Signal(NO_VALUE), InstanceLocal, NameLocal, true, false))
end

--- @ignore
function Bind.TagNode(InstanceLocal: Instance, TagLocal: string): Graph.Node<boolean>
	if type(TagLocal) ~= "string" then
		error(`Interfacer.Tag expects a tag name string, got {CompatTypeof(TagLocal)}`, 3)
	elseif TagLocal == "" then
		error("Interfacer.Tag tag name cannot be empty", 3)
	end
	return (Bind.From(Signal(NO_VALUE), InstanceLocal, TagLocal, false, true))
end

--[[
Creates a reactive `Node<{ Instance }>` backed by `CollectionService:CreateCollection(query, root or game)`.
Falls back to `CollectionService` tag signals (for single `.Tag` selectors) or `(root or game):QueryDescendants(query)`
with `DescendantAdded`/`DescendantRemoving` and tag signals when `CreateCollection` is unavailable or unsupported.
Destroys the underlying collection automatically when the node or its owning scope is destroyed.
]]
function Bind.Collection(Query: string, Root: Instance?): Graph.Node<{ Instance }>
	if type(Query) ~= "string" then
		error(`Interfacer.Collection expects a query string, got {CompatTypeof(Query)}`, 2)
	elseif Root ~= nil and not IsInstance(Root) then
		error(`Interfacer.Collection expects an Instance root or nil, got {CompatTypeof(Root)}`, 2)
	end
	const NodeLocal, Conns: { any } = Signal({} :: { Instance }), {}
	local Items: { Instance }, HasInst: { [Instance]: true }, Destroyed, Collection: any = {}, {}, false, nil
	const function ConnectSig(SignalValue: any, CallbackFunction: (...any) -> ())
		const C = if not Destroyed
				and SignalValue ~= nil
				and type(SignalValue.Connect) == "function"
			then (SignalValue :: any):Connect(CallbackFunction)
			else nil
		if C ~= nil and Destroyed then
			Dispose(C)
		elseif C ~= nil then
			Conns[#Conns + 1] = C
		end
	end
	const function Publish()
		if not Destroyed then
			NodeLocal:Set(table.clone(Items), true)
		end
	end
	const function AddItem(TargetInstance: Instance): boolean
		if HasInst[TargetInstance] then
			return false
		end
		HasInst[TargetInstance], Items[#Items + 1] = true, TargetInstance
		return true
	end
	const function OnAdd(TargetInstance: Instance)
		if not Destroyed and AddItem(TargetInstance) then
			Publish()
		end
	end
	const function OnRem(TargetInstance: Instance)
		if not Destroyed and HasInst[TargetInstance] then
			HasInst[TargetInstance] = nil
			RemoveFrom(Items, TargetInstance)
			Publish()
		end
	end
	const function PruneRemoved(Rem: Instance)
		if Destroyed or #Items == 0 then
			return
		end
		local W = 0
		for ILocal = 1, #Items do
			const It = Items[ILocal]
			if It == Rem or IsDescendantSafe(It, Rem) then
				HasInst[It] = nil
			else
				W += 1
				Items[W] = It
			end
		end
		if W < #Items then
			for ILocal = W + 1, #Items do
				Items[ILocal] = nil
			end
			Publish()
		end
	end
	const Stop = BindDestroy(NodeLocal, function()
		const ALocal = Collection
		Destroyed, Collection = true, nil
		if ALocal ~= nil then
			const _okDestroy = pcall(ALocal.Destroy, ALocal)
		end
		for ILocal = 1, #Conns do
			Dispose(Conns[ILocal])
		end
		table.clear(Conns)
	end)
	const TargetRoot: any, Cs = if Root ~= nil then Root else game, Compat.GetService("CollectionService")
	const OkCol, Created = TryMethod(Cs, "CreateCollection", Query, TargetRoot)
	local Attached = OkCol and Created ~= nil
	if Attached and Destroyed then
		const _okDestroy = pcall(Created.Destroy, Created)
	elseif Attached then
		Collection, Created.OnAdded, Created.OnRemoved = Created, OnAdd, OnRem
		if type(Created.ForEach) == "function" then
			const OkE, ErrE = pcall(Created.ForEach, Created, AddItem)
			if not OkE then
				Warn(`[Interfacer] collection ForEach error:\n{ErrE}`)
			end
			if #Items > 0 then
				Publish()
			end
		end
	end
	if not Attached and not Destroyed and Cs ~= nil and string.match(Query, "^%.[%w_%-]+$") ~= nil then
		const TagLocal = string.sub(Query, 2)
		const OkT, Tagged = TryMethod(Cs, "GetTagged", TagLocal)
		const OkA, AddedSig = TryMethod(Cs, "GetInstanceAddedSignal", TagLocal)
		const OkR, RemovedSig = TryMethod(Cs, "GetInstanceRemovedSignal", TagLocal)
		if
			OkT
			and type(Tagged) == "table"
			and OkA
			and OkR
			and AddedSig
			and RemovedSig
			and type(AddedSig.Connect) == "function"
			and type(RemovedSig.Connect) == "function"
		then
			Attached = true
			for _, TargetInstance in Tagged do
				if Root == nil or IsDescendantSafe(TargetInstance, Root) then
					AddItem(TargetInstance)
				end
			end
			if #Items > 0 then
				Publish()
			end
			ConnectSig(AddedSig, function(TargetInstance: Instance)
				if Root == nil or IsDescendantSafe(TargetInstance, Root) then
					OnAdd(TargetInstance)
				end
			end)
			ConnectSig(RemovedSig, OnRem)
			if Root ~= nil then
				ConnectSig((Root :: any).DescendantAdded, function(TargetInstance: Instance)
					if Destroyed then
						return
					end
					const OkH, H = TryMethod(TargetInstance, "HasTag", TagLocal)
					if
						if OkH then H == true else select(2, TryMethod(Cs, "HasTag", TargetInstance, TagLocal)) == true
					then
						OnAdd(TargetInstance)
					end
				end)
				ConnectSig((Root :: any).DescendantRemoving, PruneRemoved)
			end
		end
	end
	if not Attached and not Destroyed and TargetRoot ~= nil and type(TargetRoot.QueryDescendants) == "function" then
		const CanPrune = not (
			string.find(Query, ":not", 1, true)
			or string.find(Query, ":has", 1, true)
			or string.find(Query, ":empty", 1, true)
		)
		const function Refresh(IgnoreInst: Instance?)
			if Destroyed then
				return
			end
			const OkQ, Found = TryMethod(TargetRoot, "QueryDescendants", Query)
			if not OkQ or type(Found) ~= "table" then
				return
			end
			const NextItems: { Instance }, NextSet: { [Instance]: true } = {}, {}
			for _, TargetInstance in Found do
				if
					(
						IgnoreInst == nil
						or (TargetInstance ~= IgnoreInst and not IsDescendantSafe(TargetInstance, IgnoreInst))
					) and not NextSet[TargetInstance]
				then
					NextSet[TargetInstance], NextItems[#NextItems + 1] = true, TargetInstance
				end
			end
			local Changed = #NextItems ~= #Items
			for ILocal = 1, if Changed then 0 else #NextItems do
				if Items[ILocal] ~= NextItems[ILocal] then
					Changed = true
					break
				end
			end
			if Changed then
				Items, HasInst = NextItems, NextSet
				Publish()
			end
		end
		Refresh(nil)
		ConnectSig(TargetRoot.DescendantAdded, function()
			Refresh(nil)
		end)
		local DeferPending = false
		const function DeferredRefresh()
			DeferPending = false
			Refresh(nil)
		end
		ConnectSig(TargetRoot.DescendantRemoving, function(TargetInstance: Instance)
			if Destroyed then
				return
			elseif CanPrune then
				PruneRemoved(TargetInstance)
			else
				Refresh(TargetInstance)
				if not Destroyed and not DeferPending then
					DeferPending = true
					CompatTask.Defer(DeferredRefresh)
				end
			end
		end)
		if not Destroyed and Cs ~= nil then
			const SeenTags: { [string]: boolean } = {}
			const function OnTag(TargetInstance: Instance)
				if not Destroyed and IsDescendantSafe(TargetInstance, TargetRoot) then
					Refresh(nil)
				end
			end
			for TagLocal in string.gmatch(Query, "%.([%w_%-]+)") do
				if not SeenTags[TagLocal] then
					SeenTags[TagLocal] = true
					const OkA, ASig = TryMethod(Cs, "GetInstanceAddedSignal", TagLocal)
					const OkR, RSig = TryMethod(Cs, "GetInstanceRemovedSignal", TagLocal)
					ConnectSig(if OkA then ASig else nil, OnTag)
					ConnectSig(if OkR then RSig else nil, OnTag)
				end
			end
		end
	end
	AddCleanup(Stop)
	return NodeLocal :: Graph.Node<{ Instance }>
end

--- @ignore
function Bind.Node(Object: any, Second: any?): Graph.Node<any>
	if IsInstance(Object) then
		if type(Second) ~= "string" then
			error(`Interfacer(instance, property) expects a property name, got {CompatTypeof(Second)}`, 3)
		end
		return (Bind.From(Signal(NO_VALUE), Object, Second, false, false))
	elseif GetSignalConnector(Object) ~= nil then
		return (Bind.FromSignal :: any)(Object, Second)
	elseif Second ~= nil then
		error(
			"Interfacer(value) takes a single argument; only an Instance takes a property name (or a signal an initial value)",
			3
		)
	end
	return New(Object)
end

--- @ignore
Bind.Call = (
	function(_: unknown, Object: any, Second: any?): Graph.Node<any>
		return Bind.Node(Object, Second)
	end
) :: (<A>(self: unknown, obj: A) -> Graph.Node<Type.FluxCall1<A>>) & (<A, B>(
	self: unknown,
	obj: A & (Instance | RBXScriptSignal | { read Connect: unknown } | { read Connect: unknown }),
	second: B | Type.PropKeys<A> | "Name"
) -> Graph.Node<Type.FluxCallReturn<A, B>>)

--- @ignore
type OnFn =
	(<D, R>(
		deps: D & Type.CheckOnDeps<D>,
		fn: (input: Type.OnInput<D>, prevInput: Type.OnInput<D>?, prevResult: R?) -> ...R
	) -> (prevResult: R?) -> R)
	& (<D, R>(
		deps: D & Type.CheckOnDeps<D>,
		fn: (input: Type.OnInput<D>, prevInput: Type.OnInput<D>?, prevResult: R?) -> ...R,
		defer: boolean
	) -> (prevResult: R?) -> R?)
const function On<D, R>(
	Dependencies: D,
	Callback: (input: Type.OnInput<D>, prevInput: Type.OnInput<D>?, prevResult: R?) -> R,
	Defer: boolean?
): (prevResult: R?) -> R?
	const RawDeps: any, RawFn: (any, any, any) -> any = Dependencies, Callback
	local IsArray, CountLocal = type(RawDeps) == "table" and not IsNode(RawDeps) and getmetatable(RawDeps) == nil, 0
	if IsArray then
		for KLocal in RawDeps do
			if type(KLocal) == "number" and KLocal >= 1 and KLocal <= 0x1000000 and KLocal == math.floor(KLocal) then
				CountLocal = if KLocal > CountLocal then KLocal else CountLocal
			else
				IsArray = false
				break
			end
		end
	end
	local PrevInput: any, CurInput: any, CurPrevResult: any = nil, nil, nil
	const function RunOnFn(): R
		const ILocal, P = CurInput, CurPrevResult
		CurInput, CurPrevResult = nil, nil
		return RawFn(ILocal, PrevInput, P)
	end
	return function(PrevResult: R?): R?
		local Input
		if IsArray then
			Input = table.create(CountLocal)
			for ILocal = 1, CountLocal do
				Input[ILocal] = Read(RawDeps[ILocal])
			end
		else
			Input = Read(RawDeps)
		end
		if Defer then
			Defer, PrevInput = false, Input
			return PrevResult
		end
		CurInput, CurPrevResult = Input, PrevResult
		const Result = Untrack(RunOnFn)
		PrevInput = Input
		return Result
	end
end
--[[
Wraps `fn` so a [computed](https://flux.kohl.gg/guide/concepts/computeds) or
[effect](https://flux.kohl.gg/guide/concepts/effects) tracks only `deps` and runs `fn(input, prevInput, prevResult)`
untracked. Pass `defer = true` to skip the initial run and fire only when `deps` change. Under `--!strict`, `deps`
accepts a single reactive node/getter or a numeric array `{ a, b }` and rejects dictionary tables. At runtime, array
dependency tables accept only finite positive integer keys up to `0x1000000` (rejecting non-finite keys such as
`math.huge`); other tables are read as a single reactive source.
]]
Bind.On = On :: OnFn

const function BindToInit(
	NodeLocal: Graph.Node<any>,
	TargetInstance: Instance,
	Property: string,
	Attribute: boolean,
	Key: string,
	Pending: number,
	SkipRelease: boolean?
): number
	if not SkipRelease then
		Release(TargetInstance, Property, Attribute)
	end
	const InitVal, InitVer, Owned = Raw(NodeLocal), NodeVersion(NodeLocal), Claims[TargetInstance] or {}
	Claims[TargetInstance], Owned[Key] = Owned, Pending
	WriteOneSafe(TargetInstance, Property, Attribute, InitVal, false)
	return InitVer
end
--- @ignore
function Bind.To<T>(
	NodeLocal: Graph.Node<T>,
	InstanceLocal: Instance,
	PropertyLocal: string,
	IsAttribute: boolean?,
	SkipRelease: boolean?
)
	BindGeneration += 1
	const Data, AttributeLocal, PendingToken = EnsureBindData(NodeLocal), IsAttribute == true, BindGeneration
	const Key = ClaimKey(PropertyLocal, AttributeLocal)
	Data.Eff, Data.Pin = Data.Eff or StartBindEffect(NodeLocal, Data), (Data.Pin or 0) + 1
	const Succeeded, InitVerOrErr: any =
		pcall(BindToInit, NodeLocal, InstanceLocal, PropertyLocal, AttributeLocal, Key, PendingToken, SkipRelease)
	const Pin = (Data.Pin or 1) - 1
	Data.Pin = if Pin > 0 then Pin else nil
	const AfterOwned = Claims[InstanceLocal]
	if not Succeeded or GetBindData(NodeLocal) ~= Data or AfterOwned == nil or AfterOwned[Key] ~= PendingToken then
		ClearClaim(InstanceLocal, Key, PendingToken)
		ReleaseSignalEffectIfIdle(NodeLocal, Data)
		if not Succeeded then
			error(InitVerOrErr, 0)
		end
		return NOOP
	end
	const Binds: { BindEntry } = Data.Binds or {}
	const Entry: BindEntry = setmetatable(
		{ Inst = InstanceLocal, Prop = PropertyLocal, Attribute = AttributeLocal, Skip = InitVerOrErr :: number },
		WEAK_V
	) :: any
	Data.Binds, Binds[#Binds + 1] = Binds, Entry
	return CommitClaim(AfterOwned, InstanceLocal, Key, function()
		if Entry.Inst ~= nil then
			Entry.Inst = nil
			RemoveFrom(Binds, Entry)
			ReleaseSignalEffectIfIdle(NodeLocal, Data)
		end
	end)
end

--- @ignore
function Bind.ToFn(
	Callback: (prev: any) -> any,
	InstanceLocal: Instance,
	PropertyLocal: string,
	IsAttribute: boolean?,
	SkipRelease: boolean?
): () -> ()
	BindGeneration += 1
	const AttributeLocal, PendingToken = IsAttribute == true, BindGeneration
	const Key = ClaimKey(PropertyLocal, AttributeLocal)
	if not SkipRelease then
		Release(InstanceLocal, PropertyLocal, AttributeLocal)
	end
	const Owned = Claims[InstanceLocal] or {}
	Claims[InstanceLocal], Owned[Key] = Owned, PendingToken
	const InstRef: { Instance? } = setmetatable({ InstanceLocal }, WEAK_V) :: any
	local HasVal, LastVal: any = false, nil
	@native
	const function RunProp()
		const Target = InstRef[1]
		if Target == nil then
			return
		end
		const NextVal = Callback(LastVal)
		if HasVal and (NextVal == LastVal or (NextVal ~= NextVal and LastVal ~= LastVal)) then
			return
		end
		LastVal = NextVal
		WriteOneSafe(Target, PropertyLocal, AttributeLocal, NextVal, HasVal)
		HasVal = true
	end
	const Succeeded, EffInner: any = SyncEffect(RunProp)
	const AfterOwned = Claims[InstanceLocal]
	if not Succeeded or EffInner == nil then
		ClearClaim(InstanceLocal, Key, PendingToken)
		if not Succeeded then
			error(EffInner, 0)
		end
		return NOOP
	elseif AfterOwned == nil or AfterOwned[Key] ~= PendingToken then
		DisposeRaw(EffInner)
		return NOOP
	end
	return CommitClaim(AfterOwned, InstanceLocal, Key, function()
		DisposeRaw(EffInner)
	end)
end

--- @ignore
function Bind.Attach(InstanceLocal: Instance, PropertyLocal: string, IsAttribute: boolean?, Releaser: any)
	const Owned, Key = Claims[InstanceLocal], ClaimKey(PropertyLocal, IsAttribute)
	const ClaimLocal = Owned and Owned[Key]
	if type(ClaimLocal) == "function" then
		Owned[Key] = { ClaimLocal, Releaser }
	elseif ClaimLocal then
		table.insert(ClaimLocal :: { any }, Releaser)
	end
end
--[[
Creates a portal that mounts `children` into `target` (static
[`Instance`](https://create.roblox.com/docs/reference/engine/classes/Instance) or reactive target node) without
transferring ownership of `target`. A bare function passed as `children` is wrapped as a reactive `Interfacer.Computed(fn)`
child factory (unlike `Interfacer.New` and `Interfacer.Edit` tables where bare functions are imperative `fn(instance)` actions).
Mounted children are unparented when the owning scope tears down, the target changes, or the portal host is destroyed.
]]
function Bind.Portal(
	Target: Graph.Reactive<Instance?>,
	ChildrenLocal: Type.Child | Type.Children | (() -> unknown) | nil
): Portal
	if Target ~= nil and not IsInstance(Target) and not Gi.IsDynamic(Target) then
		error(`Interfacer.Portal expects an Instance, reactive target, or nil, got {CompatTypeof(Target)}`, 2)
	end
	return table.freeze({ PORTAL_SYMBOL, Target, ChildrenLocal, BindContext(CallWithContext) :: any }) :: any
end
const function ClearPortalMounted(StateLocal: { [string]: any })
	StateLocal.TargetConn = DropConn(StateLocal.TargetConn)
	for _, SLocal in StateLocal.SubCleanups do
		SLocal()
	end
	table.clear(StateLocal.SubCleanups)
	const Target = StateLocal.CurrentTarget
	StateLocal.CurrentTarget = nil
	if Target ~= nil then
		for _, TargetInstance in StateLocal.MountedInstances do
			if TargetInstance.Parent == Target then
				SetParent(TargetInstance, nil)
			end
		end
		RefreshParentSlots(Target)
	end
	table.clear(StateLocal.MountedInstances)
end
const function MountPortalItem(StateLocal: { [string]: any }, Target: Instance, Item: any, Seen: { [any]: boolean? }?)
	if IsInstance(Item) then
		EnsureParentSlots(Target)
		PlaceChildOrder(Target, Item)
		if SetParent(Item, Target) then
			StateLocal.MountedInstances[#StateLocal.MountedInstances + 1] = Item
		end
	elseif IsNode(Item) then
		StateLocal.SubCleanups[#StateLocal.SubCleanups + 1] = Bind.Children(Item, Target)
	elseif type(Item) == "function" then
		const Cn = Graph.Computed(Item)
		const Succeeded, Result: any = pcall(Bind.Children, Cn, Target)
		if not Succeeded then
			Cn:Destroy()
			error(Result, 0)
		end
		StateLocal.SubCleanups[#StateLocal.SubCleanups + 1] = function()
			Result()
			Cn:Destroy()
		end
	elseif IsPortal(Item) then
		StateLocal.SubCleanups[#StateLocal.SubCleanups + 1] = MountPortal(Item)
	elseif type(Item) == "table" and not (Seen and Seen[Item]) then
		const Visited: { [any]: boolean? } = Seen or {}
		Visited[Item] = true
		for _, Subscription in Item do
			MountPortalItem(StateLocal, Target, Subscription, Visited)
		end
		Visited[Item] = nil
	end
end
const function MountPortalTarget(StateLocal: { [string]: any }, Target: any)
	ClearPortalMounted(StateLocal)
	if StateLocal.Stopped or Target == nil then
		return
	elseif not IsInstance(Target) then
		error(`Interfacer.Portal target must resolve to an Instance or nil, got {CompatTypeof(Target)}`, 2)
	end
	StateLocal.CurrentTarget, StateLocal.TargetConn = Target, (Target :: Instance).Destroying:Once(StateLocal.ClearFn)
	const Succeeded, Failure: any = pcall(MountPortalItem, StateLocal, Target, StateLocal.Content)
	if not Succeeded then
		ClearPortalMounted(StateLocal)
		error(Failure, 0)
	end
end
--- @ignore
function MountPortal(PortalLocal: any): () -> ()
	const TargetSpec, RunInCtx: ((fn: (...any) -> ...any, ...any) -> ...any)? = PortalLocal[2], PortalLocal[4]
	const StateLocal: { [string]: any } =
		{ Content = PortalLocal[3], MountedInstances = {}, SubCleanups = {}, Stopped = false }
	StateLocal.ClearFn = function()
		ClearPortalMounted(StateLocal)
	end
	local EffectNode: any = nil
	const function Stop()
		if not StateLocal.Stopped then
			StateLocal.Stopped, EffectNode = true, DropNode(EffectNode)
			Isolate(ClearPortalMounted, StateLocal)
		end
	end
	const function RunCtx(Callback: (...any) -> ...any, ...: any): any
		return if RunInCtx ~= nil then Isolate(RunInCtx, Callback, ...) else Isolate(Callback, ...)
	end
	if Gi.IsDynamic(TargetSpec) then
		local MountedTarget: any = UNMOUNTED
		EffectNode = RunCtx(Effect, function()
			const NextT = Read(TargetSpec)
			if NextT ~= MountedTarget then
				MountedTarget = NextT
				Isolate(MountPortalTarget, StateLocal, NextT)
			end
		end)
		const Succeeded, Failure: any = pcall(NodePeek, EffectNode)
		if not Succeeded then
			Warn(`[Interfacer] {Failure}`)
		end
	else
		RunCtx(MountPortalTarget, StateLocal, TargetSpec)
	end
	AddCleanup(Stop)
	return Stop
end
--- @ignore
Bind.MountPortal = MountPortal

return table.freeze(Bind)
