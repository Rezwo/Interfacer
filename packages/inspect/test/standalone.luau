--!strict
-- Bare-Luau compatibility smoke suite for InterfacerInspect (runs directly under `luau` without sert mocks).

assert(
	game == nil
		and workspace == nil
		and Instance == nil
		and Enum == nil
		and Color3 == nil
		and Vector2 == nil
		and Vector3 == nil
		and CFrame == nil
		and UDim == nil
		and UDim2 == nil
		and Rect == nil
		and NumberRange == nil
		and NumberSequence == nil
		and ColorSequence == nil
		and Font == nil
		and TweenInfo == nil
		and task == nil,
	"standalone smoke suite must run with zero Roblox globals"
)

const InterfacerInspect = require("../../../src/Inspect")
const Interfacer = InterfacerInspect.Interfacer
const ValueTypes = InterfacerInspect.ValueTypes
const ExplorerTypes = InterfacerInspect.ExplorerTypes
const InstanceTree = InterfacerInspect.InstanceTree
const InstanceProperties = InterfacerInspect.InstanceProperties

assert(Interfacer.Compat.IsRoblox == false, "standalone runs with isRoblox == false")
assert(Interfacer.Clock.IsManual() == true, "Clock defaults to manual outside Roblox")

-- ValueTypes: scalar codecs and pure-Luau helpers work cleanly outside Roblox.
assert(ValueTypes.Editable({ Kind = "boolean" }) == true)
assert(ValueTypes.Editable({ Kind = "string" }) == true)
assert(ValueTypes.Editable({ Kind = "number" }) == true)
assert(ValueTypes.Editable({ Kind = "ContentId" }) == true)
assert(ValueTypes.Editable({ Kind = "Content" }) == true)
assert(ValueTypes.Editable({ Kind = "ProtectedString" }) == false)

assert(ValueTypes.Format(42) == "42")
assert(ValueTypes.Format(-0) == "0")
assert(ValueTypes.Format(0 / 0) == "nan")
assert(ValueTypes.Format(true) == "true")
assert(ValueTypes.Format(nil, { Kind = "Instance" }) == "None")
assert(ValueTypes.Format(nil, { Kind = "PhysicalProperties" }) == "Default")

const okNum, parsedNum = ValueTypes.Parse(" 12.5 ", ValueTypes.TypeFor("float"))
assert(okNum == true and parsedNum == 12.5)
const okInt, parsedInt = ValueTypes.Parse("-7", ValueTypes.TypeFor("int"))
assert(okInt == true and parsedInt == -7)
const okBool, parsedBool = ValueTypes.Parse("yes", ValueTypes.TypeFor("bool"))
assert(okBool == true and parsedBool == true)
const okStr, parsedStr = ValueTypes.Parse("hello", { Kind = "string", MaxLength = 10 })
assert(okStr == true and parsedStr == "hello")
const okAsset, parsedAsset = ValueTypes.Parse("12345", { Kind = "ContentId" })
assert(okAsset == true and parsedAsset == "rbxassetid://12345")
const okContent, parsedContent = ValueTypes.Parse("99", { Kind = "Content" })
assert(okContent == true and (parsedContent :: any).Uri == "rbxassetid://99")
assert(ValueTypes.Equal(0 / 0, 0 / 0) == true)
assert(ValueTypes.Color("#ff0000") == nil, "color() returns nil cleanly outside Roblox")

-- All 12 Interfacer.Compat datatypes plus Roblox-only datatypes report unavailability cleanly instead of crashing.
const unavailableKinds = {
	"Vector2",
	"Vector3",
	"CFrame",
	"Color3",
	"UDim",
	"UDim2",
	"Rect",
	"NumberRange",
	"NumberSequence",
	"ColorSequence",
	"Font",
	"TweenInfo",
	"Axes",
	"BrickColor",
	"DateTime",
	"EnumItem",
	"Faces",
	"Path2DControlPoint",
	"PhysicalProperties",
	"Ray",
	"Region3",
	"Region3int16",
	"SecurityCapabilities",
	"Vector2int16",
	"Vector3int16",
}
for _, kind in unavailableKinds do
	const vt = ValueTypes.TypeFor(kind)
	assert(ValueTypes.Editable(vt) == false, `{kind} must not be editable outside Roblox`)
	assert(ValueTypes.Typed(vt) == false, `{kind} must not be typed outside Roblox`)
	const ok, reason = ValueTypes.Parse("1, 2, 3", vt)
	assert(ok == false and reason == "Datatype unavailable outside Roblox", `{kind} parse: {tostring(reason)}`)
	assert(ValueTypes.Default(vt) == nil, `{kind} default must be nil outside Roblox`)
end

-- ExplorerTypes: Explorer and PropertySheet contract helpers run purely in Luau.
const nodes: { InterfacerInspect.ExplorerNode } = {
	{ Id = "2", Name = "Beta", ClassName = "Folder" },
	{ Id = "1", Name = "Alpha", ClassName = "Part" },
	{ Id = "3", Name = "Cam", ClassName = "Camera" },
}
const arranged = ExplorerTypes.Arrange(nodes, {
	Hidden = function(node)
		return node.ClassName == "Camera"
	end,
	Sort = function(a, b)
		return a.Name < b.Name
	end,
})
assert(#arranged == 2 and arranged[1].Name == "Alpha" and arranged[2].Name == "Beta")
const merged = ExplorerTypes.Merge({
	{
		{ Name = "Name", Category = "Data", Type = { Kind = "string" } },
		{ Name = "Opacity", Category = "Appearance", Type = { Kind = "number", Min = 0, Max = 10 } },
	},
	{
		{ Name = "Name", Category = "Data", Type = { Kind = "string" } },
		{ Name = "Opacity", Category = "Appearance", Type = { Kind = "number", Min = 2, Max = 8 } },
	},
})
assert(#merged == 2 and merged[2].Type.Min == 2 and merged[2].Type.Max == 8)
const grouped = ExplorerTypes.Group(merged)
assert(#grouped == 2 and grouped[1].Category == "Appearance" and grouped[2].Category == "Data")
assert(ExplorerTypes.ValidateAttributeName("Speed_1") == nil)
assert(ExplorerTypes.ValidateAttributeName("RBXReserved") ~= nil)

-- Plain-table mock instances for non-Roblox InstanceTree / InstanceProperties paths.
const function makeSignal()
	const listeners: { (...any) -> () } = {}
	return {
		Connect = function(_self: any, fn: (...any) -> ())
			table.insert(listeners, fn)
			return {
				Disconnect = function()
					const index = table.find(listeners, fn)
					if index ~= nil then
						table.remove(listeners, index)
					end
				end,
			}
		end,
		Once = function(self: any, fn: (...any) -> ())
			local conn: any = nil
			conn = self:Connect(function(...: any)
				if conn ~= nil then
					conn:Disconnect()
				end
				fn(...)
			end)
			return conn
		end,
		Fire = function(_self: any, ...: any)
			for _, fn in table.clone(listeners) do
				fn(...)
			end
		end,
	}
end

const function makeNode(name: string, className: string, parent: any?): any
	const children: { any } = {}
	const attrs: { [string]: any } = {}
	const tags: { string } = {}
	const propSignals: { [string]: any } = {}
	const node: any = {
		Name = name,
		ClassName = className,
		Parent = parent,
		ChildAdded = makeSignal(),
		ChildRemoved = makeSignal(),
		DescendantRemoving = makeSignal(),
		Destroying = makeSignal(),
		Changed = makeSignal(),
		AttributeChanged = makeSignal(),
	}
	function node:GetChildren()
		return table.clone(children)
	end
	function node:GetDescendants()
		const out: { any } = {}
		const function walk(container: any)
			for _, child in container:GetChildren() do
				table.insert(out, child)
				walk(child)
			end
		end
		walk(self)
		return out
	end
	function node:FindFirstChildWhichIsA(_className: string)
		return children[1]
	end
	function node:IsDescendantOf(ancestor: any): boolean
		local current = self.Parent
		while current ~= nil do
			if current == ancestor then
				return true
			end
			current = current.Parent
		end
		return false
	end
	function node:IsA(target: string): boolean
		return self.ClassName == target
	end
	function node:GetPropertyChangedSignal(prop: string)
		if propSignals[prop] == nil then
			propSignals[prop] = makeSignal()
		end
		return propSignals[prop]
	end
	function node:GetAttributes()
		return table.clone(attrs)
	end
	function node:GetAttribute(attrName: string)
		return attrs[attrName]
	end
	function node:SetAttribute(attrName: string, value: any)
		attrs[attrName] = value
		self.AttributeChanged:Fire(attrName)
	end
	function node:GetTags()
		return table.clone(tags)
	end
	function node:AddTag(tag: string)
		if table.find(tags, tag) == nil then
			table.insert(tags, tag)
		end
	end
	function node:RemoveTag(tag: string)
		const index = table.find(tags, tag)
		if index ~= nil then
			table.remove(tags, index)
		end
	end
	function node:GetFullName(): string
		return if self.Parent ~= nil then `{self.Parent:GetFullName()}.{self.Name}` else self.Name
	end
	if parent ~= nil then
		table.insert(parent._children, node)
		parent.ChildAdded:Fire(node)
	end
	node._children = children
	return node
end

const mockRoot = makeNode("Root", "Folder", nil)
const mockFolder = makeNode("FolderA", "Folder", mockRoot)
const mockLeaf = makeNode("LeafPart", "Part", mockFolder)

-- InstanceProperties non-Roblox path, including `default` when `Instance == nil` and `:Destroy()`.
assert(#InstanceProperties.Reflect("Part") == 0)
const byId: { [string]: any } = { leaf = mockLeaf }
const propsAdapter = InstanceProperties.Adapter({
	Instance = function(id: string): Instance?
		return byId[id]
	end,
})
assert(#propsAdapter.Properties("leaf") == 0)
assert(propsAdapter.Get("leaf", "Name") == "LeafPart")
const hasDefault, defaultVal = (propsAdapter.Default :: any)("leaf", "Transparency")
assert(hasDefault == false and defaultVal == nil, "InstanceProperties.default must not crash when Instance == nil")
const okAttr = (propsAdapter.SetAttribute :: any)({ "leaf" }, "Rank", 3)
assert(okAttr == true and (propsAdapter.Attributes :: any)("leaf").Rank == 3)
const okTag = (propsAdapter.AddTag :: any)({ "leaf" }, "Hero")
assert(okTag == true and (propsAdapter.Tags :: any)("leaf")[1] == "Hero")
propsAdapter:Destroy()
propsAdapter:Destroy() -- idempotent

-- InstanceTree non-Roblox path, synchronous `search` inside `Interfacer.Computed`, `searchAsync` tracking guard, and `:Destroy()`.
const tree = InstanceTree.Adapter({
	Root = mockRoot,
	Properties = true,
})
const rootRows = tree.Roots:Peek()
assert(#rootRows == 1 and rootRows[1].Name == "FolderA" and rootRows[1].Branch == true)
const folderId = tree.Id(mockFolder) :: string
const childRows = (tree.Children :: any)(folderId)
assert(#childRows == 1 and childRows[1].Name == "LeafPart")
assert((tree.Path :: any)(childRows[1].Id) == "FolderA")

const treePropDefaultOk, treePropDefaultVal = ((tree.Properties :: any).Default)("i2", "Transparency")
assert(treePropDefaultOk == false and treePropDefaultVal == nil)

local computedHits: { InterfacerInspect.ExplorerNode } = {}
local asyncGuarded = false
const computedScope = Interfacer.Scope(function()
	const query = Interfacer.Signal("LeafPart")
	const derived = Interfacer.Computed(function()
		return (tree.Search :: any)(query())
	end)
	computedHits = derived()
	const badDerived = Interfacer.Computed(function()
		const ok, err = pcall(tree.SearchAsync :: any, "LeafPart")
		if not ok and string.find(tostring(err), "reactive computation", 1, true) ~= nil then
			asyncGuarded = true
		end
		return ok
	end)
	assert(badDerived() == false)
end)
assert(#computedHits == 1 and computedHits[1].Name == "LeafPart")
assert(asyncGuarded == true, "searchAsync must throw inside Interfacer.Computed")
computedScope:Destroy()

-- Direct Interfacer.Cleanup / Interfacer.Dispose integration via :Destroy().
const cleanupScope = Interfacer.Scope(function()
	Interfacer.Cleanup(tree)
end)
cleanupScope:Destroy()
tree:Destroy() -- idempotent after scope disposal

const disposeProps = InstanceProperties.Adapter({
	Instance = function(id: string): Instance?
		return byId[id]
	end,
})
Interfacer.Dispose(disposeProps)
disposeProps:Destroy() -- idempotent

print("standalone inspect ok")
