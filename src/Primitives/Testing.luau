--!strict
--[[
Internal test-seam registry so specs can reset module-level caches and inject synthetic inputs that Luau cannot
construct through public APIs. Not intended for production consumers.

```luau
Testing.Register("Ticker", { Reset = reset, Count = count })     -- in the module
Testing.Reset()                                                  -- in a spec: forget every cache
Testing.Seam("Drag").gesture(drag, from, to, true)               -- anything else
```
]]

const Interfacer = require("../Core")

--[[
Edge inset distances in pixels (`left`, `top`, `right`, `bottom`) used by `DisplayOverride`.
]]
export type DisplayEdges = { Left: number, Top: number, Right: number, Bottom: number }

--[[
Virtual screen and safe-area metrics supplied under custom roots in tests via `Testing.ProvideDisplay`.
]]
export type DisplayOverride = {
	-- Virtual topbar free rect relative to the display surface.
	Topbar: Rect?,
	-- Topbar height in pixels reserved when `CoreUISafeInsets` is active.
	TopbarHeight: number?,
	-- Safe-area edge insets applied to non-modal hosts.
	Safe: DisplayEdges?,
	-- Simulated mobile touch-control bounding edges.
	TouchAreas: { DisplayEdges }?,
	-- Simulated on-screen keyboard bounding edges.
	Keyboard: DisplayEdges?,
}

--[[
Table of test seams registered by a module. `reset` clears module-level caches; remaining fields are module-specific helpers.
]]
export type Seams = {
	-- Optional cleanup callback invoked by `Testing.reset`.
	Reset: (() -> ())?,
	[string]: any,
}

const Order: { string } = {}
const Registry: { [string]: Seams } = {}
const DisplayContext: Interfacer.Context<Interfacer.Reactive<DisplayOverride?>?> =
	Interfacer.Context(nil :: Interfacer.Reactive<DisplayOverride?>?)
local TrackingEnabled = false

const Testing = {}

--[[
Provides virtual `display` metrics while calling `fn(...)`, then restores the previous display context. Test-only seam
consumed by `LayerHost` and `TouchControls`.
]]
function Testing.ProvideDisplay<R..., A...>(
	Display: Interfacer.Reactive<DisplayOverride?>,
	Callback: (A...) -> R...,
	...: A...
): R...
	if select("#", ...) == 0 then
		return DisplayContext:Provide(Display, Callback :: () -> R...)
	end
	const Arguments = (table.pack :: (...any) -> { n: number, [number]: any })(...)
	return DisplayContext:Provide(Display, function(): R...
		return (Callback :: any)(table.unpack(Arguments, 1, Arguments.n))
	end)
end

--[[
Returns the reactive `DisplayOverride` source from the active test display context, or `nil` when unset.
]]
function Testing.CurrentDisplaySource(): Interfacer.Reactive<DisplayOverride?>?
	return DisplayContext:Get()
end

--[[
Reads and returns the current `DisplayOverride` value from the active test display context, or `nil` when unset.
]]
function Testing.CurrentDisplay(): DisplayOverride?
	const Source = DisplayContext:Get()
	return if Source ~= nil then Interfacer.Read(Source) else nil
end

--[[
Enables or disables opt-in live-handle tracking across primitive modules (disabled by default in production).
]]
function Testing.EnableTracking(Enabled: boolean)
	TrackingEnabled = Enabled == true
end

--[[
Returns `true` when opt-in test handle tracking is enabled.
]]
function Testing.IsTracking(): boolean
	return TrackingEnabled
end

--[[
Registers or replaces a module's test seams under `name`.
]]
function Testing.Register(Name: string, SeamsLocal: Seams)
	if Registry[Name] == nil then
		table.insert(Order, Name)
	end
	Registry[Name] = SeamsLocal
end

--[[
Returns `true` if a module has registered seams under `name`.
]]
function Testing.Has(Name: string): boolean
	return Registry[Name] ~= nil
end

--[[
Returns the `Seams` table registered under `name`, or errors if none is registered.
]]
function Testing.Seam(Name: string): Seams
	const SeamsLocal = Registry[Name]
	if SeamsLocal == nil then
		error(`Testing: no seams registered as {Name}`, 2)
	end
	return SeamsLocal
end

--[[
Calls every registered `reset` callback in reverse registration order so higher-level modules tear down before their dependencies.
]]
function Testing.Reset()
	for Index = #Order, 1, -1 do
		const Reset = Registry[Order[Index]].Reset
		if Reset then
			Reset()
		end
	end
end

return table.freeze(Testing)
