--!strict
--[[
	Compile-fail checks for `Interfacer.Property`, `Interfacer.Attribute`, `Interfacer.Tag`, `Interfacer.Changed`, `Interfacer.Ref`, and `Interfacer.Clean`.
	Lint requires a type error on every marked line and on no other line.
]]

const Interfacer = require("../../../src")

const box = Instance.new("TextBox")

const _text: Interfacer.Node<number> = Interfacer.Property(box, "Text") -- expect-error: Text is a string
const _size: string = Interfacer.Property(box, "AbsoluteSize"):Get() -- expect-error: AbsoluteSize is a Vector2
const _tag: string = Interfacer.Tag(box, "Focused"):Get() -- expect-error: Interfacer.Tag(inst, name) returns Node<boolean>
const _badChanged = Interfacer.Changed("Text", Interfacer.Signal("")) -- expect-error: a node is not a listener
const _badChangedMap = Interfacer.Changed({ Text = Interfacer.Signal("") } :: { [string]: Interfacer.State<string> }) -- expect-error: a node is not a listener
const _badChangedTag = Interfacer.Changed.Tag("Focused", function(_v: number) end) -- expect-error: tag listener receives boolean
const _badTagNum = Interfacer.Tag(123) -- expect-error: Interfacer.Tag expects a tag name, spec, or (instance, tag)
const _badTagMap = Interfacer.Tag({ Active = 123 } :: { [string]: number }) -- expect-error: tag map entry expects boolean/node/model
const _badTagModel = Interfacer.Tag(Interfacer.Model(Interfacer.Signal(true))) -- expect-error: bare Interfacer.Model is not a tag spec
const _badRefNum = Interfacer.Ref(Interfacer.Signal(0)) -- expect-error: Interfacer.Ref expects State<Instance?>, not State<number>
const _badRefScalar = Interfacer.Ref(123) -- expect-error: Interfacer.Ref expects a callback or state node
const _badCleanNum = Interfacer.Clean({ 123 }) -- expect-error: Interfacer.Clean rejects non-Cleanable array items
const _badCleanScalar = Interfacer.Clean(123) -- expect-error: Interfacer.Clean rejects non-Cleanable scalars
Interfacer.Edit(box)({ BorderMode = Interfacer.Signal(123) }) -- expect-error: Enum.BorderMode signal preserves strict enum type
const _badCallText: number = Interfacer(box, "Text"):Get() -- expect-error: Interfacer(box, "Text") returns Node<string>
const _badCallArity = Interfacer(box, "Text", "Text") -- expect-error: Interfacer(...) rejects 3 arguments

return nil
