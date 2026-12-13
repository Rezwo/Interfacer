--!nonstrict
const env = require("./env")
const Interfacer = env.Interfacer

const Model = {}

function Model.isolated(body: (owners: { any }) -> ())
	assert(type(body) == "function", "Model.isolated expects a function")
	const owners = {}
	const ok, err = pcall(body, owners)
	for index = #owners, 1, -1 do
		owners[index]:Destroy()
	end
	Interfacer.Flush()
	if not ok then
		error(err, 0)
	end
end

function Model.ops(g: any, weights: { { any } }): { any }
	return g:list(function(g)
		return g:weighted(weights)
	end)
end

function Model.reader(owner: any, effect: boolean, read: () -> any): any
	const reader = { Effect = effect, runs = 0, checkedRuns = 0, Value = nil, Node = nil }
	Interfacer.WithOwner(owner, function()
		reader.Node = (if effect then Interfacer.Effect else Interfacer.Computed)(function()
			reader.runs += 1
			reader.Value = read()
			return reader.Value
		end)
	end)
	if not effect then
		reader.Node:Get()
	end
	return reader
end

function Model.Float(g: any, lo: number, hi: number): number
	return g:float(lo, hi)
end

return table.freeze(Model)
