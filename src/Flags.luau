--!strict
--!optimize 2
--[[
Process-wide behavior flags exposed as `Interfacer.Flags`.
]]

--[[
Process-wide behavior switches (`Interfacer.Flags`). `defaults` toggles per-class defaults in `Interfacer.New`, and `reducedMotion`
toggles automatic snapping of `Interfacer.Spring` and `Interfacer.Tween` when `Interfacer.Responsive.ReducedMotion()` is `true`.
]]
const Flags = {
	--[[
	Controls whether [`Interfacer.New`](https://flux.kohl.gg/guide/roblox/creation#the-flux-new-function) applies the
	per-class [`Interfacer.Defaults`](https://flux.kohl.gg/guide/roblox/defaults) table to new instances (`true` by default).
	]]
	Defaults = true,
	--[[
	Controls whether [`Interfacer.Spring`](https://flux.kohl.gg/guide/motion/spring) and
	[`Interfacer.Tween`](https://flux.kohl.gg/guide/motion/tween) snap directly to their target when
	[`Interfacer.Responsive.ReducedMotion`](https://flux.kohl.gg/guide/utilities/responsive#reduced-motion) is `true` (`true`
	by default).
	]]
	ReducedMotion = true,
}

return Flags
