--!strict
const Helpers = if game ~= nil
	then require(game:GetService("ReplicatedStorage"):WaitForChild("InterfacerPrimitives.unit"):WaitForChild("Helpers"))
	else require("./Helpers")
const Interfacer = Helpers.Interfacer
const Primitives = Interfacer.LoadPrimitives()
const Geometry = if game ~= nil then require(game:GetService("ReplicatedStorage").Interfacer.Primitives.VirtualGeometry)
	else require("../../../../src/Primitives/VirtualGeometry")
const Cells = if game ~= nil then require(game:GetService("ReplicatedStorage").Interfacer.Primitives.ReusableCellPool)
	else require("../../../../src/Primitives/ReusableCellPool")
const Test = Helpers.sert.test

Test("Interfacer loaders share one scheduler and one graph", function()
	local Inspect = Interfacer.LoadInspect()
	assert(Inspect == Interfacer.LoadInspect() and Primitives == Interfacer.LoadPrimitives())
	assert(Inspect.Interfacer == Primitives.Interfacer)
	assert(Inspect.Interfacer.Clock == Interfacer.Clock and Primitives.Interfacer.Sync == Interfacer.Sync)
	local Signal = Interfacer.Signal(5)
	assert(Inspect.Interfacer.IsNode(Signal))
	Signal:Destroy()
end)

Test("variable rows share ranges, preserve anchors and cache their prefix sums", function()
	local Calls = 0
	local Layout = {
		Kind = "Grid", MinimumItemWidth = 100, OverscanRows = 0,
		ItemHeight = function(Row: number)
			Calls += 1
			return 10 * Row
		end,
		GapVertical = 2,
	}
	local Shape = Geometry.Geometry(200, 19, 8, Layout)
	local First, Last = Geometry.Window(Shape, 12)
	assert(First == 3 and Last == 4 and Shape.CanvasHeight == 106)
	local X, Y = Geometry.Position(Shape, 6)
	assert(X == 100 and Y == 34 and Shape.Rows.SizeOf(6) == 30)
	Geometry.Geometry(200, 37, 8, Layout)
	assert(Calls == 4)
	local function Key(Value: number) return Value end
	local Before = Geometry.Catalog({1,2,3,4,5,6,7,8}, Key)
	local After = Geometry.Catalog({1,2,5,6,3,4,7,8}, Key)
	local Anchor = Geometry.CaptureAnchor(Before, Shape, 15)
	assert(Geometry.RestoreAnchor(Anchor, Before, After, Shape) == 37)
	assert(not pcall(Geometry.Catalog, {1,1}, Key))
	assert(not pcall(Geometry.Geometry, 100, 20, 2, { Kind = "List", ItemHeight = function() return 0 end }))
end)

Test("recycled cells revoke stale callbacks and retain warmed capacity", function()
	local Calls, Cleaned, Created, Destroyed = 0, 0, 0, 0
	local Owner = Interfacer.Scope(function()
		local Pool = Cells.New({
			CreateCell = function()
				Created += 1
				return {
					Root = Interfacer.New("Frame")({}),
					Reset = function() end,
					Attach = function(Assignment)
						Assignment:Cleanup(function() Cleaned += 1 end)
					end,
				}
			end,
			SetVisible = function(Root, Visible) Root.Visible = Visible end,
			DestroyRoot = function(Root) Destroyed += 1 Root:Destroy() end,
		})
		Pool:SetCapacity(1)
		Pool:Warm("Row", 1)
		for Index = 1, 200 do
			local Cell = Pool:Stage(Index, Index, Index * 10, "Row")
			assert(Pool:Finish({Cell}))
			Pool:Commit(Cell)
			local Assignment = Cell.Assignment
			local Fire = Assignment:Guard(function() Calls += 1 end)
			assert(Assignment:GetItem() == Index * 10)
			Fire()
			Pool:Release(Cell)
			Fire()
			assert(not Assignment:IsCurrent())
		end
		assert(Calls == 200 and Created == 1 and Cleaned == 200 and Destroyed == 0)
	end)
	Owner:Destroy()
	assert(Destroyed == 1)
end)

Test("dialog dismiss, interrupted exit and stack lifetime", function()
	local Owner = Interfacer.Scope(function()
		Helpers.motion(false)
		local Stack = Primitives.ModalStack()
		local Dialog = Primitives.Dialog(Stack, function()
			return Interfacer.New("CanvasGroup")({ Name = "DialogTest" })
		end, { ExitDuration = 0.1 })
		Dialog:Open()
		Interfacer.Flush()
		local Surface = assert(Dialog:GetContent())
		assert(Stack:GetTop() == Dialog and Primitives.Overlay.ForemostModal:Peek() == Surface)
		Dialog:Close()
		Interfacer.Flush()
		Interfacer.Clock.Step(0.04)
		assert(Stack:GetTop() == nil and Primitives.Overlay.ForemostModal:Peek() == nil)
		Dialog:Open()
		Interfacer.Flush()
		assert(Dialog:GetContent() == Surface and Primitives.Overlay.ForemostModal:Peek() == Surface)
		Stack:CloseAll()
		Interfacer.Flush()
		Interfacer.Clock.Step(0.3)
		Interfacer.Flush()
		assert(Dialog:GetContent() == nil and not Dialog:IsOpen())
		Helpers.motion(true)
		Dialog:Open()
		Interfacer.Flush()
		Dialog:Close()
		Interfacer.Flush()
		assert(Dialog:GetContent() == nil, "reduced motion completes immediately")
		Stack:Destroy()
		assert(not pcall(Dialog.Open, Dialog))
	end)
	Owner:Destroy()
end)
