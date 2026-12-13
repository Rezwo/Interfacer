--!nonstrict
local Helpers
if game ~= nil then
	Helpers =
		require(game:GetService("ReplicatedStorage"):WaitForChild("InterfacerPrimitives.unit"):WaitForChild("Helpers")) :: any
else
	Helpers = require("./Helpers")
end

const Interfacer = Helpers.Interfacer
const InterfacerPrimitives = Helpers.InterfacerPrimitives
const Compat = Helpers.Compat
const test = Helpers.test
const ctest = Helpers.ctest
const expect = Helpers.expect
const settle = Helpers.settle

const Virtualizer = InterfacerPrimitives.Virtualizer

const function visibleChildren(parent: Instance, class: string?): { GuiObject }
	const found = {}
	for _, child in parent:GetChildren() do
		if child:IsA(class or "GuiObject") and child.Visible then
			table.insert(found, child)
		end
	end
	return found
end

const function mount(fn)
	const m = Helpers.Mount(fn, { Name = "InterfacerPrimitives.VirtualizerSpec" })
	return m.built, m.Gui
end

test("virtualizer · lays out fixed rows, varying rows and grids, and finds the range in view", function()
	const fixed = Virtualizer.Layout({ Count = 100, Size = 20, Gap = 4, PaddingStart = 8, PaddingEnd = 8 })
	expect.eq(fixed.Total, 8 + 100 * 20 + 99 * 4 + 8)
	expect.eq(fixed.OffsetOf(1), 8)
	expect.eq(fixed.OffsetOf(3), 56)
	expect.eq(fixed.SizeOf(50), 20)
	expect.eq(fixed.RowAt(0), 1)
	expect.eq(fixed.RowAt(55), 2)
	expect.eq(fixed.RowAt(56), 3)
	expect.eq(fixed.RowAt(1e6), 100, "clamped to the last row")
	expect.eq(
		Virtualizer.Range(fixed, 100, 200, 2),
		{ First = 2, Last = 15 },
		"the rows in view and two past each edge"
	)
	expect.eq(Virtualizer.Range(fixed, 0, 100, 2), { First = 1, Last = 6 }, "row 4 ends at the edge")

	const varying = Virtualizer.Layout({
		Count = 10,
		Size = function(row)
			return if row % 2 == 0 then 40 else 20
		end,
	})
	expect.eq(varying.Total, 300)
	expect.eq(varying.OffsetOf(4), 80)
	expect.eq(varying.SizeOf(4), 40)
	expect.eq(varying.RowAt(59), 2)
	expect.eq(varying.RowAt(60), 3)
	expect.eq(Virtualizer.Range(varying, 60, 60, 0), { First = 3, Last = 4 })

	-- Leading zero-height rows: rowAt(0) resolves to row 1 cleanly via binary search.
	const leadingZero = Virtualizer.Layout({
		Count = 5,
		Size = function(row)
			return if row <= 2 then 0 else 25
		end,
	})
	expect.eq(leadingZero.RowAt(0), 1, "rowAt(0) with leading zero-height rows returns row 1")
	expect.eq(leadingZero.Total, 75)
	expect.eq(leadingZero.RowAt(10), 3)

	const grid = Virtualizer.Layout({ Count = 10, Size = 50, Columns = 3 })
	expect.eq(grid.Rows, 4)
	expect.eq(grid.Total, 200)
	expect.eq(grid.OffsetOf(4), 50, "the second row")
	expect.eq(grid.OffsetOf(6), 50)
	expect.eq(Virtualizer.Range(grid, 60, 40, 0), { First = 4, Last = 6 }, "whole rows")
	expect.eq(Virtualizer.Range(grid, 60, 41, 0), { First = 4, Last = 9 })
	expect.eq(Virtualizer.Range(grid, 160, 100, 0), { First = 10, Last = 10 }, "the short last row")

	const empty = Virtualizer.Layout({ Count = 0, Size = 20, PaddingStart = 8 })
	expect.eq(empty.Total, 0)
	const nothing = Virtualizer.Range(empty, 0, 100, 2)
	expect.eq(nothing.Last < nothing.First, true, "nothing to build")

	expect.eq(Virtualizer.ScrollOffset(fixed, 50, 0, 200, "start"), fixed.OffsetOf(50))
	expect.eq(Virtualizer.ScrollOffset(fixed, 50, 0, 200, "end"), fixed.OffsetOf(50) + 20 - 200)
	expect.eq(Virtualizer.ScrollOffset(fixed, 50, 0, 200, "center"), fixed.OffsetOf(50) - 90)
	expect.eq(Virtualizer.ScrollOffset(fixed, 3, 0, 200, "nearest"), 0, "already in view")
	expect.eq(
		Virtualizer.ScrollOffset(fixed, 100, 0, 200, "nearest"),
		fixed.Total - 200,
		"the last row and the padding"
	)
	expect.eq(Virtualizer.ScrollOffset(fixed, 100, 0, 200, "start"), fixed.Total - 200, "no further than the end")
	expect.eq(Virtualizer.ScrollOffset(fixed, 1, 500, 200), 0, "the first row and the padding")
	expect.eq(Virtualizer.ScrollOffset(fixed, 2, 500, 200), fixed.OffsetOf(2))
end)

ctest("virtualizer · builds only the rows in view, reuses them, and holds the view as rows arrive", function()
	const rows = Interfacer.Signal({})
	const list = {}
	for index = 1, 1000 do
		list[index] = { Id = index }
	end
	rows:Set(list)
	local builds = 0
	const built = mount(function(gui)
		const scroller = Interfacer.New "ScrollingFrame" {
			Name = "Scroller",
			Parent = gui,
			Size = UDim2.fromOffset(300, 200),
			ScrollBarThickness = 0,
		}
		const view = Virtualizer.Mount(scroller, {
			Count = function()
				return #rows:Get()
			end,
			Size = 20,
			Render = function(index)
				builds += 1
				return Interfacer.New "TextLabel" {
					Name = "Item",
					Text = function()
						const i = index:Get()
						return if i then tostring(rows:Get()[i].Id) else ""
					end,
				}
			end,
			Key = function(index)
				return rows:Peek()[index].Id
			end,
		})
		return { scroller = scroller, view = view }
	end)
	const scroller, view = built.scroller, built.view
	settle()
	expect.eq(scroller.CanvasSize, UDim2.new(0, 0, 0, 20000), "the canvas is the whole list")
	expect.eq(#visibleChildren(scroller, "TextLabel"), 12, "the rows in view and two below")
	expect.eq(builds, 12)
	const first = view.ElementOf(1)
	expect.eq(first.Text, "1")
	expect.eq(first.Position, UDim2.fromOffset(0, 0))
	expect.eq(first.Size, UDim2.new(1, 0, 0, 20))
	expect.eq(view.ElementOf(7).Position, UDim2.fromOffset(0, 120))

	scroller.CanvasPosition = Vector2.new(0, 1000)
	settle()
	expect.eq(view.Range:Get(), { First = 49, Last = 62 })
	const shown = visibleChildren(scroller, "TextLabel")
	expect.eq(#shown, 14)
	expect(builds <= 14, `items are reused as the view moves ({builds} built)`)
	const item = view.ElementOf(55)
	expect.eq(item.Text, "55")
	expect.eq(item.Position, UDim2.fromOffset(0, 1080))
	scroller.CanvasPosition = Vector2.new(0, 1030)
	settle()
	expect.eq(view.ElementOf(55), item, "an item in range keeps its instance")
	expect.eq(item.Text, "55")

	const more = {}
	for index = 1, 5 do
		more[index] = { Id = -index }
	end
	table.move(list, 1, #list, 6, more)
	rows:Set(more)
	settle()
	expect.eq(scroller.CanvasPosition.Y, 1130, "held on the rows it showed")
	expect.eq(view.ElementOf(view.Range:Get().First + 2).Text, tostring(view.Range:Get().First + 2 - 5))

	view.ScrollToIndex(500, "center")
	settle()
	expect.eq(scroller.CanvasPosition.Y, (499 * 20) - 90)
	expect.eq(view.ElementOf(500).Text, "495")

	scroller.CanvasPosition = Vector2.new(0, 0)
	settle()
	const again = table.clone(more)
	table.insert(again, 1, { Id = -99 })
	rows:Set(again)
	settle()
	expect.eq(scroller.CanvasPosition.Y, 0)
	expect.eq(view.ElementOf(1).Text, "-99")
end)

ctest("virtualizer · lays a grid out in columns and follows its size", function()
	const columns = Interfacer.Signal(4)
	const built = mount(function(gui)
		const scroller = Interfacer.New "ScrollingFrame" {
			Name = "Scroller",
			Parent = gui,
			Size = UDim2.fromOffset(400, 300),
			ScrollBarThickness = 0,
		}
		const view = Virtualizer.Mount(scroller, {
			Count = 50,
			Size = 100,
			Gap = 8,
			Columns = columns,
			Render = function()
				return Interfacer.New "Frame" { Name = "Tile" }
			end,
		})
		return { scroller = scroller, view = view }
	end)
	const scroller, view = built.scroller, built.view
	settle()
	const tile = view.ElementOf(6)
	const offset = tile.AbsolutePosition - scroller.AbsolutePosition
	expect.eq(offset, Vector2.new(102, 108), "the second row's second column")
	expect.eq(tile.AbsoluteSize, Vector2.new(94, 100), "a quarter of the width less its share of the gaps")
	expect.eq(scroller.CanvasSize.Y.Offset, 13 * 100 + 12 * 8)
	columns:Set(5)
	settle()
	expect.eq(scroller.CanvasSize.Y.Offset, 10 * 100 + 9 * 8)
	expect.eq(view.ElementOf(6).AbsolutePosition - scroller.AbsolutePosition, Vector2.new(0, 108))
end)

test(
	"virtualizer · syncs CanvasSize before CanvasPosition on scrollToIndex and holdAnchor, invalidates shrunk segments, merges segments cleanly, and respects maxPool + post-destroy guards",
	function()
		const simEnv = Helpers.sert.env.new({
			isClient = true,
			signalBehavior = "Immediate",
			datatypes = Compat,
		})
		const fluxCompat = require("@interfacer/Compat") :: any
		const prevInst = fluxCompat.Instance
		fluxCompat.Instance = simEnv.Instance

		const ok, err = pcall(function()
			const function makeClampingScroller(width: number, height: number)
				const posChanged = Helpers.fakeSignal()
				const winChanged = Helpers.fakeSignal()
				const state = {
					AutomaticCanvasSize = Compat.Enum.AutomaticSize.None,
					CanvasSize = Compat.UDim2.new(0, 0, 0, 0),
					CanvasPosition = Compat.Vector2.new(0, 0),
					AbsoluteWindowSize = Compat.Vector2.new(width, height),
					AncestryChanged = Helpers.fakeSignal(),
					Destroying = Helpers.fakeSignal(),
					Parent = { Name = "Parent" },
				}
				const log: { { Kind: string, y: number, canvasY: number } } = {}
				const scroller: any = setmetatable({
					GetPropertyChangedSignal = function(_, prop: string)
						if prop == "CanvasPosition" then
							return posChanged
						elseif prop == "AbsoluteWindowSize" then
							return winChanged
						end
						return Helpers.fakeSignal()
					end,
				}, {
					__index = state,
					__newindex = function(_, key: string, value: any)
						if key == "CanvasSize" then
							state.CanvasSize = value
							table.insert(log, { Kind = "size", y = value.Y.Offset, canvasY = value.Y.Offset })
						elseif key == "CanvasPosition" then
							const maxY = math.max(0, state.CanvasSize.Y.Offset - state.AbsoluteWindowSize.Y)
							const clampedY = math.clamp(value.Y, 0, maxY)
							const nextPos = Compat.Vector2.new(value.X, clampedY)
							const changed = nextPos ~= state.CanvasPosition
							state.CanvasPosition = nextPos
							table.insert(log, { Kind = "pos", y = clampedY, canvasY = state.CanvasSize.Y.Offset })
							if changed then
								posChanged:Fire()
							end
						else
							(state :: any)[key] = value
						end
					end,
				})
				return scroller, log
			end

			const function renderDummy()
				return {
					Position = Compat.UDim2.new(),
					Size = Compat.UDim2.new(),
					Visible = true,
					Parent = nil :: any,
					Destroy = function() end,
				} :: any
			end

			-- (a1) scrollToIndex after append updates CanvasSize before CanvasPosition so ScrollingFrame does not clamp.
			const scrollerA, logA = makeClampingScroller(300, 200)
			const countA = Interfacer.Signal(10)
			const viewA = Virtualizer.Mount(scrollerA, {
				Count = countA,
				Size = 20,
				Render = renderDummy,
			})
			Interfacer.Flush()
			expect.eq(scrollerA.CanvasSize.Y.Offset, 200)
			table.clear(logA)

			countA:Set(100)
			viewA.ScrollToIndex(100, "end")
			expect.eq(scrollerA.CanvasSize.Y.Offset, 2000, "CanvasSize synced to appended total")
			expect.eq(scrollerA.CanvasPosition.Y, 1800, "CanvasPosition was not clamped to old CanvasSize")
			const firstPosA = (function()
				for idx, entry in logA do
					if entry.Kind == "pos" then
						return idx, entry
					end
				end
				return nil, nil
			end)()
			expect(firstPosA ~= nil, "CanvasPosition write logged")
			expect.eq(logA[firstPosA :: number].canvasY, 2000, "CanvasSize updated before CanvasPosition write")
			viewA:Destroy()

			-- Post-destroy guards: scrollToIndex and elementOf are safe no-ops after Destroy.
			viewA.ScrollToIndex(1, "start")
			expect.eq(viewA.ElementOf(1), nil, "elementOf returns nil after Destroy")

			-- (a2) holdAnchor (anchorPrepend without key) updates CanvasSize before CanvasPosition on prepend.
			const scrollerB, logB = makeClampingScroller(300, 200)
			const countB = Interfacer.Signal(20)
			const viewB = Virtualizer.Mount(scrollerB, {
				Count = countB,
				Size = 20,
				AnchorPrepend = true,
				Render = renderDummy,
			})
			Interfacer.Flush()
			scrollerB.CanvasPosition = Compat.Vector2.new(0, 200)
			expect.eq(scrollerB.CanvasPosition.Y, 200)
			table.clear(logB)

			countB:Set(30)
			Interfacer.Flush()
			expect.eq(scrollerB.CanvasSize.Y.Offset, 600, "CanvasSize expanded on prepend")
			expect.eq(scrollerB.CanvasPosition.Y, 400, "holdAnchor (anchorPrepend) was not clamped to old CanvasSize")
			expect.eq(logB[1].Kind, "size")
			expect.eq(logB[1].y, 600)
			expect.eq(logB[2].Kind, "pos")
			expect.eq(logB[2].canvasY, 600)
			viewB:Destroy()

			-- (a3) holdAnchor (keyed) updates CanvasSize before CanvasPosition on prepend.
			const scrollerC, logC = makeClampingScroller(300, 200)
			const itemsC = Interfacer.Signal({
				1,
				2,
				3,
				4,
				5,
				6,
				7,
				8,
				9,
				10,
				11,
				12,
				13,
				14,
				15,
				16,
				17,
				18,
				19,
				20,
			})
			const viewC = Virtualizer.Mount(scrollerC, {
				Count = function()
					return #itemsC:Get()
				end,
				Size = 20,
				Key = function(index)
					return itemsC:Peek()[index]
				end,
				Render = renderDummy,
			})
			Interfacer.Flush()
			scrollerC.CanvasPosition = Compat.Vector2.new(0, 200)
			expect.eq(scrollerC.CanvasPosition.Y, 200)
			table.clear(logC)

			itemsC:Set({
				-5,
				-4,
				-3,
				-2,
				-1,
				1,
				2,
				3,
				4,
				5,
				6,
				7,
				8,
				9,
				10,
				11,
				12,
				13,
				14,
				15,
				16,
				17,
				18,
				19,
				20,
			})
			Interfacer.Flush()
			expect.eq(scrollerC.CanvasSize.Y.Offset, 500)
			expect.eq(scrollerC.CanvasPosition.Y, 300, "keyed holdAnchor was not clamped to old CanvasSize")
			expect.eq(logC[1].Kind, "size")
			expect.eq(logC[1].y, 500)
			expect.eq(logC[2].Kind, "pos")
			expect.eq(logC[2].canvasY, 500)
			viewC:Destroy()

			-- (b) Variable-height shrink + repeated small appends triggering mergeSmallestSegments preserve exact prefix sums.
			const scrollerD = makeClampingScroller(300, 200)
			const heights: { number } = {}
			for i = 1, 80 do
				heights[i] = 15 + (i % 4) * 5
			end
			const countD = Interfacer.Signal(5)
			const viewD = Virtualizer.Mount(scrollerD, {
				Count = countD,
				RowSize = function(row)
					return heights[row]
				end,
				Render = renderDummy,
			})
			Interfacer.Flush()
			-- Grow one row at a time past segment merge threshold (32+ segments) and verify exact offsetOf & total!
			for n = 6, 60 do
				countD:Set(n)
				Interfacer.Flush()
			end
			const merged = viewD.Layout:Get()
			local expectedSum = 0
			for r = 1, 60 do
				expect.eq(merged.OffsetOf(r), expectedSum, `merged prefix sum exact at row {r}`)
				expect.eq(merged.SizeOf(r), heights[r])
				expectedSum += heights[r]
			end
			expect.eq(merged.Total, expectedSum, "merged total exact after segment merges")

			-- Now mutate row 2 and shrink to 3 -> prefix sums recompute accurately.
			heights[2] = 60
			countD:Set(3)
			Interfacer.Flush()
			const shrunk = viewD.Layout:Get()
			expect.eq(shrunk.SizeOf(2), 60, "truncated segment picked up updated row height")
			expect.eq(shrunk.OffsetOf(3), heights[1] + 60, "prefix sums recomputed instead of reusing stale prevLayout")
			expect.eq(shrunk.Total, heights[1] + 60 + heights[3])
			viewD:Destroy()

			-- (c) maxPool caps hidden pool growth and disposes excess slot child scopes + elements.
			const scrollerP = makeClampingScroller(300, 200)
			const countP = Interfacer.Signal(50)
			local destroyedSlots = 0
			local scopeCleanups = 0
			const viewP = Virtualizer.Mount(scrollerP, {
				Count = countP,
				Size = 20,
				MaxPool = 2,
				Render = function()
					Interfacer.Cleanup(function()
						scopeCleanups += 1
					end)
					return {
						Position = Compat.UDim2.new(),
						Size = Compat.UDim2.new(),
						Visible = true,
						Parent = nil :: any,
						Destroy = function()
							destroyedSlots += 1
						end,
					} :: any
				end,
			})
			Interfacer.Flush()
			-- Initial visible range at 200px viewport / 20px rows + 2 overscan = 12 slots.
			-- Shrinking count to 1 leaves 1 active slot + at most maxPool (2) hidden slots -> 9 slots disposed!
			countP:Set(1)
			Interfacer.Flush()
			expect(destroyedSlots >= 8, `maxPool trimmed excess hidden slots (destroyed={destroyedSlots})`)
			expect.eq(scopeCleanups, destroyedSlots, "trimmed slots disposed their child Interfacer scopes")
			viewP:Destroy()
		end)

		fluxCompat.Instance = prevInst
		simEnv:shutdown()
		if not ok then
			error(err, 0)
		end
	end
)

test("virtualizer · NaN guards and invalid layout/range edge cases", function()
	const fixed = Virtualizer.Layout({ Count = 10, Size = 20, Gap = 0 / 0, PaddingStart = 0 / 0, PaddingEnd = 0 / 0 })
	expect.eq(fixed.RowAt(0 / 0), 0)
	expect.eq(fixed.Total, 200)

	const varying = Virtualizer.Layout({
		Count = 4,
		Size = function(row)
			return if row == 2 then 0 / 0 else 30
		end,
	})
	expect.eq(varying.RowAt(0 / 0), 0)
	expect.eq(varying.Total, 90)

	const invalid = Virtualizer.Layout({ Count = 0 / 0, Size = 0 / 0, Columns = 0 / 0 })
	expect.eq(invalid.Count, 0)
	expect.eq(invalid.Columns, 1)
	expect.eq(invalid.Total, 0)

	expect.eq(Virtualizer.Range(fixed, 0 / 0, 100), { First = 1, Last = 0 })
	expect.eq(Virtualizer.Range(fixed, 250, 100), { First = 1, Last = 0 })
	expect.eq(Virtualizer.Range(fixed, -200, 100), { First = 1, Last = 0 })
	expect.eq(Virtualizer.Range(fixed, 0, 100, 0 / 0), { First = 1, Last = 5 })
end)

ctest(
	"virtualizer · restores CanvasSize/AutomaticCanvasSize, honors anchorPrepend contract, and pools slots",
	function()
		const built1 = mount(function(gui)
			const scroller = Interfacer.New "ScrollingFrame" {
				Size = UDim2.fromOffset(300, 100),
				AutomaticCanvasSize = Compat.Enum.AutomaticSize.Y,
				CanvasSize = Compat.UDim2.fromOffset(0, 77),
				ScrollBarThickness = 0,
				Parent = gui,
			} :: ScrollingFrame
			const count1 = Interfacer.Signal(20)
			local renders = 0
			const view = Virtualizer.Mount(scroller, {
				Count = count1,
				Size = 20,
				Render = function()
					renders += 1
					return Interfacer.New "Frame" { Size = UDim2.fromOffset(100, 20) }
				end,
			})
			return {
				scroller = scroller,
				count1 = count1,
				view = view,
				getRenders = function()
					return renders
				end,
			}
		end)
		const scroller1, view1 = built1.scroller, built1.view
		settle()
		scroller1.CanvasPosition = Vector2.new(0, 40)
		settle()
		expect.eq(scroller1.CanvasPosition.Y, 40)
		built1.count1:Set(30)
		settle()
		expect.eq(scroller1.CanvasPosition.Y, 40, "bottom append without anchorPrepend does not shift scroll")
		view1.ScrollToIndex(0 / 0)
		expect.eq(scroller1.CanvasPosition.Y, 40, "NaN scrollToIndex is a safe no-op")

		const initialRenders = built1.getRenders()
		scroller1.CanvasPosition = Vector2.new(0, 200)
		settle()
		expect.eq(built1.getRenders(), initialRenders, "scrolled slots reuse pooled instances without re-rendering")

		view1:Destroy()
		expect.eq(scroller1.AutomaticCanvasSize, Compat.Enum.AutomaticSize.Y, "destroy restores AutomaticCanvasSize")
		expect.eq(scroller1.CanvasSize, Compat.UDim2.fromOffset(0, 77), "destroy restores CanvasSize")

		const built2 = mount(function(gui)
			const scroller = Interfacer.New "ScrollingFrame" {
				Size = UDim2.fromOffset(300, 100),
				AutomaticCanvasSize = Compat.Enum.AutomaticSize.Y,
				CanvasSize = Compat.UDim2.fromOffset(0, 77),
				ScrollBarThickness = 0,
				Parent = gui,
			} :: ScrollingFrame
			const count2 = Interfacer.Signal(20)
			const view = Virtualizer.Mount(scroller, {
				Count = count2,
				Size = 20,
				AnchorPrepend = true,
				Render = function()
					return Interfacer.New "Frame" { Size = UDim2.fromOffset(100, 20) }
				end,
			})
			return { scroller = scroller, count2 = count2, view = view }
		end)
		settle()
		built2.scroller.CanvasPosition = Vector2.new(0, 40)
		settle()
		built2.count2:Set(25)
		settle()
		expect.eq(built2.scroller.CanvasPosition.Y, 140, "anchorPrepend shifts offset by delta total")
		built2.view:Destroy()
		expect.eq(built2.scroller.CanvasSize, Compat.UDim2.fromOffset(0, 77))
	end
)

test("virtualizer · size getter runs O(1) while rowSize computes variable per-row heights", function()
	const simEnv = Helpers.sert.env.new({
		isClient = true,
		signalBehavior = "Immediate",
		datatypes = Compat,
	})
	const fluxCompat = require("@interfacer/Compat") :: any
	const prevInst = fluxCompat.Instance
	fluxCompat.Instance = simEnv.Instance

	const ok, err = pcall(function()
		const scroller1 = simEnv.Instance.new("ScrollingFrame")
		scroller1.Size = Compat.UDim2.fromOffset(200, 100)
		const height = Interfacer.Signal(25)
		local getterCalls = 0
		const uniformView = Virtualizer.Mount(scroller1 :: any, {
			Count = 1000,
			Size = function()
				getterCalls += 1
				return height:Get()
			end,
			Render = function()
				return simEnv.Instance.new("Frame") :: any
			end,
		})
		Interfacer.Flush()
		expect.eq(getterCalls, 1, "uniform reactive size getter runs once (O(1)), not N times")
		expect.eq(uniformView.Layout:Get().Total, 25000)

		height:Set(30)
		Interfacer.Flush()
		expect.eq(getterCalls, 2, "updating reactive size re-evaluates getter once")
		expect.eq(uniformView.Layout:Get().Total, 30000)
		uniformView:Destroy()

		const scroller2 = simEnv.Instance.new("ScrollingFrame")
		scroller2.Size = Compat.UDim2.fromOffset(200, 100)
		const variableView = Virtualizer.Mount(scroller2 :: any, {
			Count = 4,
			RowSize = function(row: number): number
				return row * 10
			end,
			Render = function()
				return simEnv.Instance.new("Frame") :: any
			end,
		})
		Interfacer.Flush()
		expect.eq(variableView.Layout:Get().Total, 10 + 20 + 30 + 40, "rowSize computes variable prefix-sum layout")
		expect.eq(variableView.Layout:Get().OffsetOf(3), 30)
		variableView:Destroy()
	end)

	fluxCompat.Instance = prevInst
	simEnv:shutdown()
	if not ok then
		error(err, 0)
	end
end)

test("virtualizer · mount validates size/rowSize runtime contract", function()
	const simEnv = Helpers.sert.env.new({
		isClient = true,
		signalBehavior = "Immediate",
		datatypes = Compat,
	})
	const fluxCompat = require("@interfacer/Compat") :: any
	const prevInst = fluxCompat.Instance
	fluxCompat.Instance = simEnv.Instance

	const ok, err = pcall(function()
		const scroller = simEnv.Instance.new("ScrollingFrame")
		scroller.Size = Compat.UDim2.fromOffset(200, 100)
		const renderRow = function()
			return simEnv.Instance.new("Frame") :: any
		end

		const okMissing, errMissing = pcall(
			Virtualizer.Mount,
			scroller :: any,
			{
				Count = 5,
				Render = renderRow,
			} :: any
		)
		expect.eq(okMissing, false, "missing size and rowSize throws")
		expect(
			string.find(tostring(errMissing), "Virtualizer.mount requires options.size or options.rowSize", 1, true)
				~= nil,
			`unexpected missing-size error: {tostring(errMissing)}`
		)

		const okBoth, errBoth = pcall(
			Virtualizer.Mount,
			scroller :: any,
			{
				Count = 5,
				Size = 32,
				RowSize = function(row: number): number
					return row * 10
				end,
				Render = renderRow,
			} :: any
		)
		expect.eq(okBoth, false, "providing both size and rowSize throws")
		expect(
			string.find(
				tostring(errBoth),
				"Virtualizer.mount accepts either options.size or options.rowSize, not both",
				1,
				true
			) ~= nil,
			`unexpected both-size error: {tostring(errBoth)}`
		)

		const okArity, errArity = pcall(
			Virtualizer.Mount,
			scroller :: any,
			{
				Count = 5,
				Size = function(row: number): number
					return row * 10
				end,
				Render = renderRow,
			} :: any
		)
		expect.eq(okArity, false, "1-arg options.size callback throws with rowSize migration error")
		expect(
			string.find(tostring(errArity), "per-row sizing moved to options.rowSize", 1, true) ~= nil,
			`unexpected arity error: {tostring(errArity)}`
		)

		const validView = Virtualizer.Mount(scroller :: any, {
			Count = 5,
			Size = function()
				return 32
			end,
			Render = renderRow,
		})
		Interfacer.Flush()
		expect.eq(validView.Layout:Get().Total, 160, "0-arg options.size getter mounts and computes uniform layout")
		validView:Destroy()
	end)

	fluxCompat.Instance = prevInst
	simEnv:shutdown()
	if not ok then
		error(err, 0)
	end
end)

test("virtualizer · scrollOffset guards NaN, Inf, and count == 0", function()
	const fixed = Virtualizer.Layout({ Count = 10, Size = 20 })
	const empty = Virtualizer.Layout({ Count = 0, Size = 20 })

	expect.eq(Virtualizer.ScrollOffset(empty, 1, 0, 100, "start"), 0)
	expect.eq(Virtualizer.ScrollOffset(empty, 1, 0 / 0, 0 / 0, "center"), 0)
	expect.eq(Virtualizer.ScrollOffset(fixed, 0 / 0, 0, 100, "start"), 0)
	expect.eq(Virtualizer.ScrollOffset(fixed, 5, 0 / 0, 100, "nearest"), 0)
	expect.eq(Virtualizer.ScrollOffset(fixed, 8, 0 / 0, 100, "nearest"), 60)
	expect.eq(Virtualizer.ScrollOffset(fixed, 5, 0, 0 / 0, "center"), 90)
	expect.eq(Virtualizer.ScrollOffset(fixed, 5, 0, 0 / 0, "end"), 100)
	expect.eq(Virtualizer.ScrollOffset(fixed, 5, math.huge, math.huge, "nearest"), 100)
	expect.eq(Virtualizer.ScrollOffset(fixed, math.huge, 0, 100, "end"), 100)
end)

test("virtualizer · holdAnchor and scrollToIndex guard re-entrant CanvasPosition flush", function()
	const simEnv = Helpers.sert.env.new({
		isClient = true,
		signalBehavior = "Immediate",
		datatypes = Compat,
	})
	const fluxCompat = require("@interfacer/Compat") :: any
	const prevInst = fluxCompat.Instance
	fluxCompat.Instance = simEnv.Instance

	const ok, err = pcall(function()
		const posChanged = Helpers.fakeSignal()
		const winChanged = Helpers.fakeSignal()
		const state = {
			AutomaticCanvasSize = Compat.Enum.AutomaticSize.None,
			CanvasSize = Compat.UDim2.new(0, 0, 0, 0),
			CanvasPosition = Compat.Vector2.new(0, 0),
			AbsoluteWindowSize = Compat.Vector2.new(300, 100),
			AncestryChanged = Helpers.fakeSignal(),
			Destroying = Helpers.fakeSignal(),
			Parent = { Name = "Parent" },
		}
		const scroller: any = setmetatable({
			GetPropertyChangedSignal = function(_, prop: string)
				if prop == "CanvasPosition" then
					return posChanged
				elseif prop == "AbsoluteWindowSize" then
					return winChanged
				end
				return Helpers.fakeSignal()
			end,
		}, {
			__index = state,
			__newindex = function(_, key: string, value: any)
				if key == "CanvasSize" then
					state.CanvasSize = value
				elseif key == "CanvasPosition" then
					const maxY = math.max(0, state.CanvasSize.Y.Offset - state.AbsoluteWindowSize.Y)
					const nextPos = Compat.Vector2.new(value.X, math.clamp(value.Y, 0, maxY))
					const changed = nextPos ~= state.CanvasPosition
					state.CanvasPosition = nextPos
					if changed then
						posChanged:Fire()
					end
				else
					(state :: any)[key] = value
				end
			end,
		})

		const count = Interfacer.Signal(20)
		const view = Virtualizer.Mount(scroller, {
			Count = count,
			Size = 20,
			AnchorPrepend = true,
			Render = function()
				return {
					Position = Compat.UDim2.new(),
					Size = Compat.UDim2.new(),
					Visible = true,
					Parent = nil :: any,
					Destroy = function() end,
				} :: any
			end,
		})
		Interfacer.Flush()

		scroller.CanvasPosition = Compat.Vector2.new(0, 40)
		Interfacer.Flush()

		local staleObserverHits = 0
		const watch = Interfacer.Effect(function()
			const r = view.Range:Get()
			if r.Last >= r.First and view.ElementOf(r.First) == nil then
				staleObserverHits += 1
			end
		end)
		Interfacer.Flush()

		count:Set(30)
		Interfacer.Flush()
		expect.eq(scroller.CanvasPosition.Y, 240, "anchorPrepend shifted CanvasPosition")
		expect.eq(staleObserverHits, 0, "no re-entrant flush observed unreconciled elementOf slots mid-holdAnchor")

		view.ScrollToIndex(30, "end")
		expect.eq(scroller.CanvasPosition.Y, 500, "scrollToIndex scrolls to end")
		expect.eq(staleObserverHits, 0, "scrollToIndex does not flush stale slots before reconciliation")

		local nestedTriggered = false
		const extConn = posChanged:Connect(function()
			if not nestedTriggered then
				nestedTriggered = true
				view.ScrollToIndex(1, "start")
			end
		end)
		count:Set(35)
		Interfacer.Flush()
		extConn:Disconnect()
		expect.eq(nestedTriggered, true, "external CanvasPosition listener fired")
		expect.eq(staleObserverHits, 0, "nested scrollToIndex keeps adjustDepth guarded until outer scrollTo returns")

		watch:Destroy()
		view:Destroy()
	end)

	fluxCompat.Instance = prevInst
	simEnv:shutdown()
	if not ok then
		error(err, 0)
	end
end)

test("virtualizer · horizontal axis, grid mount, incremental prev layout reuse, and out-of-range queries", function()
	-- Out-of-bounds offsetOf / sizeOf + incremental prev layout reuse (same, grow, shrink).
	const function sizeFn(row: number): number
		return row * 10
	end
	const prev = Virtualizer.Layout({
		Count = 4,
		Gap = 4,
		PaddingStart = 10,
		PaddingEnd = 10,
		Size = sizeFn,
	})
	expect.eq(prev.OffsetOf(0), 10)
	expect.eq(prev.OffsetOf(99), 10)
	expect.eq(prev.SizeOf(0), 0)
	expect.eq(prev.SizeOf(99), 0)

	const same = Virtualizer.Layout({
		Count = 4,
		Gap = 4,
		PaddingStart = 10,
		PaddingEnd = 10,
		Size = sizeFn,
		Previous = prev,
	})
	expect.eq(same.Total, prev.Total)
	const grown = Virtualizer.Layout({
		Count = 6,
		Gap = 4,
		PaddingStart = 10,
		PaddingEnd = 10,
		Size = sizeFn,
		Previous = same,
	})
	expect.eq(grown.SizeOf(6), 60)
	const shrunk = Virtualizer.Layout({
		Count = 2,
		Gap = 4,
		PaddingStart = 10,
		PaddingEnd = 10,
		Size = sizeFn,
		Previous = grown,
	})
	expect.eq(shrunk.Total, 10 + 10 + 4 + 20 + 10)
	-- Non-linear branch (extending from an earlier snapshot whose shared tail has already advanced).
	const branched = Virtualizer.Layout({
		Count = 5,
		Gap = 4,
		PaddingStart = 10,
		PaddingEnd = 10,
		Size = sizeFn,
		Previous = same,
	})
	expect.eq(branched.SizeOf(5), 50)

	-- Horizontal axis ("x") and grid columns mount headlessly via simEnv.
	const simEnv = Helpers.sert.env.new({
		isClient = true,
		signalBehavior = "Immediate",
		datatypes = Compat,
	})
	const fluxCompat = require("@interfacer/Compat") :: any
	const prevInst = fluxCompat.Instance
	fluxCompat.Instance = simEnv.Instance

	const ok, err = pcall(function()
		const horizScroller = simEnv.Instance.new("ScrollingFrame")
		horizScroller.Size = Compat.UDim2.fromOffset(200, 80)
		const hView = Virtualizer.Mount(horizScroller :: any, {
			Count = 40,
			Size = 50,
			Gap = 5,
			Horizontal = true,
			PaddingStart = 8,
			PaddingEnd = 8,
			Render = function()
				return simEnv.Instance.new("Frame") :: any
			end,
		})
		Interfacer.Flush()
		expect.eq(horizScroller.CanvasSize.X.Offset, hView.Layout:Get().Total)
		hView.ScrollToIndex(20, "center")
		expect(horizScroller.CanvasPosition.X > 0, "horizontal scrollToIndex updates CanvasPosition.X")
		hView:Destroy()

		const gridScroller = simEnv.Instance.new("ScrollingFrame")
		gridScroller.Size = Compat.UDim2.fromOffset(300, 120)
		const gView = Virtualizer.Mount(gridScroller :: any, {
			Count = 30,
			Size = 40,
			Gap = 6,
			Columns = 3,
			Render = function()
				return simEnv.Instance.new("Frame") :: any
			end,
		})
		Interfacer.Flush()
		const el = gView.ElementOf(2)
		expect(el ~= nil, "grid column item mounted")
		gView.ScrollToIndex(25, "end")
		gView:Destroy()
	end)
	fluxCompat.Instance = prevInst
	simEnv:shutdown()
	if not ok then
		error(err, 0)
	end
end)
