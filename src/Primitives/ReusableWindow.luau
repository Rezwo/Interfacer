--!strict
const Geometry = require("./VirtualGeometry")

const function Covers(Shape: Geometry.Geometry, First: number, Last: number, Offset: number): boolean
	if Shape.Count == 0 then
		return Last < First
	end
	local Start, Finish = Geometry.Window(Shape, Offset, math.min(1, Shape.OverscanRows))
	return First <= Start and Last >= Finish
end

return table.freeze({ Covers = Covers })
