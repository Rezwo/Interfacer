--!strict
--[[
	Compile-fail checks for the InterfacerInspect barrel and sub-modules. Lint requires a type error on each marked line.
]]

const InterfacerInspect = require("../../../../../src/Inspect")

-- Touch a real export first so missing-key checks stay active across large barrel tables.
const _missingVT = InterfacerInspect.ValueTypes.nonexistent -- expect-error: ValueTypes has no such export
const _missing = InterfacerInspect.nonexistent -- expect-error: barrel has no such export
const _noCompat = InterfacerInspect.Compat -- expect-error: Compat was removed; use Interfacer.Compat
const _noTesting = InterfacerInspect.Testing -- expect-error: Testing is internal to test suites
const _noPropertySections = InterfacerInspect.PropertySections -- expect-error: merged into ExplorerTypes
const _noDefine = InterfacerInspect.ValueTypes.define -- expect-error: define was removed
const _noTopLookAt = InterfacerInspect.ValueTypes.lookAt -- expect-error: moved to ValueTypes.CFrame.lookAt
const _badTypeFor = InterfacerInspect.ValueTypes.TypeFor(123) -- expect-error: name must be a string
const _badEditable = InterfacerInspect.ValueTypes.Editable({ Kind = 123 }) -- expect-error: kind must be a string
const _badAsset: InterfacerInspect.AssetKind = "video" -- expect-error: AssetKind excludes "video"
const _badArrange = InterfacerInspect.ExplorerTypes.Arrange({}, { ShowHidden = "yes" }) -- expect-error: showHidden is a boolean
const _badArrangeRet: string = InterfacerInspect.ExplorerTypes.Arrange({}) -- expect-error: arrange returns { ExplorerNode }
const _badValidate = InterfacerInspect.ExplorerTypes.ValidateAttributeName(5) -- expect-error: attribute name is a string
const _badGroup: InterfacerInspect.PropertySectionGroup = { Category = "Data", properties = {} } -- expect-error: group uses items, not properties
const _badTree = InterfacerInspect.InstanceTree.Adapter({}) -- expect-error: root is required
const _badProps = InterfacerInspect.InstanceProperties.Adapter({}) -- expect-error: instance lookup is required
const _badBounds: InterfacerInspect.Bounds = { Min = "nope" } -- expect-error: Bounds.min must be a number
const _badWatchLimit: InterfacerInspect.InstancePropertiesOptions = {
	Instance = function()
		return nil
	end,
	WatchLimit = "many", -- expect-error: watchLimit must be a number
}
const _leakedProps: InterfacerInspect.InstanceTreeProps = nil :: any -- expect-error: *Props aliases are not exported from the barrel
const _treeAdapter: InterfacerInspect.InstanceTreeAdapter = InterfacerInspect.InstanceTree.Adapter({ Root = workspace })
const _oldTreeDestroy = _treeAdapter.destroy -- expect-error: adapters use :Destroy(), not .destroy
const _propsAdapter: InterfacerInspect.InstancePropertiesAdapter = InterfacerInspect.InstanceProperties.Adapter({
	Instance = function()
		return nil
	end,
})
const _oldPropsDestroy = _propsAdapter.destroy -- expect-error: adapters use :Destroy(), not .destroy

return nil
