--!strict
const Interfacer = require("../../../src")
const Primitives = Interfacer.LoadPrimitives()
const Inspect = Interfacer.LoadInspect()
const Stack = Primitives.ModalStack()
const _WrongPanel = Primitives.Dialog(Stack, function() return Instance.new("Frame") end) -- expect-error: requires CanvasGroup
const _WrongTop: number = Stack:GetTop() -- expect-error: returns optional Dialog
const _WrongSignal: Interfacer.Node<string> = Inspect.Interfacer.Signal(5) -- expect-error: numeric
const _WrongLength = Primitives.Virtualizer.Layout({ Count = 5, Size = true }) -- expect-error: invalid length
const _Removed = Interfacer.State(0) -- expect-error: type only
Interfacer.Sync.Ready:Set(false) -- expect-error: read only
