--!strict
--[[
Type-level machinery for property tables and component props (`Props`, `Merge`, `Child`, `Children`, `Portal`,
`DefaultProp`).
]]

const Graph = require("./Graph")
const Instances = require("@self/Instances")

--- @ignore
type GraphCleanableAtom =
	(() -> ())
	| ((oldValue: any) -> ())
	| ((oldValue: any, destroyed: boolean) -> ())
	| thread
	| Instance
	| RBXScriptConnection
	| { read Destroy: (self: unknown) -> () }
	| { read Destroy: (self: unknown) -> () }
	| { read Disconnect: (self: unknown) -> () }
	| { read Disconnect: (self: unknown) -> () }
--- @ignore
type GraphCleanable = GraphCleanableAtom | { read [number]: GraphCleanable }
--- @ignore
type RobloxInstance = Instance

--- @within Interfacer
--- @private
export type Map<T> = { [T]: any }

--[[
Handle returned by `Interfacer.Portal(target, children)` that mounts UI into `target` and unmounts it on owning-scope cleanup
or portal removal.
]]
export type Portal = { read __fluxPortal: true }

--[[
Directive descriptor returned by `Interfacer.Attribute`, `Interfacer.Tag`, `Interfacer.Changed`, `Interfacer.Ref`, or `Interfacer.Clean` for placement in
a `Interfacer.New` or `Interfacer.Edit` table.
]]
export type Directive = { read __fluxDirective: true }

--[[
Two-way binding descriptor returned by `Interfacer.Model(signal)` for writable properties, `Interfacer.Attribute` attributes, and
`Interfacer.Tag` entries. Pass it to a property table entry or directive; unwrap it with `Interfacer.ModelNode`.
]]
export type Model<T> = setmetatable<{ read __fluxModel: T, read __fluxProp: T }, {}>

--- @ignore
type PropSource<T> = setmetatable<{ read __fluxProp: T }, {}>

--[[
Value accepted by a writable instance property in `Interfacer.New` / `Interfacer.Edit` tables: either a `Reactive<T>` value or a
two-way `Model<T>` binding.
]]
export type PropValue<T> = T | (() -> T) | PropSource<T>

--- @within Interfacer
--- @private
export type function ModelValue(TLocal: type): type
	const ModelKey, PropKey = types.singleton("__fluxModel"), types.singleton("__fluxProp")
	const function Extract(Arm: type): type?
		return if Arm:is("table") then Arm:readproperty(ModelKey) or Arm:readproperty(PropKey) else nil
	end
	const Direct = Extract(TLocal)
	if Direct then
		return Direct
	elseif TLocal:is("union") then
		const Parts: { type } = {}
		for _, Arm in TLocal:components() do
			const M = Extract(Arm)
			if M and not table.find(Parts, M) then
				table.insert(Parts, M)
			end
		end
		if #Parts > 0 then
			return if #Parts == 1 then Parts[1] else types.unionof(table.unpack(Parts))
		end
	end
	return types.unknown
end

--[[
Component schema marker returned by `Interfacer.Prop(default)` that makes the key optional in `Interfacer.Props` and non-nil in
`Interfacer.Split`.
]]
export type DefaultProp<T> = { read __fluxDefault: T }

--[[
Anything a property table accepts at a numeric index: a child Instance, a node yielding children, a portal, a
directive (`Interfacer.Attribute`, `Interfacer.Tag`, `Interfacer.Changed`, `Interfacer.Ref`, `Interfacer.Clean`), an init action run with the instance, or
a nested property table flattened into its parent.
]]
export type Child =
	Instance
	| Graph.Node<unknown>
	| Portal
	| Directive
	| ((instance: Instance) -> ())
	| { read [number]: Child? }
	| { read __fluxModel: nil }

--[[
Array of `Child` entries accepted in component props or instance construction tables.
]]
export type Children = { Child }

--- @ignore
type function isAbsent(GLocal: type): boolean
	return GLocal:is("nil") or GLocal:is("never") or GLocal:is("unknown")
end
--- @ignore
type function propOf(P: any): type?
	return P.read or P.write
end
--- @ignore
type function canBeNil(Source: type): boolean
	return Source:is("nil") or (Source:is("union") and select(2, splitUnion(Source)))
end
--- @ignore
type function unionOrSingle(Parts: { type }, Empty: type): type
	return if #Parts == 0 then Empty elseif #Parts == 1 then Parts[1] else types.unionof(table.unpack(Parts))
end

--- @ignore
type function readProp(TLocal: type, Key: type, NameLocal: string): type?
	if TLocal:is("table") then
		return TLocal:readproperty(Key)
	elseif TLocal:is("extern") then
		for K, Property in TLocal:properties() do
			if K:value() == NameLocal then
				return Property.read
			end
		end
	end
	return nil
end
--- @ignore
type function isFunctionType(TLocal: type): boolean
	if TLocal:is("function") then
		return true
	elseif TLocal:is("intersection") then
		for _, Part in TLocal:components() do
			if not isFunctionType(Part) then
				return false
			end
		end
		return true
	end
	return false
end
--- @ignore
type function fnReturn(Callback: type): type
	const H = Callback:returns().head
	return if H and H[1] then H[1] else types.singleton(nil)
end
--- @ignore
type function nodeValue(TLocal: type): type?
	const GLocal = if TLocal:is("table") then TLocal:readproperty(types.singleton("Get")) else nil
	return if GLocal
			and GLocal:is("function")
			and TLocal:readproperty(types.singleton("Peek"))
		then fnReturn(GLocal)
		else nil
end
--- @ignore
type function combineList(List: { type }, Intersect: boolean): type
	const Unique: { type } = {}
	const function Add(TLocal: type)
		if not Intersect and TLocal:is("never") then
			return
		elseif not Intersect and TLocal:is("union") then
			for _, Part in TLocal:components() do
				Add(Part)
			end
		elseif not table.find(Unique, TLocal) then
			table.insert(Unique, TLocal)
		end
	end
	for _, TLocal in List do
		Add(TLocal)
	end
	if #Unique <= 1 then
		return Unique[1] or types.never
	end
	return if Intersect then types.intersectionof(table.unpack(Unique)) else types.unionof(table.unpack(Unique))
end
--- @ignore
type function splitUnion(Source: type): ({ type }, boolean)
	const NonNilLocal: { type } = {}
	local HasNil = false
	for _, Part in Source:components() do
		if Part:is("nil") then
			HasNil = true
		else
			table.insert(NonNilLocal, Part)
		end
	end
	return NonNilLocal, HasNil
end
--- @ignore
type function unwrapDefault(Source: type): type?
	const DefaultKey = types.singleton("__fluxDefault")
	if Source:is("table") then
		return Source:readproperty(DefaultKey)
	elseif Source:is("union") then
		const Parts: { type } = {}
		local Found, HasNil = false, false
		for _, Part in Source:components() do
			if Part:is("nil") then
				HasNil = true
			else
				const Inner = if Part:is("table") then Part:readproperty(DefaultKey) else nil
				Found = Found or Inner ~= nil
				table.insert(Parts, Inner or Part)
			end
		end
		if Found and #Parts > 0 then
			if HasNil then
				table.insert(Parts, types.singleton(nil))
			end
			return unionOrSingle(Parts, types.never)
		end
	end
	return nil
end
--- @ignore
type function flattenTable(SourceLocal: type, KeepIndexer: boolean): (type?, boolean, boolean)
	if SourceLocal:is("nil") then
		return nil, true, false
	elseif SourceLocal:is("union") then
		const NonNilLocal, HasNil = splitUnion(SourceLocal)
		if #NonNilLocal == 1 then
			const Inner, InnerNil, Complex = flattenTable(NonNilLocal[1], KeepIndexer)
			return Inner, HasNil or InnerNil, Complex
		end
		return nil, HasNil, #NonNilLocal > 1
	elseif not SourceLocal:is("intersection") then
		return if SourceLocal:is("table") then SourceLocal else nil, false, false
	end
	const Merged = types.newtable()
	local HasTable = false
	const function Collect(Ps: type)
		if Ps:is("intersection") then
			for _, Part in Ps:components() do
				Collect(Part)
			end
		elseif Ps:is("union") then
			const Inner, _, Complex = flattenTable(Ps, KeepIndexer)
			if Inner and not Complex then
				Collect(Inner)
			end
		elseif Ps:is("table") then
			HasTable = true
			for Key, Property in Ps:properties() do
				const V = propOf(Property)
				if V then
					Merged:setproperty(Key, V)
				end
			end
			const Index = if KeepIndexer then Ps:indexer() else nil
			if Index then
				Merged:setindexer(Index.index, Index.readresult)
			end
		end
	end
	Collect(SourceLocal)
	return if HasTable then Merged else nil, false, false
end
--- @ignore
type function isSchemaType(Source: type): boolean
	if Source:is("intersection") or Source:is("union") then
		for _, Part in Source:components() do
			if not Part:is("nil") and not isSchemaType(Part) then
				return false
			end
		end
		return true
	end
	return Source:is("table") and Source:indexer() == nil
end
--- @ignore
type function applyDefaultType(PropType: type, Def: type, WasOpt: boolean): type
	const NonNilLocal = NonNil(PropType)
	return if NonNilLocal:is("never")
		then Def
		elseif canBeNil(Def) then (if WasOpt then types.optional(NonNilLocal) else PropType)
		else NonNilLocal
end
-- Shared table-type merger for Merge (MODE_MERGE), MergeOwn (MODE_OWN), and MergeTables (MODE_TABLES).
--- @ignore
type function setMergedProp(TLocal: type, Key: type, Val: type, IsOpt: boolean, Mode: number)
	const MODE_MERGE, MODE_OWN = 0, 1
	if Mode == MODE_OWN then
		TLocal:setreadproperty(Key, Val)
	elseif Mode == MODE_MERGE then
		const Def = unwrapDefault(Val)
		TLocal:setproperty(Key, if Def or IsOpt then types.optional(Def or Val) else Val)
	else
		const Previous = TLocal:readproperty(Key)
		TLocal:setreadproperty(
			Key,
			if Previous == nil
				then (if IsOpt then types.optional(Val) else Val)
				elseif not IsOpt and not canBeNil(Val) then Val
				else combineList({ Previous, NonNil(Val) }, false)
		)
	end
end
--- @ignore
type function mergeUnionBranches(Target: type, NonNilLocal: { type }, BOpt: boolean, Mode: number)
	const MODE_TABLES = 2
	const Branches: { type }, KeyByName: { [any]: type } = {}, {}
	for _, Part in NonNilLocal do
		const B = types.newtable()
		mergeIntoTarget(B, Part, false, Mode)
		table.insert(Branches, B)
		for Key in B:properties() do
			const NameLocal = Key:value()
			if NameLocal ~= nil and KeyByName[NameLocal] == nil then
				KeyByName[NameLocal] = Key
			end
		end
	end
	for _, Key in KeyByName do
		const Parts: { type } = {}
		local AllOk = true
		for _, B in Branches do
			const V = B:readproperty(Key)
			if V == nil then
				AllOk = false
			else
				AllOk = AllOk and not (Mode == MODE_TABLES and canBeNil(V))
				table.insert(Parts, if Mode == MODE_TABLES then NonNil(V) else V)
			end
		end
		if #Parts > 0 then
			setMergedProp(Target, Key, combineList(Parts, false), BOpt or not AllOk, Mode)
		end
	end
	local Ik: type?, Iv: type?, AllIdx = nil, nil, true
	for _, B in Branches do
		const Index = B:indexer()
		if Index == nil then
			AllIdx = false
		elseif Mode == MODE_TABLES then
			Ik = if Ik then combineList({ Ik, Index.index }, false) else Index.index
			Iv = if Iv then combineList({ Iv, Index.readresult }, false) else Index.readresult
		else
			Target:setindexer(Index.index, Index.readresult)
		end
	end
	if Mode == MODE_TABLES and Ik ~= nil and Iv ~= nil then
		Target:setindexer(Ik, if BOpt or not AllIdx then types.optional(Iv) else Iv)
	end
end
--- @ignore
type function mergeIntoTarget(Target: type, SourceLocal: type, Opt: boolean, Mode: number)
	const MODE_OWN, MODE_TABLES = 1, 2
	if SourceLocal:is("intersection") then
		for _, Part in SourceLocal:components() do
			mergeIntoTarget(Target, Part, Opt, Mode)
		end
	elseif SourceLocal:is("union") then
		const NonNilLocal, HasNil = splitUnion(SourceLocal)
		if Mode == MODE_OWN then
			for _, Part in NonNilLocal do
				mergeIntoTarget(Target, Part, false, MODE_OWN)
			end
		elseif #NonNilLocal == 1 then
			mergeIntoTarget(Target, NonNilLocal[1], Opt or HasNil, Mode)
		elseif #NonNilLocal > 1 then
			mergeUnionBranches(Target, NonNilLocal, Opt or HasNil, Mode)
		end
	elseif SourceLocal:is("table") then
		for Key, Property in SourceLocal:properties() do
			const V = propOf(Property)
			if V then
				setMergedProp(Target, Key, V, Opt, Mode)
			end
		end
		const Index = SourceLocal:indexer()
		if Index then
			const Cur = if Mode == MODE_TABLES then Target:indexer() else nil
			const Iv = if Mode == MODE_TABLES and Opt then types.optional(Index.readresult) else Index.readresult
			Target:setindexer(
				if Cur then combineList({ Cur.index, Index.index }, false) else Index.index,
				if Cur then combineList({ Cur.readresult, Iv }, false) else Iv
			)
		end
	end
end

--- @within Interfacer
--- @private
export type function Properties(InstanceLocal: type?)
	const ConnectKey = types.singleton("Connect")
	const PropKey = types.singleton("__fluxProp")
	const NilSingle = types.singleton(nil)
	const Result = types.newtable(nil, { index = types.number, readresult = types.any, writeresult = types.any })
	const DerivedCache: { [type]: boolean } = {}
	const function IsExternDerived(Subscription: type?, Base: type): boolean
		if Subscription == nil or not Subscription:is("extern") then
			return false
		end
		const Cached = DerivedCache[Subscription]
		if Cached ~= nil then
			return Cached
		end
		local Cur: type? = Subscription
		while Cur and Cur:is("extern") do
			if Cur == Base then
				DerivedCache[Subscription] = true
				return true
			end
			Cur = Cur:readparent()
		end
		DerivedCache[Subscription] = false
		return false
	end
	const function IsMethod(ReadType: type?): boolean
		return ReadType ~= nil
			and (ReadType:is("function") or (ReadType:is("intersection") and isFunctionType(ReadType)))
	end
	const SigFlagCache: { [type]: boolean } = {}
	const SigFnCache: { [type]: type } = {}
	const function ProbeSignal(ReadType: type?): (boolean, type?)
		if ReadType == nil then
			return false, nil
		elseif ReadType:is("table") then
			const Connection = ReadType:readproperty(ConnectKey)
			if Connection == nil then
				return false, nil
			end
			const P = if Connection:is("function") then Connection:parameters().head else nil
			const SigFn = if P and P[2] then P[2] else nil
			return SigFn ~= nil, SigFn
		elseif ReadType:is("extern") then
			const CachedFlag = SigFlagCache[ReadType]
			if CachedFlag ~= nil then
				return CachedFlag, SigFnCache[ReadType]
			end
			const Connection = readProp(ReadType, ConnectKey, "Connect")
			const P = if Connection and Connection:is("function") then Connection:parameters().head else nil
			const SigFn = if P and P[2] then P[2] else nil
			const IsSig = SigFn ~= nil or Connection ~= nil
			SigFlagCache[ReadType] = IsSig
			if SigFn ~= nil then
				SigFnCache[ReadType] = SigFn
			end
			return IsSig, SigFn
		end
		return false, nil
	end
	const PropValCache: { [type]: type } = {}
	const EmptyMt = types.newtable()
	const function PropValOf(Wt: type): type
		const Cached = PropValCache[Wt]
		if Cached ~= nil then
			return Cached
		end
		const P = types.newtable()
		P:setreadproperty(PropKey, Wt)
		P:setmetatable(EmptyMt)
		const Out = types.optional(types.unionof(Wt, types.newfunction({}, { head = { Wt } }), P))
		PropValCache[Wt] = Out
		return Out
	end
	if InstanceLocal ~= nil and InstanceLocal:is("extern") then
		const Seen: { [string]: boolean } = {}
		local Class: type? = InstanceLocal
		while Class and Class:is("extern") do
			for I, V in Class:properties() do
				const NameLocal = I:value()
				if NameLocal == nil or NameLocal == true or NameLocal == false then
					continue
				end
				const NameStr = NameLocal :: string
				if Seen[NameStr] or IsMethod(V.read) then
					continue
				end
				Seen[NameStr] = true
				const IsSig, SigFn = ProbeSignal(V.read)
				if IsSig then
					if SigFn ~= nil then
						Result:setreadproperty(I, types.optional(SigFn))
					end
					continue
				end
				if V.write ~= nil then
					const Wt = if IsExternDerived(V.write, RobloxInstance) then types.optional(V.write) else V.write
					Result:setreadproperty(I, PropValOf(Wt))
				elseif V.read ~= nil then
					Result:setreadproperty(I, NilSingle)
				end
			end
			Class = Class:readparent()
		end
	else
		type MemberInfo = { Key: type, Signal: type?, read: type?, write: type? }
		const function CollectBranch(Root: type?): { [string]: MemberInfo }
			const Merged: { [string]: MemberInfo } = {}
			const function Walk(Computation: type?)
				if Computation and Computation:is("intersection") then
					for _, Part in Computation:components() do
						Walk(Part)
					end
					return
				end
				local Class: type? = Computation
				while Class and (Class:is("extern") or Class:is("table")) do
					const IsExt = Class:is("extern")
					for I, V in Class:properties() do
						const NameLocal, Previous = I:value(), Merged[I:value() :: any]
						if
							NameLocal == nil
							or NameLocal == true
							or NameLocal == false
							or (IsExt and IsMethod(V.read))
							or (Previous ~= nil and Class ~= Computation)
						then
							continue
						end
						const IsSig, SigFn = ProbeSignal(V.read)
						const Info: MemberInfo = if IsSig
							then { Key = I, Signal = SigFn }
							else { Key = I, read = V.read, write = V.write }
						Merged[NameLocal] = if Previous == nil
							then Info
							else {
								Key = Previous.Key,
								Signal = Info.Signal or Previous.Signal,
								read = Info.read or Previous.read,
								write = Info.write or Previous.write,
							}
					end
					Class = if IsExt then Class:readparent() else nil
				end
			end
			Walk(Root)
			return Merged
		end
		const function EmitMember(Info: MemberInfo)
			if Info.Signal then
				Result:setreadproperty(Info.Key, types.optional(Info.Signal))
				return
			end
			if Info.write then
				const Wt = if IsExternDerived(Info.write, RobloxInstance)
					then types.optional(Info.write)
					else Info.write
				Result:setreadproperty(Info.Key, PropValOf(Wt))
			elseif Info.read then
				Result:setreadproperty(Info.Key, NilSingle)
			end
		end
		const BranchMaps: { { [string]: MemberInfo } } = {}
		for _, Part in
			if InstanceLocal and InstanceLocal:is("union") then InstanceLocal:components() else { InstanceLocal }
		do
			if Part == nil or not Part:is("nil") then
				table.insert(BranchMaps, CollectBranch(Part))
			end
		end
		if #BranchMaps == 1 then
			for _, Info in BranchMaps[1] do
				EmitMember(Info)
			end
		elseif #BranchMaps > 1 then
			for PropName, FirstInfo in BranchMaps[1] do
				local AllPresent, AllSig, AllWrite = true, FirstInfo.Signal ~= nil, FirstInfo.write ~= nil
				const Sigs, Reads, Writes = {}, {}, {}
				for _, MapLocal in BranchMaps do
					const M = MapLocal[PropName]
					if M == nil then
						AllPresent = false
						break
					end
					AllSig, AllWrite = AllSig and M.Signal ~= nil, AllWrite and M.write ~= nil
					if M.Signal then
						table.insert(Sigs, M.Signal)
					end
					if M.read then
						table.insert(Reads, M.read)
					end
					if M.write then
						table.insert(Writes, M.write)
					end
				end
				if AllPresent and AllSig and #Sigs > 0 then
					EmitMember({ Key = FirstInfo.Key, Signal = combineList(Sigs, true) })
				elseif AllPresent and not AllSig then
					EmitMember({
						Key = FirstInfo.Key,
						read = if #Reads == #BranchMaps then combineList(Reads, false) else nil,
						write = if AllWrite and #Writes > 0 then combineList(Writes, true) else nil,
					})
				end
			end
		end
	end
	return Result
end

--- @ignore
type function resolveWalk(Source: type, OnLeaf: (type) -> type?, StrictUnion: boolean): type
	const function Walk(TLocal: type): type?
		if TLocal:is("any") or TLocal:is("unknown") then
			return types.any
		elseif TLocal:is("nil") then
			return nil
		elseif TLocal:is("union") then
			const Parts: { type } = {}
			for _, Part in TLocal:components() do
				if not Part:is("nil") then
					const F = Walk(Part)
					if StrictUnion and (F == nil or F:is("any")) then
						return types.any
					elseif F ~= nil and not table.find(Parts, F) then
						table.insert(Parts, F)
					end
				end
			end
			return if #Parts == 0 then nil else combineList(Parts, false)
		elseif TLocal:is("intersection") then
			for _, Part in TLocal:components() do
				const F = Walk(Part)
				if F ~= nil then
					return F
				end
			end
			return nil
		end
		local Cur: type? = TLocal
		while Cur and (Cur:is("extern") or Cur:is("table")) do
			const Found = OnLeaf(Cur)
			if Found ~= nil then
				return Found
			end
			Cur = if Cur:is("extern") then Cur:readparent() else nil
		end
		return nil
	end
	return Walk(Source) or types.any
end
--- @within Interfacer
--- @private
export type function PropertyType(InstanceLocal: type, Key: type)
	const NameLocal = if Key:is("singleton") then Key:value() else nil
	if NameLocal == nil or NameLocal == true or NameLocal == false then
		return types.any
	end
	const NameStr = NameLocal :: string
	const ConnectKey = types.singleton("Connect")
	return resolveWalk(InstanceLocal, function(Cur)
		const V = readProp(Cur, Key, NameStr)
		return if V == nil then nil elseif readProp(V, ConnectKey, "Connect") ~= nil then types.any else V
	end, true)
end
--- @within Interfacer
--- @private
export type Creatable = Instances.Creatable
--- @within Interfacer
--- @private
export type Editable = Instances.Editable
--- @within Interfacer
--- @private
export type Resolve<Name> = index<Creatable & { [string]: Instance }, Name>
--- @ignore
type function filterUnion(TLocal: type, DropFalse: boolean): type
	const function Drop(P: type): boolean
		return P:is("nil") or (DropFalse and P:is("singleton") and P:value() == false)
	end
	if Drop(TLocal) then
		return types.never
	elseif not TLocal:is("union") then
		return TLocal
	end
	const Parts: { type } = {}
	for _, Part in TLocal:components() do
		if not Drop(Part) then
			table.insert(Parts, Part)
		end
	end
	return unionOrSingle(Parts, types.never)
end
--- @ignore
type function mergeAll(List: { type }, Mode: number): type
	const MODE_TABLES = 2
	const Result = types.newtable()
	for _, S in List do
		mergeIntoTarget(Result, S, false, Mode)
	end
	if Mode == MODE_TABLES and Result:indexer() == nil then
		Result:setindexer(types.number, types.any)
	end
	return Result
end
--- @private
export type function Merge(Base: type, Extra: type)
	const MODE_MERGE = 0
	return mergeAll({ Base, Extra }, MODE_MERGE)
end
--- @within Interfacer
--- @private
export type function MergeOwn(A: type, B: type, C: type, D: type): type
	const MODE_OWN = 1
	return mergeAll({ A, B, C, D }, MODE_OWN)
end
--- @within Interfacer
--- @private
export type function MergeTables(A: type, B: type, C: type, D: type): type
	const MODE_TABLES = 2
	return mergeAll({ A, B, C, D }, MODE_TABLES)
end
--- @within Interfacer
--- @private
export type function NonNil(TLocal: type): type
	return filterUnion(TLocal, false)
end
--- @within Interfacer
--- @private
export type function Truthy(TLocal: type): type
	return filterUnion(TLocal, true)
end
--- @within Interfacer
--- @private
export type function CloneProps(TLocal: type): type
	return if TLocal:is("nil") then types.newtable() elseif canBeNil(TLocal) then Partial(TLocal) else TLocal
end

--- @private
export type function Partial(TLocal: type): type
	if TLocal:is("nil") then
		return TLocal
	elseif TLocal:is("union") then
		const Parts: { type } = {}
		for _, Part in TLocal:components() do
			if not Part:is("nil") then
				table.insert(Parts, Partial(Part))
			end
		end
		return unionOrSingle(Parts, types.newtable())
	end
	const Flat = if TLocal:is("intersection")
		then flattenTable(TLocal, true)
		elseif TLocal:is("table") then TLocal
		else nil
	if Flat == nil then
		return TLocal
	end
	const Result = types.newtable()
	for Key, Property in Flat:properties() do
		const V = propOf(Property)
		if V then
			Result:setproperty(Key, types.optional(V))
		end
	end
	const Index = Flat:indexer()
	if Index then
		Result:setindexer(Index.index, Index.readresult)
	end
	return Result
end
--- @ignore
type function groupKeys(Group: type): type
	const Keys = types.newtable()
	if Group:is("nil") then
		return Keys
	elseif Group:is("union") or Group:is("intersection") then
		for _, Part in Group:components() do
			const Pk = groupKeys(Part)
			if Pk:is("string") then
				return Pk
			end
			for Key, Property in Pk:properties() do
				Keys:setproperty(Key, propOf(Property) or Key)
			end
		end
		return Keys
	elseif not Group:is("table") then
		return types.string
	end
	const Index = Group:indexer()
	if Index then
		const R = Index.readresult
		for _, Part in if R:is("union") then R:components() else { R } do
			const NameLocal = if Part:is("singleton") then Part:value() else nil
			if NameLocal ~= nil and NameLocal ~= true and NameLocal ~= false then
				Keys:setproperty(Part, Part)
			elseif NameLocal ~= true then
				return types.string
			end
		end
	end
	for Key, Property in Group:properties() do
		Keys:setproperty(Key, propOf(Property) or Key)
	end
	return Keys
end
--- @ignore
type function fillSchema(Out: type, Keys: type, Excluded: type?, WasOpt: boolean, ApplyExisting: boolean)
	for Key, Property in Keys:properties() do
		if Excluded == nil or Excluded:readproperty(Key) == nil then
			const Pt = propOf(Property)
			const Def = if Pt then unwrapDefault(Pt) else nil
			const Cur = Out:readproperty(Key)
			if ApplyExisting then
				if Def then
					Out:setproperty(Key, if Cur then applyDefaultType(Cur, Def, false) else Def)
				end
			elseif Cur == nil and Pt then
				Out:setproperty(Key, Def or (if WasOpt then types.optional(Pt) else Pt))
			end
		end
	end
end
--- @ignore
type function pickWhere(TLocal: type, Group: type, Prior: type, InGroup: type): type
	const WantAll, SchemaGroup = InGroup:is("singleton") and InGroup:value() == false, isSchemaType(Group)
	const Flat, WasOpt = flattenTable(TLocal, true)
	if Flat == nil then
		if TLocal:is("union") and not TLocal:is("nil") then
			const Parts, SKeys = {}, if WasOpt and not WantAll and SchemaGroup then groupKeys(Group) else nil
			for _, Part in TLocal:components() do
				if not Part:is("nil") then
					const Subscription = pickWhere(Part, Group, Prior, InGroup)
					const Entry = if WasOpt then Partial(Subscription) else Subscription
					if SKeys and not SKeys:is("string") and Entry:is("table") then
						fillSchema(Entry, SKeys, nil, false, true)
					end
					table.insert(Parts, Entry)
				end
			end
			if #Parts > 0 then
				return unionOrSingle(Parts, types.never)
			end
		end
		if WantAll and TLocal:is("nil") then
			return types.newtable()
		elseif not TLocal:is("any") and not WantAll and SchemaGroup then
			const Keys = groupKeys(Group)
			if Keys:is("string") then
				return Group
			end
			const Out = types.newtable()
			fillSchema(Out, Keys, nil, WasOpt, false)
			return Out
		end
		return TLocal
	elseif not WantAll and Group:is("nil") then
		return Partial(Flat)
	end
	const Wanted, Excluded = groupKeys(Group), groupKeys(Prior)
	if Wanted:is("string") or Excluded:is("string") then
		return Partial(Flat)
	end
	const Result = types.newtable()
	for Key, Property in Flat:properties() do
		const Vt, Sp = propOf(Property), Wanted:readproperty(Key)
		local Out = if WasOpt and Vt then types.optional(Vt) else Vt
		if not WantAll and SchemaGroup and Sp and Vt then
			const Def = unwrapDefault(Sp)
			if Def then
				Out = applyDefaultType(Vt, Def, WasOpt)
			end
		end
		if Out and Excluded:readproperty(Key) == nil and (Sp ~= nil) ~= WantAll then
			Result:setproperty(Key, Out)
		end
	end
	if not WantAll and SchemaGroup then
		fillSchema(Result, Wanted, Excluded, true, false)
	end
	const Index = Flat:indexer()
	if Index and WantAll then
		Result:setindexer(Index.index, Index.readresult)
	end
	return Result
end

--- @ignore
export type Pick<T, G> = pickWhere<T, G, nil, true>
--- @ignore
export type Omit<T, G> = pickWhere<T, nil, G, false>
--- @within Interfacer
--- @private
export type function SignalPayload(SignalValue: type): type
	const CKey, LKey = types.singleton("Connect"), types.singleton("connect")
	return resolveWalk(SignalValue, function(Cur)
		const Connection = readProp(Cur, CKey, "Connect") or readProp(Cur, LKey, "connect")
		const P = if Connection and Connection:is("function") then Connection:parameters().head else nil
		const L = if P
				and P[2]
				and P[2]:is("function")
			then P[2]
			elseif P and P[1] and P[1]:is("function") then P[1]
			else nil
		if L then
			const CallbackFunction = L:parameters()
			return if CallbackFunction.head and CallbackFunction.head[1] ~= nil
				then CallbackFunction.head[1]
				elseif CallbackFunction.tail == nil then types.singleton(nil)
				else types.any
		end
		return nil
	end, false)
end
--- @within Interfacer
--- @private
export type function OnInput(Dependencies: type): type
	const function ResolveLocal(TLocal: type, AllowArr: boolean): type
		if TLocal:is("any") or TLocal:is("unknown") then
			return types.any
		elseif TLocal:is("union") then
			const Parts: { type } = {}
			for _, Part in TLocal:components() do
				table.insert(Parts, ResolveLocal(Part, AllowArr))
			end
			return combineList(Parts, false)
		elseif TLocal:is("intersection") then
			for _, Part in TLocal:components() do
				const F = nodeValue(Part)
				if F then
					return F
				end
			end
		elseif TLocal:is("function") then
			return fnReturn(TLocal)
		elseif TLocal:is("table") then
			const F = nodeValue(TLocal)
			if F then
				return F
			end
			const Index = if AllowArr then TLocal:indexer() else nil
			if Index and Index.index:is("number") and Index.readresult then
				const Elem = ResolveLocal(Index.readresult, false)
				return types.newtable(nil, { index = types.number, readresult = Elem, writeresult = Elem })
			end
		end
		return TLocal
	end
	return ResolveLocal(Dependencies, true)
end
--- @ignore
type function splitAt(TLocal: type, GLocal: type, Prior: type): type
	return if isAbsent(GLocal)
		then pickWhere(TLocal, types.singleton(nil), Prior, types.singleton(false))
		else pickWhere(TLocal, GLocal, Prior, types.singleton(true))
end
--- @within Interfacer
--- @private
export type function SplitFirst(TLocal: type, G1: type): type
	return if isAbsent(G1)
		then CloneProps(TLocal)
		else pickWhere(TLocal, G1, types.singleton(nil), types.singleton(true))
end
--- @within Interfacer
--- @private
export type function SplitSecond(TLocal: type, G1: type, G2: type): type
	return if isAbsent(G1) then types.singleton(nil) else splitAt(TLocal, G2, G1)
end
--- @within Interfacer
--- @private
export type function SplitThird(TLocal: type, G1: type, G2: type, G3: type): type
	return if isAbsent(G1) or isAbsent(G2) then types.singleton(nil) else splitAt(TLocal, G3, types.unionof(G1, G2))
end
--- @within Interfacer
--- @private
export type function SplitRest(TLocal: type, G1: type, G2: type, G3: type): type
	return if isAbsent(G1)
			or isAbsent(G2)
			or isAbsent(G3)
		then types.singleton(nil)
		else pickWhere(TLocal, types.singleton(nil), types.unionof(G1, G2, G3), types.singleton(false))
end
--- @within Interfacer
--- @private
export type function PropKeys(InstanceLocal: type): type
	const ConnectKey = types.singleton("Connect")
	const Seen: { [string]: boolean }, Keys: { type } = {}, {}
	const SigCache: { [type]: boolean } = {}
	const function HasConnectProp(ReadType: type): boolean
		if ReadType:is("table") then
			return ReadType:readproperty(ConnectKey) ~= nil
		elseif ReadType:is("extern") then
			const Cached = SigCache[ReadType]
			if Cached ~= nil then
				return Cached
			end
			const Found = readProp(ReadType, ConnectKey, "Connect") ~= nil
			SigCache[ReadType] = Found
			return Found
		end
		return false
	end
	const function Collect(Source: type)
		if Source:is("union") or Source:is("intersection") then
			for _, Part in Source:components() do
				if not Part:is("nil") then
					Collect(Part)
				end
			end
			return
		end
		local Cur: type? = Source
		while Cur and (Cur:is("extern") or Cur:is("table")) do
			const IsExt = Cur:is("extern")
			for K, V in Cur:properties() do
				const NameLocal = if K:is("singleton") then K:value() else nil
				if
					NameLocal == nil
					or NameLocal == true
					or NameLocal == false
					or Seen[NameLocal :: string]
					or V.read == nil
				then
					continue
				end
				if IsExt and (V.read:is("function") or (V.read:is("intersection") and isFunctionType(V.read))) then
					continue
				end
				if HasConnectProp(V.read) then
					continue
				end
				Seen[NameLocal :: string] = true
				table.insert(Keys, K)
			end
			Cur = if IsExt then Cur:readparent() else nil
		end
	end
	Collect(InstanceLocal)
	return unionOrSingle(Keys, types.string)
end
--- @within Interfacer
--- @private
export type function CheckOnDeps(Dependencies: type): type
	if Dependencies:is("any") or Dependencies:is("function") then
		return types.unknown
	elseif Dependencies:is("union") then
		for _, Part in Dependencies:components() do
			if CheckOnDeps(Part):is("never") then
				return types.never
			end
		end
		return types.unknown
	elseif Dependencies:is("intersection") then
		for _, Part in Dependencies:components() do
			if not CheckOnDeps(Part):is("never") then
				return types.unknown
			end
		end
		return types.never
	elseif Dependencies:is("table") then
		if Dependencies:readproperty(types.singleton("Get")) and Dependencies:readproperty(types.singleton("Peek")) then
			return types.unknown
		end
		for _ in Dependencies:properties() do
			return types.never
		end
		const Index = Dependencies:indexer()
		if Index and Index.index:is("number") then
			return types.unknown
		end
		return types.never
	end
	return types.unknown
end
--- @within Interfacer
--- @private
export type function FluxCall1(Object: type): type
	if Object:is("any") then
		return types.any
	elseif hasConnect(Object) then
		return types.optional(SignalPayload(Object))
	end
	const function Unwrap(TLocal: type): type
		if TLocal:is("union") then
			const Parts: { type } = {}
			for _, P in TLocal:components() do
				table.insert(Parts, Unwrap(P))
			end
			return combineList(Parts, false)
		elseif TLocal:is("intersection") then
			for _, P in TLocal:components() do
				const F = nodeValue(P)
				if F then
					return F
				end
			end
			return TLocal
		end
		return if TLocal:is("function") then fnReturn(TLocal) else (nodeValue(TLocal) or TLocal)
	end
	return Unwrap(Object)
end
--- @ignore
type function hasConnect(TLocal: type): boolean
	const CKey, LKey = types.singleton("Connect"), types.singleton("connect")
	const HasSig = resolveWalk(TLocal, function(Cur)
		const Connection = readProp(Cur, CKey, "Connect") or readProp(Cur, LKey, "connect")
		return if Connection ~= nil then types.boolean else nil
	end, false)
	return HasSig:is("boolean")
end
--- @ignore
type function isInstance(TLocal: type): boolean
	if TLocal:is("extern") then
		local Cur: type? = TLocal
		while Cur and Cur:is("extern") do
			if Cur == RobloxInstance then
				return true
			end
			Cur = Cur:readparent()
		end
	elseif TLocal:is("union") then
		for _, P in TLocal:components() do
			if not P:is("nil") and not isInstance(P) then
				return false
			end
		end
		return true
	end
	return false
end
--- @within Interfacer
--- @private
export type function FluxCallReturn(Object: type, Second: type): type
	if Second:is("nil") or Second:is("unknown") or Second:is("never") then
		return FluxCall1(Object)
	end
	const Arg2 = if Second:is("union") then filterUnion(Second, false) else Second
	if Arg2:is("never") or Arg2:is("nil") then
		return FluxCall1(Object)
	elseif hasConnect(Object) then
		return types.unionof(SignalPayload(Object), Arg2)
	elseif isInstance(Object) then
		return PropertyType(Object, Arg2)
	end
	return types.unknown
end

return nil
