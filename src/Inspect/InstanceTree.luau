--!strict
--!optimize 2
--[[
Live instance `ExplorerAdapter` over a root `Instance`. Assigns stable ids while instances stay under `root`,
attaches property and leaf-chevron listeners only on root children and actively watched branches, prunes departed
instances via `DescendantRemoving`, and optionally builds or accepts an `InstanceProperties` pane adapter.

```luau
local tree = InstanceTree.Adapter({
	Root = workspace,
	Properties = true,
})
```
]]

const LowerClassCache: { [string]: string } = {}

const function LowerClassName(ClassNameLocal: string): string
	const Cached = LowerClassCache[ClassNameLocal]
	if Cached ~= nil then
		return Cached
	end
	const Lowered = string.lower(ClassNameLocal)
	LowerClassCache[ClassNameLocal] = Lowered
	return Lowered
end

const ExplorerTypes = require("./ExplorerTypes")
const Interfacer = require("../Core")
const InstanceProperties = require("./InstanceProperties")
const Testing = require("./Testing")

--- @ignore
type ExplorerNode = ExplorerTypes.ExplorerNode

--[[
Configuration table accepted by `InstanceTree.Adapter`.
]]
export type Options = {
	Root: Instance,
	Include: ((instance: Instance) -> boolean)?,
	Hidden: ((instance: Instance) -> boolean)?,
	Sort: ((a: Instance, b: Instance) -> boolean)?,
	Icon: ((instance: Instance) -> string?)?,
	Watch: { string }?,
	Search: boolean?,
	Interval: number?,
	Rename: ((instance: Instance, name: string) -> (boolean, string?))?,
	Move: ((instances: { Instance }, parent: Instance) -> (boolean, string?))?,
	Delete: ((instances: { Instance }) -> (boolean, string?))?,
	Paste: ((instances: { Instance }, target: Instance) -> (boolean, string?))?,
	Copyable: ((instance: Instance) -> boolean)?,
	CopyRefused: string?,
	CanEdit: Interfacer.Reactive<boolean>?,
	OnSelect: ((instances: { Instance }) -> ())?,
	Properties: (
		boolean
		| InstanceProperties.TreeOptions
		| ((instance: (id: string) -> Instance?) -> ExplorerTypes.PropertyAdapter)
	)?,
}

--[[
Live instance explorer adapter handle returned by `InstanceTree.Adapter`.
]]
export type Adapter = ExplorerTypes.ExplorerAdapterBase & {
	--[[
	Resolves an explorer `id` back to its `Instance`, or `nil` if unmapped or removed.
	]]
	read Instance: (id: string) -> Instance?,
	--[[
	Returns the assigned explorer id for `instance`, or `nil` if it has not been described.
	]]
	read Id: (instance: Instance) -> string?,
	--[[
	Re-reads root children and triggers all active branch watchers immediately.
	]]
	read Refresh: () -> (),
	--[[
	Suspends or resumes throttled updates and live search collections; reactivating refreshes `roots` and bumps `searchVersion`.
	]]
	read SetActive: (active: boolean) -> (),
	--[[
	Destroys the adapter's owning scope, disconnecting all listeners, canceling timers, and destroying any owned `properties` adapter.
	]]
	read Destroy: (self: unknown) -> (),
}

const InstanceTree = {}

--[[
Standard error message returned when operating on an Instance that no longer exists under `root` (`ExplorerTypes.GONE`).
]]
InstanceTree.GONE = ExplorerTypes.GONE
--[[
Sentinel branch id targeting the explorer tree root itself (`ExplorerTypes.ROOT`).
]]
InstanceTree.ROOT = ExplorerTypes.ROOT
--[[
Maximum number of descendant matches returned by `search` (`5000`).
]]
InstanceTree.SEARCH_LIMIT = 5000

const SEARCH_SLICE = 2000
const MISS_CLASS_CAP = 64
const LOWER_CAP = 8192

--- @ignore
type ActiveEntry = {
	ListenerCount: () -> number,
	HasSearchCollection: () -> boolean,
}

const KnownClasses: { [string]: boolean } = {}
const MissClasses: { [string]: boolean } = {}
local MissClassCount = 0
const LowerNames: { [string]: string } = {}
local LowerCount = 0
local CollectionFactory: ((query: string, root: Instance) -> any)? = nil
const ActiveAdapters: { [Adapter]: ActiveEntry } = setmetatable({} :: any, { __mode = "k" }) :: any

const function ReadProp(InstanceLocal: Instance, Property: string): any
	return (InstanceLocal :: any)[Property]
end

const function ConnectPropChanged(
	InstanceLocal: Instance,
	PropertyLocal: string,
	Callback: () -> ()
): RBXScriptConnection
	return InstanceLocal:GetPropertyChangedSignal(PropertyLocal :: any):Connect(Callback)
end

const function ConnectSignalProp(InstanceLocal: Instance, SignalName: string, Callback: () -> ()): RBXScriptConnection
	return ((InstanceLocal :: any)[SignalName]):Connect(Callback)
end

const function LowerOf(Text: string): string
	const Cached = LowerNames[Text]
	if Cached ~= nil then
		return Cached
	end
	if LowerCount >= LOWER_CAP then
		table.clear(LowerNames)
		LowerCount = 0
	end
	const Lowered = string.lower(Text)
	LowerNames[Text] = Lowered
	LowerCount += 1
	return Lowered
end

const function IsClass(Text: string): boolean
	if KnownClasses[Text] then
		return true
	end
	if MissClasses[Text] or game == nil then
		return false
	end
	const Succeeded, Class = pcall(function(): any
		return (game:GetService("ReflectionService") :: any):GetClass(Text)
	end)
	if Succeeded and Class ~= nil then
		KnownClasses[Text] = true
		return true
	end
	if MissClassCount >= MISS_CLASS_CAP then
		table.clear(MissClasses)
		MissClassCount = 0
	end
	MissClasses[Text] = true
	MissClassCount += 1
	return false
end

const function IsSelector(Text: string): boolean
	return string.find(Text, "^[%.#>%[:]") ~= nil
		or string.find(Text, "[>%[%]]") ~= nil
		or string.find(Text, ",", 1, true) ~= nil
		or string.find(Text, "[%w_][%.#][%a_]") ~= nil
		or string.find(Text, ":[%a_][%w_%-]*%(") ~= nil
end

const function WalkDescendants(Container: Instance, Out: { Instance })
	const OkChildren, Children = pcall(Container.GetChildren, Container)
	if not OkChildren or type(Children) ~= "table" then
		return
	end
	for _, Child in Children do
		const OkName = pcall(ReadProp, Child, "Name")
		if OkName then
			table.insert(Out, Child)
			WalkDescendants(Child, Out)
		end
	end
end

const function GetDescendantsLocal(Container: Instance): { Instance }
	const OkAll, All = pcall(Container.GetDescendants, Container)
	if OkAll and type(All) == "table" then
		return All
	end
	const Out: { Instance } = {}
	WalkDescendants(Container, Out)
	return Out
end

--[[
Creates a live `ExplorerAdapter` over `options.Root`. Assigns stable ids while instances stay descendants of `root`,
attaches property and `ChildAdded`/`ChildRemoved` listeners only on root children and actively watched branches,
cleans up removed descendants on `DescendantRemoving`, and backs active class/selector searches with
`CollectionService:CreateCollection` when available (synchronous `search` plus chunked `searchAsync` capped at
`SEARCH_LIMIT`).
]]
function InstanceTree.Adapter(OptionsLocal: Options): Adapter
	local ScopeLocal: Interfacer.Scope
	local AdapterLocal: Adapter
	ScopeLocal, AdapterLocal = Interfacer.Scope(function(): Adapter
		const Root = OptionsLocal.Root
		const Include = OptionsLocal.Include
		const Interval = OptionsLocal.Interval or 0.2
		const Watched = OptionsLocal.Watch or { "Name" }
		local Alive, Active = true, true
		local SearchGen = 0
		const WatchStops: { [() -> ()]: boolean } = {}

		const Ids: { [Instance]: string } = {}
		const Instances: { [string]: Instance } = {}
		const Order: { [Instance]: number } = {}
		const SearchIds: { [Instance]: boolean } = {}
		const Listening: { [Instance]: { RBXScriptConnection } } = {}
		local Count = 0

		const function Shows(InstanceLocal: Instance): boolean
			if Include == nil then
				return true
			end
			const Succeeded, Yes = pcall(Include, InstanceLocal)
			return Succeeded and Yes == true
		end

		const function Throttled(Callback: () -> ()): (() -> (), () -> (), () -> ())
			local Pending, Last = false, -math.huge
			local Deferred: thread? = nil
			const function Run()
				Deferred = nil
				Pending = false
				if Alive and Active then
					Last = Interfacer.Clock.Now()
					Callback()
				end
			end
			const function Cancel()
				if Deferred ~= nil and Deferred ~= coroutine.running() then
					pcall(Interfacer.Clock.Cancel, Deferred)
				end
				Deferred = nil
				Pending = false
			end
			const function FlushNow()
				Cancel()
				if Alive and Active then
					Last = Interfacer.Clock.Now()
					Callback()
				end
			end
			return function()
				if Pending or not Alive or not Active then
					return
				end
				Pending = true
				const Wait = Last + Interval - Interfacer.Clock.Now()
				if Wait > 0 then
					Deferred = Interfacer.Clock.Delay(Wait, Run)
				else
					Deferred = Interfacer.Clock.Defer(Run)
				end
			end,
				Cancel,
				FlushNow
		end

		const Roots = Interfacer.Signal({} :: { ExplorerNode })
		const Watchers: { [string]: { [() -> ()]: (() -> ())? } } = {}
		const WatchFlushes: { [() -> ()]: () -> () } = {}
		const RootWatchers: { [() -> ()]: number } = {}

		local Describe: (instance: Instance, fromSearch: boolean?) -> ExplorerNode?
		const function Rows(ParentLocal: Instance): { ExplorerNode }
			const Out: { ExplorerNode } = {}
			const Succeeded, Children = pcall(ParentLocal.GetChildren, ParentLocal)
			for _, Child in if Succeeded then Children else {} do
				if Shows(Child) then
					const Node = Describe(Child)
					if Node ~= nil then
						table.insert(Out, Node)
					end
				end
			end
			return Out
		end

		const ReadRoots, CancelRoots, FlushRoots = Throttled(function()
			Roots:Set(Rows(Root))
			for CallbackFunction in table.clone(RootWatchers) do
				if Alive and RootWatchers[CallbackFunction] then
					CallbackFunction()
				end
			end
		end)
		Interfacer.Cleanup(CancelRoots)

		const function ChangedAbove(InstanceLocal: Instance)
			if InstanceLocal == Root then
				ReadRoots()
				return
			end
			const OkParent, ParentLocal = pcall(ReadProp, InstanceLocal, "Parent")
			if not OkParent or ParentLocal == nil then
				return
			end
			if ParentLocal == Root then
				ReadRoots()
				return
			end
			const Id = Ids[ParentLocal]
			if Id == nil then
				return
			end
			const Set = Watchers[Id]
			if Set == nil then
				return
			end
			for Fire in Set do
				Fire()
			end
		end

		const function UnlistenInstance(InstanceLocal: Instance)
			const Connections = Listening[InstanceLocal]
			if Connections == nil then
				return
			end
			Listening[InstanceLocal] = nil
			for _, Connection in Connections do
				Connection:Disconnect()
			end
		end

		const function Forget(InstanceLocal: Instance)
			UnlistenInstance(InstanceLocal)
			SearchIds[InstanceLocal] = nil
			const Id = Ids[InstanceLocal]
			if Id ~= nil then
				Ids[InstanceLocal] = nil
				Instances[Id] = nil
				const Set = Watchers[Id]
				if Set ~= nil then
					for _, Stop in table.clone(Set) do
						Stop()
					end
					if Watchers[Id] == Set then
						Watchers[Id] = nil
					end
				end
			end
			Order[InstanceLocal] = nil
		end

		const function IsWatchedRow(InstanceLocal: Instance): boolean
			const OkParent, ParentLocal = pcall(ReadProp, InstanceLocal, "Parent")
			if not OkParent or ParentLocal == nil then
				return false
			elseif ParentLocal == Root then
				return true
			end
			const ParentId = Ids[ParentLocal]
			return ParentId ~= nil and Watchers[ParentId] ~= nil
		end

		-- Attaches property watches and leaf chevron watches (`ChildAdded`/`ChildRemoved`) to rows under watched parents.
		const function ListenInstance(InstanceLocal: Instance)
			if Listening[InstanceLocal] ~= nil or not Alive or not IsWatchedRow(InstanceLocal) then
				return
			end
			const Connections: { RBXScriptConnection } = {}
			const function OnChanged()
				ChangedAbove(InstanceLocal)
			end
			for _, PropertyLocal in Watched do
				const Succeeded, Conn = pcall(ConnectPropChanged, InstanceLocal, PropertyLocal, OnChanged)
				if Succeeded and Conn ~= nil then
					table.insert(Connections, Conn)
				end
			end
			const OkAdded, AddedConn = pcall(ConnectSignalProp, InstanceLocal, "ChildAdded", OnChanged)
			if OkAdded and AddedConn ~= nil then
				table.insert(Connections, AddedConn)
			end
			const OkRemoved, RemovedConn = pcall(ConnectSignalProp, InstanceLocal, "ChildRemoved", OnChanged)
			if OkRemoved and RemovedConn ~= nil then
				table.insert(Connections, RemovedConn)
			end
			Listening[InstanceLocal] = Connections
		end

		const function IsBranch(InstanceLocal: Instance): boolean
			if Include == nil then
				return InstanceLocal:FindFirstChildWhichIsA("Instance") ~= nil
			end
			for _, Child in InstanceLocal:GetChildren() do
				if Shows(Child) then
					return true
				end
			end
			return false
		end

		const function ReadDescribe(InstanceLocal: Instance): (string, string, boolean)
			return InstanceLocal.Name, InstanceLocal.ClassName, IsBranch(InstanceLocal)
		end

		function Describe(InstanceLocal: Instance, FromSearch: boolean?): ExplorerNode?
			const Succeeded, NameLocal, ClassNameLocal, Branch = pcall(ReadDescribe, InstanceLocal)
			if not Succeeded then
				return nil
			end
			local Id = Ids[InstanceLocal]
			if Id == nil then
				Count += 1
				Id = `i{Count}`
				Ids[InstanceLocal] = Id
				Instances[Id] = InstanceLocal
				Order[InstanceLocal] = Count
				if FromSearch == true then
					SearchIds[InstanceLocal] = true
				end
			elseif FromSearch ~= true then
				SearchIds[InstanceLocal] = nil
			end
			ListenInstance(InstanceLocal)
			return { Id = Id :: string, Name = NameLocal, ClassName = ClassNameLocal, Branch = Branch }
		end

		const function EvictSearchIds(Keep: { [Instance]: boolean }?)
			if next(SearchIds) == nil then
				return
			end
			for InstanceLocal in table.clone(SearchIds) do
				if Keep ~= nil and Keep[InstanceLocal] then
					continue
				end
				const Id = Ids[InstanceLocal]
				if Id == nil then
					SearchIds[InstanceLocal] = nil
				elseif not IsWatchedRow(InstanceLocal) and Watchers[Id] == nil and Listening[InstanceLocal] == nil then
					Forget(InstanceLocal)
				end
			end
		end

		const function Resolve(List: { string }): { Instance }
			const Out: { Instance } = {}
			for _, Id in List do
				const InstanceLocal = Instances[Id]
				if InstanceLocal ~= nil and InstanceLocal:IsDescendantOf(Root) then
					table.insert(Out, InstanceLocal)
				end
			end
			return Out
		end

		const function Lookup(Id: string): Instance?
			return Instances[Id]
		end

		const SearchVersion = Interfacer.Signal(0)
		local SearchCollection: any = nil
		const SearchCollectionConns: { any } = {}
		local SearchCollectionQuery: string? = nil
		const SearchMatched: { [Instance]: boolean } = {}
		local SearchMatchCount = 0

		const BumpSearchVersion, CancelSearchBump = Throttled(function()
			SearchVersion:Update(function(N)
				return N + 1
			end)
		end)
		Interfacer.Cleanup(CancelSearchBump)

		const function TeardownSearchCollection()
			for _, Conn in SearchCollectionConns do
				pcall(function()
					(Conn :: any):Disconnect()
				end)
			end
			table.clear(SearchCollectionConns)
			const Col = SearchCollection
			SearchCollection = nil
			SearchCollectionQuery = nil
			CancelSearchBump()
			if Col ~= nil then
				pcall(function()
					(Col :: any):Destroy()
				end)
			end
		end

		const function ClearSearchCollection()
			TeardownSearchCollection()
			table.clear(SearchMatched)
			SearchMatchCount = 0
		end

		const function AttachSearchCollection(QueryText: string)
			if not Alive or not Active then
				return
			end
			if SearchCollectionQuery == QueryText and SearchCollection ~= nil then
				return
			end
			TeardownSearchCollection()

			local Succeeded = false
			local Col: any = nil
			if CollectionFactory ~= nil then
				Succeeded, Col = pcall(CollectionFactory, QueryText, Root)
			elseif game ~= nil then
				const OkService, Cs = pcall(game.GetService, game, "CollectionService")
				if OkService and Cs ~= nil then
					Succeeded, Col = pcall((Cs :: any).CreateCollection, Cs, QueryText, Root)
				end
			end

			if Succeeded and Col ~= nil then
				const function HandleAdded(InstanceLocal: Instance)
					if not Alive or not Active or SearchCollection ~= Col then
						return
					end
					if
						SearchMatched[InstanceLocal]
						or not Shows(InstanceLocal)
						or SearchMatchCount >= InstanceTree.SEARCH_LIMIT
					then
						return
					end
					SearchMatched[InstanceLocal] = true
					SearchMatchCount += 1
					BumpSearchVersion()
				end
				const function HandleRemoved(InstanceLocal: Instance)
					if not Alive or not Active or SearchCollection ~= Col then
						return
					end
					if SearchMatched[InstanceLocal] then
						SearchMatched[InstanceLocal] = nil
						SearchMatchCount = math.max(0, SearchMatchCount - 1)
						BumpSearchVersion()
					end
				end

				const OkAdded, AddedSig = pcall(ReadProp, Col, "OnAdded")
				const OkRemoved, RemovedSig = pcall(ReadProp, Col, "OnRemoved")
				const AddedConnect = if OkAdded and AddedSig ~= nil then (AddedSig :: any).Connect else nil
				const RemovedConnect = if OkRemoved and RemovedSig ~= nil then (RemovedSig :: any).Connect else nil
				if type(AddedConnect) == "function" and type(RemovedConnect) == "function" then
					SearchCollection = Col
					SearchCollectionQuery = QueryText
					const OkConnAdded, ConnAdded = pcall(AddedConnect, AddedSig, HandleAdded)
					if OkConnAdded and ConnAdded ~= nil then
						table.insert(SearchCollectionConns, ConnAdded)
					end
					const OkConnRemoved, ConnRemoved = pcall(RemovedConnect, RemovedSig, HandleRemoved)
					if OkConnRemoved and ConnRemoved ~= nil then
						table.insert(SearchCollectionConns, ConnRemoved)
					end
					if not OkConnAdded or ConnAdded == nil or not OkConnRemoved or ConnRemoved == nil then
						ClearSearchCollection()
					end
					return
				elseif type(Col) == "userdata" or type((Col :: any).ForEach) == "function" then
					const ColAny: any = Col
					const OkAssign = pcall(function()
						ColAny.OnAdded = HandleAdded
						ColAny.OnRemoved = HandleRemoved
					end)
					if OkAssign then
						SearchCollection = Col
						SearchCollectionQuery = QueryText
						return
					end
				end
			end
			if Col ~= nil then
				pcall(function()
					(Col :: any):Destroy()
				end)
			end
		end

		local Properties: ExplorerTypes.PropertyAdapter? = nil
		if OptionsLocal.Properties == true then
			Properties = InstanceProperties.Adapter({ Instance = Lookup })
		elseif type(OptionsLocal.Properties) == "function" then
			Properties = (
				OptionsLocal.Properties :: (instance: (id: string) -> Instance?) -> ExplorerTypes.PropertyAdapter
			)(Lookup)
		elseif type(OptionsLocal.Properties) == "table" then
			const PropOptions = table.clone(OptionsLocal.Properties :: any)
			if PropOptions.Instance == nil then
				PropOptions.Instance = Lookup
			end
			Properties = InstanceProperties.Adapter(PropOptions)
		end

		const function RunSearch(Query: string, YieldSlices: boolean): { ExplorerNode }
			if not Alive then
				return {}
			end
			SearchGen += 1
			const Gen = SearchGen
			const Text = string.match(Query, "^%s*(.-)%s*$") :: string
			const Out: { ExplorerNode } = {}
			if Text == "" then
				EvictSearchIds(nil)
				ClearSearchCollection()
				return Out
			end
			if SearchCollectionQuery ~= Text then
				ClearSearchCollection()
			end
			table.clear(SearchMatched)
			SearchMatchCount = 0
			const Seen: { [Instance]: boolean } = {}
			const function Add(InstanceLocal: Instance): boolean
				if not Seen[InstanceLocal] and Shows(InstanceLocal) then
					Seen[InstanceLocal] = true
					const Node = Describe(InstanceLocal, true)
					if Node ~= nil then
						table.insert(Out, Node)
						SearchMatched[InstanceLocal] = true
						SearchMatchCount += 1
					end
				end
				return #Out >= InstanceTree.SEARCH_LIMIT
			end
			const function IsStale(): boolean
				if Alive and Gen == SearchGen then
					return false
				end
				if not Alive or not Active then
					ClearSearchCollection()
				end
				return true
			end
			const function FinishSearch(AttachCollection: boolean): { ExplorerNode }
				if AttachCollection and Active then
					AttachSearchCollection(Text)
				end
				EvictSearchIds(Seen)
				return Out
			end
			const ExplicitSelector = IsSelector(Text)
			local SelectorOk = false
			if ExplicitSelector or IsClass(Text) then
				const Succeeded, Found = pcall(function(): any
					return (Root :: any):QueryDescendants(Text)
				end)
				if IsStale() then
					return {}
				end
				if Succeeded then
					SelectorOk = true
					if type(Found) == "table" then
						for _, InstanceLocal in Found do
							if Add(InstanceLocal) then
								return FinishSearch(true)
							end
						end
					end
				end
				if ExplicitSelector and Succeeded and #Out > 0 then
					return FinishSearch(true)
				end
			end
			const Wanted = string.lower(Text)
			const All = GetDescendantsLocal(Root)
			if IsStale() then
				return {}
			end
			for Index, InstanceLocal in All do
				if YieldSlices and Index % SEARCH_SLICE == 0 then
					-- Yield a frame between scan slices to avoid frame drops on large trees.
					Interfacer.Clock.Wait()
					if IsStale() then
						return {}
					end
				end
				if Seen[InstanceLocal] then
					continue
				end
				const OkName, NameLocal = pcall(ReadProp, InstanceLocal, "Name")
				local Matched = OkName
					and type(NameLocal) == "string"
					and string.find(string.lower(NameLocal), Wanted, 1, true) ~= nil
				if not Matched then
					const OkClass, ClassNameLocal = pcall(ReadProp, InstanceLocal, "ClassName")
					Matched = OkClass
						and type(ClassNameLocal) == "string"
						and string.find(LowerClassName(ClassNameLocal), Wanted, 1, true) ~= nil
				end
				if Matched then
					if Add(InstanceLocal) then
						break
					end
				end
			end
			if IsStale() then
				return {}
			end
			return FinishSearch(SelectorOk)
		end

		const function Search(Query: string): { ExplorerNode }
			return RunSearch(Query, false)
		end

		const function SearchAsync(Query: string): { ExplorerNode }
			if Interfacer.IsTracking() then
				error(
					"InstanceTree.searchAsync cannot yield inside a reactive computation (use adapter.search instead)",
					2
				)
			end
			return RunSearch(Query, true)
		end

		const function Request(
			List: { string },
			Run: (instances: { Instance }) -> (boolean, string?)
		): (boolean, string?)
			const Found = Resolve(List)
			if #Found == 0 then
				return false, InstanceTree.GONE
			end
			return Run(Found)
		end

		const Rename, Move, Delete, Paste =
			OptionsLocal.Rename, OptionsLocal.Move, OptionsLocal.Delete, OptionsLocal.Paste
		const Copyable = OptionsLocal.Copyable
		const CustomSort = OptionsLocal.Sort

		const function Refresh()
			if not Alive or not Active then
				return
			end
			FlushRoots()
			for _, Set in table.clone(Watchers) do
				for Fire in table.clone(Set) do
					if not Alive or not Active then
						return
					end
					if Set[Fire] ~= nil then
						const FlushFire = WatchFlushes[Fire]
						if FlushFire ~= nil then
							FlushFire()
						end
					end
				end
			end
		end

		const PendingForget: { Instance } = {}
		local ForgetScheduled = false
		const function FlushPendingForget()
			ForgetScheduled = false
			if not Alive then
				table.clear(PendingForget)
				return
			end
			const Batch = table.clone(PendingForget)
			table.clear(PendingForget)
			for I = 1, #Batch do
				const Descendant = Batch[I]
				if
					Alive
					and (Ids[Descendant] ~= nil or Listening[Descendant] ~= nil)
					and not Descendant:IsDescendantOf(Root)
				then
					Forget(Descendant)
				end
			end
		end

		const Connections = {
			Root.ChildAdded:Connect(function(Child: Instance)
				if Shows(Child) then
					ListenInstance(Child)
				end
				ReadRoots()
			end),
			Root.ChildRemoved:Connect(function(Child: Instance)
				if not IsWatchedRow(Child) then
					UnlistenInstance(Child)
				end
				ReadRoots()
			end),
			Root.DescendantRemoving:Connect(function(Descendant: Instance)
				if not Alive or (Ids[Descendant] == nil and Listening[Descendant] == nil) then
					return
				end
				table.insert(PendingForget, Descendant)
				if not ForgetScheduled then
					ForgetScheduled = true
					Interfacer.Clock.Defer(FlushPendingForget)
				end
			end),
		}

		const function Path(Id: string): string?
			const InstanceLocal = Instances[Id]
			if InstanceLocal == nil then
				return nil
			end
			const Chain: { string } = {}
			local Depth = 0
			local Succeeded, ParentLocal: Instance? = pcall(ReadProp, InstanceLocal, "Parent")
			if not Succeeded then
				return nil
			end
			while ParentLocal ~= nil and ParentLocal ~= Root do
				const OkName, NameLocal = pcall(ReadProp, ParentLocal, "Name")
				if not OkName or type(NameLocal) ~= "string" then
					return nil
				end
				Depth += 1
				Chain[Depth] = NameLocal
				const OkParent, NextParent: Instance? = pcall(ReadProp, ParentLocal, "Parent")
				if not OkParent then
					return nil
				end
				ParentLocal = NextParent
			end
			if ParentLocal ~= Root or Depth == 0 then
				return nil
			end
			local Lo, Hi = 1, Depth
			while Lo < Hi do
				Chain[Lo], Chain[Hi] = Chain[Hi], Chain[Lo]
				Lo += 1
				Hi -= 1
			end
			return table.concat(Chain, " › ")
		end

		local Built: Adapter
		const function DestroyLocal()
			if not Alive then
				return
			end
			Alive = false
			ForgetScheduled = false
			table.clear(PendingForget)
			SearchGen += 1
			ClearSearchCollection()
			ActiveAdapters[Built] = nil
			for _, Connection in Connections do
				Connection:Disconnect()
			end
			for Stop in table.clone(WatchStops) do
				Stop()
			end
			table.clear(WatchStops)
			table.clear(RootWatchers)
			table.clear(SearchIds)
			for InstanceLocal in table.clone(Ids) do
				Forget(InstanceLocal)
			end
			for InstanceLocal in table.clone(Listening) do
				UnlistenInstance(InstanceLocal)
			end
			table.clear(Watchers)
			table.clear(WatchFlushes)
			const Release: any = if Properties ~= nil then Properties.Destroy else nil
			if type(Release) == "function" then
				(Release :: (any) -> ())(Properties)
			end
		end
		Interfacer.Cleanup(DestroyLocal)

		Built = table.freeze({
			Roots = Roots,
			Children = function(Id: string): { ExplorerNode }
				const InstanceLocal = if Id == InstanceTree.ROOT then Root else Instances[Id]
				return if InstanceLocal ~= nil and (InstanceLocal == Root or InstanceLocal:IsDescendantOf(Root))
					then Rows(InstanceLocal)
					else {}
			end,
			Search = if OptionsLocal.Search ~= false then Search else nil,
			SearchAsync = if OptionsLocal.Search ~= false then SearchAsync else nil,
			SearchVersion = SearchVersion,
			Path = Path,
			Sort = function(A: ExplorerNode, B: ExplorerNode): boolean
				const Left, Right = Instances[A.Id], Instances[B.Id]
				if (Left == nil) ~= (Right == nil) then
					return Left ~= nil
				end
				if CustomSort ~= nil and Left ~= nil and Right ~= nil then
					return CustomSort(Left, Right)
				end
				const LeftName, RightName = LowerOf(A.Name), LowerOf(B.Name)
				if LeftName ~= RightName then
					return LeftName < RightName
				end
				const LeftOrder = if Left ~= nil then (Order[Left] or math.huge) else math.huge
				const RightOrder = if Right ~= nil then (Order[Right] or math.huge) else math.huge
				if LeftOrder ~= RightOrder then
					return LeftOrder < RightOrder
				end
				return A.Id < B.Id
			end,
			Hidden = if OptionsLocal.Hidden ~= nil
				then function(Node: ExplorerNode): boolean
					const InstanceLocal = Instances[Node.Id]
					return InstanceLocal ~= nil and (OptionsLocal.Hidden :: (Instance) -> boolean)(InstanceLocal)
				end
				else nil,
			Icon = if OptionsLocal.Icon ~= nil
				then function(Node: ExplorerNode): string?
					const InstanceLocal = Instances[Node.Id]
					return if InstanceLocal ~= nil
						then (OptionsLocal.Icon :: (Instance) -> string?)(InstanceLocal)
						else nil
				end
				else nil,
			Watch = function(Id: string, Changed: () -> ()): () -> ()
				if not Alive then
					return function() end
				end
				if Id == InstanceTree.ROOT then
					RootWatchers[Changed] = (RootWatchers[Changed] or 0) + 1
					local Stopped = false
					const function StopRoot()
						if Stopped then
							return
						end
						Stopped = true
						WatchStops[StopRoot] = nil
						const Remaining = (RootWatchers[Changed] or 1) - 1
						if Remaining <= 0 then
							RootWatchers[Changed] = nil
						else
							RootWatchers[Changed] = Remaining
						end
					end
					WatchStops[StopRoot] = true
					return StopRoot
				end
				const InstanceLocal = Instances[Id]
				if InstanceLocal == nil or not InstanceLocal:IsDescendantOf(Root) then
					return function() end
				end
				const Set: { [() -> ()]: (() -> ())? } = Watchers[Id] or {}
				Watchers[Id] = Set
				const OkKids, Children = pcall(InstanceLocal.GetChildren, InstanceLocal)
				for _, Child in if OkKids then Children else {} do
					if Shows(Child) then
						ListenInstance(Child)
					end
				end
				const Fire, CancelFire, FlushFire = Throttled(Changed)
				const Added = InstanceLocal.ChildAdded:Connect(function(Child: Instance)
					if Shows(Child) then
						ListenInstance(Child)
					end
					Fire()
				end)
				const Removed = InstanceLocal.ChildRemoved:Connect(function(Child: Instance)
					if not IsWatchedRow(Child) then
						UnlistenInstance(Child)
					end
					Fire()
				end)
				local Stopped = false
				const function Stop()
					if Stopped then
						return
					end
					Stopped = true
					WatchStops[Stop] = nil
					CancelFire()
					WatchFlushes[Fire] = nil
					Set[Fire] = nil
					if next(Set) == nil and Watchers[Id] == Set then
						Watchers[Id] = nil
						if Alive then
							const OkCurrent, CurrentChildren = pcall(InstanceLocal.GetChildren, InstanceLocal)
							for _, Child in if OkCurrent then CurrentChildren else {} do
								if not IsWatchedRow(Child) then
									UnlistenInstance(Child)
								end
							end
						end
					end
					Added:Disconnect()
					Removed:Disconnect()
				end
				WatchFlushes[Fire] = FlushFire
				Set[Fire] = Stop
				WatchStops[Stop] = true
				return Stop
			end,
			Rename = if Rename ~= nil
				then function(Id: string, NameLocal: string): (boolean, string?)
					return Request({ Id }, function(Found: { Instance }): (boolean, string?)
						return Rename(Found[1], NameLocal)
					end)
				end
				else nil,
			Move = if Move ~= nil
				then function(List: { string }, ParentId: string): (boolean, string?)
					const ParentLocal = if ParentId == InstanceTree.ROOT then Root else Instances[ParentId]
					if ParentLocal == nil or (ParentLocal ~= Root and not ParentLocal:IsDescendantOf(Root)) then
						return false, InstanceTree.GONE
					end
					return Request(List, function(Found: { Instance }): (boolean, string?)
						return Move(Found, ParentLocal)
					end)
				end
				else nil,
			Delete = if Delete ~= nil
				then function(List: { string }): (boolean, string?)
					return Request(List, Delete)
				end
				else nil,
			Paste = if Paste ~= nil
				then function(List: { string }, TargetId: string): (boolean, string?)
					const Target = if TargetId == InstanceTree.ROOT then Root else Instances[TargetId]
					if Target == nil or (Target ~= Root and not Target:IsDescendantOf(Root)) then
						return false, InstanceTree.GONE
					end
					return Request(List, function(Found: { Instance }): (boolean, string?)
						return Paste(Found, Target)
					end)
				end
				else nil,
			Copy = if Copyable ~= nil
				then function(List: { string }): ({ string }?, string?)
					const Kept: { string } = {}
					for _, Id in List do
						const InstanceLocal = Instances[Id]
						if InstanceLocal == nil or not InstanceLocal:IsDescendantOf(Root) then
							continue
						end
						const Succeeded, Yes = pcall(Copyable, InstanceLocal)
						if Succeeded and Yes == true then
							table.insert(Kept, Id)
						end
					end
					if #Kept == 0 then
						return nil, OptionsLocal.CopyRefused or "Selection cannot be copied"
					end
					return Kept, nil
				end
				else nil,
			OnSelect = if OptionsLocal.OnSelect ~= nil
				then function(List: { string })
					(OptionsLocal.OnSelect :: ({ Instance }) -> ())(Resolve(List))
				end
				else nil,
			CanEdit = OptionsLocal.CanEdit,
			Properties = Properties,
			Instance = Lookup,
			Id = function(InstanceLocal: Instance): string?
				return Ids[InstanceLocal]
			end,
			Refresh = Refresh,
			SetActive = function(Value: boolean)
				if Value == Active or not Alive then
					return
				end
				Active = Value
				if Value then
					SearchVersion:Update(function(N)
						return N + 1
					end)
					Refresh()
				else
					SearchGen += 1
					ClearSearchCollection()
				end
			end,
			Destroy = function(_self: any)
				ScopeLocal:Destroy()
			end,
		})

		const function DestroySelf()
			Built:Destroy()
		end

		const OkDestroying, DestroyingSignal = pcall(ReadProp, Root, "Destroying")
		if OkDestroying and DestroyingSignal ~= nil then
			const HasOnce = type((DestroyingSignal :: any).Once) == "function"
			const OkOnce, Conn = pcall(function()
				return if HasOnce
					then (DestroyingSignal :: any):Once(DestroySelf)
					else (DestroyingSignal :: any):Connect(DestroySelf)
			end)
			if OkOnce and Conn ~= nil then
				table.insert(Connections, Conn)
			end
		end

		ActiveAdapters[Built] = {
			ListenerCount = function(): number
				local Total = 0
				for _, List in Listening do
					Total += #List
				end
				return Total
			end,
			HasSearchCollection = function(): boolean
				return SearchCollection ~= nil
			end,
		}
		Roots:Set(Rows(Root))
		return Built
	end)
	return AdapterLocal
end

Testing.Register("InstanceTree", {
	Reset = function()
		CollectionFactory = nil
		for AdapterLocal in table.clone(ActiveAdapters) do
			AdapterLocal:Destroy()
		end
		table.clear(ActiveAdapters)
		table.clear(KnownClasses)
		table.clear(MissClasses)
		MissClassCount = 0
		table.clear(LowerNames)
		LowerCount = 0
	end,
	ListenerCount = function(AdapterLocal: Adapter): number
		const Entry = ActiveAdapters[AdapterLocal]
		return if Entry ~= nil then Entry.ListenerCount() else 0
	end,
	HasSearchCollection = function(AdapterLocal: Adapter): boolean
		const Entry = ActiveAdapters[AdapterLocal]
		return if Entry ~= nil then Entry.HasSearchCollection() else false
	end,
	SetCollectionFactory = function(Factory: ((query: string, root: Instance) -> any)?)
		CollectionFactory = Factory
	end,
})

return table.freeze(InstanceTree)
