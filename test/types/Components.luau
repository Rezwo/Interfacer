--!strict
--[[
	Compile-time checks for the component authoring API. `luau-lsp analyze` type-checks this file during lint; it is
	never run. A regression in Interfacer.Props, Component, Children, split, scope, or cleanup surfaces here as a lint
	error.
]]

const Interfacer = require("../../src")

type ButtonProps = Interfacer.Props<"TextButton", {
	Label: Interfacer.Reactive<string>,
	variant: Interfacer.Reactive<"filled" | "tonal">?,
	onClick: (() -> ())?,
}>

const OWN: { "Label" | "variant" | "onClick" } = { "Label", "variant", "onClick" }

const Button: Interfacer.Component<ButtonProps, TextButton> = function(props: ButtonProps): TextButton
	const own, rest = Interfacer.Split(props, OWN)
	return Interfacer.Edit(Interfacer.New("TextButton")({
		Text = own.Label,
		Activated = function()
			const onClick = own.onClick
			if onClick then
				onClick()
			end
		end,
	}))(rest)
end

const children: Interfacer.Children = {
	Button({
		Label = "Save",
		variant = "tonal",
		Size = UDim2.fromOffset(120, 40),
		onClick = function() end,
	}),
	Interfacer.Show(true, function()
		return Interfacer.New("Frame")({})
	end),
	function(instance: Instance)
		print(instance.Name)
	end,
}

const _panel: Frame = Interfacer.New("Frame")({
	Name = "Panel",
	Interfacer.Shadow({ BlurRadius = 6, Mode = "text", Inset = true, Offset = Vector2.new(0, 2) }),
	children,
})

-- A scope body may return nothing, and a stored `() -> ()` (an unsubscribe) is a valid cleanup.
const unsubscribe: () -> () = function() end
const _scope: Interfacer.Scope = Interfacer.Scope(function()
	Interfacer.Cleanup(unsubscribe)
end)
const _hereFn: Interfacer.Here = Interfacer.Here()
const _clockSlot: Interfacer.ClockSlot = Interfacer.Clock.Slot()

const function TakeComp(props: ButtonProps): Frame
	const children, rest = Interfacer.TakeChildren(props, 0)
	return Interfacer.New("Frame")({ rest, children })
end
const _taken: Frame = TakeComp({ Label = "Taken" })

const stats = Interfacer.CreateStore({ hp = 100, Name = "Hero" })
const _hp: number = stats.hp
stats.Name = "Renamed"
assert(stats.Name == "Renamed")

-- Interfacer.Namespace supports dependency injection and frozen parent barrels (`table.freeze`) while keeping callability.
const barrel: { read Interfacer: Interfacer.Namespace } = table.freeze({ Interfacer = Interfacer })
const _nsCall: Interfacer.Node<any> = barrel.Interfacer(0)
const _nsSync: Interfacer.SyncSignal<number> = barrel.Interfacer.Sync("Count", 0)
const _nsFrame: Frame = barrel.Interfacer.New("Frame")({})

type Merged = Interfacer.Merge<{ a: number, b: string }, { b: boolean, c: number }>
const _merged: Merged = { a = 1, b = true, c = 2 }

const SCHEMA_BASE = Interfacer.Own({
	Label = Interfacer.Prop() :: Interfacer.Reactive<string>,
})
const SCHEMA_OWN = Interfacer.Own(SCHEMA_BASE, {
	searchable = Interfacer.Prop() :: boolean?,
	variant = Interfacer.Prop() :: Interfacer.Reactive<"solid" | "tonal">?,
})
type SchemaProps = Interfacer.Props<"Frame", typeof(SCHEMA_OWN)>
const function SchemaComp(props: SchemaProps): Frame
	const own, rest = Interfacer.Split(props, SCHEMA_OWN)
	const _label: Interfacer.Reactive<string> = own.Label
	const _searchable: boolean? = own.searchable
	const _variant: Interfacer.Reactive<"solid" | "tonal">? = own.variant
	return Interfacer.Edit(Interfacer.New("Frame")({}))(rest)
end
const _schemaInst: Frame = SchemaComp({ Label = "Search", searchable = true, variant = "tonal", Name = "Box" })

-- Optional props (`Props?`) and intersection props (`A & B`) split cleanly without losing field types.
const function OptSchemaComp(props: SchemaProps?): Frame
	const own, rest = Interfacer.Split(props, SCHEMA_OWN)
	const _optLabel: Interfacer.Reactive<string>? = own.Label
	const _optVariant: Interfacer.Reactive<"solid" | "tonal">? = own.variant
	return Interfacer.Edit(Interfacer.New("Frame")({}))(rest)
end
const _optInst: Frame = OptSchemaComp(nil)

type IntersectedProps = Interfacer.Props<"Frame"> & { Label: Interfacer.Reactive<string>, Count: number? }
const function IntersectComp(props: IntersectedProps): Frame
	const own, rest = Interfacer.Split(props, { Label = true, Count = true })
	const _iLabel: Interfacer.Reactive<string> = own.Label
	const _iCount: number? = own.Count
	return Interfacer.Edit(Interfacer.New("Frame")({}))(rest)
end
const interInput: IntersectedProps = ({ Label = "Hi", Count = 2, Name = "Inter" } :: any) :: IntersectedProps
const _interInst: Frame = IntersectComp(interInput)
const _partialInter: Interfacer.Partial<IntersectedProps> = {}

const clonedOpt = Interfacer.Split(nil :: SchemaProps?)
const _clonedName: Interfacer.PropValue<string>? = clonedOpt.Name

const DEFAULT_BASE = Interfacer.Own({
	Gap = Interfacer.Prop(8),
})
const DEFAULT_OWN = Interfacer.Own(DEFAULT_BASE, {
	Size = Interfacer.Prop(16),
	Label = Interfacer.Prop() :: Interfacer.Reactive<string>,
})
type DefaultProps = Interfacer.Props<"Frame", typeof(DEFAULT_OWN)>
const function DefaultComp(props: DefaultProps): Frame
	const own, rest = Interfacer.Split(props, DEFAULT_OWN)
	const _gap: number = own.Gap
	const _size: number = own.Size
	const _label: Interfacer.Reactive<string> = own.Label
	const merged = Interfacer.Merge(rest, { Name = "DefaultFrame" })
	return Interfacer.New("Frame")({
		Name = merged.Name,
		Parent = merged.Parent,
		Interfacer.Portal(Interfacer.New("Folder")({}), {
			Interfacer.New("TextLabel")({ Text = "Portaled" }),
		}),
	})
end
const _defaultInst: Frame = DefaultComp({ Label = "Hi" })
const _defaultWithOpt: Frame = DefaultComp({ Label = "Hi", Size = 24, Gap = 4 })

const function OptDefaultComp(props: DefaultProps?): Frame
	const own, _rest = Interfacer.Split(props, DEFAULT_OWN)
	const _gap: number = own.Gap
	const _size: number = own.Size
	return Interfacer.New("Frame")({})
end
const _optDefaultInst: Frame = OptDefaultComp(nil)

const narrowedMerge = Interfacer.Merge({ Size = nil :: number?, Label = "a" }, { Size = 12 })
const _narrowedSize: number = narrowedMerge.Size
const _narrowedLabel: string = narrowedMerge.Label

type BranchConfig = { Gap: number, Shared: string } | { Gap: string, Shared: number }
const branchBase = ({ Gap = 4, Shared = "a" }) :: BranchConfig
const branchOverride = Interfacer.Merge(branchBase, { Shared = true })
const _branchShared: boolean = branchOverride.Shared
const _branchGap: number | string = branchOverride.Gap

const _unmountRoot: () -> () = Interfacer.Mount(function()
	return Interfacer.New("Frame")({})
end, nil :: Instance?)

const reactiveTarget = Interfacer.Signal(nil :: Instance?)
const _unmountReactive: () -> () = Interfacer.Mount(function()
	return Interfacer.New("Frame")({})
end, reactiveTarget)

const function SplitOwnSchemaComp(props: SchemaProps): Frame
	const own, rest = Interfacer.SplitOwn(props, SCHEMA_OWN)
	const _fastLabel: Interfacer.Reactive<string> = own.Label
	const _fastSearchable: boolean? = own.searchable
	const _fastVariant: Interfacer.Reactive<"solid" | "tonal">? = own.variant
	return Interfacer.Edit(Interfacer.New("Frame")({}))(rest)
end
const _splitOwnInst: Frame = SplitOwnSchemaComp({ Label = "Fast", variant = "tonal" })

const _sel: Interfacer.Selection = Interfacer.Find.Child("Label")({ Text = "Found" })
const _untrackedSum: number = Interfacer.Untrack(function(a: number, b: number): number
	return a + b
end, 2, 3)
local _ = { _sel, _untrackedSum }

return nil
