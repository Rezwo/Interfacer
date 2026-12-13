--!strict
--[[
Roblox Instance reflection, explorer/property adapters, Studio property semantics, and value codecs for Interfacer.
Zero UI dependencies so server tools and non-UI plugins can depend on it directly.
]]

const ExplorerTypes = require("@self/ExplorerTypes")
const Interfacer = require("./Core")
const InstanceProperties = require("@self/InstanceProperties")
const InstanceTree = require("@self/InstanceTree")
const ValueTypes = require("@self/ValueTypes")

--[[
Opaque value accepted and returned by `ValueTypes` formatters, parsers, defaults, and equality checks.
]]
export type Value = ValueTypes.Value
--[[
Asset kind hint (`"image"`, `"audio"`, `"mesh"`, `"animation"`, or `"other"`) attached to asset-backed `ValueType` entries.
]]
export type AssetKind = ValueTypes.AssetKind
--[[
Numeric validation constraints (`integer`, `min`, `max`) shared by number codecs and `Parts<T>` descriptors.
]]
export type Bounds = ValueTypes.Bounds
--[[
Optional schema metadata (enum reference, class constraint, asset kind, numeric bounds, and string/nullability hints) on a `ValueType`.
]]
export type ValueTypeOptions = ValueTypes.ValueTypeOptions
--[[
Schema descriptor for a Roblox datatype or primitive (`kind` plus optional constraints from `ValueTypeOptions`).
]]
export type ValueType = ValueTypes.ValueType
--[[
Formatting, text parsing, default construction, and equality contract for a single `ValueType` kind `T`.
]]
export type Codec<T> = ValueTypes.Codec<T>
--[[
Component splitter and joiner for multi-number datatypes (`Vector3`, `UDim2`, `Rect`, `Ray`, `Region3`).
]]
export type Parts<T> = ValueTypes.Parts<T>
--[[
Bitmask and flag-set inspection and construction contract for `Faces`, `Axes`, and `SecurityCapabilities`.
]]
export type Flags<T> = ValueTypes.Flags<T>

--[[
Serializable descriptor for one node in an explorer tree (`id`, `name`, `className`, optional `branch` flag, and optional `children`).
]]
export type ExplorerNode = ExplorerTypes.ExplorerNode
--[[
Core explorer tree data source and mutation adapter contract without the `Destroy` method.
]]
export type ExplorerAdapterBase = ExplorerTypes.ExplorerAdapterBase
--[[
Explorer tree data source and mutation adapter contract, including optional `Destroy`.
]]
export type ExplorerAdapter = ExplorerTypes.ExplorerAdapter
--[[
Filtering and sorting options accepted by `ExplorerTypes.Arrange`.
]]
export type ArrangeOptions = ExplorerTypes.ArrangeOptions
--[[
Metadata for one reflected or inspected property (`name`, `category`, `type`, `readOnly`, `deprecated`).
]]
export type PropertyInfo = ExplorerTypes.PropertyInfo
--[[
Core properties, attributes, and tags adapter contract keyed by explorer id, without the `Destroy` method.
]]
export type PropertyAdapterBase = ExplorerTypes.PropertyAdapterBase
--[[
Properties, attributes, and tags adapter contract keyed by explorer id, including optional `Destroy`.
]]
export type PropertyAdapter = ExplorerTypes.PropertyAdapter
--[[
Grouped category section (`category` and `items`) returned by `ExplorerTypes.Group`.
]]
export type PropertySectionGroup = ExplorerTypes.PropertySectionGroup
--[[
Custom error-message overrides accepted by `ExplorerTypes.ValidateAttributeName`.
]]
export type AttributeNameStrings = ExplorerTypes.AttributeNameStrings

--[[
Configuration table accepted by `InstanceTree.Adapter`.
]]
export type InstanceTreeOptions = InstanceTree.Options
--[[
Live instance explorer adapter handle returned by `InstanceTree.Adapter`.
]]
export type InstanceTreeAdapter = InstanceTree.Adapter

--[[
Property-adapter options accepted inline under `InstanceTree.Options.properties`.
]]
export type InstancePropertiesTreeOptions = InstanceProperties.TreeOptions
--[[
Configuration table accepted by `InstanceProperties.Adapter`.
]]
export type InstancePropertiesOptions = InstanceProperties.Options
--[[
Live instance property adapter handle returned by `InstanceProperties.Adapter`.
]]
export type InstancePropertiesAdapter = InstanceProperties.Adapter

const InterfacerInspect = table.freeze({
	--[[
	Re-exported shared `Interfacer` core library namespace used by `InterfacerInspect`.
	]]
	Interfacer = (Interfacer :: any) :: Interfacer.Namespace,
	--[[
	Pure Roblox value schemas, codecs, parsers, formatters, defaults, equality, parts, flag sets, and `CFrame` helpers.
	]]
	ValueTypes = ValueTypes,
	--[[
	Explorer and property adapter contracts, sentinel ids, sibling arrangement, category grouping, and attribute name validation.
	]]
	ExplorerTypes = ExplorerTypes,
	--[[
	Reactive `ExplorerAdapter` factory over a live Roblox `Instance` hierarchy.
	]]
	InstanceTree = InstanceTree,
	--[[
	`ReflectionService`-backed `PropertyAdapter` factory with security-isolated reflection, silent-property polling, and attribute/tag editing.
	]]
	InstanceProperties = InstanceProperties,
})

--[[
Exact module table type of `InterfacerInspect` (`typeof(InterfacerInspect)`).
]]
export type Namespace = typeof(InterfacerInspect)

return InterfacerInspect
