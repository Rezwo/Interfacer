--!strict
const Interfacer = require("../../src")
const Primitives = Interfacer.LoadPrimitives()
const Inspect = Interfacer.LoadInspect()
const Stack = Primitives.ModalStack()
const Dialog = Primitives.Dialog(Stack, function(Close)
    const Panel = Interfacer.New("CanvasGroup")({})
    return Panel
end, { ExitDuration = 0.2 })
const _Open: boolean = Dialog:IsOpen()
const _Panel: CanvasGroup? = Dialog:GetContent()
const _Node: Interfacer.Node<number> = Inspect.Interfacer.Signal(5)
const _Ready: Interfacer.Node<boolean> = Primitives.Interfacer.Sync.Ready
const _Range: number = Primitives.Virtualizer.Range(Primitives.Virtualizer.Layout({ Count = 5, Size = 30 }), 0, 40).Last
