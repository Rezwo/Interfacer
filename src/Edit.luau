--!strict
--!optimize 2
--[[
Declarative Roblox instance creation (`new`), hydration (`edit`), root mounting (`mount`), per-class `Defaults`,
global `Flags`, `Find` selectors, and component prop helpers (`own`, `prop`, `split`, `splitOwn`, `takeChildren`,
`merge`).
]]

const Bind = require("./Bind")
const Compat = require("./Compat")
const Flags = require("./Flags")
const Graph = require("./Graph")
const Type = require("./Type")

const IS_ROBLOX, Color3, Enum, Vector3 = Compat.IsRoblox, Compat.Color3, Compat.Enum, Compat.Vector3
const CompatTypeof, Task, Warn = Compat.TypeOf, Compat.Task, Compat.Warn
const Dispose, Effect, GetOwner = Graph.Dispose, Graph.Effect, Graph.GetOwner
const Cleanup, BindContext, IsNode, Untrack = Graph.Cleanup, Graph.BindContext, Graph.IsNode, Graph.Untrack
const Gi = Graph._internal
const Get, Isolate, Suspend, Snapshot, Restore, KindOf =
	Gi.Node.Get, Gi.Isolate, Gi.Suspend, Gi.Snapshot, Gi.Restore, Gi.KindOf
const NewNode: (init: any, equals: any?) -> Graph.Node<any> = Gi.New
const BindFrom, BindTo, BindToFn, ReleaseBinding = Bind.From, Bind.To, Bind.ToFn, Bind.Release
const AttachToBinding, IsModel, OnChanged, OnTagChanged = Bind.Attach, Bind.IsModel, Bind.OnChanged, Bind.OnTagChanged
const SetAttribute, SetProperty = Bind.SetAttribute, Bind.SetProperty

-- Defaults & Find -----------------------------------------------------------------------------------------------------

const function BuildDefaults(): { [string]: { [string]: unknown } }
	if Color3 == nil or Enum == nil or Vector3 == nil then
		return {}
	end
	const WHITE, BLACK = Color3.new(1, 1, 1), Color3.new(0, 0, 0)
	const Gui: { [string]: unknown } = { BackgroundColor3 = WHITE, BorderColor3 = BLACK, BorderSizePixel = 0 }
	const Txt = table.clone(Gui)
	Txt.Font, Txt.Text, Txt.TextColor3 = Enum.Font.SourceSans, "", BLACK
	const Out: { [string]: { [string]: unknown } } = {
		Part = { Material = Enum.Material.SmoothPlastic, Size = Vector3.new(1, 1, 1), Anchored = true },
	}
	const Groups: { { any } } = {
		{
			{ "BillboardGui", "ScreenGui", "SurfaceGui" },
			{ ResetOnSpawn = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling },
		},
		{ { "Frame", "ImageButton", "ImageLabel", "VideoFrame", "ViewportFrame", "ScrollingFrame" }, Gui },
		{ { "TextBox", "TextButton", "TextLabel" }, Txt },
		{
			{ "UIListLayout", "UIGridLayout", "UITableLayout", "UIPageLayout" },
			{ SortOrder = Enum.SortOrder.LayoutOrder },
		},
	}
	for _, GLocal in Groups do
		for _, Count in GLocal[1] do
			Out[Count] = table.clone(GLocal[2])
		end
	end
	Out.SurfaceGui.PixelsPerStud, Out.SurfaceGui.SizingMode = 50, Enum.SurfaceGuiSizingMode.PixelsPerStud
	Out.ImageButton.AutoButtonColor, Out.ScrollingFrame.ScrollBarImageColor3 = false, BLACK
	Out.TextBox.ClearTextOnFocus, Out.TextButton.AutoButtonColor = false, false
	return Out
end

--[[
Mutable table of per-class default properties applied by
[`Interfacer.New`](https://flux.kohl.gg/guide/roblox/creation#the-flux-new-function).
]]
const Defaults: { [string]: { [string]: unknown } } = BuildDefaults()
const FIND_SYMBOL: any, RawGame: any = table.freeze({ Type = "Symbol" }), game
const PROP_DEFAULT: any = table.freeze({ Type = "PropDefault" })
const DIRECTIVE_SYMBOL: any = table.freeze({ Type = "Directive" })
const DIR_ATTR, DIR_ATTR_MAP, DIR_TAG, DIR_TAG_NAMED, DIR_CHANGED, DIR_CHANGED_MAP, DIR_REF, DIR_CLEAN =
	1, 2, 3, 4, 5, 6, 7, 8
const EMPTY_CLEAN_DIR: any = table.freeze({ DIRECTIVE_SYMBOL, DIR_CLEAN, nil })

const function MakeSelector(FindLocal: any): any
	const Callback = if type(FindLocal) ~= "string"
		then FindLocal
		elseif IS_ROBLOX then RawGame[FindLocal]
		else function(TargetInstance: any, Q: string): any
			return TargetInstance[FindLocal](TargetInstance, Q)
		end
	return function(QueryLocal: string)
		return function(PropsLocal: Type.Map<any>)
			return { FIND_SYMBOL, Callback, PropsLocal, QueryLocal }
		end
	end
end
const function Push<T>(List: { T }?, Value: T): { T }
	const Out = List or {}
	Out[#Out + 1] = Value
	return Out
end
const function IsDefaultSpec(S: any): boolean
	return type(S) == "table" and rawget(S, 1) == PROP_DEFAULT
end
const function IsKeyList(GLocal: { [any]: any }): boolean
	return GLocal[1] ~= nil and GLocal[1] ~= true and not IsDefaultSpec(GLocal[1])
end
const function IsFiniteInt(Key: any): boolean
	return type(Key) == "number" and Key == math.floor(Key) and math.abs(Key) ~= math.huge
end
const function RawAddTag(TargetInstance: Instance, TagLocal: string)
	TargetInstance:AddTag(TagLocal)
end
const function RawRemoveTag(TargetInstance: Instance, TagLocal: string)
	TargetInstance:RemoveTag(TagLocal)
end
const function IsPlainTbl(Value: any): boolean
	return type(Value) == "table" and getmetatable(Value) == nil and not table.isfrozen(Value)
end
--- @ignore
type Fallback<Name> = index<Type.Editable & { [string]: Instance }, Name>

--[[
Result type returned by `Interfacer.Find` selectors when placed as children inside `Interfacer.Edit`.
]]
export type Selection = { read __fluxSelection: true }

--[[
Class-matched `Interfacer.Find` selector accepting typed properties for `className`.
]]
export type ClassSelector = <T>(
	className: T | keyof<Type.Editable>
) -> (properties: Type.Properties<Fallback<T>>) -> Selection

--[[
Name, path, or query `Interfacer.Find` selector returning a property-table applier.
]]
export type QuerySelector = (query: string) -> ({ read [string | number]: any }) -> Selection

--[[
Zero-argument parent `Interfacer.Find` selector (`Find.Parent() { ... }`).
]]
export type ParentSelector = () -> ({ read [string | number]: any }) -> Selection

const function ResolveFind(
	Applied: { any },
	TargetInstance: Instance,
	Apply: (Instance, Type.Map<any>, ...any) -> ...any
)
	const Q, Res, PropsLocal = Applied[4], Applied[2](TargetInstance, Applied[4]), Applied[3]
	const Kind, Who = KindOf(Res), if Q == nil then "a Find selector" else `query "{Q}"`
	if Kind == "Instance" then
		Apply(Res, PropsLocal)
	elseif Kind == "table" then
		for _, Item in Res do
			if KindOf(Item) == "Instance" then
				Apply(Item, PropsLocal)
			else
				Warn(`[Interfacer] Instance expected for {Who}, got {CompatTypeof(Item)}`)
			end
		end
	else
		Warn(`[Interfacer] Instance expected for {Who}, got {CompatTypeof(Res)}`)
	end
end

--[[
Instance selectors (`Child`, `Descendant`, `Ancestor`, `Path`, `Query`) for hydrating trees inside
[`Interfacer.Edit`](https://flux.kohl.gg/guide/roblox/hydration).
]]
const Find = table.freeze({
	--[[
	Selects the first ancestor named `name` via
	[`Instance:FindFirstAncestor`](https://create.roblox.com/docs/reference/engine/classes/Instance#FindFirstAncestor)
	and applies the property table to it.
	]]
	Ancestor = MakeSelector("FindFirstAncestor") :: QuerySelector,
	--[[
	Selects the first ancestor of class `className` via
	[`Instance:FindFirstAncestorOfClass`](https://create.roblox.com/docs/reference/engine/classes/Instance#FindFirstAncestorOfClass)
	and applies the property table to it.
	]]
	AncestorClass = MakeSelector("FindFirstAncestorOfClass") :: ClassSelector,
	--[[
	Selects the first ancestor matching `IsA(className)` via
	[`Instance:FindFirstAncestorWhichIsA`](https://create.roblox.com/docs/reference/engine/classes/Instance#FindFirstAncestorWhichIsA)
	and applies the property table to it.
	]]
	AncestorIsA = MakeSelector("FindFirstAncestorWhichIsA") :: ClassSelector,
	--[[
	Selects the first direct child named `name` via
	[`Instance:FindFirstChild`](https://create.roblox.com/docs/reference/engine/classes/Instance#FindFirstChild)
	and applies the property table to it.
	]]
	Child = MakeSelector("FindFirstChild") :: QuerySelector,
	--[[
	Selects the first direct child of class `className` via
	[`Instance:FindFirstChildOfClass`](https://create.roblox.com/docs/reference/engine/classes/Instance#FindFirstChildOfClass)
	and applies the property table to it.
	]]
	ChildClass = MakeSelector("FindFirstChildOfClass") :: ClassSelector,
	--[[
	Selects the first direct child matching `IsA(className)` via
	[`Instance:FindFirstChildWhichIsA`](https://create.roblox.com/docs/reference/engine/classes/Instance#FindFirstChildWhichIsA)
	and applies the property table to it.
	]]
	ChildIsA = MakeSelector("FindFirstChildWhichIsA") :: ClassSelector,
	--[[
	Selects the first descendant named `name` via `Instance:FindFirstChild(name, true)` and applies the property table
	to it.
	]]
	Descendant = MakeSelector(function(Index: Instance, Count: string): Instance?
		return Index:FindFirstChild(Count, true)
	end) :: QuerySelector,
	--[[
	Selects the target's [`Instance.Parent`](https://create.roblox.com/docs/reference/engine/classes/Instance#Parent)
	and applies the property table to it (`Find.Parent() { ... }`).
	]]
	Parent = MakeSelector(function(Index: Instance): Instance?
		return Index.Parent
	end) :: ParentSelector,
	--[[
	Walks a `.`-separated child path from the target (`Parent` or `^` climbs to `Instance.Parent`) and applies the
	property table to the final [`Instance`](https://create.roblox.com/docs/reference/engine/classes/Instance).
	]]
	Path = MakeSelector(function(TargetInstance: Instance, PathStr: string): Instance?
		local Cur: Instance? = TargetInstance
		for _, Seg in string.split(PathStr, ".") do
			if Seg ~= "" and Cur ~= nil then
				Cur = if Seg == "Parent" or Seg == "^" then Cur.Parent else Cur:FindFirstChild(Seg)
			end
		end
		return Cur
	end) :: QuerySelector,
	--[[
	Selects every descendant matching a Roblox query string via
	[`Instance:QueryDescendants`](https://create.roblox.com/docs/reference/engine/classes/Instance#QueryDescendants)
	and applies the property table to each match.
	]]
	Query = MakeSelector("QueryDescendants") :: QuerySelector,
	--[[
	Selects the first descendant matching a Roblox query string via
	[`Instance:QueryDescendants`](https://create.roblox.com/docs/reference/engine/classes/Instance#QueryDescendants)
	and applies the property table to it.
	]]
	QueryFirst = MakeSelector(function(Index: Instance, Q: string): Instance?
		return Index:QueryDescendants(Q)[1]
	end) :: QuerySelector,
})

-- Split, Own, Prop, Merge, TakeChildren -------------------------------------------------------------------------------

--- @ignore
export type Portal = Bind.Portal
--- @ignore
export type DefaultProp<T> = Type.DefaultProp<T>

--[[
`T` with every property optional.
]]
export type Partial<T> = Type.Partial<T>

--[[
Members of `T` that a `split` group named by `G` receives. Required members stay required; when key names are only
known as `string` (an unannotated array), every member becomes optional.
]]
export type Pick<T, G> = Type.Pick<T, G>

--[[
Members of `T` that no `split` group claimed: properties forwarded to the root instance.
]]
export type Omit<T, G> = Type.Omit<T, G>

const SchemasWithDefaults: { [any]: boolean } = setmetatable({}, { __mode = "k" })
const TakenOrderFrom: { [any]: number } = setmetatable({}, { __mode = "k" })

const function MergeLocal(...: any): any
	const Merged = {}
	for Index = 1, select("#", ...) do
		const Source = select(Index, ...)
		if Source ~= nil then
			if type(Source) ~= "table" then
				error(`Interfacer.Merge expects tables or nil, got {CompatTypeof(Source)}`, 2)
			end
			for Key, Value in Source do
				Merged[Key] = Value
			end
		end
	end
	return table.freeze(Merged)
end
const function Property(...: any): any
	const DLocal = if select("#", ...) > 0 then select(1, ...) else nil
	return if DLocal == nil then true else table.freeze({ PROP_DEFAULT, DLocal })
end
const function OwnLocal(...: { [string]: any }): any
	const Schema = {}
	local HasDefaults = false
	for Index = 1, select("#", ...) do
		const PartLocal: any = select(Index, ...)
		if PartLocal ~= nil then
			if type(PartLocal) ~= "table" then
				error(`Interfacer.Own expected table at argument #{Index}, got {CompatTypeof(PartLocal)}`, 2)
			end
			for Key, Value in PartLocal do
				Schema[Key], HasDefaults = Value, HasDefaults or IsDefaultSpec(Value)
			end
		end
	end
	SchemasWithDefaults[Schema] = HasDefaults
	return table.freeze(Schema)
end
const function ClonePlainDefault(Value: any, Seen: { [any]: any }?): any
	if not IsPlainTbl(Value) then
		return Value
	elseif Seen and Seen[Value] ~= nil then
		return Seen[Value]
	end
	const Copy = table.clone(Value)
	local NamespaceValue = Seen
	if NamespaceValue then
		NamespaceValue[Value] = Copy
	end
	for Key, Sv in Copy do
		if IsPlainTbl(Sv) then
			NamespaceValue = NamespaceValue or { [Value] = Copy }
			Copy[Key] = ClonePlainDefault(Sv, NamespaceValue)
		end
	end
	return Copy
end
const function ApplyDefaults(Target: { [any]: any }, Schema: { [any]: any }, Owners: { [any]: number }?, Idx: number?)
	local Has = SchemasWithDefaults[Schema]
	if Has == nil then
		Has = false
		for _, Spec in Schema do
			if IsDefaultSpec(Spec) then
				Has = true
				break
			end
		end
		if table.isfrozen(Schema) then
			SchemasWithDefaults[Schema] = Has
		end
	end
	if Has then
		for Key, Spec in Schema do
			if Target[Key] == nil and (Owners == nil or Owners[Key] == Idx) and IsDefaultSpec(Spec) then
				Target[Key] = ClonePlainDefault(rawget(Spec, 2))
			end
		end
	end
end
const function SplitLocal(PropsLocal: any, Keys: any, ...: any): ...any
	const Extra, IsTbl = select("#", ...), type(PropsLocal) == "table"
	if Extra == 0 and Keys == nil then
		if not IsTbl then
			return {}
		elseif getmetatable(PropsLocal) == nil then
			return table.clone(PropsLocal)
		end
		const Out: { [any]: any } = {}
		for Key, Value in PropsLocal do
			Out[Key] = Value
		end
		return Out
	elseif Extra == 0 and type(Keys) == "table" and not IsKeyList(Keys) then
		const OwnLocal, Rest = {}, {}
		if IsTbl then
			for Key, Value in PropsLocal do
				const Destination = if Keys[Key] ~= nil then OwnLocal else Rest
				Destination[Key] = Value
			end
		end
		ApplyDefaults(OwnLocal, Keys, nil, nil)
		return OwnLocal, Rest
	end
	const Groups = table.pack(Keys, ...)
	const CountLocal, Owners: { [any]: number }, IsSchema: { [number]: boolean }, Results: any = Groups.n, {}, {}, {}
	for Index = 1, CountLocal do
		const GLocal = Groups[Index]
		const Kl = type(GLocal) ~= "table" or IsKeyList(GLocal)
		Results[Index], IsSchema[Index] = {}, not Kl
		if type(GLocal) == "table" then
			for Key, Value in GLocal do
				const NameLocal = if Kl then Value else Key
				if Owners[NameLocal] == nil then
					Owners[NameLocal] = Index
				end
			end
		end
	end
	const Rest = {}
	Results[CountLocal + 1] = Rest
	if IsTbl then
		for Key, Value in PropsLocal do
			const O = Owners[Key]
			const Destination = if O ~= nil then Results[O] else Rest
			Destination[Key] = Value
		end
	end
	for Index = 1, CountLocal do
		if IsSchema[Index] then
			ApplyDefaults(Results[Index], Groups[Index], Owners, Index)
		end
	end
	return table.unpack(Results, 1, CountLocal + 1)
end
type SeenSet = { [any]: boolean? }

const function IsTakeableChild(Value: any, Seen: SeenSet?): boolean
	if KindOf(Value) == "Instance" then
		return (Value :: Instance):IsA("GuiObject")
	elseif IsNode(Value) or Bind.IsPortal(Value) then
		return true
	elseif
		type(Value) ~= "table"
		or IsModel(Value)
		or rawget(Value, 1) == FIND_SYMBOL
		or rawget(Value, 1) == DIRECTIVE_SYMBOL
		or (Seen and Seen[Value])
	then
		return false
	end
	const NamespaceValue: SeenSet = Seen or {}
	NamespaceValue[Value] = true
	local Succeeded = false
	for Key, Sv in Value do
		if not IsFiniteInt(Key) or not IsTakeableChild(Sv, NamespaceValue) then
			NamespaceValue[Value] = nil
			return false
		end
		Succeeded = true
	end
	NamespaceValue[Value] = nil
	return Succeeded
end
const function SortedIntKeys(Record: { [any]: any }, Filter: boolean, Rest: { [any]: any }?): { number }
	const Keys: { number } = {}
	local Count, Last, Sorted = 0, -math.huge, true
	for Key, Value in Record do
		if not Filter or (IsFiniteInt(Key) and IsTakeableChild(Value, nil)) then
			Count += 1
			Keys[Count], Sorted, Last = Key, Sorted and Key >= Last, Key
		elseif Rest then
			Rest[Key] = Value
		end
	end
	if Count > 1 and not Sorted then
		table.sort(Keys)
	end
	return Keys
end
const function AppendOrdered(Taken: { any }, ChildLocal: any, OrderFrom: number, Seen: SeenSet?)
	if KindOf(ChildLocal) == "Instance" then
		const Place = #Taken + 1
		Bind.SetAutoOrder(ChildLocal, OrderFrom + Place)
		Taken[Place] = ChildLocal
	elseif IsNode(ChildLocal) or Bind.IsPortal(ChildLocal) then
		Taken[#Taken + 1] = ChildLocal
	elseif not (Seen and Seen[ChildLocal]) then
		const NamespaceValue: SeenSet = Seen or {}
		NamespaceValue[ChildLocal] = true
		for _, Key in SortedIntKeys(ChildLocal, false, nil) do
			AppendOrdered(Taken, ChildLocal[Key], OrderFrom, NamespaceValue)
		end
		NamespaceValue[ChildLocal] = nil
	end
end
const function TakeChildrenLocal(PropsLocal: any, OrderFrom: number?): ({ any }, { [any]: any })
	if PropsLocal == nil then
		return {}, {}
	elseif type(PropsLocal) ~= "table" then
		error(`Interfacer.TakeChildren expects a table or nil, got {CompatTypeof(PropsLocal)}`, 2)
	end
	const Rest: { [any]: any } = {}
	const Keys = SortedIntKeys(PropsLocal, true, Rest)
	const Taken = table.create(#Keys)
	for Place, KeyLocal in Keys do
		if OrderFrom ~= nil then
			AppendOrdered(Taken, PropsLocal[KeyLocal], OrderFrom, nil)
		else
			Taken[Place] = PropsLocal[KeyLocal]
		end
	end
	if OrderFrom ~= nil and #Taken > 0 then
		TakenOrderFrom[Taken] = OrderFrom
	end
	return Taken, Rest
end

-- Tags ----------------------------------------------------------------------------------------------------------------

const WEAK_V: any = table.freeze({ __mode = "v" })
const TagCounts: { [Instance]: { [string]: number } } = setmetatable({}, { __mode = "k" })
const NamedTagClaims: { [Instance]: { [string]: (inst: Instance, strip: boolean) -> () } } = setmetatable(
	{},
	{ __mode = "k" }
)

const function SetTagCount(TargetInstance: Instance, TagLocal: string, On: boolean, Apply: boolean)
	const Counts = TagCounts[TargetInstance]
	const Previous = Counts and Counts[TagLocal]
	if On then
		const CLocal = Counts or {}
		TagCounts[TargetInstance], CLocal[TagLocal] = CLocal, (Previous or 0) + 1
		if Apply and not Previous then
			Isolate(RawAddTag, TargetInstance, TagLocal)
		end
	elseif Previous and Previous > 1 then
		(Counts :: { [string]: number })[TagLocal] = Previous - 1
	else
		if Counts then
			Counts[TagLocal] = nil
			if next(Counts) == nil then
				TagCounts[TargetInstance] = nil
			end
		end
		if Apply then
			Isolate(RawRemoveTag, TargetInstance, TagLocal)
		end
	end
end
const function StripTag(TargetInstance: Instance, TagLocal: string)
	const CLocal = TagCounts[TargetInstance]
	if (not CLocal or not CLocal[TagLocal]) and TargetInstance:HasTag(TagLocal) then
		Isolate(RawRemoveTag, TargetInstance, TagLocal)
	end
end
const function DropClaim(
	TargetInstance: Instance,
	TagLocal: string,
	Expected: ((Instance, boolean) -> ())?,
	Strip: boolean
)
	const Claims = NamedTagClaims[TargetInstance]
	const Rel = Claims and Claims[TagLocal]
	if Rel and (Expected == nil or Rel == Expected) then
		Claims[TagLocal] = nil
		if next(Claims) == nil then
			NamedTagClaims[TargetInstance] = nil
		end
		Rel(TargetInstance, Strip)
	end
end
const function ClaimTag(TargetInstance: Instance, TagLocal: string, Rel: (Instance, boolean) -> (), Clean: { any })
	const Claims = NamedTagClaims[TargetInstance] or {}
	NamedTagClaims[TargetInstance], Claims[TagLocal] = Claims, Rel
	Clean[#Clean + 1] = function()
		DropClaim(TargetInstance, TagLocal, Rel, false)
	end
end
const function HoldStaticTag(TargetInstance: Instance, TagLocal: string, Clean: { any }, Named: boolean)
	SetTagCount(TargetInstance, TagLocal, true, true)
	local Released = false
	const function Rel(Target: Instance, Strip: boolean)
		if not Released then
			Released = true
			SetTagCount(Target, TagLocal, false, Strip)
		end
	end
	if Named then
		ClaimTag(TargetInstance, TagLocal, Rel, Clean)
	else
		Clean[#Clean + 1] = function()
			Rel(TargetInstance, false)
		end
	end
end
const function BindNamedTag(
	TargetInstance: Instance,
	TagLocal: string,
	Val: any,
	Clean: { any },
	SeenTags: { [string]: boolean }?
)
	if SeenTags then
		if SeenTags[TagLocal] then
			return
		end
		SeenTags[TagLocal] = true
	end
	DropClaim(TargetInstance, TagLocal, nil, true)
	const ModelNode: any = if IsModel(Val) then Val[2] else nil
	const Made: Graph.Node<any>? = if ModelNode == nil and type(Val) == "function" then Isolate(NewNode, Val) else nil
	if ModelNode ~= nil then
		Val = ModelNode
	elseif Made ~= nil then
		Val, Clean[#Clean + 1] = Made, Made
	end
	if IsNode(Val) then
		const NodeLocal = Val :: Graph.Node<any>
		const InstRef: { Instance? } = setmetatable({ TargetInstance }, WEAK_V) :: any
		local ActiveLocal, Disposed, DisconnectLocal: (() -> ())? = false, false, nil
		const function Sync(NextOn: boolean, Apply: boolean)
			const Target = InstRef[1]
			if Target == nil then
				return
			end
			if not Disposed and NextOn ~= ActiveLocal then
				ActiveLocal = NextOn
				SetTagCount(Target, TagLocal, NextOn, Apply)
			elseif not Disposed and Apply and not NextOn then
				StripTag(Target, TagLocal)
			end
		end
		Sync(not not NodeLocal:Peek(), true)
		const EffectNode = Isolate(Effect, function()
			Sync(not not Get(NodeLocal), true)
		end)
		Clean[#Clean + 1] = EffectNode
		if ModelNode ~= nil then
			const Initial = TargetInstance:HasTag(TagLocal)
			if Initial then
				Sync(true, false)
			end
			ModelNode:Set(Initial)
			DisconnectLocal = Bind.BindDestroy(
				ModelNode,
				OnTagChanged(TargetInstance, TagLocal, function(H)
					Sync(H, false)
					ModelNode:Set(H)
				end)
			)
			Clean[#Clean + 1] = DisconnectLocal
		end
		ClaimTag(TargetInstance, TagLocal, function(Target: Instance, Strip: boolean)
			if not Disposed then
				Disposed = true
				if DisconnectLocal then
					DisconnectLocal()
				end
				EffectNode:Destroy()
				if Made then
					Made:Destroy()
				end
				if ActiveLocal then
					ActiveLocal = false
					SetTagCount(Target, TagLocal, false, Strip)
				end
			end
		end, Clean)
	elseif Val then
		HoldStaticTag(TargetInstance, TagLocal, Clean, true)
	else
		StripTag(TargetInstance, TagLocal)
	end
end
const function BindTag(TargetInstance: Instance, Val: any, Clean: { any }, SeenTags: { [string]: boolean }?)
	if type(Val) == "string" then
		HoldStaticTag(TargetInstance, Val, Clean, false)
		return
	elseif IsModel(Val) then
		error(
			'Interfacer.Tag does not accept Interfacer.Model; use Interfacer.Tag("TagName", Interfacer.Model(node)) or Interfacer.Tag({ TagName = Interfacer.Model(node) })',
			0
		)
	elseif type(Val) == "function" then
		Val = Isolate(NewNode, Val)
		Clean[#Clean + 1] = Val
	end
	if IsNode(Val) then
		const NodeLocal = Val :: Graph.Node<any>
		const InstRef: { Instance? } = setmetatable({ TargetInstance }, WEAK_V) :: any
		local CurSet: { [string]: boolean }, Disposed = {}, false
		const function DiffTags(NextSet: { [string]: boolean }, Apply: boolean)
			const Target = InstRef[1]
			if Target == nil then
				CurSet = NextSet
				return
			end
			for TLocal in NextSet do
				if not CurSet[TLocal] then
					SetTagCount(Target, TLocal, true, Apply)
				end
			end
			for TLocal in CurSet do
				if not NextSet[TLocal] then
					SetTagCount(Target, TLocal, false, Apply)
				end
			end
			CurSet = NextSet
		end
		const function Update(NewTag: string | { string })
			if Disposed then
				return
			end
			const NextSet: { [string]: boolean } = {}
			if type(NewTag) == "table" then
				for _, TLocal in NewTag do
					if type(TLocal) == "string" then
						NextSet[TLocal] = true
					end
				end
			elseif type(NewTag) == "string" then
				NextSet[NewTag] = true
			end
			DiffTags(NextSet, true)
		end
		Update(NodeLocal:Peek())
		Clean[#Clean + 1] = Isolate(Effect, function()
			Update(Get(NodeLocal))
		end)
		Clean[#Clean + 1] = function()
			if not Disposed then
				Disposed = true
				DiffTags({}, false)
			end
		end
	elseif type(Val) == "table" then
		for Key, Value in Val do
			if type(Key) == "number" then
				BindTag(TargetInstance, Value, Clean, SeenTags)
			elseif type(Key) == "string" then
				BindNamedTag(TargetInstance, Key, Value, Clean, SeenTags)
			end
		end
	end
end

-- Directives ----------------------------------------------------------------------------------------------------------

--- @ignore
type TagNode = setmetatable<
	{ read Get: (unknown) -> unknown, read Peek: (unknown) -> unknown, read __fluxProp: unknown },
	{}
>
--- @ignore
type TagSource = setmetatable<{ read __fluxProp: unknown }, {}>
--- @ignore
type TagAtom = string | TagNode | (() -> unknown)
--- @ignore
type TagValue = boolean? | TagSource | (() -> unknown)
--- @ignore
type TagSpec =
	TagAtom
	| { read [number]: TagAtom }
	| { read [string]: TagValue }
	| { read [number | string]: TagAtom | TagValue }
--- @ignore
type ChangedListener = (value: any) -> ()
--- @ignore
type TagChangedListener = (present: boolean) -> ()
--- @ignore
type AttrFn =
	((instance: Instance, name: string) -> Graph.Node<any>)
	& ((name: string, value: any) -> Type.Directive)
	& ((attrs: { read [string]: any }) -> Type.Directive)
--- @ignore
type TagFn =
	((instance: Instance, tag: string) -> Graph.Node<boolean>)
	& ((name: string, value: TagValue) -> Type.Directive)
	& ((tags: TagSpec) -> Type.Directive)
--- @ignore
type ChangedMapFn =
	((name: string, listener: ChangedListener) -> Type.Directive)
	& ((listeners: { read [string]: ChangedListener }) -> Type.Directive)
--- @ignore
type TagChangedMapFn =
	((tag: string, listener: TagChangedListener) -> Type.Directive)
	& ((listeners: { read [string]: TagChangedListener }) -> Type.Directive)
--- @ignore
type Changed = setmetatable<
	{
		read Attribute: ChangedMapFn,
		read Tag: TagChangedMapFn,
	},
	{
		__call: ((self: any, property: string, listener: ChangedListener) -> Type.Directive)
			& ((self: any, listeners: { read [string]: ChangedListener }) -> Type.Directive),
	}
>
--- @ignore
type RefState = {
	read Set: (unknown, never, boolean?) -> unknown,
	read Get: (unknown) -> Instance?,
}
--- @ignore
type RefFn = (target: RefState | ((instance: any) -> ...any)) -> Type.Directive
--- @ignore
type CleanFn = (...Graph.Cleanable?) -> Type.Directive

const function Attribute(ALocal: any, BLocal: any): any
	if KindOf(ALocal) == "Instance" then
		return Bind.AttrNode(ALocal, BLocal)
	elseif type(ALocal) == "string" then
		if ALocal == "" then
			error("Interfacer.Attribute attribute name cannot be empty", 2)
		end
		return table.freeze({ DIRECTIVE_SYMBOL, DIR_ATTR, ALocal, BLocal })
	elseif
		type(ALocal) == "table"
		and not IsNode(ALocal)
		and not IsModel(ALocal)
		and rawget(ALocal, 1) ~= DIRECTIVE_SYMBOL
	then
		return table.freeze({ DIRECTIVE_SYMBOL, DIR_ATTR_MAP, ALocal })
	end
	error(
		`Interfacer.Attribute expects (name, value), an attribute map, or (instance, name), got {CompatTypeof(ALocal)}`,
		2
	)
end

const function TagLocal(ALocal: any, ...: any): any
	if KindOf(ALocal) == "Instance" then
		return Bind.TagNode(ALocal, (...))
	elseif type(ALocal) == "string" then
		if ALocal == "" then
			error("Interfacer.Tag tag name cannot be empty", 2)
		elseif select("#", ...) >= 1 then
			return table.freeze({ DIRECTIVE_SYMBOL, DIR_TAG_NAMED, ALocal, (...) })
		end
		return table.freeze({ DIRECTIVE_SYMBOL, DIR_TAG, ALocal })
	elseif IsModel(ALocal) then
		error(
			'Interfacer.Tag does not accept Interfacer.Model; use Interfacer.Tag("TagName", Interfacer.Model(node)) or Interfacer.Tag({ TagName = Interfacer.Model(node) })',
			2
		)
	elseif
		IsNode(ALocal)
		or type(ALocal) == "function"
		or (type(ALocal) == "table" and rawget(ALocal, 1) ~= DIRECTIVE_SYMBOL)
	then
		return table.freeze({ DIRECTIVE_SYMBOL, DIR_TAG, ALocal })
	end
	error(
		`Interfacer.Tag expects a tag name, (name, value), tag spec, or (instance, tag), got {CompatTypeof(ALocal)}`,
		2
	)
end

const function MakeChanged(IsAttr: boolean, IsTag: boolean, Label: string, Level: number): (any, any) -> any
	return function(ALocal: any, BLocal: any): any
		if type(ALocal) == "string" then
			if ALocal == "" then
				error(`{Label} name cannot be empty`, Level)
			elseif IsNode(BLocal) then
				error(
					`{Label}("{ALocal}") is a node: use Interfacer.Model(node) for two-way binding or Interfacer.Property / Interfacer.Attribute / Interfacer.Tag to follow changes`,
					Level
				)
			elseif type(BLocal) ~= "function" then
				error(`{Label}("{ALocal}") expects a listener function, got {CompatTypeof(BLocal)}`, Level)
			end
			return table.freeze({ DIRECTIVE_SYMBOL, DIR_CHANGED, ALocal, IsAttr, IsTag, BLocal })
		elseif
			type(ALocal) == "table"
			and not IsNode(ALocal)
			and not IsModel(ALocal)
			and rawget(ALocal, 1) ~= DIRECTIVE_SYMBOL
		then
			return table.freeze({ DIRECTIVE_SYMBOL, DIR_CHANGED_MAP, IsAttr, IsTag, ALocal })
		end
		error(`{Label} expects (name, listener) or a listener map, got {CompatTypeof(ALocal)}`, Level)
	end
end

const ChangedProp = MakeChanged(false, false, "Interfacer.Changed", 3)
const ChangedAttr = MakeChanged(true, false, "Interfacer.Changed.Attribute", 2)
const ChangedTag = MakeChanged(false, true, "Interfacer.Changed.Tag", 2)
const ChangedLocal: Changed = table.freeze(setmetatable(
	{
		--[[
	Connects `GetAttributeChangedSignal(name)` listeners inside a `Interfacer.New` or `Interfacer.Edit` table. Accepts
	`(name, listener)` or `{ Name = listener }`.
	]]
		Attribute = ChangedAttr :: ChangedMapFn,
		--[[
	Connects `CollectionService` tag change listeners inside a `Interfacer.New` or `Interfacer.Edit` table. Listeners receive
	`present: boolean`. Accepts `(tag, listener)` or `{ Tag = listener }`.
	]]
		Tag = ChangedTag :: TagChangedMapFn,
	},
	table.freeze({
		__call = function(_: any, ALocal: any, BLocal: any): any
			return ChangedProp(ALocal, BLocal)
		end,
	})
)) :: any

const function Ref(Target: any): any
	if type(Target) ~= "function" and not IsNode(Target) then
		error(`Interfacer.Ref expects a writable state node or callback, got {CompatTypeof(Target)}`, 2)
	end
	return table.freeze({ DIRECTIVE_SYMBOL, DIR_REF, Target })
end

const function CleanDir(...: any): any
	const Count = select("#", ...)
	if Count == 0 then
		return EMPTY_CLEAN_DIR
	elseif Count == 1 then
		const CLocal = select(1, ...)
		return if CLocal == nil then EMPTY_CLEAN_DIR else table.freeze({ DIRECTIVE_SYMBOL, DIR_CLEAN, CLocal })
	end
	const List: { any } = {}
	for Index = 1, Count do
		const CLocal = select(Index, ...)
		if CLocal ~= nil then
			List[#List + 1] = CLocal
		end
	end
	if #List == 0 then
		return EMPTY_CLEAN_DIR
	elseif #List == 1 then
		return table.freeze({ DIRECTIVE_SYMBOL, DIR_CLEAN, List[1] })
	end
	return table.freeze({ DIRECTIVE_SYMBOL, DIR_CLEAN, List })
end

-- Edit & Construct ----------------------------------------------------------------------------------------------------

--- @ignore
type EditPlan = {
	Properties: Type.Map<any>,
	Keys: { number }?,
	Signals: { any }?,
	Changed: { number }?,
	Refs: { number }?,
	Nested: { [number]: EditPlan }?,
}
--- @ignore
type EditState = {
	Parent: any,
	SeenProps: { [any]: boolean }?,
	SeenAttrs: { [any]: boolean }?,
	SeenTags: { [string]: boolean }?,
	Clean: { any },
	Actions: { any }?,
	Refs: { any }?,
	IsNew: boolean?,
	ClassName: string?,
}
--- @ignore
type ConstructorMap = { [any]: (properties: Type.Map<any>) -> Instance }
--- @ignore
type MergeProps = <A, B, C, D>(a: A & {}, b: (B & {})?, c: (C & {})?, d: (D & {})?) -> Type.MergeTables<A, B, C, D>
--- @ignore
type Split = <T, G1, G2, G3>(
	props: T,
	g1: G1?,
	g2: G2?,
	g3: G3?,
	...{ [any]: any }
) -> (Type.SplitFirst<T, G1>, Type.SplitSecond<T, G1, G2>, Type.SplitThird<T, G1, G2, G3>, ...Type.SplitRest<
	T,
	G1,
	G2,
	G3
>)
--- @ignore
type SplitOwn = <T, G>(props: T, schema: G) -> (Type.Pick<T, G>, Type.Omit<T, G>)
--- @ignore
type TakeChildren = <T>(props: T, orderFrom: number?) -> (Type.Children, Type.CloneProps<T>)
--- @ignore
type Prop = (() -> any) & (<T>(default: T) -> Type.DefaultProp<T>)
--- @ignore
type Own =
	(<A>(a: A & {}) -> A)
	& (<A, B, C, D>(a: A & {}, b: B & {}, c: (C & {})?, d: (D & {})?) -> Type.MergeOwn<A, B, C, D>)

const PooledState: EditState = { Parent = nil, Clean = {} }
local StateInUse, FreeClean: { any }? = false, {}
const ClassSignalKeys: { [string]: { [string]: boolean } } = {}

const function ApplyVal(
	TargetInstance: Instance,
	NameLocal: any,
	Val: any,
	IsAttr: boolean,
	Seen: any,
	Clean: { any },
	IsNew: boolean?
)
	if Seen then
		if Seen[NameLocal] then
			return
		end
		Seen[NameLocal] = true
	end
	if type(Val) == "function" then
		Clean[#Clean + 1] = BindToFn(Val, TargetInstance, NameLocal, IsAttr, IsNew)
	elseif IsModel(Val) then
		const NodeLocal = Val[2]
		Clean[#Clean + 1] = BindTo(NodeLocal, TargetInstance, NameLocal, IsAttr)
		const _, Disc = BindFrom(NodeLocal, TargetInstance, NameLocal, IsAttr)
		Clean[#Clean + 1] = Disc
		AttachToBinding(TargetInstance, NameLocal, IsAttr, Disc)
	elseif IsNode(Val) then
		Clean[#Clean + 1] = BindTo(Val, TargetInstance, NameLocal, IsAttr, IsNew)
	else
		if not IsNew then
			ReleaseBinding(TargetInstance, NameLocal, IsAttr)
		end
		const Sa, S1, S2, S3, S4, S5, S6 = Suspend()
		if IsAttr then
			SetAttribute(TargetInstance, NameLocal, Val)
		else
			(TargetInstance :: any)[NameLocal] = Val
		end
		Restore(Sa, S1, S2, S3, S4, S5, S6)
	end
	if not IsAttr and NameLocal == "LayoutOrder" then
		Bind.PinOrder(TargetInstance)
	end
end
const function ConnectChanged(
	TargetInstance: Instance,
	NameLocal: string,
	IsAttr: boolean,
	IsTag: boolean,
	Val: any,
	Lbl: string,
	Clean: { any }
)
	if IsNode(Val) then
		error(
			`{Lbl} is a node: use Interfacer.Model(node) for two-way binding or Interfacer.Property / Interfacer.Attribute / Interfacer.Tag to follow changes`,
			0
		)
	elseif type(Val) ~= "function" then
		error(`{Lbl} expects a function called with the new value, got {CompatTypeof(Val)}`, 0)
	elseif not IsAttr and not IsTag and KindOf((TargetInstance :: any)[NameLocal]) == "RBXScriptSignal" then
		error(`{Lbl} is an event, not a property: connect \`{NameLocal}\` as a top-level key`, 0)
	end
	const Bound = BindContext(Val)
	Clean[#Clean + 1] = if IsTag
		then OnTagChanged(TargetInstance, NameLocal, Bound)
		else OnChanged(TargetInstance, NameLocal, IsAttr, Bound)
end
const function IsSignalKey(TargetInstance: Instance, RawInst: any, Property: string, State: EditState): boolean
	if IS_ROBLOX then
		const Cls = State.ClassName or TargetInstance.ClassName
		State.ClassName = Cls
		const Known = ClassSignalKeys[Cls] or {}
		ClassSignalKeys[Cls] = Known
		local Hit = Known[Property]
		if Hit == nil then
			Hit = KindOf(RawInst[Property]) == "RBXScriptSignal"
			Known[Property] = Hit
		end
		return Hit
	end
	const S = RawInst[Property]
	return S ~= nil and (type(S) == "table" or type(S) == "userdata") and KindOf(S) == "RBXScriptSignal"
end
const function DisposeCleanList(Clean: { any })
	for Index = 1, #Clean do
		Dispose(Clean[Index])
	end
	table.clear(Clean)
end
const function CollectNestedPlans(
	TargetInstance: Instance,
	PropsLocal: Type.Map<any>,
	State: EditState,
	NestedKeys: { number },
	Seen: SeenSet?,
	Collect: (Instance, Type.Map<any>, EditState, SeenSet?) -> EditPlan?
): { [number]: EditPlan }
	if State.SeenProps == nil then
		const SeenMap: { [any]: boolean } = {}
		for Key in PropsLocal do
			if type(Key) ~= "number" then
				SeenMap[Key] = true
			end
		end
		State.SeenProps = SeenMap
	end
	table.sort(NestedKeys)
	const Np: { [number]: EditPlan }, Visited: SeenSet = {}, Seen or {}
	Visited[PropsLocal] = true
	for Index = #NestedKeys, 1, -1 do
		const Key = NestedKeys[Index]
		Np[Key] = Collect(TargetInstance, PropsLocal[Key], State, Visited) :: any
	end
	Visited[PropsLocal] = nil
	return Np
end
const function CollectProps(
	TargetInstance: Instance,
	PropsLocal: Type.Map<any>,
	State: EditState,
	Seen: SeenSet?
): EditPlan?
	if Seen and Seen[PropsLocal] then
		return nil
	end
	const Clean, SeenProps, RawInst: any, IsNew = State.Clean, State.SeenProps, TargetInstance, State.IsNew
	if PropsLocal.Parent ~= nil and (SeenProps == nil or not SeenProps.Parent) then
		if SeenProps then
			SeenProps.Parent = true
		end
		State.Parent = PropsLocal.Parent
	end
	local Signals: { any }?, DirKeys: { number }?, ChangedKeys: { number }?, RefKeys: { number }?, ChildKeys: { number }?, NestedKeys: { number }? =
		nil, nil, nil, nil, nil, nil
	local IsSusp, Sa, S3, S1: any, S2: any, S4: any, S5: any, S6: any = false, false, false, nil, nil, nil, nil, nil
	const function ResumeIfSuspended()
		if IsSusp then
			IsSusp = false
			Restore(Sa, S1, S2, S3, S4, S5, S6)
		end
	end
	for KeyLocal, Val in PropsLocal do
		const Pt = type(KeyLocal)
		if Pt == "number" and IsFiniteInt(KeyLocal) then
			const IsInst = KindOf(Val) == "Instance"
			const IsTbl = not IsInst and type(Val) == "table" and not IsModel(Val)
			if IsTbl and rawget(Val, 1) == DIRECTIVE_SYMBOL then
				const Kind = Val[2]
				if Kind == DIR_CLEAN then
					if Val[3] ~= nil then
						Clean[#Clean + 1] = Val[3]
					end
				elseif Kind == DIR_CHANGED or Kind == DIR_CHANGED_MAP then
					ChangedKeys = Push(ChangedKeys, KeyLocal)
				elseif Kind == DIR_REF then
					RefKeys = Push(RefKeys, KeyLocal)
				else
					DirKeys = Push(DirKeys, KeyLocal)
				end
			elseif IsInst or IsTbl or type(Val) == "function" then
				ChildKeys = Push(ChildKeys, KeyLocal)
				if IsTbl and rawget(Val, 1) ~= FIND_SYMBOL and not Bind.IsPortal(Val) and not IsNode(Val) then
					NestedKeys = Push(NestedKeys, KeyLocal)
				end
			end
			continue
		elseif Pt == "string" and KeyLocal == "Parent" then
			continue
		end
		const Vt = type(Val)
		if Vt ~= "function" and (Vt ~= "table" or (not IsNode(Val) and not IsModel(Val))) then
			if SeenProps == nil or not SeenProps[KeyLocal] then
				if SeenProps then
					SeenProps[KeyLocal] = true
				end
				if not IsNew then
					ReleaseBinding(TargetInstance, KeyLocal, false)
				end
				if not IsSusp then
					Sa, S1, S2, S3, S4, S5, S6 = Suspend()
					IsSusp = true
				end
				RawInst[KeyLocal] = Val
				if KeyLocal == "LayoutOrder" then
					Bind.PinOrder(TargetInstance)
				end
			end
			continue
		end
		ResumeIfSuspended()
		if Vt == "function" and IsSignalKey(TargetInstance, RawInst, KeyLocal, State) then
			const Sg = Signals or {}
			Signals = Sg
			Sg[#Sg + 1], Sg[#Sg + 2] = RawInst[KeyLocal], Val
			continue
		end
		ApplyVal(TargetInstance, KeyLocal, Val, false, SeenProps, Clean, IsNew)
	end
	ResumeIfSuspended()
	if DirKeys then
		if #DirKeys > 1 then
			table.sort(DirKeys)
		end
		for Index = #DirKeys, 1, -1 do
			const DLocal = PropsLocal[DirKeys[Index]]
			const Kind = DLocal[2]
			if Kind == DIR_ATTR then
				State.SeenAttrs = State.SeenAttrs or {}
				ApplyVal(TargetInstance, DLocal[3], DLocal[4], true, State.SeenAttrs, Clean, IsNew)
			elseif Kind == DIR_ATTR_MAP then
				State.SeenAttrs = State.SeenAttrs or {}
				for Key, Value in DLocal[3] do
					ApplyVal(TargetInstance, Key, Value, true, State.SeenAttrs, Clean, IsNew)
				end
			elseif Kind == DIR_TAG_NAMED then
				State.SeenTags = State.SeenTags or {}
				BindNamedTag(TargetInstance, DLocal[3], DLocal[4], Clean, State.SeenTags)
			elseif Kind == DIR_TAG then
				State.SeenTags = State.SeenTags or {}
				BindTag(TargetInstance, DLocal[3], Clean, State.SeenTags)
			end
		end
	end
	if ChangedKeys and #ChangedKeys > 1 then
		table.sort(ChangedKeys)
	end
	if RefKeys and #RefKeys > 1 then
		table.sort(RefKeys)
	end
	local NestedPlans: { [number]: EditPlan }? = nil
	if ChildKeys then
		table.sort(ChildKeys)
		if NestedKeys then
			NestedPlans = CollectNestedPlans(TargetInstance, PropsLocal, State, NestedKeys, Seen, CollectProps)
		end
	elseif Signals == nil and ChangedKeys == nil and RefKeys == nil then
		return nil
	end
	return {
		Properties = PropsLocal,
		Keys = ChildKeys,
		Signals = Signals,
		Changed = ChangedKeys,
		Refs = RefKeys,
		Nested = NestedPlans,
	}
end

local EditInstance: (instance: Instance, properties: Type.Map<any>, defaults: { [string]: unknown }?) -> Instance

const function ApplyChildren(TargetInstance: Instance, Plan: EditPlan?, State: EditState)
	if Plan == nil then
		return
	end
	const PropsLocal, Clean = Plan.Properties, State.Clean
	if Plan.Keys then
		const Nested, OrderBase = Plan.Nested, TakenOrderFrom[PropsLocal]
		for _, KeyLocal in Plan.Keys do
			const ChildLocal: any = PropsLocal[KeyLocal]
			if KindOf(ChildLocal) == "Instance" then
				Bind.PlaceChildOrder(TargetInstance, ChildLocal)
				ChildLocal.Parent = TargetInstance
			elseif type(ChildLocal) == "function" then
				State.Actions = Push(State.Actions, ChildLocal)
			elseif IsNode(ChildLocal) then
				Clean[#Clean + 1] =
					Bind.Children(ChildLocal, TargetInstance, if OrderBase ~= nil then OrderBase + KeyLocal else nil)
			elseif Bind.IsPortal(ChildLocal) then
				Clean[#Clean + 1] = Bind.MountPortal(ChildLocal)
			elseif rawget(ChildLocal, 1) == FIND_SYMBOL then
				ResolveFind(ChildLocal, TargetInstance, EditInstance)
			elseif Nested then
				ApplyChildren(TargetInstance, Nested[KeyLocal], State)
			end
		end
	end
	if Plan.Signals then
		for Index = 1, #Plan.Signals, 2 do
			Clean[#Clean + 1] = Plan.Signals[Index]:Connect(BindContext(Plan.Signals[Index + 1]))
		end
	end
	if Plan.Changed then
		for _, KeyLocal in Plan.Changed do
			const DLocal = PropsLocal[KeyLocal]
			if DLocal[2] == DIR_CHANGED then
				const Lbl = if DLocal[4]
					then `Interfacer.Changed.Attribute("{DLocal[3]}")`
					elseif DLocal[5] then `Interfacer.Changed.Tag("{DLocal[3]}")`
					else `Interfacer.Changed("{DLocal[3]}")`
				ConnectChanged(TargetInstance, DLocal[3], DLocal[4], DLocal[5], DLocal[6], Lbl, Clean)
			else
				const IsAttr, IsTag = DLocal[3], DLocal[4]
				const Prefix = if IsAttr
					then "Interfacer.Changed.Attribute"
					elseif IsTag then "Interfacer.Changed.Tag"
					else "Interfacer.Changed"
				for Key, Value in DLocal[5] do
					ConnectChanged(TargetInstance, Key, IsAttr, IsTag, Value, `{Prefix}.{Key}`, Clean)
				end
			end
		end
	end
	if Plan.Refs then
		for _, KeyLocal in Plan.Refs do
			State.Refs = Push(State.Refs, PropsLocal[KeyLocal][3])
		end
	end
end
const function RunEdit(
	TargetInstance: Instance,
	PropsLocal: Type.Map<any>,
	Clean: { any },
	DefaultsLocal: any,
	IsNew: boolean?,
	Cls: string?
)
	const UsingPool = not StateInUse
	const State: EditState = if UsingPool
		then PooledState
		else { Parent = nil, Clean = Clean, IsNew = IsNew, ClassName = Cls } :: EditState
	if UsingPool then
		StateInUse = true
		State.Parent, State.SeenProps, State.SeenAttrs, State.SeenTags, State.Clean, State.Actions, State.Refs, State.IsNew, State.ClassName =
			nil, nil, nil, nil, Clean, nil, nil, IsNew, Cls
	end
	const Plan = CollectProps(TargetInstance, PropsLocal, State)
	if DefaultsLocal ~= nil and type(PropsLocal) == "table" then
		const Seen = State.SeenProps or PropsLocal
		const RawInst: any, HasFF, HasF = TargetInstance, Seen.FontFace ~= nil, Seen.Font ~= nil
		const Sa, S1, S2, S3, S4, S5, S6 = Suspend()
		for Key, Value in DefaultsLocal do
			if Seen[Key] == nil and not (Key == "Font" and HasFF) and not (Key == "FontFace" and HasF) then
				RawInst[Key] = Value
			end
		end
		Restore(Sa, S1, S2, S3, S4, S5, S6)
	end
	ApplyChildren(TargetInstance, Plan, State)
	const Refs, ParentLocal, Actions = State.Refs, State.Parent, State.Actions
	if UsingPool then
		table.clear(State)
		StateInUse = false
	end
	if Refs then
		for _, R in Refs do
			if type(R) == "function" then
				const Rc = Untrack(R :: (Instance) -> any, TargetInstance)
				if Rc ~= nil then
					Clean[#Clean + 1] = Rc
				end
			elseif IsNode(R) then
				R:Set(TargetInstance)
			end
		end
	end
	const ParentIsFn, HasActions = type(ParentLocal) == "function", Actions ~= nil and #Actions > 0
	const ParentIsDyn = ParentIsFn or IsNode(ParentLocal)
	local Cleaned = false
	if ParentIsDyn or Clean[1] ~= nil or HasActions then
		const function CleanAll()
			if not Cleaned then
				Cleaned = true
				DisposeCleanList(Clean)
			end
		end
		Clean[#Clean + 1] = TargetInstance.Destroying:Once(CleanAll)
		if GetOwner() then
			Cleanup(CleanAll)
		end
	end
	if ParentLocal ~= nil then
		if ParentIsDyn then
			const Unbind = if ParentIsFn
				then BindToFn(ParentLocal, TargetInstance, "Parent", false, IsNew)
				else BindTo(ParentLocal, TargetInstance, "Parent", false, IsNew)
			if Cleaned then
				Unbind()
			else
				Clean[#Clean + 1] = Unbind
			end
		else
			if not IsNew then
				ReleaseBinding(TargetInstance, "Parent", false)
			end
			Isolate(SetProperty, TargetInstance, "Parent", ParentLocal)
		end
	end
	if HasActions and Actions ~= nil and not Cleaned then
		for _, Action in Actions do
			Clean[#Clean + 1] = Task.Defer(BindContext(Action), TargetInstance)
		end
	end
end
const function RunProtectedEdit(
	TargetInstance: Instance,
	PropsLocal: Type.Map<any>,
	DefaultsLocal: any,
	IsNew: boolean,
	Cls: string?
): Instance
	const Clean, PrevPool = FreeClean or {}, StateInUse
	FreeClean = nil
	const GNode, GOwner, GSet, GCtx, GEval, GChildren = Snapshot()
	const Succeeded, Failure = (pcall :: (...any) -> (boolean, any))(
		RunEdit,
		TargetInstance,
		PropsLocal,
		Clean,
		DefaultsLocal,
		IsNew,
		Cls
	)
	if not Succeeded then
		if not PrevPool then
			table.clear(PooledState)
		end
		StateInUse = PrevPool
		Restore(true, GNode, GOwner, GSet, GCtx, GEval, GChildren)
		DisposeCleanList(Clean)
		if IsNew then
			TargetInstance:Destroy()
		end
		error(Failure, 0)
	end
	if Clean[1] == nil then
		FreeClean = Clean
	end
	return TargetInstance
end
function EditInstance(
	InstanceLocal: Instance,
	PropertiesLocal: Type.Map<any>,
	DefaultsLocal: { [string]: unknown }?
): Instance
	Compat.RequireRoblox("Interfacer.Edit")
	return RunProtectedEdit(InstanceLocal, PropertiesLocal, DefaultsLocal, false, nil)
end
const function ConstructLocal(ClassNameLocal: string, PropertiesLocal: any): Instance
	Compat.RequireRoblox("Interfacer.New")
	const TargetInstance = RunProtectedEdit(
		Compat.Instance.new(ClassNameLocal),
		PropertiesLocal,
		if Flags.Defaults then Defaults[ClassNameLocal] else nil,
		true,
		ClassNameLocal
	)
	if GetOwner() then
		Cleanup(TargetInstance)
	end
	return TargetInstance
end

const Constructors: ConstructorMap = setmetatable({} :: ConstructorMap, {
	__index = function(self: ConstructorMap, ClassLocal: string)
		if type(ClassLocal) ~= "string" then
			error(`String expected, got {typeof(ClassLocal)}`, 3)
		end
		self[ClassLocal] = function(PropsLocal: Type.Map<any>): Instance
			return ConstructLocal(ClassLocal, PropsLocal)
		end
		return self[ClassLocal]
	end,
})

const EMPTY_PORTALS: { any } = table.freeze({} :: { any })
const function WalkPortals(Item: any, Into: { any }?, Seen: SeenSet?)
	if Into ~= nil then
		while IsNode(Item) do
			Item = Get(Item)
		end
	end
	if Item == nil then
		return
	elseif Bind.IsPortal(Item) then
		if Into ~= nil then
			Into[#Into + 1] = Item
		else
			Bind.MountPortal(Item)
		end
	elseif Into == nil and IsNode(Item) then
		const Pd: { Portals: any?, NextPortals: any? } = {}
		local Stopped = false
		Cleanup(function()
			if not Stopped then
				Stopped = true
				Bind.SyncPortals(Pd, EMPTY_PORTALS, 0)
			end
		end)
		Effect(function()
			if not Stopped then
				const DLocal: { any } = {}
				WalkPortals(Item, DLocal, nil)
				Bind.SyncPortals(Pd, DLocal, #DLocal)
			end
		end):Peek()
	elseif type(Item) == "table" and KindOf(Item) ~= "Instance" and not (Seen and Seen[Item]) then
		const NamespaceValue: SeenSet = Seen or {}
		NamespaceValue[Item] = true
		for _, ChildLocal in Item do
			WalkPortals(ChildLocal, Into, NamespaceValue)
		end
		NamespaceValue[Item] = nil
	end
end
const function Mount(Callback: () -> unknown, Target: Graph.Reactive<Instance?>?): () -> ()
	if type(Callback) ~= "function" then
		error(`Interfacer.Mount expects a function, got {CompatTypeof(Callback)}`, 2)
	elseif Target ~= nil and KindOf(Target) ~= "Instance" and not Gi.IsDynamic(Target) then
		error(`Interfacer.Mount expects an Instance target, reactive target, or nil, got {CompatTypeof(Target)}`, 2)
	end
	const Root = Graph.Scope(function()
		const ResultLocal = Callback()
		if Target ~= nil then
			Bind.MountPortal(Bind.Portal(Target, ResultLocal :: any))
		elseif ResultLocal ~= nil then
			WalkPortals(ResultLocal, nil, nil)
		end
	end)
	local Done, TargetConn: RBXScriptConnection? = false, nil
	const function DropTarget()
		if TargetConn ~= nil then
			TargetConn:Disconnect()
			TargetConn = nil
		end
	end
	const function Unmount()
		if not Done then
			Done = true
			DropTarget()
			Root:Destroy()
		end
	end
	Root:OnDestroy(DropTarget)
	if Target ~= nil and KindOf(Target) == "Instance" then
		TargetConn = (Target :: Instance).Destroying:Once(Unmount)
	end
	return Unmount
end

return table.freeze({
	--[[
	Applies reactive properties, events, children, and directives to an existing
	[`Instance`](https://create.roblox.com/docs/reference/engine/classes/Instance). Guards against cyclic child tables
	to prevent stack overflow.
	]]
	Edit = function<T>(InstanceLocal: T & Instance)
		return function(PropertiesLocal: Type.Properties<T>): T
			return EditInstance(InstanceLocal, PropertiesLocal :: any) :: any
		end
	end,
	--[[
	Creates a Roblox [`Instance`](https://create.roblox.com/docs/reference/engine/classes/Instance) of `className` with
	its per-class [defaults](https://flux.kohl.gg/guide/roblox/defaults) and applies a table of properties, events,
	children, and directives. Guards against cyclic child tables to prevent stack overflow.
	]]
	New = function<T>(ClassNameLocal: T | keyof<Type.Creatable>)
		return Constructors[ClassNameLocal] :: (Type.Properties<Type.Resolve<T>>) -> Type.Resolve<T>
	end,
	--- @ignore
	_internal = table.freeze({ Construct = ConstructLocal, Edit = EditInstance }),
	--[[
	Sets or binds [`Instance`](https://create.roblox.com/docs/reference/engine/classes/Instance) attributes inside a
	`Interfacer.New` or `Interfacer.Edit` table (`Interfacer.Attribute(name, value)` or `Interfacer.Attribute({ Name = value })`, supporting static
	values, reactive nodes, getters, and `Interfacer.Model`), or creates a reactive `Node<any>` mirroring an existing
	instance's attribute (`Interfacer.Attribute(instance, name)`).
	]]
	Attribute = Attribute :: AttrFn,
	--[[
	Applies or binds [`CollectionService`](https://create.roblox.com/docs/reference/engine/classes/CollectionService)
	tags inside a `Interfacer.New` or `Interfacer.Edit` table (`Interfacer.Tag("Name")`, `Interfacer.Tag("Name", condOrModel)`,
	`Interfacer.Tag(nodeOrFn)`, or `Interfacer.Tag({ "Static", Active = cond })`), or creates a reactive `Node<boolean>` mirroring
	an existing instance's tag (`Interfacer.Tag(instance, tag)`).
	]]
	Tag = TagLocal :: TagFn,
	--[[
	Connects `GetPropertyChangedSignal` listeners inside a `Interfacer.New` or `Interfacer.Edit` table (`Interfacer.Changed(prop, fn)` or
	`Interfacer.Changed({ Prop = fn })`). Use `Interfacer.Changed.Attr` for attribute changes and `Interfacer.Changed.Tag` for tag
	changes.
	]]
	Changed = ChangedLocal,
	--[[
	Captures the constructed or edited [`Instance`](https://create.roblox.com/docs/reference/engine/classes/Instance)
	synchronously after children and listeners are wired and before `Parent` is set. Accepts a writable state node
	(`Interfacer.Signal(nil :: Frame?)`) or a callback `(instance) -> Cleanable?`.
	]]
	Ref = Ref :: RefFn,
	--[[
	Registers one or more [`Cleanable`](https://flux.kohl.gg/guide/concepts/effects#cleanup-with-flux-cleanup) values
	inside a `Interfacer.New` or `Interfacer.Edit` table to be disposed when the instance is destroyed or its owning scope tears
	down.
	]]
	Clean = CleanDir :: CleanFn,
	--[[
	Runs `fn` inside a new root [scope](https://flux.kohl.gg/guide/concepts/scopes), mounts the returned UI into
	`target` (or mounts returned portals when `target` is omitted), and returns an idempotent `unmount` function. Never
	destroys `target`.
	]]
	Mount = Mount,
	Portal = Bind.Portal,
	Flags = Flags,
	--[[
	Mutable table of per-class default properties applied by
	[`Interfacer.New`](https://flux.kohl.gg/guide/roblox/creation#the-flux-new-function).
	]]
	Defaults = Defaults,
	Find = Find,
	--[[
	Partitions `props` into one table per `keys` group plus a final table holding every remaining key, leaving `props`
	untouched. Pass a `Interfacer.Prop()` / `Interfacer.Own()` schema or an annotated key-literal array (`{ "label" | "onClick" }`)
	to preserve exact `Pick` and `Omit` types on a single group.

	```luau
	const OWN = {
		Label = Interfacer.Prop() :: Interfacer.Reactive<string>,
		OnClick = Interfacer.Prop() :: ((...any) -> ())?,
	}
	const own, Rest = Interfacer.Split(props, OWN)
	```
	]]
	Split = SplitLocal :: Split,
	--[[
	Partitions `props` into `(own, rest)` for a single `Interfacer.Own` schema. Supports optional `props` and
	`Interfacer.Prop(default)` defaults.
	]]
	SplitOwn = SplitLocal :: SplitOwn,
	--[[
	Extracts integer-keyed children into a sorted dense array and returns `(children, rest)` without mutating `props`,
	keeping non-`GuiObject` instances such as layouts and padding in `rest`. Guards against cyclic child tables to
	prevent stack overflow. When `orderFrom` is provided, sets `LayoutOrder = orderFrom + index` on extracted
	`GuiObject`s whose `LayoutOrder` is still `0`.
	]]
	TakeChildren = TakeChildrenLocal :: TakeChildren,
	--[[
	Marks a key in a component prop schema for `Interfacer.Split`. Cast a bare call to declare the type
	(`Interfacer.Prop() :: Interfacer.Reactive<string>`), or pass `default` (`Interfacer.Prop(16)`) to fill missing or `nil` values
	automatically.
	]]
	Prop = Property :: Prop,
	--[[
	Merges one or more component prop schemas into a single frozen schema table for `Interfacer.Props` and `Interfacer.Split`.
	]]
	Own = OwnLocal :: Own,
	--[[
	Returns a frozen shallow snapshot merging 1 to 4 prop tables left-to-right so the rightmost non-`nil` value wins per
	key. Nest `{ base, rest }` arrays or chain `Interfacer.Edit` to combine children and directives instead.
	]]
	Merge = MergeLocal :: MergeProps,
})
