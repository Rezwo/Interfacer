--!strict
--!optimize 2
--[[
Live instance `ExplorerTypes.PropertyAdapter`: discovers class properties via `ReflectionService`, maps them to
`ValueTypes`, reads/writes properties, attributes, and tags, and monitors active selections via a shared poll loop.

```luau
local properties = InstanceProperties.Adapter({
	Instance = function(id)
    return instances[id]
end,
})
```
]]

const ExplorerTypes = require("./ExplorerTypes")
const Interfacer = require("../Core")
const Testing = require("./Testing")
const ValueTypes = require("./ValueTypes")

--- @ignore
type PropertyInfo = ExplorerTypes.PropertyInfo
--- @ignore
type ValueType = ValueTypes.ValueType

--[[
Property-adapter options accepted inline under `InstanceTree.Options.properties` without providing an `instance` resolver.
Default write handlers enforce `canEdit`, `locked`, `writable`, and reflected `readOnly` checks; custom write callbacks
(`set`, `setAttribute`, `renameAttribute`, `addTag`, `removeTag`) bypass those default guards.
]]
export type TreeOptions = {
	Set: ((instances: { Instance }, name: string, value: any) -> (boolean, string?))?,
	SetAttribute: ((instances: { Instance }, name: string, value: any) -> (boolean, string?))?,
	RenameAttribute: ((instances: { Instance }, from: string, to: string) -> (boolean, string?))?,
	AddTag: ((instances: { Instance }, tag: string) -> (boolean, string?))?,
	RemoveTag: ((instances: { Instance }, tag: string) -> (boolean, string?))?,
	Locked: ((instance: Instance) -> string?)?,
	Writable: ((instance: Instance, info: PropertyInfo) -> string?)?,
	Security: unknown?,
	Describe: ((instance: Instance) -> string)?,
	Interval: number?,
	WatchLimit: number?,
	CanEdit: Interfacer.Reactive<boolean>?,
}

--[[
Configuration table accepted by `InstanceProperties.Adapter`.
]]
export type Options = TreeOptions & {
	Instance: (id: string) -> Instance?,
}

--[[
Live instance property adapter handle returned by `InstanceProperties.Adapter`.
]]
export type Adapter = ExplorerTypes.PropertyAdapterBase & {
	--[[
	Destroys the adapter's owning scope, stopping all watches, silent-property polling, and cached template instances.
	]]
	read Destroy: (self: unknown) -> (),
}

const InstanceProperties = {}

--[[
Default maximum number of simultaneously watched instances polled for silent properties and tags (`20`).
]]
InstanceProperties.WATCH_LIMIT = 20
--[[
Read-only message attached to the `Parent` property and returned when attempting to write `Parent` directly.
]]
InstanceProperties.PARENT = "Parent cannot be modified from properties"

const READ_ONLY = "Property is read-only"
const NEEDS_MORE = "Insufficient security capability to write property"
const EDITING_DISABLED = "Editing is disabled"
const WRITE_GUARD_FAILED = "Write guard failed"
const NIL_SENTINEL: any = newproxy(false)

--[[
Known numeric engine bounds keyed by `"ClassName.PropertyName"` first, then universal property name.
]]
InstanceProperties.RANGES = table.freeze({
	Transparency = { 0, 1 },
	BackgroundTransparency = { 0, 1 },
	TextTransparency = { 0, 1 },
	TextStrokeTransparency = { 0, 1 },
	ImageTransparency = { 0, 1 },
	ScrollBarImageTransparency = { 0, 1 },
	GroupTransparency = { 0, 1 },
	Reflectance = { 0, 1 },
	LightEmission = { 0, 1 },
	LightInfluence = { 0, 1 },
	["ParticleEmitter.TimeScale"] = { 0, 1 },
	["Camera.FieldOfView"] = { 1, 120 },
	["Sound.Volume"] = { 0, 10 },
	["SoundGroup.Volume"] = { 0, 10 },
} :: { [string]: { number } })

const RANGED_CLASSES: { [string]: true } = {
	ParticleEmitter = true,
	Camera = true,
	Sound = true,
	SoundGroup = true,
}

const ASSET_KINDS: { [string]: string } = {
	Image = "image",
	Decal = "image",
	TShirt = "image",
	Audio = "audio",
	Mesh = "mesh",
	MeshPart = "mesh",
	Animation = "animation",
	Video = "other",
}

const ENGINE_NAMES: { [string]: boolean } = {
	int = true,
	int64 = true,
	float = true,
	double = true,
	bool = true,
	ContentId = true,
	ProtectedString = true,
	OptionalCoordinateFrame = true,
}

--[[
Maps a reflected `ReflectionType` descriptor and optional `Enum.AssetType` into a `ValueTypes.ValueType`.
]]
function InstanceProperties.ValueType(Reflected: unknown, ContentTypeLocal: unknown?): ValueType
	const ReflectedTbl = if type(Reflected) == "table" then Reflected :: { [string]: any } else nil
	const EngineLocal = if ReflectedTbl ~= nil then ReflectedTbl.EngineType else nil
	const ScriptTypeLocal = if ReflectedTbl ~= nil then ReflectedTbl.ScriptType else nil
	if EngineLocal == "Enum" then
		return { Kind = "EnumItem", Enum = (ReflectedTbl :: { [string]: any }).EnumType }
	elseif EngineLocal == "RefType" then
		return { Kind = "Instance", ClassName = (ReflectedTbl :: { [string]: any }).InstanceType, Optional = true }
	end
	const NameLocal = if EngineLocal ~= nil and (ENGINE_NAMES[EngineLocal] or ScriptTypeLocal == nil)
		then EngineLocal
		else ScriptTypeLocal
	local Extra: { [string]: any }? = nil
	if ContentTypeLocal ~= nil then
		const AssetName = if ValueTypes.TypeOf(ContentTypeLocal).Kind == "EnumItem"
			then (ContentTypeLocal :: EnumItem).Name
			else tostring(ContentTypeLocal)
		Extra = { Asset = ASSET_KINDS[AssetName] or "other" }
	end
	return ValueTypes.TypeFor(tostring(NameLocal or Reflected), Extra)
end

const function CallContains(Capabilities: any, Needed: any): boolean
	return Capabilities:Contains(Needed)
end

const function ContainsLocal(Capabilities: any, Needed: any): boolean
	if Needed == nil then
		return false
	end
	const Succeeded, Has = pcall(CallContains, Capabilities, Needed)
	return Succeeded and Has
end

--[[
Engine property category names omitted from `InstanceProperties.Reflect` results (`EventReplicator`, `Internal`, `Debug`, `RenderingTest`).
]]
InstanceProperties.HIDDEN_CATEGORIES = table.freeze({
	EventReplicator = true,
	Internal = true,
	Debug = true,
	RenderingTest = true,
} :: { [string]: boolean })

--- @ignore
type ActiveEntry = {
	WaitQueueState: () -> (number, number, number),
}

const ReflectCache: { [string]: { [string]: { PropertyInfo } } } = {}
const ReadableCache: { [string]: { [string]: { PropertyInfo } } } = {}
const ReflectByNameCache: { [{ PropertyInfo }]: { [string]: PropertyInfo } } =
	setmetatable({} :: any, { __mode = "k" }) :: any

const function ByPropertyName(A: PropertyInfo, B: PropertyInfo): boolean
	return A.Name < B.Name
end

const function GetPropertyMap(List: { PropertyInfo }): { [string]: PropertyInfo }
	const Cached = ReflectByNameCache[List]
	if Cached ~= nil then
		return Cached
	end
	const Map: { [string]: PropertyInfo } = {}
	for Index = 1, #List do
		const Item = List[Index]
		Map[Item.Name] = Item
	end
	ReflectByNameCache[List] = Map
	return Map
end
const ActiveAdapters: { [Adapter]: ActiveEntry } = setmetatable({} :: any, { __mode = "k" }) :: any
local MockReflectionService: any? = nil
local MockSecurity: any? = nil
local LastCaps: any = nil
local LastCapsKey: string? = nil
local PrevCaps: any = nil
local PrevCapsKey: string? = nil
const EMPTY_PROPERTIES: { PropertyInfo } = table.freeze({}) :: { PropertyInfo }

const function ReadProp(InstanceLocal: Instance, Prop: string): any
	return (InstanceLocal :: any)[Prop]
end

const function ReadTags(InstanceLocal: Instance): { string }
	return InstanceLocal:GetTags()
end

const function ReadAttributes(InstanceLocal: Instance): { [string]: any }
	return InstanceLocal:GetAttributes()
end

const function ReadAttribute(InstanceLocal: Instance, NameLocal: string): any
	return InstanceLocal:GetAttribute(NameLocal)
end

const function ReadFullName(InstanceLocal: Instance): string
	return InstanceLocal:GetFullName()
end

const function IsValueBaseInstance(InstanceLocal: Instance): boolean
	return InstanceLocal:IsA("ValueBase")
end

const function SecurityCacheKey(Caps: any): string
	if Caps == nil then
		return "default"
	end
	if LastCaps ~= nil and Caps == LastCaps then
		return LastCapsKey :: string
	end
	if PrevCaps ~= nil and Caps == PrevCaps then
		const HitKey = PrevCapsKey :: string
		PrevCaps, PrevCapsKey = LastCaps, LastCapsKey
		LastCaps, LastCapsKey = Caps, HitKey
		return HitKey
	end
	const FlagKind = ValueTypes.FlagKind("SecurityCapabilities")
	const Names = if FlagKind ~= nil then FlagKind.Names() else {}
	local Key: string
	if #Names > 0 then
		const Held: { string } = {}
		for _, NameLocal in Names do
			if FlagKind ~= nil and FlagKind.Holds(Caps, NameLocal) then
				table.insert(Held, NameLocal)
			end
		end
		Key = `caps:{table.concat(Held, ",")}`
	else
		Key = `custom:{tostring(Caps)}`
	end
	PrevCaps, PrevCapsKey = LastCaps, LastCapsKey
	LastCaps, LastCapsKey = Caps, Key
	return Key
end

const function Readable(List: { PropertyInfo }, Sample: Instance): { PropertyInfo }
	const Out: { PropertyInfo } = {}
	for _, Info in List do
		if pcall(ReadProp, Sample, Info.Name) then
			table.insert(Out, Info)
		end
	end
	return table.freeze(Out)
end

--[[
Returns reflected `PropertyInfo` entries for `className` under `security`, sorted alphabetically and cached per security capability key.
When `sample` is provided, filters out properties that error when read on `sample`.
]]
function InstanceProperties.Reflect(
	ClassNameLocal: string,
	SecurityLocal: unknown?,
	Sample: Instance?
): { PropertyInfo }
	local CurrentCaps: any = nil
	if SecurityLocal == nil or Sample ~= nil then
		if (SecurityCapabilities :: any) ~= nil then
			const OkCaps, Current = pcall((SecurityCapabilities :: any).FromCurrent)
			CurrentCaps = if OkCaps then Current else nil
		elseif game == nil and MockSecurity ~= nil then
			CurrentCaps = if type(MockSecurity) == "function" then (MockSecurity :: () -> any)() else MockSecurity
		end
	end
	const Caps: any = if SecurityLocal ~= nil then SecurityLocal else CurrentCaps
	const CacheKey = SecurityCacheKey(Caps)
	local ReadableKey = CacheKey
	if Sample ~= nil and SecurityLocal ~= nil then
		const CurrentKey = SecurityCacheKey(CurrentCaps)
		if CurrentKey ~= CacheKey then
			ReadableKey = `{CurrentKey}|{CacheKey}`
		end
	end
	local SampleClass: string? = nil
	if Sample ~= nil then
		const OkSampleClass, Sc = pcall(ReadProp, Sample, "ClassName")
		if OkSampleClass and type(Sc) == "string" then
			SampleClass = Sc
		end
		if SampleClass == ClassNameLocal then
			const ByReadable = ReadableCache[ReadableKey]
			const CachedReadable = if ByReadable ~= nil then ByReadable[ClassNameLocal] else nil
			if CachedReadable ~= nil then
				return CachedReadable
			end
		end
	end

	const function FinishSample(List: { PropertyInfo }): { PropertyInfo }
		if Sample == nil then
			return List
		end
		const Filtered = Readable(List, Sample)
		if SampleClass == ClassNameLocal then
			local ByReadable = ReadableCache[ReadableKey]
			if ByReadable == nil then
				ByReadable = {}
				ReadableCache[ReadableKey] = ByReadable
			end
			ByReadable[ClassNameLocal] = Filtered
		end
		return Filtered
	end

	local ByClass = ReflectCache[CacheKey]
	const Cached = if ByClass ~= nil then ByClass[ClassNameLocal] else nil
	if Cached ~= nil then
		return FinishSample(Cached)
	end

	local ReflectionServiceLocal: any = nil
	if game ~= nil then
		const OkService, FoundService = pcall(function(): any
			return game:GetService("ReflectionService")
		end)
		if OkService then
			ReflectionServiceLocal = FoundService
		end
	elseif MockReflectionService ~= nil then
		ReflectionServiceLocal = MockReflectionService
	end
	if ReflectionServiceLocal == nil then
		return EMPTY_PROPERTIES
	end
	const Succeeded, Reflected = pcall(function(): { any }
		return ReflectionServiceLocal:GetPropertiesOfClass(
			ClassNameLocal,
			if SecurityLocal ~= nil then { Security = SecurityLocal } else nil
		)
	end)
	if not Succeeded or type(Reflected) ~= "table" then
		return EMPTY_PROPERTIES
	end

	const Out: { PropertyInfo } = {}
	const HasClassRange = RANGED_CLASSES[ClassNameLocal] == true
	for _, PropertyLocal in Reflected do
		const DisplayLocal = PropertyLocal.Display
		const PermitsLocal = PropertyLocal.Permits or {}
		const NameLocal: string = PropertyLocal.Name
		const FirstByte = string.byte(NameLocal, 1)
		if
			DisplayLocal == nil
			or PermitsLocal.Read == nil
			or (Caps ~= nil and not ContainsLocal(Caps, PermitsLocal.Read))
			or (FirstByte ~= nil and FirstByte >= 97 and FirstByte <= 122)
			or string.find(NameLocal, " ", 1, true) ~= nil
			or InstanceProperties.HIDDEN_CATEGORIES[DisplayLocal.Category] ~= nil
		then
			continue
		end
		const ValueTypeLocal = InstanceProperties.ValueType(PropertyLocal.Type, PropertyLocal.ContentType)
		const Range = (if HasClassRange then InstanceProperties.RANGES[`{ClassNameLocal}.{NameLocal}`] else nil)
			or InstanceProperties.RANGES[NameLocal]
		if Range ~= nil and ValueTypeLocal.Kind == "number" then
			ValueTypeLocal.Min, ValueTypeLocal.Max = Range[1], Range[2]
		end
		local ReadOnly: string? = nil
		if NameLocal == "Parent" then
			ReadOnly = InstanceProperties.PARENT
		elseif PermitsLocal.Write == nil or not ValueTypes.Editable(ValueTypeLocal) then
			ReadOnly = READ_ONLY
		elseif Caps ~= nil and not ContainsLocal(Caps, PermitsLocal.Write) then
			ReadOnly = NEEDS_MORE
		end
		const DeprecatedLocal = DisplayLocal.DeprecationMessage
		const Info: PropertyInfo = {
			Name = NameLocal,
			Category = if type(DisplayLocal.Category) == "string" and DisplayLocal.Category ~= ""
				then DisplayLocal.Category
				else nil,
			Type = ValueTypeLocal,
			ReadOnly = ReadOnly,
			Deprecated = if type(DeprecatedLocal) == "string"
				then (if DeprecatedLocal == "" then "Deprecated" else DeprecatedLocal)
				else nil,
		}
		table.insert(Out, (table.freeze(Info) :: any) :: PropertyInfo)
	end
	table.sort(Out, ByPropertyName)
	const List = table.freeze(Out)
	if ByClass == nil then
		ByClass = {}
		ReflectCache[CacheKey] = ByClass
	end
	ByClass[ClassNameLocal] = List
	return FinishSample(List)
end

const SILENT: { [string]: boolean } = {
	CFrame = true,
	Position = true,
	Orientation = true,
	Rotation = true,
	WorldPivot = true,
	AssemblyLinearVelocity = true,
	AssemblyAngularVelocity = true,
	WorldCFrame = true,
	WorldPosition = true,
	WorldOrientation = true,
	TimePosition = true,
	PlaybackLoudness = true,
	Health = true,
	MoveDirection = true,
	FloorMaterial = true,
	AbsolutePosition = true,
	AbsoluteSize = true,
	AbsoluteRotation = true,
}

const function SameTags(A: { string }, B: { string }): boolean
	const Count = #A
	if Count ~= #B then
		return false
	end
	if Count == 0 then
		return true
	end
	local Ordered = true
	for Index = 1, Count do
		if A[Index] ~= B[Index] then
			Ordered = false
			break
		end
	end
	if Ordered then
		return true
	end
	const Set: { [string]: boolean } = {}
	for Index = 1, Count do
		Set[A[Index]] = true
	end
	for Index = 1, Count do
		if not Set[B[Index]] then
			return false
		end
	end
	return true
end

const function Each(InstancesLocal: { Instance }, Action: (instance: Instance) -> ()): (boolean, string?)
	if #InstancesLocal == 0 then
		return false, ExplorerTypes.GONE
	end
	local Failed = 0
	local Why: string? = nil
	for _, InstanceLocal in InstancesLocal do
		const Succeeded, Problem = pcall(Action, InstanceLocal)
		if not Succeeded then
			Failed += 1
			Why = Why or tostring(Problem)
		end
	end
	if Failed == 0 then
		return true, nil
	elseif Failed == #InstancesLocal then
		return false, Why
	end
	return false, `{Failed} of {#InstancesLocal} writes failed: {Why}`
end

--- @ignore
type PollEntry = {
	Id: string,
	Target: Instance,
	Changed: (name: string?) -> (),
	Clear: () -> (),
	Stop: () -> (),
	PollNames: { string },
	PollSet: { [string]: boolean },
	Last: { [string]: any },
	Tags: { string },
}

--[[
Creates a live `PropertyAdapter` over Instances resolved via `options.Instance`. Reflects properties via
`ReflectionService` (`reflect`), wires `Changed` / `AttributeChanged` / `Destroying` listeners, polls silent
properties and tags up to `watchLimit` (default `WATCH_LIMIT = 20`) with FIFO promotion, and supports
property, attribute, and tag edits (enforcing `canEdit`, `locked`, `writable`, and reflected `readOnly` rules
on default write handlers unless overridden by custom write callbacks).
]]
function InstanceProperties.Adapter(OptionsLocal: Options): Adapter
	local ScopeLocal: Interfacer.Scope
	local AdapterLocal: Adapter
	ScopeLocal, AdapterLocal = Interfacer.Scope(function(): Adapter
		const Interval = OptionsLocal.Interval or 1
		const SecurityLocal = OptionsLocal.Security
		local Alive = true

		const function Resolve(Ids: { string }): { Instance }
			const Out: { Instance } = {}
			for _, Id in Ids do
				const InstanceLocal = OptionsLocal.Instance(Id)
				if InstanceLocal ~= nil then
					table.insert(Out, InstanceLocal)
				end
			end
			return Out
		end

		const Fresh: { [string]: Instance | false } = {}
		const function FreshOf(ClassNameLocal: string): Instance?
			local Made = Fresh[ClassNameLocal]
			if Made == nil then
				local Succeeded = false
				local InstanceLocal: any = nil
				if (Instance :: any) ~= nil then
					Succeeded, InstanceLocal = pcall(Instance.new, ClassNameLocal :: any)
				end
				const Built: Instance | false = if Succeeded
						and Interfacer.Compat.TypeOf(InstanceLocal) == "Instance"
					then InstanceLocal
					else false
				Fresh[ClassNameLocal] = Built
				Made = Built
			end
			return Made or nil
		end

		const function Properties(Id: string): { PropertyInfo }
			const InstanceLocal = OptionsLocal.Instance(Id)
			if InstanceLocal == nil then
				return {}
			end
			const OkClass, ClassNameLocal = pcall(ReadProp, InstanceLocal, "ClassName")
			if not OkClass or type(ClassNameLocal) ~= "string" then
				return {}
			end
			const List = InstanceProperties.Reflect(ClassNameLocal, SecurityLocal, InstanceLocal)
			const Rule = OptionsLocal.Writable
			local Whole: string? = nil
			if OptionsLocal.Locked ~= nil then
				const Succeeded, Why = pcall(OptionsLocal.Locked, InstanceLocal)
				if not Succeeded then
					Whole = WRITE_GUARD_FAILED
				elseif type(Why) == "string" then
					Whole = Why
				end
			end
			if Rule == nil and Whole == nil then
				return List
			end
			const Out: { PropertyInfo } = {}
			for _, Info in List do
				if Info.ReadOnly == nil then
					local Succeeded, Why = true, Whole
					if Why == nil and Rule ~= nil then
						Succeeded, Why = pcall(Rule, InstanceLocal, Info)
					end
					const Reason = if not Succeeded
						then WRITE_GUARD_FAILED
						elseif type(Why) == "string" then Why
						else nil
					if Reason ~= nil then
						const ChangedLocal = table.clone(Info)
						ChangedLocal.ReadOnly = Reason
						table.insert(Out, ChangedLocal)
						continue
					end
				end
				table.insert(Out, Info)
			end
			return Out
		end

		const function Get(Id: string, NameLocal: string): any
			const InstanceLocal = OptionsLocal.Instance(Id)
			if InstanceLocal == nil then
				return nil
			end
			const Succeeded, ValueLocal = pcall(ReadProp, InstanceLocal, NameLocal)
			return if Succeeded then ValueLocal else nil
		end

		--- @ignore
		type QueuedWatch = {
			Cancelled: boolean,
			Slot: number,
			Promote: (() -> boolean)?,
		}
		const RawLimit = OptionsLocal.WatchLimit
		const WatchLimit = if type(RawLimit) == "number" and math.isfinite(RawLimit)
			then math.max(0, math.floor(RawLimit))
			else InstanceProperties.WATCH_LIMIT
		const PolledEntries: { [PollEntry]: boolean } = {}
		local PolledCount = 0
		const WaitQueue: { [number]: QueuedWatch } = {}
		local WaitHead = 1
		local WaitTail = 0
		const PollSlot = Interfacer.Clock.Slot()
		const WatchStops: { [() -> ()]: boolean } = {}

		const function EncodePoll(ValueLocal: any): any
			return if ValueLocal == nil then NIL_SENTINEL else ValueLocal
		end

		const function DecodePoll(Stored: any): any
			return if Stored == NIL_SENTINEL then nil else Stored
		end

		local PromoteNext: () -> ()
		const function EvictPoll(Entry: PollEntry)
			if not PolledEntries[Entry] then
				return
			end
			PolledEntries[Entry] = nil
			PolledCount = math.max(0, PolledCount - 1)
			Entry.Clear()
			PromoteNext()
			if PolledCount <= 0 then
				PolledCount = 0
				PollSlot.Cancel()
			end
		end

		const PollScratch: { PollEntry } = {}
		local SchedulePoll: () -> ()
		const function RunPoll()
			if not Alive or PolledCount <= 0 then
				return
			end
			local CountLocal = 0
			for Entry in PolledEntries do
				CountLocal += 1
				PollScratch[CountLocal] = Entry
			end
			for Index = 1, CountLocal do
				const Entry = PollScratch[Index]
				PollScratch[Index] = nil :: any
				if not Alive or not PolledEntries[Entry] then
					continue
				end
				if OptionsLocal.Instance(Entry.Id) ~= Entry.Target then
					Entry.Stop()
					continue
				end
				const Target = Entry.Target
				const PollNames = Entry.PollNames
				for Cursor = 1, #PollNames do
					if not Alive or not PolledEntries[Entry] then
						break
					end
					const NameLocal = PollNames[Cursor]
					const OkRead, Val = pcall(ReadProp, Target, NameLocal)
					const Now = if OkRead then Val else nil
					const Before = DecodePoll(Entry.Last[NameLocal])
					if not ValueTypes.Equal(Now, Before) then
						Entry.Last[NameLocal] = EncodePoll(Now)
						const _okChanged = pcall(Entry.Changed, NameLocal)
					end
				end
				if not Alive or not PolledEntries[Entry] then
					continue
				end
				const OkTags, Current = pcall(ReadTags, Target)
				if OkTags and not SameTags(Current, Entry.Tags) then
					Entry.Tags = Current
					const _okChanged = pcall(Entry.Changed, ExplorerTypes.TAGS)
				end
			end
			if Alive and PolledCount > 0 then
				SchedulePoll()
			end
		end

		function SchedulePoll()
			if not Alive or PolledCount <= 0 or PollSlot.Active() then
				return
			end
			PollSlot.Delay(Interval, RunPoll)
		end

		const function CompactWaitHead()
			while WaitHead <= WaitTail and WaitQueue[WaitHead] == nil do
				WaitHead += 1
			end
			if WaitHead > WaitTail then
				table.clear(WaitQueue)
				WaitHead = 1
				WaitTail = 0
			end
		end

		function PromoteNext()
			while Alive and PolledCount < WatchLimit and WaitHead <= WaitTail do
				const Candidate: QueuedWatch? = WaitQueue[WaitHead]
				WaitQueue[WaitHead] = nil
				WaitHead += 1
				if Candidate ~= nil and not Candidate.Cancelled then
					const Promote = Candidate.Promote
					Candidate.Promote = nil
					if Promote ~= nil then
						Promote()
					end
				end
			end
			CompactWaitHead()
		end

		const function Watch(Id: string, ChangedLocal: (name: string?) -> ()): () -> ()
			const InstanceLocal = OptionsLocal.Instance(Id)
			if InstanceLocal == nil or not Alive then
				return function() end
			end
			local PollEntryLocal: PollEntry? = nil
			const function Notify(PropName: string)
				if PollEntryLocal ~= nil and PollEntryLocal.PollSet[PropName] then
					PollEntryLocal.Last[PropName] = EncodePoll(Get(Id, PropName))
				end
				ChangedLocal(PropName)
			end
			const OkValueBase, IsValueBase = pcall(IsValueBaseInstance, InstanceLocal)
			const ValueObject = OkValueBase and IsValueBase == true
			const Connections: { RBXScriptConnection } = {}
			const OkChanged, ChangedConn = pcall(function(): RBXScriptConnection
				return InstanceLocal.Changed:Connect(function(NameLocal: any)
					Notify(if ValueObject or type(NameLocal) ~= "string" then "Value" else NameLocal)
				end)
			end)
			if OkChanged and ChangedConn ~= nil then
				table.insert(Connections, ChangedConn)
			end
			const OkAttr, AttrConn = pcall(function(): RBXScriptConnection
				return InstanceLocal.AttributeChanged:Connect(function()
					ChangedLocal(ExplorerTypes.ATTRIBUTES)
				end)
			end)
			if OkAttr and AttrConn ~= nil then
				table.insert(Connections, AttrConn)
			end
			if ValueObject then
				for _, PropName in { "Name", "Parent", "Archivable" } do
					const OkPropConn, PropConn = pcall(function(): RBXScriptConnection
						return InstanceLocal:GetPropertyChangedSignal(PropName :: any):Connect(function()
							Notify(PropName)
						end)
					end)
					if OkPropConn and PropConn ~= nil then
						table.insert(Connections, PropConn)
					end
				end
			end
			if #Connections == 0 and not pcall(ReadProp, InstanceLocal, "ClassName") then
				return function() end
			end

			local Stopped = false
			local Queued: QueuedWatch? = nil
			const function Stop()
				if Stopped then
					return
				end
				Stopped = true
				WatchStops[Stop] = nil
				if Queued ~= nil then
					const Entry = Queued
					Queued = nil
					Entry.Cancelled = true
					Entry.Promote = nil
					if WaitQueue[Entry.Slot] == Entry then
						WaitQueue[Entry.Slot] = nil
					end
					CompactWaitHead()
				end
				for _, Connection in Connections do
					Connection:Disconnect()
				end
				if PollEntryLocal ~= nil then
					EvictPoll(PollEntryLocal)
				end
			end

			const function StartPolling()
				if PollEntryLocal ~= nil then
					return
				end
				const OkClass, ClassNameLocal = pcall(ReadProp, InstanceLocal, "ClassName")
				const List = if OkClass and type(ClassNameLocal) == "string"
					then InstanceProperties.Reflect(ClassNameLocal, SecurityLocal, InstanceLocal)
					else {}
				const PollNames: { string } = {}
				const PollSet: { [string]: boolean } = {}
				const Last: { [string]: any } = {}
				for _, Info in List do
					if SILENT[Info.Name] then
						table.insert(PollNames, Info.Name)
						PollSet[Info.Name] = true
						Last[Info.Name] = EncodePoll(Get(Id, Info.Name))
					end
				end
				const OkTags, InitialTags = pcall(ReadTags, InstanceLocal)
				const Entry: PollEntry = {
					Id = Id,
					Target = InstanceLocal,
					Changed = ChangedLocal,
					Clear = function()
						PollEntryLocal = nil
					end,
					Stop = Stop,
					PollNames = PollNames,
					PollSet = PollSet,
					Last = Last,
					Tags = if OkTags and type(InitialTags) == "table" then InitialTags else {},
				}
				PollEntryLocal = Entry
				PolledEntries[Entry] = true
				PolledCount += 1
				SchedulePoll()
			end

			if PolledCount < WatchLimit then
				StartPolling()
			elseif WatchLimit > 0 then
				WaitTail += 1
				const Slot = WaitTail
				const Entry: QueuedWatch = {
					Cancelled = false,
					Slot = Slot,
					Promote = function(): boolean
						Queued = nil
						if Stopped or not Alive or OptionsLocal.Instance(Id) ~= InstanceLocal then
							Stop()
							return false
						end
						StartPolling()
						return true
					end,
				}
				Queued = Entry
				WaitQueue[Slot] = Entry
			end

			const OkDestroying, DestroyingSignal = pcall(ReadProp, InstanceLocal, "Destroying")
			if not Stopped and OkDestroying and DestroyingSignal ~= nil then
				const HasOnce = type((DestroyingSignal :: any).Once) == "function"
				const OkOnce, Conn = pcall(function()
					return if HasOnce
						then (DestroyingSignal :: any):Once(Stop)
						else (DestroyingSignal :: any):Connect(Stop)
				end)
				if OkOnce and Conn ~= nil then
					if Stopped then
						Conn:Disconnect()
					else
						table.insert(Connections, Conn)
					end
				end
			end
			if not Stopped then
				WatchStops[Stop] = true
			end
			return Stop
		end

		const function CheckWriteAccess(InstancesLocal: { Instance }): string?
			const CanEdit = OptionsLocal.CanEdit
			if CanEdit ~= nil then
				const OkCanEdit, Allowed = pcall(Interfacer.Raw, CanEdit)
				if not OkCanEdit or not Allowed then
					return EDITING_DISABLED
				end
			end
			const Locked = OptionsLocal.Locked
			if Locked ~= nil then
				for _, InstanceLocal in InstancesLocal do
					const Succeeded, Why = pcall(Locked, InstanceLocal)
					if not Succeeded then
						return WRITE_GUARD_FAILED
					elseif type(Why) == "string" then
						return Why
					end
				end
			end
			return nil
		end

		const function CheckPropertyWritable(InstancesLocal: { Instance }, NameLocal: string): string?
			const Rule = OptionsLocal.Writable
			const ByClass: { [string]: { Info: PropertyInfo?, HasMetadata: boolean } } = {}
			for _, InstanceLocal in InstancesLocal do
				const OkClass, ClassNameLocal = pcall(ReadProp, InstanceLocal, "ClassName")
				local Info: PropertyInfo? = nil
				local HasMetadata = false
				if OkClass and type(ClassNameLocal) == "string" then
					const Cached = ByClass[ClassNameLocal]
					if Cached == nil then
						const List = InstanceProperties.Reflect(ClassNameLocal, SecurityLocal, InstanceLocal)
						HasMetadata = #List > 0
						Info = GetPropertyMap(List)[NameLocal]
						ByClass[ClassNameLocal] = { Info = Info, HasMetadata = HasMetadata }
					else
						Info = Cached.Info
						HasMetadata = Cached.HasMetadata
					end
				end
				if Info ~= nil and Info.ReadOnly ~= nil then
					return Info.ReadOnly
				elseif Info == nil and HasMetadata then
					return READ_ONLY
				end
				if Rule ~= nil then
					local TargetInfo: PropertyInfo
					if Info ~= nil then
						TargetInfo = Info
					else
						const OkVal, Val = pcall(ReadProp, InstanceLocal, NameLocal)
						const FallbackType: ValueType = if OkVal then ValueTypes.TypeOf(Val) else { Kind = "unknown" }
						TargetInfo = {
							Name = NameLocal,
							Type = FallbackType,
						} :: PropertyInfo
					end
					const Succeeded, Why = pcall(Rule, InstanceLocal, TargetInfo)
					if not Succeeded then
						return WRITE_GUARD_FAILED
					elseif type(Why) == "string" then
						return Why
					end
				end
			end
			return nil
		end

		const function SetProp(Ids: { string }, NameLocal: string, ValueLocal: any): (boolean, string?)
			const InstancesLocal = Resolve(Ids)
			if #InstancesLocal == 0 then
				return false, ExplorerTypes.GONE
			end
			const Custom = OptionsLocal.Set
			if Custom ~= nil then
				return Custom(InstancesLocal, NameLocal, ValueLocal)
			end
			const AccessDenied = CheckWriteAccess(InstancesLocal)
			if AccessDenied ~= nil then
				return false, AccessDenied
			end
			if string.lower(NameLocal) == "parent" then
				return false, InstanceProperties.PARENT
			end
			const PropDenied = CheckPropertyWritable(InstancesLocal, NameLocal)
			if PropDenied ~= nil then
				return false, PropDenied
			end
			return Each(InstancesLocal, function(InstanceLocal: Instance)
				(InstanceLocal :: any)[NameLocal] = ValueLocal
			end)
		end

		local Built: Adapter? = nil
		Interfacer.Cleanup(function()
			if not Alive then
				return
			end
			Alive = false
			if Built then
				ActiveAdapters[Built] = nil
			end
			PollSlot.Cancel()
			table.clear(WaitQueue)
			WaitHead = 1
			WaitTail = 0
			for Stop in table.clone(WatchStops) do
				Stop()
			end
			table.clear(WatchStops)
			table.clear(PolledEntries)
			PolledCount = 0
			for _, Made in Fresh do
				if Made then
					pcall(Made.Destroy, Made)
				end
			end
			table.clear(Fresh)
		end)

		const function WriteInstances(
			Ids: { string },
			Custom: ((instances: { Instance }, ...any) -> (boolean, string?))?,
			Apply: (Instance) -> (),
			...: any
		): (boolean, string?)
			const InstancesLocal = Resolve(Ids)
			if #InstancesLocal == 0 then
				return false, ExplorerTypes.GONE
			end
			if Custom ~= nil then
				return Custom(InstancesLocal, ...)
			end
			const AccessDenied = CheckWriteAccess(InstancesLocal)
			if AccessDenied ~= nil then
				return false, AccessDenied
			end
			return Each(InstancesLocal, Apply)
		end

		const Result: Adapter = {
			Properties = Properties,
			Get = Get,
			Watch = Watch,
			Set = SetProp,
			Default = function(Id: string, NameLocal: string): (boolean, any)
				const InstanceLocal = OptionsLocal.Instance(Id)
				if InstanceLocal == nil or string.lower(NameLocal) == "parent" or NameLocal == "Name" then
					return false, nil
				end
				const OkClass, ClassNameLocal = pcall(ReadProp, InstanceLocal, "ClassName")
				if not OkClass or type(ClassNameLocal) ~= "string" then
					return false, nil
				end
				const Made = FreshOf(ClassNameLocal)
				if Made == nil then
					return false, nil
				end
				const Succeeded, ValueLocal = pcall(ReadProp, Made, NameLocal)
				return Succeeded, if Succeeded then ValueLocal else nil
			end,
			Fallback = function(Id: string, NameLocal: string): any
				if NameLocal == "CustomPhysicalProperties" then
					return Get(Id, "CurrentPhysicalProperties")
				end
				return nil
			end,
			Attributes = function(Id: string): { [string]: any }
				const InstanceLocal = OptionsLocal.Instance(Id)
				if InstanceLocal == nil then
					return {}
				end
				const Succeeded, Attrs = pcall(ReadAttributes, InstanceLocal)
				return if Succeeded and type(Attrs) == "table" then Attrs else {}
			end,
			SetAttribute = function(Ids: { string }, NameLocal: string, ValueLocal: any): (boolean, string?)
				return WriteInstances(Ids, OptionsLocal.SetAttribute :: any, function(InstanceLocal: Instance)
					InstanceLocal:SetAttribute(NameLocal, ValueLocal)
				end, NameLocal, ValueLocal)
			end,
			RenameAttribute = function(Ids: { string }, From: string, To: string): (boolean, string?)
				const InstancesLocal = Resolve(Ids)
				if #InstancesLocal == 0 then
					return false, ExplorerTypes.GONE
				end
				const NameProblem = ExplorerTypes.ValidateAttributeName(To)
				if NameProblem ~= nil then
					return false, NameProblem
				end
				if From == To then
					return true, nil
				end
				const Custom = OptionsLocal.RenameAttribute
				if Custom ~= nil then
					return Custom(InstancesLocal, From, To)
				end
				const AccessDenied = CheckWriteAccess(InstancesLocal)
				if AccessDenied ~= nil then
					return false, AccessDenied
				end
				local FoundAny = false
				for _, InstanceLocal in InstancesLocal do
					const OkFrom, FromValue = pcall(ReadAttribute, InstanceLocal, From)
					if not OkFrom then
						return false, tostring(FromValue)
					end
					if FromValue ~= nil then
						FoundAny = true
					end
					const OkTo, ToValue = pcall(ReadAttribute, InstanceLocal, To)
					if not OkTo then
						return false, tostring(ToValue)
					end
					if ToValue ~= nil then
						return false, "Attribute already exists"
					end
				end
				if not FoundAny then
					return false, `Attribute '{From}' does not exist`
				end
				return Each(InstancesLocal, function(InstanceLocal: Instance)
					const ValueLocal = InstanceLocal:GetAttribute(From)
					if ValueLocal == nil then
						return
					end
					InstanceLocal:SetAttribute(To, ValueLocal)
					InstanceLocal:SetAttribute(From, nil)
				end)
			end,
			Tags = function(Id: string): { string }
				const InstanceLocal = OptionsLocal.Instance(Id)
				if InstanceLocal == nil then
					return {}
				end
				const Succeeded, List = pcall(ReadTags, InstanceLocal)
				return if Succeeded and type(List) == "table" then List else {}
			end,
			AddTag = function(Ids: { string }, Tag: string): (boolean, string?)
				return WriteInstances(Ids, OptionsLocal.AddTag :: any, function(InstanceLocal: Instance)
					InstanceLocal:AddTag(Tag)
				end, Tag)
			end,
			RemoveTag = function(Ids: { string }, Tag: string): (boolean, string?)
				return WriteInstances(Ids, OptionsLocal.RemoveTag :: any, function(InstanceLocal: Instance)
					InstanceLocal:RemoveTag(Tag)
				end, Tag)
			end,
			Resolve = OptionsLocal.Instance,
			Describe = function(ValueLocal: any): string
				if Interfacer.Compat.TypeOf(ValueLocal) ~= "Instance" then
					return tostring(ValueLocal)
				end
				const InstanceLocal: Instance = ValueLocal
				const Custom = OptionsLocal.Describe
				if Custom ~= nil then
					const Succeeded, Text = pcall(Custom, InstanceLocal)
					if Succeeded and type(Text) == "string" then
						return Text
					end
				end
				const OkName, FullName = pcall(ReadFullName, InstanceLocal)
				return if OkName and type(FullName) == "string" then FullName else "?"
			end,
			Label = function(Id: string): (string, string?)
				const InstanceLocal = OptionsLocal.Instance(Id)
				if InstanceLocal == nil then
					return Id, nil
				end
				const OkName, NameLocal = pcall(ReadProp, InstanceLocal, "Name")
				const OkClass, ClassNameLocal = pcall(ReadProp, InstanceLocal, "ClassName")
				return if OkName and type(NameLocal) == "string" then NameLocal else Id,
					if OkClass and type(ClassNameLocal) == "string" then ClassNameLocal else nil
			end,
			CanEdit = OptionsLocal.CanEdit,
			Destroy = function(_self: any)
				ScopeLocal:Destroy()
			end,
		}
		table.freeze(Result)
		Built = Result
		ActiveAdapters[Result] = {
			WaitQueueState = function(): (number, number, number)
				local Entries = 0
				for _ in WaitQueue do
					Entries += 1
				end
				return Entries, WaitHead, WaitTail
			end,
		}
		return Result
	end)
	return AdapterLocal
end

Testing.Register("InstanceProperties", {
	Reset = function()
		table.clear(ReflectCache)
		table.clear(ReadableCache)
		table.clear(ReflectByNameCache)
		table.clear(ActiveAdapters)
		MockReflectionService = nil
		MockSecurity = nil
		LastCaps = nil
		LastCapsKey = nil
		PrevCaps = nil
		PrevCapsKey = nil
	end,
	SetEnv = function(ReflectionSvc: any?, SecurityLocal: any?)
		MockReflectionService = ReflectionSvc
		MockSecurity = SecurityLocal
	end,
	WaitQueueState = function(AdapterLocal: Adapter): (number, number, number)
		const Entry = ActiveAdapters[AdapterLocal]
		if Entry ~= nil then
			return Entry.WaitQueueState()
		end
		return 0, 1, 0
	end,
})

return table.freeze(InstanceProperties)
