--!strict
--[[
	Generalized seam and reset registry for specs (`register`, `seam`, `has`, `reset`). Modules register their
	internal caches or test seams here without creating upward requires, and test hooks tear everything down in reverse
	registration order.
]]

type Seams = {
	Reset: (() -> ())?,
	[string]: any,
}

const Order: { string } = {}
const Registry: { [string]: Seams } = {}

const Testing = {}

-- Registers (or replaces) a module's seams under `name`.
function Testing.Register(Name: string, SeamsLocal: Seams)
	if Registry[Name] == nil then
		table.insert(Order, Name)
	end
	Registry[Name] = SeamsLocal
end

-- Returns whether any seams are registered under `name`.
function Testing.Has(Name: string): boolean
	return Registry[Name] ~= nil
end

-- Returns a module's seams; errors when nothing is registered under `name`.
function Testing.Seam(Name: string): Seams
	const SeamsLocal = Registry[Name]
	if SeamsLocal == nil then
		error(`Testing: no seams registered as {Name}`, 2)
	end
	return SeamsLocal
end

-- Calls every registered `reset` in reverse registration order.
function Testing.Reset()
	for Index = #Order, 1, -1 do
		const Reset = Registry[Order[Index]].Reset
		if Reset then
			Reset()
		end
	end
end

return table.freeze(Testing)
