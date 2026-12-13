# Moving to the 303c0604 port

Migrate consumers together. There are no legacy runtime aliases. Start by replacing imports and scope boundaries, then convert props and update tests.

| Previous call or upstream spelling | Current contract |
| --- | --- |
| Interfacer.State(value), Flux.signal(value) | Interfacer.Signal(value). State<T> remains a type. Read with Get, Peek or a zero-argument call. Write nil explicitly with Set. |
| Asynchronous | Async |
| Untrack() followed by Retrack() | Return a result from Untrack(function() ... end). Tracking restores at callback exit. |
| Flux.store | CreateStore. Use Store.Insert, Remove, Move, Reconcile, Unwrap and Destroy on proxies. |
| _ATTR, __ATTR, attribute prefixes | Attribute(name, value) or Attribute(map) as numeric entries in a props table |
| _TAG, __TAG, tag prefixes | Tag(name, condition) or Tag(map) |
| _EVENT or __EVENT | Changed(property, callback), Changed.Attribute or Changed.Tag. Bind a regular engine event such as Activated by its property name. |
| _REF and _CLEAN, including double underscores | Ref(target) and Clean(...resources) inside props. Cleanup(resource) attaches to the current owner. |
| Interact | LoadPrimitives().Interact |
| Dialog, ModalStack and both collection constructors | LoadPrimitives().Dialog, ModalStack, VirtualCollection and ReusableVirtualCollection |
| Lowercase Flux functions, handle methods and option keys | Use PascalCase. Keep literal enum values, Roblox APIs and user data in their original spelling. |

## Directives and lifetime

```luau
const Owner = Interfacer.Scope(function()
    const Enabled = Interfacer.Signal(true)
    Interfacer.Cleanup(Enabled)
    Interfacer.New("Frame")({
        Interfacer.Attribute("Available", Enabled),
        Interfacer.Tag("Selectable", Enabled),
        Interfacer.Changed.Attribute("Available", function(Value)
            print(Value)
        end),
    })
end)
Owner:Destroy()
```

For dynamic children, use Show, Switch or a keyed mapper. Use Presence when a child must survive until an exit animation finishes. Here, GetOwner and WithOwner are available for explicit ownership. Do not yield while collecting dependencies.

## Replication

Declare the same keys on both sides. The server initializes transport when Sync is first used. Reserve Ready, Flush and Get. A client can check Sync.Ready:Get() before reading the initial snapshot. Sync.Get(key) looks up an existing signal without declaring it.

```luau
-- Server
const Sync = Interfacer.Sync
const Round = Sync("Round", "Lobby")
const Theme = Sync("Theme", "Dark", function(_Player: Player, Value: unknown)
    return Value == "Light" or Value == "Dark"
end)
Round:Set("Playing")
Sync.Flush()
```

```luau
-- Client
const Theme = Interfacer.Sync("Theme", "Dark")
Theme:Set("Light")
```

Validated writes default to a per-player override. On the server use Theme:Of(Player) and Theme:Clear(Player). A validator can return true and a replacement value. Rejection rolls back optimistic client state. Pass "global" as the fourth argument only when broadcasting an accepted client change is intentional. Use :Unreliable(true) for replaceable updates. Do not destroy shared Sync signals. See the two-client example under verification/network.

## Primitives

Create the following inside a client scope. The dialog owns its rendered CanvasGroup. Closing drops modal input ownership and Presence keeps the surface until the fade ends. Reopening during exit reuses that surface.

```luau
const Primitives = Interfacer.LoadPrimitives()
const Stack = Primitives.ModalStack()
const Dialog = Primitives.Dialog(Stack, function(Close)
    return Interfacer.New("CanvasGroup")({
        Size = UDim2.fromOffset(300, 180),
        Interfacer.New("TextButton")({
            Text = "Close",
            Size = UDim2.fromOffset(120, 40),
            Activated = function()
                Close()
            end,
        }),
    })
end, { ExitDuration = 0.15 })
Dialog:Open()
```

Stack:GetTop() returns the active handle. Stack:CloseAll() requests exits. Destroy the stack to release all owned dialogs immediately.

Use Virtualizer.Mount for windowed rendering. Supply one of Size or RowSize. The lower-level Virtualizer.Layout takes Size as a number or a row callback. VirtualCollection adds keyed item lifetime, focus and scroll anchoring.

```luau
const Primitives = Interfacer.LoadPrimitives()
const List = Primitives.VirtualCollection(Viewport, {
    Items = { "A", "B", "C" },
    GetKey = function(Item: string)
        return Item
    end,
    Layout = {
        Kind = "List",
        ItemHeight = function(Row: number)
            return if Row == 1 then 64 else 40
        end,
    },
    Render = function(Row)
        return Interfacer.New("TextLabel")({ Text = Row.Item })
    end,
})
List:ScrollToKey("B")
```

Use dense arrays and unique string or number keys. Row numbers start at one. Use a new reactive Layout value when height rules change. For grids set Kind to "Grid" and supply MinimumItemWidth. ReusableVirtualCollection replaces Render with CreateCell(Cell, CellType) returning Root, Reset and Attach. Use Assignment:Connect, :Guard and :Cleanup for work tied to a single assignment. Handle Failure and call Retry after correcting the source. Keep cell creation, reset and attachment synchronous.

## Inspect

```luau
const Inspect = Interfacer.LoadInspect()
const Tree = Inspect.InstanceTree.Adapter({ Root = workspace, Properties = true })
-- Use Tree.Properties in a trusted inspection UI.
Tree:Destroy()
```

Use ValueTypes for parsing, formatting and conversion. ExplorerTypes supplies adapter contracts. InstanceProperties.Adapter accepts an Instance lookup by ID.
