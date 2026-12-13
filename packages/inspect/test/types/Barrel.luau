--!strict
--[[
	Compile-time checks: the barrel types every path and type alias it exports (`Interfacer`, `ValueTypes`,
	`ExplorerTypes`, `InstanceTree`, `InstanceProperties`, and `Namespace`). `fail/Barrel.luau` checks that bad input
	errors.
]]

const Interfacer = require("../../../../src/Core")
const InterfacerInspect = require("../../../../src/Inspect")

const CFrame = Interfacer.Compat.CFrame
const Vector3 = Interfacer.Compat.Vector3

const _ns: InterfacerInspect.Namespace = InterfacerInspect
const _flux: Interfacer.Namespace = InterfacerInspect.Interfacer
const _count: Interfacer.Node<number> = InterfacerInspect.Interfacer.Signal(1)
const _compatColor: Color3 = Interfacer.Compat.Color3.new(1, 0, 0)

-- ValueTypes types and helpers.
const _val: InterfacerInspect.Value = 42
const _asset: InterfacerInspect.AssetKind = "audio"
const _bounds: InterfacerInspect.Bounds = { Integer = true, Min = 0, Max = 10 }
const _opts: InterfacerInspect.ValueTypeOptions = { Integer = true, Min = 0, Max = 10 }
const _vt: InterfacerInspect.ValueType = InterfacerInspect.ValueTypes.TypeFor("int", _opts)
const _codec: InterfacerInspect.Codec<InterfacerInspect.Value>? = InterfacerInspect.ValueTypes.Codec(_vt.Kind)
const _parts: InterfacerInspect.Parts<InterfacerInspect.Value>? = InterfacerInspect.ValueTypes.Parts("Vector3")
const _flags: InterfacerInspect.Flags<InterfacerInspect.Value>? = InterfacerInspect.ValueTypes.FlagKind("Faces")
const _editable: boolean = InterfacerInspect.ValueTypes.Editable(_vt)
const _typed: boolean = InterfacerInspect.ValueTypes.Typed(_vt)
const _formatted: string = InterfacerInspect.ValueTypes.Format(_val, _vt)
const _okParse, _parsedVal = InterfacerInspect.ValueTypes.Parse("5", _vt)
const _def: InterfacerInspect.Value = InterfacerInspect.ValueTypes.Default(_vt)
const _eq: boolean = InterfacerInspect.ValueTypes.Equal(1, 1)
const _look: CFrame? = InterfacerInspect.ValueTypes.CFrame.LookAt(Vector3.zero, Vector3.zAxis, Vector3.xAxis)
const _finiteCf: boolean = InterfacerInspect.ValueTypes.CFrame.IsFinite(CFrame.identity)
const _phys: PhysicalProperties = InterfacerInspect.ValueTypes.PhysicsStart(nil)

-- ExplorerTypes.
const _rootId: string = InterfacerInspect.ExplorerTypes.ROOT
const _node: InterfacerInspect.ExplorerNode = { Id = "1", Name = "Workspace", ClassName = "Workspace", Branch = true }
const _arrangeOpts: InterfacerInspect.ArrangeOptions = { ShowHidden = true }
const _arranged: { InterfacerInspect.ExplorerNode } = InterfacerInspect.ExplorerTypes.Arrange({ _node }, _arrangeOpts)
const _propInfo: InterfacerInspect.PropertyInfo = { Name = "Name", Category = "Data", Type = { Kind = "string" } }
const _group: InterfacerInspect.PropertySectionGroup = { Category = "Data", Items = { _propInfo } }
const _groups: { InterfacerInspect.PropertySectionGroup } = InterfacerInspect.ExplorerTypes.Group({ _propInfo })
const _merged: { InterfacerInspect.PropertyInfo } = InterfacerInspect.ExplorerTypes.Merge({ { _propInfo } })
const _nameStrings: InterfacerInspect.AttributeNameStrings = { NameEmpty = "Empty" }
const _validMsg: string? = InterfacerInspect.ExplorerTypes.ValidateAttributeName("Speed", _nameStrings)

const _propAdapter: InterfacerInspect.PropertyAdapter = {
	Properties = function(_id: string): { InterfacerInspect.PropertyInfo }
		return { _propInfo }
	end,
	Get = function(_id: string, _name: string): any
		return "Workspace"
	end,
	Destroy = function(_self: any) end,
}

const _explorerAdapter: InterfacerInspect.ExplorerAdapter = {
	Roots = Interfacer.Signal({ _node }),
	SearchAsync = function(_query: string): { InterfacerInspect.ExplorerNode }
		return {}
	end,
	Properties = _propAdapter,
	Destroy = function(_self: any) end,
}

-- Live InstanceTree and InstanceProperties adapters.
const _treeOpts: InterfacerInspect.InstanceTreeOptions = { Root = workspace, Properties = true }
const _treeWithPropOpts: InterfacerInspect.InstanceTreeOptions = { Root = workspace, Properties = { Interval = 0.5 } }
const _treeAdapter: InterfacerInspect.InstanceTreeAdapter = InterfacerInspect.InstanceTree.Adapter(_treeOpts)
const _destroyTree: (self: any) -> () = _treeAdapter.Destroy
const _cleanTree: Interfacer.Cleanable = _treeAdapter
const _searchAsync: ((query: string) -> { InterfacerInspect.ExplorerNode })? = _treeAdapter.SearchAsync
const _propsOpts: InterfacerInspect.InstancePropertiesOptions = {
	Instance = function(_id: string): Instance?
		return workspace
	end,
	WatchLimit = 10,
	Set = function(): (boolean, string?)
		return true, nil
	end,
	SetAttribute = function(): (boolean, string?)
		return true, nil
	end,
}
const _propsAdapter: InterfacerInspect.InstancePropertiesAdapter = InterfacerInspect.InstanceProperties.Adapter(_propsOpts)
const _destroyProps: (self: any) -> () = _propsAdapter.Destroy
const _cleanProps: Interfacer.Cleanable = _propsAdapter
Interfacer.Dispose(_treeAdapter)
Interfacer.Dispose(_propsAdapter)

const _keep = {
	_ns :: any,
	_flux,
	_count,
	_compatColor,
	_asset,
	_bounds,
	_codec,
	_parts,
	_flags,
	_editable,
	_typed,
	_formatted,
	_okParse,
	_parsedVal,
	_def,
	_eq,
	_look,
	_finiteCf,
	_phys,
	_rootId,
	_arranged,
	_group,
	_groups,
	_merged,
	_validMsg,
	_explorerAdapter,
	_treeWithPropOpts,
	_treeAdapter,
	_destroyTree,
	_cleanTree,
	_searchAsync,
	_propsAdapter,
	_destroyProps,
	_cleanProps,
}
const _expBase: InterfacerInspect.ExplorerAdapterBase = _treeAdapter
const _propBase: InterfacerInspect.PropertyAdapterBase = _propsAdapter
const _ = { _keep, _expBase, _propBase }

return nil
