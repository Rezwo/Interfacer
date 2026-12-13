# Interfacer

Interfacer is a reactive UI library for Roblox. This breaking update follows [Flux at 303c0604](https://github.com/kohltastrophe/flux/tree/303c060413c78618a9874ea72dedca9d8768d5f7) with PascalCase APIs. It includes the reactive graph, UI construction, motion, layout, replicated signals, client primitives and inspection tools.

## Install

Drag [Interfacer.rbxm](dist/Interfacer.rbxm) into ReplicatedStorage or map the entire `src` directory there as `Interfacer` with Rojo. Keep a single copy shared by your server and client code. The optional libraries load on demand and share Core within each Luau environment.

```luau
--!strict
const Interfacer = require(game:GetService("ReplicatedStorage").Interfacer)
const Player = game:GetService("Players").LocalPlayer

const Screen = Interfacer.Scope(function()
    const Count = Interfacer.Signal(0)
    Interfacer.Cleanup(Count)
    Interfacer.New("ScreenGui")({
        Parent = Player:WaitForChild("PlayerGui"),
        ResetOnSpawn = false,
        Interfacer.New("TextButton")({
            Size = UDim2.fromOffset(180, 44),
            Text = function()
                return `Clicks {Count()}`
            end,
            Activated = function()
                Count:Set(Count:Get() + 1)
            end,
            Interfacer.Attribute("Counter", true),
        }),
    })
end)

script.Destroying:Connect(function()
    Screen:Destroy()
end)
```

Construction, bindings and effects belong to a scope. Register standalone signals and external resources with `Cleanup`. Use `Flush()` when a test needs to observe queued work immediately.

## Optional libraries

```luau
const Primitives = Interfacer.LoadPrimitives()
const Inspect = Interfacer.LoadInspect()
```

Use Primitives for input, focus, overlays, dialogs and virtual lists. Inspect provides typed value codecs, explorer trees and property adapters. Keep inspection tools in trusted tooling contexts. The core `Sync` namespace replicates named signals. By default only the server writes them. Validators on the server can accept, transform or reject client writes.

- [Migration guide and worked examples](skills/interfacer/references/migration.md)
- [Namespace and type index](skills/interfacer/references/api.md)
- [Verification, timing and pending Studio checks](verification/ACCEPTANCE.md)
- [Project coding skill and static auditor](skills/interfacer/SKILL.md)
- [Credits and licenses](NOTICE.md)

## Build and verify

Use Python 3.11+ and the tool versions in [rokit.toml](rokit.toml). The first run downloads pinned Sert dependencies. Run from the repository root.

```sh
rojo build default.project.json -o dist/Interfacer.rbxm
python verify_distribution.py --luau /path/to/luau --full
```

The distribution manifest describes the checked-in files. During development, use the individual commands in [acceptance](verification/ACCEPTANCE.md) until the source and build changes have been reviewed.
