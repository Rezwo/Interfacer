--!strict
--[[
	Compile-fail checks for component props. Lint requires a type error on every marked line and on no other line, so a
	props type that quietly accepts these calls fails lint even though a normal analysis would pass.
]]

const Interfacer = require("../../../src")

type ButtonProps = Interfacer.Props<"TextButton", {
	Label: Interfacer.Reactive<string>,
	variant: Interfacer.Reactive<"filled" | "tonal">?,
}>

const function Button(_props: ButtonProps): TextButton
	return Interfacer.New("TextButton")({})
end

Button({ Label = 5 }) -- expect-error: label is not a string
Button({ Label = "Save", variant = "ghost" }) -- expect-error: variant is not one of the options
Button({ Label = "Save", Size = "big" }) -- expect-error: Size is not a UDim2
Button({ variant = "tonal" }) -- expect-error: label is required
Button({ Label = "Save", nonexistent = 1 }) -- expect-error: unknown prop
type ReadOnlyHost = { read Locked: number, Name: string }
const function idNum(v: number): number
	return v
end

Button({ Label = "Save", __EVENT = { Text = 123 } }) -- expect-error: removed __EVENT key is an unknown prop
Button({ Label = "Save", __ATTR = { Kind = "Btn" } }) -- expect-error: removed __ATTR key is an unknown prop
Button({ Label = "Save", __TAG = "Active" }) -- expect-error: removed __TAG key is an unknown prop
const _badTextNode = Interfacer.New("TextLabel")({ Text = Interfacer.Signal(123) }) -- expect-error: Text expects string or Node<string>
const _badReadOnly: Interfacer.Props<ReadOnlyHost> = { Locked = 1 } -- expect-error: read-only properties map to nil
const _badDeferredOn: Interfacer.Node<number> = Interfacer.Computed(Interfacer.On(Interfacer.Signal(1), idNum, true)) -- expect-error: deferred Interfacer.On returns (number?) -> number?
const _badFrame: Interfacer.Props<"Frame"> = { BackgroundTransparency = "opaque" } -- expect-error: BackgroundTransparency is a number
Button({ Label = "Save", __CLEAN = function() end }) -- expect-error: removed __CLEAN key is an unknown prop

-- Own props given as an intersection merge like a single table: every part's members are checked.
type FieldProps = Interfacer.Props<"Frame", { Label: string } & { help: string? }>
const _field: FieldProps = { Label = "Name", help = 5 } -- expect-error: help is not a string
const _missing: FieldProps = { help = "Shown under the field" } -- expect-error: label is required

const DEFAULT_OWN = Interfacer.Own({ Label = Interfacer.Prop("ok") })
const function DefaultOwnComp(props: Interfacer.Props<"Frame", typeof(DEFAULT_OWN)>): Frame
	const own, rest = Interfacer.Split(props, DEFAULT_OWN)
	const _badLabel: number = own.Label -- expect-error: unwrapped DefaultProp<string> is a string
	const _badSize = own.Size -- expect-error: Size is not in DEFAULT_OWN
	return Interfacer.New("Frame")(rest)
end
const _okDefaultOwn = DefaultOwnComp({})
const _badDefaultOwn = DefaultOwnComp({ Label = 123 }) -- expect-error: label expects string

const FAST_OWN = Interfacer.Own({ title = Interfacer.Prop() :: string? })
const function FastOwnComp(props: Interfacer.Props<"Frame", typeof(FAST_OWN)>): Frame
	const own, rest = Interfacer.Split(props, FAST_OWN)
	const _badTitle: number = own.title -- expect-error: title is string?
	const _badFastSize = own.Size -- expect-error: Size is not in FAST_OWN
	return Interfacer.New("Frame")(rest)
end
const _badFastOwn = FastOwnComp({ title = 123 }) -- expect-error: title expects string?

const SPLIT_OWN_SCHEMA = Interfacer.Own({ title = Interfacer.Prop() :: Interfacer.Reactive<string> })
const function SplitOwnFailComp(props: Interfacer.Props<"Frame", typeof(SPLIT_OWN_SCHEMA)>): Frame
	const own, rest = Interfacer.SplitOwn(props, SPLIT_OWN_SCHEMA)
	const _badSplitOwnTitle: number = own.title -- expect-error: title is Interfacer.Reactive<string>, not number
	const _badSplitOwnSize = own.Size -- expect-error: Size is not in SPLIT_OWN_SCHEMA
	return Interfacer.New("Frame")(rest)
end
const _badSplitOwnInput = SplitOwnFailComp({ title = 123 }) -- expect-error: title expects Interfacer.Reactive<string>

const SPLIT_OWN_OPT_SCHEMA = Interfacer.Own({ Gap = Interfacer.Prop(8), title = Interfacer.Prop() :: string })
const function SplitOwnOptFailComp(props: Interfacer.Props<"Frame", typeof(SPLIT_OWN_OPT_SCHEMA)>?): Frame
	const own, rest = Interfacer.SplitOwn(props, SPLIT_OWN_OPT_SCHEMA)
	const _badGap: string = own.Gap -- expect-error: DefaultProp<number> unwraps to number
	const _badTitle: string = own.title -- expect-error: optional props makes non-defaulted key optional
	return Interfacer.New("Frame")(rest)
end

const _strModel = Interfacer.Model(Interfacer.Signal("hello"))
const _badModelAsStr: string = _strModel -- expect-error: Model<string> is not a plain string
const _badModelMethod = _strModel:upper() -- expect-error: Model<string> does not expose string methods

const _g1 = Interfacer.Own({ a = Interfacer.Prop() :: number })
const _g2 = Interfacer.Own({ b = Interfacer.Prop() :: string })
const _g3 = Interfacer.Own({ c = Interfacer.Prop() :: boolean })
const _p3: { a: number, b: string, c: boolean, d: number? } = { a = 1, b = "x", c = true, d = 2 }
const _o1, _o2, _o3, _rest3 = Interfacer.Split(_p3, _g1, _g2, _g3)
const _leakedA: number? = _rest3.a -- expect-error: SplitRest omits keys claimed by g1/g2/g3

return nil
