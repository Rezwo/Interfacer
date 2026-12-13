--!strict
--[[
Explorer and property panel data contracts and helpers: `ExplorerNode` and `ExplorerAdapter` for trees,
`PropertyInfo` and `PropertyAdapter` for property lists (`InstanceProperties.adapter` builds one over live
instances), sibling filtering/sorting (`arrange`), Studio category ordering (`CATEGORIES`, `group`), multi-selection
property intersection (`merge`), and attribute name validation (`validateAttributeName`).
]]

const Interfacer = require("../Core")
const ValueTypes = require("./ValueTypes")

--[[
Serializable node describing one item in an explorer tree.
]]
export type ExplorerNode = {
	Id: string,
	Name: string,
	ClassName: string,
	--[[
	Whether the node can hold children, so a row displays an expand chevron before children are fetched.
	]]
	Branch: boolean?,
	--[[
	Pre-populated child nodes when provided eagerly by the adapter; otherwise `children(id)` fetches lazily.
	]]
	Children: { ExplorerNode }?,
}

--[[
Filtering and sorting callbacks accepted by `ExplorerTypes.arrange`.
]]
export type ArrangeOptions = {
	Sort: ((a: ExplorerNode, b: ExplorerNode) -> boolean)?,
	Hidden: ((node: ExplorerNode) -> boolean)?,
	ShowHidden: boolean?,
}

--[[
Metadata for one property displayed by a properties panel.
]]
export type PropertyInfo = {
	Name: string,
	--[[
	Studio category name (`"Appearance"`, `"Data"`); grouped under `"Other"` when omitted.
	]]
	Category: string?,
	--[[
	Value schema controlling formatting, text parsing, and bounds validation.
	]]
	Type: ValueTypes.ValueType,
	--[[
	Reason the property cannot be written, or `nil` when writable.
	]]
	ReadOnly: string?,
	--[[
	Deprecation message; hidden in UI panels unless deprecated properties are shown.
	]]
	Deprecated: string?,
}

--[[
Properties, attributes, and tags contract keyed by explorer id, excluding `Destroy` so concrete adapters can
require non-optional `Destroy` without creating an overloaded intersection.
]]
export type PropertyAdapterBase = {
	--[[
	Returns reflected or inspected `PropertyInfo` entries for `id`.
	]]
	read properties: (id: string) -> { PropertyInfo },
	--[[
	Reads the current value of property `name` on `id`.
	]]
	read Get: (id: string, name: string) -> any,
	--[[
	Subscribes to property, attribute (`ATTRIBUTES`), and tag (`TAGS`) changes on `id`, returning an unsubscribe callback.
	]]
	read Watch: ((id: string, changed: (name: string?) -> ()) -> () -> ())?,
	--[[
	Writes `value` to property `name` across `ids`, returning `(ok, reason)`.
	]]
	read Set: ((ids: { string }, name: string, value: any) -> (boolean, string?))?,
	--[[
	Returns `(found, defaultValue)` for property `name` on `id`.
	]]
	read Default: ((id: string, name: string) -> (boolean, any))?,
	--[[
	Returns a fallback display value for `name` when the stored property value is `nil`.
	]]
	read Fallback: ((id: string, name: string) -> any)?,
	--[[
	Returns a table of attributes keyed by attribute name on `id`.
	]]
	read Attributes: ((id: string) -> { [string]: any })?,
	--[[
	Sets or clears (`nil`) attribute `name` across `ids`, returning `(ok, reason)`.
	]]
	read SetAttribute: ((ids: { string }, name: string, value: any) -> (boolean, string?))?,
	--[[
	Renames attribute `from` to `to` across `ids`, returning `(ok, reason)`.
	]]
	read RenameAttribute: ((ids: { string }, from: string, to: string) -> (boolean, string?))?,
	--[[
	Returns the list of CollectionService tags on `id`.
	]]
	read Tags: ((id: string) -> { string })?,
	--[[
	Adds `tag` to `ids`, returning `(ok, reason)`.
	]]
	read AddTag: ((ids: { string }, tag: string) -> (boolean, string?))?,
	--[[
	Removes `tag` from `ids`, returning `(ok, reason)`.
	]]
	read RemoveTag: ((ids: { string }, tag: string) -> (boolean, string?))?,
	--[[
	Resolves explorer `id` back to its underlying object or `Instance`.
	]]
	read Resolve: ((id: string) -> any)?,
	--[[
	Formats an arbitrary object or `Instance` reference value into a display string.
	]]
	read Describe: ((value: any) -> string)?,
	--[[
	Returns `(displayName, className)` for `id`.
	]]
	read Label: ((id: string) -> (string, string?))?,
	--[[
	Optional custom Studio category display order overriding `CATEGORIES`.
	]]
	read Categories: { string }?,
	--[[
	Reactive flag controlling whether property, attribute, and tag edits are permitted.
	]]
	read CanEdit: Interfacer.Reactive<boolean>?,
}

--[[
Property panel adapter contract extending `PropertyAdapterBase` with an optional `Destroy` teardown method.
]]
export type PropertyAdapter = PropertyAdapterBase & {
	--[[
	Tears down active property watches, polls, and owned resources.
	]]
	read Destroy: ((self: any) -> ())?,
}

--[[
Explorer hierarchy contract keyed by explorer id, excluding `Destroy` so concrete adapters can require
non-optional `Destroy` without creating an overloaded intersection.
]]
export type ExplorerAdapterBase = {
	--[[
	Reactive list of top-level explorer nodes beneath the tree root.
	]]
	read Roots: Interfacer.Node<{ ExplorerNode }>,
	--[[
	Returns child nodes under `id` (or root children when `id == ROOT`).
	]]
	read Children: ((id: string) -> { ExplorerNode })?,
	--[[
	Searches the tree synchronously for nodes matching `query`.
	]]
	read Search: ((query: string) -> { ExplorerNode })?,
	--[[
	Searches the tree asynchronously for nodes matching `query`, yielding between scan slices on large trees.
	]]
	read SearchAsync: ((query: string) -> { ExplorerNode })?,
	--[[
	Monotonic version node bumped when live search matches change.
	]]
	read SearchVersion: Interfacer.Node<number>?,
	--[[
	Reparents `ids` under `parentId` (or root when `parentId == ROOT`), returning `(ok, reason)`.
	]]
	read Move: ((ids: { string }, parentId: string) -> (boolean, string?))?,
	--[[
	Renames node `id` to `name`, returning `(ok, reason)`.
	]]
	read Rename: ((id: string, name: string) -> (boolean, string?))?,
	--[[
	Deletes nodes `ids`, returning `(ok, reason)`.
	]]
	read Delete: ((ids: { string }) -> (boolean, string?))?,
	--[[
	Pastes `ids` into `targetId` (or root when `targetId == ROOT`), returning `(ok, reason)`.
	]]
	read Paste: ((ids: { string }, targetId: string) -> (boolean, string?))?,
	--[[
	Filters `ids` to copyable nodes, returning `(keptIds, nil)` or `(nil, reason)`.
	]]
	read Copy: ((ids: { string }) -> ({ string }?, string?))?,
	--[[
	Returns whether `node` should be hidden from normal sibling listings.
	]]
	read Hidden: ((node: ExplorerNode) -> boolean)?,
	--[[
	Comparator ordering sibling `ExplorerNode` entries.
	]]
	read Sort: ((a: ExplorerNode, b: ExplorerNode) -> boolean)?,
	--[[
	Returns an optional icon identifier or asset URI for `node`.
	]]
	read Icon: ((node: ExplorerNode) -> string?)?,
	--[[
	Subscribes to child and watched-property updates under `id`, returning an unsubscribe callback.
	]]
	read Watch: ((id: string, changed: () -> ()) -> () -> ())?,
	--[[
	Invoked when the selected explorer node `ids` change.
	]]
	read OnSelect: ((ids: { string }) -> ())?,
	--[[
	Reactive flag controlling whether tree mutations are permitted.
	]]
	read CanEdit: Interfacer.Reactive<boolean>?,
	--[[
	Companion `PropertyAdapter` paired with this explorer tree, if any.
	]]
	read properties: PropertyAdapter?,
	--[[
	Returns the ancestor breadcrumb string for `id`, or `nil` for direct root children or missing ids.
	]]
	read Path: ((id: string) -> string?)?,
}

--[[
Explorer tree adapter contract extending `ExplorerAdapterBase` with an optional `Destroy` teardown method.
]]
export type ExplorerAdapter = ExplorerAdapterBase & {
	--[[
	Tears down listeners, timers, search collections, and any owned `properties` adapter.
	]]
	read Destroy: ((self: any) -> ())?,
}

--[[
One grouped category heading (`category`) and its ordered `PropertyInfo` entries returned by `ExplorerTypes.group`.
]]
export type PropertySectionGroup = { Category: string, Items: { PropertyInfo } }

--[[
Optional localized or custom validation error messages accepted by `ExplorerTypes.validateAttributeName`.
]]
export type AttributeNameStrings = {
	read NameEmpty: string?,
	read TooLong: ((limit: number) -> string)?,
	read NameCharacters: string?,
	read NameReserved: string?,
}

const DEFAULT_ATTRIBUTE_STRINGS = table.freeze({
	NameEmpty = "Attribute name cannot be empty",
	TooLong = function(Limit: number): string
		return `Attribute name exceeds {Limit} characters`
	end,
	NameCharacters = "Attribute name may only contain letters, digits, '.', '-', '/', and '_'",
	NameReserved = "Attribute name cannot start with 'RBX'",
})

const ExplorerTypes = {
	--[[
	Sentinel branch id targeting the explorer tree root itself (`"\0root"`).
	]]
	ROOT = "\0root",
	--[[
	Property watch notification sentinel passed to `changed` when Instance attributes change (`"\0attributes"`).
	]]
	ATTRIBUTES = "\0attributes",
	--[[
	Property watch notification sentinel passed to `changed` when CollectionService tags change (`"\0tags"`).
	]]
	TAGS = "\0tags",
	--[[
	Standard error message returned when operating on an Instance that no longer exists under the tree root.
	]]
	GONE = "Instance no longer exists",
	--[[
	Maximum attribute name byte length accepted by Roblox (`100`).
	]]
	NAME_LIMIT = 100,
	--[[
	Canonical Roblox Studio property category display order (`40` categories from `"Appearance"` to `"Permissions"`).
	]]
	CATEGORIES = table.freeze({
		"Appearance",
		"Data",
		"Text",
		"Image",
		"Transform",
		"Pivot",
		"Behavior",
		"Collision",
		"Part",
		"Assembly",
		"Character",
		"Camera",
		"Shape",
		"Emission",
		"Motion",
		"Particles",
		"Flipbook",
		"EmitterShape",
		"Emitter",
		"Asset",
		"Playback",
		"Regions",
		"Exposure",
		"Fog",
		"Scrolling",
		"Localization",
		"Selection",
		"Surface Inputs",
		"Surface",
		"Physics",
		"State",
		"Control",
		"Jump Settings",
		"Game",
		"Goals",
		"Limits",
		"Streaming",
		"Networking",
		"Other",
		"Permissions",
	}),
}

--[[
Filters hidden siblings from `list` (unless `options.showHidden == true`) and sorts with `options.sort`.
Callbacks that error are ignored safely without dropping items or throwing.
]]
function ExplorerTypes.Arrange(List: { ExplorerNode }, Options: ArrangeOptions?): { ExplorerNode }
	const Opts: ArrangeOptions = Options or {}
	const Hide = if Opts.ShowHidden == true then nil else Opts.Hidden
	local Out: { ExplorerNode } = {}
	for _, Entry in List do
		if Hide ~= nil then
			const Succeeded, Hidden = pcall(Hide, Entry)
			if Succeeded and Hidden == true then
				continue
			end
		end
		table.insert(Out, Entry)
	end
	const Order = Opts.Sort
	if Order ~= nil then
		const Sorted = table.clone(Out)
		const Succeeded = pcall(function()
			table.sort(Sorted, Order)
		end)
		if Succeeded then
			Out = Sorted
		end
	end
	return Out
end

const function EnumsMatch(ALocal: ValueTypes.ValueType, B: ValueTypes.ValueType): boolean
	const EnumA = ValueTypes.EnumOf(ALocal)
	const EnumB = ValueTypes.EnumOf(B)
	if EnumA ~= nil or EnumB ~= nil then
		return EnumA == EnumB
	end
	return ALocal.Enum == B.Enum
end

const function MergeNumericConstraints(
	AType: ValueTypes.ValueType,
	BType: ValueTypes.ValueType,
	MutableType: () -> ValueTypes.ValueType
): boolean
	const NextMin = if AType.Min ~= nil and BType.Min ~= nil
		then math.max(AType.Min, BType.Min)
		else AType.Min or BType.Min
	const NextMax = if AType.Max ~= nil and BType.Max ~= nil
		then math.min(AType.Max, BType.Max)
		else AType.Max or BType.Max
	const NextInt: boolean? = if AType.Integer == true or BType.Integer == true then true else nil
	const NextName: string? = if AType.Name == "float" or BType.Name == "float"
		then "float"
		elseif AType.Name == BType.Name then AType.Name
		else nil
	if NextMin ~= nil and NextMax ~= nil and NextMin > NextMax then
		return false
	end
	if NextMin ~= AType.Min or NextMax ~= AType.Max or NextInt ~= AType.Integer or NextName ~= AType.Name then
		const NextType = MutableType()
		NextType.Min = NextMin
		NextType.Max = NextMax
		NextType.Integer = NextInt
		NextType.Name = NextName
	end
	return true
end

const function MergeCommonConstraints(
	AType: ValueTypes.ValueType,
	BType: ValueTypes.ValueType,
	MutableType: () -> ValueTypes.ValueType
)
	const NextOptional: boolean? = if AType.Optional == false or BType.Optional == false
		then false
		elseif AType.Optional == true and BType.Optional == true then true
		else nil
	const NextAsset = if AType.Asset == BType.Asset then AType.Asset else nil
	const NextMaxLength = if AType.MaxLength ~= nil and BType.MaxLength ~= nil
		then math.min(AType.MaxLength, BType.MaxLength)
		else AType.MaxLength or BType.MaxLength
	const NextStep = if AType.Step == BType.Step then AType.Step else nil
	const NextMultiline: boolean? = if AType.Multiline == false or BType.Multiline == false
		then false
		elseif AType.Multiline == true and BType.Multiline == true then true
		else nil
	if
		NextOptional ~= AType.Optional
		or NextAsset ~= AType.Asset
		or NextMaxLength ~= AType.MaxLength
		or NextStep ~= AType.Step
		or NextMultiline ~= AType.Multiline
	then
		const NextType = MutableType()
		NextType.Optional = NextOptional
		NextType.Asset = NextAsset
		NextType.MaxLength = NextMaxLength
		NextType.Step = NextStep
		NextType.Multiline = NextMultiline
	end
end

--[[
Intersects property metadata across multiple selected items, keeping properties shared with compatible type
(`kind`, `enum`, `className`, and overlapping numeric bounds), propagating `readOnly` and `deprecated`, and
cloning before mutating nested tables.
]]
function ExplorerTypes.Merge(Lists: { { PropertyInfo } }): { PropertyInfo }
	const Unique: { { PropertyInfo } } = {}
	const Seen: { [{ PropertyInfo }]: boolean } = {}
	for _, List in Lists do
		if not Seen[List] then
			Seen[List] = true
			table.insert(Unique, List)
		end
	end
	const First = Unique[1]
	if First == nil then
		return {}
	end
	if #Unique == 1 then
		return First
	end
	const Others: { { [string]: PropertyInfo } } = {}
	for Index = 2, #Unique do
		const ByName: { [string]: PropertyInfo } = {}
		for _, Info in Unique[Index] do
			ByName[Info.Name] = Info
		end
		table.insert(Others, ByName)
	end
	const Out: { PropertyInfo } = {}
	for _, Info in First do
		local Merged = Info
		local ClonedInfo = false
		local ClonedType = false
		const function MutableInfo(): PropertyInfo
			if not ClonedInfo then
				ClonedInfo = true
				Merged = table.clone(Merged)
			end
			return Merged
		end
		const function MutableType(): ValueTypes.ValueType
			const Copy = MutableInfo()
			if not ClonedType then
				ClonedType = true
				Copy.Type = table.clone(Copy.Type)
			end
			return Copy.Type
		end
		local Shared = true
		for _, ByName in Others do
			const OtherLocal = ByName[Info.Name]
			if
				OtherLocal == nil
				or OtherLocal.Type.Kind ~= Merged.Type.Kind
				or not EnumsMatch(Merged.Type, OtherLocal.Type)
				or (Merged.Type.Kind == "Instance" and Merged.Type.ClassName ~= OtherLocal.Type.ClassName)
			then
				Shared = false
				break
			end
			const AType, BType = Merged.Type, OtherLocal.Type
			if AType.Kind == "number" and not MergeNumericConstraints(AType, BType, MutableType) then
				Shared = false
				break
			end
			MergeCommonConstraints(Merged.Type, BType, MutableType)
			if Merged.ReadOnly == nil and OtherLocal.ReadOnly ~= nil then
				MutableInfo().ReadOnly = OtherLocal.ReadOnly
			end
			if Merged.Deprecated == nil and OtherLocal.Deprecated ~= nil then
				MutableInfo().Deprecated = OtherLocal.Deprecated
			end
		end
		if Shared then
			table.insert(Out, Merged)
		end
	end
	return Out
end

--[[
Groups `infos` into category sections ordered by `order` (defaulting to `ExplorerTypes.CATEGORIES`), preserving
first-seen order for unlisted categories and defaulting missing `category` fields to `"Other"`.
]]
function ExplorerTypes.Group(Infos: { PropertyInfo }, Order: { string }?): { PropertySectionGroup }
	const Rank: { [string]: number } = {}
	for Index, Category in Order or ExplorerTypes.CATEGORIES do
		Rank[Category] = Index
	end
	const Sections: { PropertySectionGroup } = {}
	const ByCategory: { [string]: PropertySectionGroup } = {}
	for _, Info in Infos do
		const Category = Info.Category or "Other"
		local Section = ByCategory[Category]
		if Section == nil then
			Section = { Category = Category, Items = {} }
			ByCategory[Category] = Section
			table.insert(Sections, Section)
		end
		table.insert(Section.Items, Info)
	end
	const Seen: { [PropertySectionGroup]: number } = {}
	for Index, Section in Sections do
		Seen[Section] = Index
	end
	table.sort(Sections, function(ALocal: PropertySectionGroup, B: PropertySectionGroup): boolean
		const Left, Right = Rank[ALocal.Category], Rank[B.Category]
		if Left ~= nil and Right ~= nil then
			return Left < Right
		elseif Left ~= nil or Right ~= nil then
			return Left ~= nil
		end
		return Seen[ALocal] < Seen[B]
	end)
	return Sections
end

--[[
Validates a Roblox attribute name against length (`NAME_LIMIT = 100`), allowed characters (`[A-Za-z0-9._/-]`),
non-empty requirement, and reserved `"RBX"` prefix rules, returning `nil` when valid or a failure message.
]]
function ExplorerTypes.ValidateAttributeName(Name: string, Strings: AttributeNameStrings?): string?
	const Given: AttributeNameStrings = Strings or {}
	if Name == "" then
		return Given.NameEmpty or DEFAULT_ATTRIBUTE_STRINGS.NameEmpty
	elseif #Name > ExplorerTypes.NAME_LIMIT then
		return (Given.TooLong or DEFAULT_ATTRIBUTE_STRINGS.TooLong)(ExplorerTypes.NAME_LIMIT)
	elseif string.find(Name, "[^%w%._/%-]") ~= nil then
		return Given.NameCharacters or DEFAULT_ATTRIBUTE_STRINGS.NameCharacters
	elseif string.sub(Name, 1, 3) == "RBX" then
		return Given.NameReserved or DEFAULT_ATTRIBUTE_STRINGS.NameReserved
	end
	return nil
end

return table.freeze(ExplorerTypes)
