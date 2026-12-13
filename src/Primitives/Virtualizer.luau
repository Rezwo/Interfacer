--!strict
--!optimize 2
--[[
Windowed list and grid virtualizer for `ScrollingFrame`: renders only visible items plus overscan rows and pools item
instances as the user scrolls so large collections pay only for on-screen elements.

```luau
local list = Virtualizer.Mount(scroller, { Count = function()
    return #rows:Get()
end, Size = 48, Render = row })
```
]]

const Interfacer = require("../Core")
const Geometry = require("./Geometry")

const Compat = Interfacer.Compat
const Enum = Compat.Enum
const UDim = Compat.UDim
const UDim2 = Compat.UDim2
const Vector2 = Compat.Vector2

--[[
Target alignment when scrolling an item into view via `Virtualizer.ScrollOffset` or `scrollToIndex`.
]]
export type Align = "start" | "center" | "end" | "nearest"

--[[
Inputs for `Virtualizer.Layout` describing item count, row sizing, spacing, and optional incremental prefix reuse.
]]
export type LayoutOptions = {
	-- Total number of items in the collection.
	Count: number,
	-- Row length along the scroll axis: a fixed pixel size or a 1-based `(row) -> number` callback.
	Size: number | (row: number) -> number,
	-- Pixel gap inserted between consecutive rows (`0` by default).
	Gap: number?,
	-- Leading canvas padding in pixels before row 1 (`0` by default).
	PaddingStart: number?,
	-- Trailing canvas padding in pixels after the final row (`0` by default).
	PaddingEnd: number?,
	-- Items per row (`1` by default).
	Columns: number?,
	-- Optional prior layout whose cached prefix sums can extend incrementally as `count` grows.
	Previous: Layout?,
}

--[[
Immutable row-geometry snapshot produced by `Virtualizer.Layout`.
]]
export type Layout = {
	--[[
	Total item count represented by this layout.
	]]
	read Count: number,
	--[[
	Total row count (`math.ceil(count / columns)`).
	]]
	read Rows: number,
	--[[
	Items per row (at least `1`).
	]]
	read Columns: number,
	--[[
	Total canvas length along the scroll axis including `paddingStart` and `paddingEnd`.
	]]
	read Total: number,
	--[[
	Returns the starting pixel offset along the scroll axis for the row containing 1-based item `index`.
	]]
	read OffsetOf: (index: number) -> number,
	--[[
	Returns the pixel length along the scroll axis for the row containing 1-based item `index`.
	]]
	read SizeOf: (index: number) -> number,
	--[[
	Returns the clamped 1-based row index covering `offset`, or `0` when the layout is empty.
	]]
	read RowAt: (offset: number) -> number,
}

--[[
Inclusive 1-based item index window; `last < first` indicates an empty range.
]]
export type Range = {
	-- First 1-based item index in range.
	First: number,
	-- Last 1-based item index in range (less than `first` when empty).
	Last: number,
}

--[[
Configuration for `Virtualizer.Mount`.
]]
export type Options = {
	-- Reactive total item count.
	Count: Interfacer.Reactive<number>,
	-- Reactive uniform row size in pixels (O(1) layout; getters evaluate once per layout pass).
	Size: Interfacer.Reactive<number>?,
	-- 1-based `(row) -> number` callback for variable per-row heights (O(N) prefix-sum layout).
	RowSize: ((row: number) -> number)?,
	-- Reactive pixel gap between rows (`0` by default).
	Gap: Interfacer.Reactive<number>?,
	-- Reactive leading canvas padding in pixels (`0` by default).
	PaddingStart: Interfacer.Reactive<number>?,
	-- Reactive trailing canvas padding in pixels (`0` by default).
	PaddingEnd: Interfacer.Reactive<number>?,
	-- Reactive column count per row (`1` by default).
	Columns: Interfacer.Reactive<number>?,
	-- Extra rows built past each viewport edge (`2` by default).
	Overscan: number?,
	-- Builds an item `GuiObject` driven by a reactive `index` node (`nil` while pooled).
	Render: (index: Interfacer.Node<number?>) -> GuiObject,
	-- Stable identity key per index so viewport position holds when items are inserted or removed above.
	Key: ((index: number) -> unknown)?,
	-- Reactive cross-axis size of the canvas (`UDim.new(0, 0)` by default).
	CrossSize: Interfacer.Reactive<UDim>?,
	-- Scroll horizontally along X instead of vertically along Y.
	Horizontal: boolean?,
	-- Hold the viewport scroll position when items are prepended above a scrolled or paused view without item keys.
	-- Leave nil/false when appending to the bottom so growing the list does not shift the scroll offset.
	AnchorPrepend: boolean?,
	-- Reactive pause flag used with `anchorPrepend` when the viewport offset is at `0`.
	Paused: Interfacer.Reactive<boolean>?,
	-- Maximum number of hidden pooled item elements retained when the visible window shrinks (defaults to `math.max(16, visibleCount)`).
	MaxPool: number?,
}

--[[
Handle returned by `Virtualizer.Mount` exposing reactive scroll state and imperative scroll/lookup helpers.
]]
export type Virtualizer = {
	--[[
	Reactive `Layout` node derived from item count, sizing, spacing, and column options.
	]]
	read Layout: Interfacer.Node<Layout>,
	--[[
	Reactive `Range` currently mounted including overscan; `last < first` when nothing is built.
	]]
	read Range: Interfacer.Node<Range>,
	--[[
	Reactive scroll offset along the primary axis in layout units (DPI/UIScale-adjusted).
	]]
	read Offset: Interfacer.Node<number>,
	--[[
	Reactive viewport length along the primary axis in layout units.
	]]
	read Length: Interfacer.Node<number>,
	--[[
	Scrolls the `ScrollingFrame` so 1-based item `index` is visible using `align` (`"nearest"` by default) and flushes UI layout.
	]]
	read ScrollToIndex: (index: number, align: Align?) -> (),
	--[[
	Returns the currently mounted `GuiObject` displaying `index`, or `nil` if `index` is not built.
	]]
	read ElementOf: (index: number) -> GuiObject?,
	--[[
	Tears down reactive effects, destroys pooled and visible slots, and restores `ScrollingFrame` canvas properties.
	]]
	read Destroy: (self: unknown) -> (),
}

const EMPTY_RANGE: Range = table.freeze({ First = 1, Last = 0 }) :: any
const IS_ROBLOX = game ~= nil
const VIEW_EPSILON = 1e-3
const MAX_ANCHOR_SCAN = 512
const DEFAULT_MIN_POOL = 16

--- @ignore
type PrefixShared = {
	Starts: { number },
	Lengths: { number },
	TailRow: number,
	Cursor: number,
}
--- @ignore
type PrefixCache = {
	Size: (row: number) -> number,
	Gap: number,
	PaddingStart: number,
	Columns: number,
	Rows: number,
	Shared: PrefixShared,
}
const PrefixCaches: { [Layout]: PrefixCache } = setmetatable({}, { __mode = "k" }) :: any

const Virtualizer = {}

const function FiniteOr(Value: number?, Fallback: number): number
	if Value ~= nil and math.isfinite(Value) then
		return Value
	end
	return Fallback
end

--[[
Computes row positions and canvas length for `options.Count` items. Fixed row sizes compute in O(1); variable row
sizes build prefix sums (extending `options.Previous` incrementally when compatible) and binary-search `rowAt`.
]]
function Virtualizer.Layout(OptionsLocal: LayoutOptions): Layout
	const RawCount = FiniteOr(OptionsLocal.Count, 0)
	const Count = math.max(0, math.floor(RawCount))
	const Columns = math.max(1, math.floor(FiniteOr(OptionsLocal.Columns, 1)))
	const Rows = math.ceil(Count / Columns)
	const Gap = FiniteOr(OptionsLocal.Gap, 0)
	const PaddingStart = FiniteOr(OptionsLocal.PaddingStart, 0)
	const PaddingEnd = FiniteOr(OptionsLocal.PaddingEnd, 0)
	const SizeLocal = OptionsLocal.Size

	const function RowOf(Index: number): number
		return math.floor((Index - 1) / Columns) + 1
	end

	if type(SizeLocal) == "number" then
		const FixedSize = math.max(0, FiniteOr(SizeLocal, 0))
		const Stride = FixedSize + Gap
		const TotalLocal = if Rows > 0 and Stride > 0
			then PaddingStart + Rows * FixedSize + (Rows - 1) * Gap + PaddingEnd
			else 0
		return table.freeze({
			Count = Count,
			Rows = Rows,
			Columns = Columns,
			Total = TotalLocal,
			OffsetOf = function(Index: number): number
				return PaddingStart + (RowOf(Index) - 1) * Stride
			end,
			SizeOf = function(_index: number): number
				return FixedSize
			end,
			RowAt = function(OffsetLocal: number): number
				if Rows == 0 or Stride <= 0 or math.isnan(OffsetLocal) then
					return 0
				end
				const RowLocal = math.floor((OffsetLocal - PaddingStart) / Stride) + 1
				return math.clamp(RowLocal, 1, Rows)
			end,
		})
	end

	-- starts[row] is where the row begins.
	const SizeOfRow = SizeLocal :: (row: number) -> number
	const Previous = OptionsLocal.Previous
	const PrevCache = if Previous ~= nil then PrefixCaches[Previous] else nil
	local Starts: { number }
	local Lengths: { number }
	local Cursor: number
	local Shared: PrefixShared

	if
		PrevCache ~= nil
		and PrevCache.Size == SizeOfRow
		and PrevCache.Gap == Gap
		and PrevCache.PaddingStart == PaddingStart
		and PrevCache.Columns == Columns
	then
		const PrevRows = PrevCache.Rows
		const PrevShared = PrevCache.Shared
		const Linear = PrevShared.TailRow == PrevRows
		if Rows == PrevRows and Linear then
			Starts = PrevShared.Starts
			Lengths = PrevShared.Lengths
			Cursor = PrevShared.Cursor
			Shared = PrevShared
		elseif Rows > PrevRows and Linear then
			Starts = PrevShared.Starts
			Lengths = PrevShared.Lengths
			Cursor = PrevShared.Cursor
			Shared = PrevShared
			for RowLocal = PrevRows + 1, Rows do
				const Length = math.max(0, FiniteOr(SizeOfRow(RowLocal), 0))
				Starts[RowLocal] = Cursor
				Lengths[RowLocal] = Length
				Cursor += Length + Gap
			end
			Shared.TailRow = Rows
			Shared.Cursor = Cursor
		else
			const KeepRows = math.min(Rows, PrevRows)
			Starts = table.create(Rows) :: any
			Lengths = table.create(Rows) :: any
			if KeepRows > 0 then
				table.move(PrevShared.Starts, 1, KeepRows, 1, Starts)
				table.move(PrevShared.Lengths, 1, KeepRows, 1, Lengths)
				Cursor = Starts[KeepRows] + Lengths[KeepRows] + Gap
			else
				Cursor = PaddingStart
			end
			for RowLocal = KeepRows + 1, Rows do
				const Length = math.max(0, FiniteOr(SizeOfRow(RowLocal), 0))
				Starts[RowLocal] = Cursor
				Lengths[RowLocal] = Length
				Cursor += Length + Gap
			end
			Shared = {
				Starts = Starts,
				Lengths = Lengths,
				TailRow = Rows,
				Cursor = Cursor,
			}
		end
	else
		Starts = table.create(Rows) :: any
		Lengths = table.create(Rows) :: any
		Cursor = PaddingStart
		for RowLocal = 1, Rows do
			const Length = math.max(0, FiniteOr(SizeOfRow(RowLocal), 0))
			Starts[RowLocal] = Cursor
			Lengths[RowLocal] = Length
			Cursor += Length + Gap
		end
		Shared = {
			Starts = Starts,
			Lengths = Lengths,
			TailRow = Rows,
			Cursor = Cursor,
		}
	end

	const TotalLocal = if Rows > 0 then Cursor - Gap + PaddingEnd else 0
	const Built = table.freeze({
		Count = Count,
		Rows = Rows,
		Columns = Columns,
		Total = TotalLocal,
		OffsetOf = function(Index: number): number
			const RowLocal = RowOf(Index)
			if RowLocal < 1 or RowLocal > Rows then
				return PaddingStart
			end
			return Starts[RowLocal] or PaddingStart
		end,
		SizeOf = function(Index: number): number
			const RowLocal = RowOf(Index)
			if RowLocal < 1 or RowLocal > Rows then
				return 0
			end
			return Lengths[RowLocal] or 0
		end,
		RowAt = function(OffsetLocal: number): number
			if Rows == 0 or math.isnan(OffsetLocal) then
				return 0
			end
			-- The last row that starts at or before the offset.
			local Low, High = 1, Rows
			while Low < High do
				const Middle = (Low + High + 1) // 2
				if Starts[Middle] <= OffsetLocal then
					Low = Middle
				else
					High = Middle - 1
				end
			end
			-- When multiple zero-height rows share this exact start, return the first so leading rows are not skipped.
			if Starts[Low] == OffsetLocal and Low > 1 and Starts[Low - 1] == OffsetLocal then
				local Lo, Hi = 1, Low
				while Lo < Hi do
					const Middle = (Lo + Hi) // 2
					if Starts[Middle] < OffsetLocal then
						Lo = Middle + 1
					else
						Hi = Middle
					end
				end
				return Lo
			end
			return Low
		end,
	})
	PrefixCaches[Built] = {
		Size = SizeOfRow,
		Gap = Gap,
		PaddingStart = PaddingStart,
		Columns = Columns,
		Rows = Rows,
		Shared = Shared,
	}
	return Built
end

const function ComputeRange(
	LayoutLocal: Layout,
	OffsetLocal: number,
	Length: number,
	Overscan: number?
): (number, number)
	if
		LayoutLocal.Count == 0
		or LayoutLocal.Rows == 0
		or LayoutLocal.Total <= 0
		or math.isnan(OffsetLocal)
		or math.isnan(Length)
		or Length <= 0
		or OffsetLocal >= LayoutLocal.Total
		or OffsetLocal + Length <= 0
	then
		return 1, 0
	end
	const FirstHit = LayoutLocal.RowAt(OffsetLocal)
	-- A row starting right where the view ends is out of view.
	const LastHit = LayoutLocal.RowAt(OffsetLocal + Length - VIEW_EPSILON)
	if FirstHit <= 0 or LastHit <= 0 or math.isnan(FirstHit) or math.isnan(LastHit) then
		return 1, 0
	end
	const ExtraLocal = math.max(0, math.floor(FiniteOr(Overscan, 0)))
	const FirstRow = math.max(1, FirstHit - ExtraLocal)
	const LastRow = math.min(LayoutLocal.Rows, LastHit + ExtraLocal)
	const Columns = LayoutLocal.Columns
	return (FirstRow - 1) * Columns + 1, math.min(LayoutLocal.Count, LastRow * Columns)
end

--[[
Returns the inclusive 1-based item index `Range` visible within `[offset, offset + length)`, expanded by `overscan` rows
on each edge. Returns `last < first` when no items intersect the view.
]]
function Virtualizer.Range(LayoutLocal: Layout, OffsetLocal: number, Length: number, Overscan: number?): Range
	const FirstLocal, LastLocal = ComputeRange(LayoutLocal, OffsetLocal, Length, Overscan)
	if LastLocal < FirstLocal then
		return EMPTY_RANGE
	end
	return {
		First = FirstLocal,
		Last = LastLocal,
	}
end

--[[
Computes the clamped canvas scroll offset that places 1-based item `index` according to `align` (`"nearest"` moves the
minimum distance, or stays unchanged if already in view). First and last rows include leading/trailing canvas padding.
]]
function Virtualizer.ScrollOffset(
	LayoutLocal: Layout,
	Index: number,
	OffsetLocal: number,
	Length: number,
	AlignLocal: Align?
): number
	if LayoutLocal.Count <= 0 or math.isnan(Index) then
		return 0
	end
	const ClampedIndex = math.clamp(Index, 1, LayoutLocal.Count)
	const SafeOffset = FiniteOr(OffsetLocal, 0)
	const SafeLength = math.max(0, FiniteOr(Length, 0))
	const RowLocal = math.floor((ClampedIndex - 1) / LayoutLocal.Columns) + 1
	const Start = if RowLocal <= 1 then 0 else LayoutLocal.OffsetOf(ClampedIndex)
	const Finish = if RowLocal >= LayoutLocal.Rows
		then LayoutLocal.Total
		else LayoutLocal.OffsetOf(ClampedIndex) + LayoutLocal.SizeOf(ClampedIndex)
	local TargetLocal: number
	if AlignLocal == "center" then
		TargetLocal = Start - (SafeLength - (Finish - Start)) / 2
	elseif
		AlignLocal == "end" or (AlignLocal ~= "start" and Start >= SafeOffset and Finish > SafeOffset + SafeLength)
	then
		TargetLocal = Finish - SafeLength
	elseif AlignLocal == "start" or Start < SafeOffset then
		TargetLocal = Start
	else
		TargetLocal = SafeOffset
	end
	return math.clamp(TargetLocal, 0, math.max(0, LayoutLocal.Total - SafeLength))
end

--- @ignore
type Slot = {
	Scope: Interfacer.Scope,
	Element: GuiObject,
	Index: Interfacer.State<number?>,
	LastLength: number?,
	LastColumns: number?,
	LastGap: number?,
	Visible: boolean?,
}

--[[
Mounts a virtualized list or grid onto `scroller`. Drives `scroller.CanvasSize` along the scroll axis and pools item
elements, rendering visible rows immediately and deferring `overscan` rows by one tick in Roblox to minimize first paint.
]]
function Virtualizer.Mount(Scroller: ScrollingFrame, OptionsLocal: Options): Virtualizer
	const SizeOption = OptionsLocal.Size
	const RowSizeOption = OptionsLocal.RowSize
	assert(SizeOption ~= nil or RowSizeOption ~= nil, "Virtualizer.mount requires options.size or options.rowSize")
	assert(
		not (SizeOption ~= nil and RowSizeOption ~= nil),
		"Virtualizer.mount accepts either options.size or options.rowSize, not both"
	)
	if type(SizeOption) == "function" then
		const Arity = debug.info(SizeOption, "a")
		assert(
			Arity == 0,
			"Virtualizer.mount: per-row sizing moved to options.rowSize (options.size accepts a uniform number, Node<number>, or 0-arg getter)"
		)
	end
	const OuterOwner = Interfacer.GetOwner()
	const PrevAutoSize = Scroller.AutomaticCanvasSize
	const PrevCanvasSize = Scroller.CanvasSize
	local Destroyed = false
	local DestroyingConn: any = nil
	local ScopeLocal: Interfacer.Scope
	local HandleLocal: Virtualizer

	const function DestroyLocal(_self: any?)
		if Destroyed then
			return
		end
		Destroyed = true
		if DestroyingConn ~= nil then
			DestroyingConn:Disconnect()
			DestroyingConn = nil
		end
		ScopeLocal:Destroy()
		pcall(function()
			Scroller.AutomaticCanvasSize = PrevAutoSize
			Scroller.CanvasSize = PrevCanvasSize
		end)
	end

	ScopeLocal, HandleLocal = Interfacer.WithOwner(nil, function(): (Interfacer.Scope, Virtualizer)
		return Interfacer.Scope(function(): Virtualizer
			local SlotOwner: Interfacer.Owner? = nil
			Interfacer.Scope(function()
				SlotOwner = Interfacer.GetOwner()
			end)
			const Horizontal = OptionsLocal.Horizontal == true
			const Wanted = OptionsLocal.Overscan or 2
			-- No overscan until the first rows in view are built (at once headless, where there are no frames).
			const Overscan = Interfacer.Signal(if IS_ROBLOX then 0 else Wanted)
			const OverscanSlot = Interfacer.Clock.Slot()

			const MountOwner = Interfacer.GetOwner()

			-- The view in the rows' units: the scroll and the window are on the screen, which a host on a TV draws at a scale.
			const function ComputeScale(): number
				if not IS_ROBLOX then
					return 1
				end
				const RawScale = Geometry.ScaleOf(Scroller)
				return if RawScale > 0 then RawScale else 1
			end
			local ScrollerScale = ComputeScale()
			local ScaleDirty = false
			const function CurrentScale(): number
				if ScaleDirty then
					ScrollerScale = ComputeScale()
					ScaleDirty = false
				end
				return ScrollerScale
			end
			const OffsetLocal = Interfacer.Signal(0)
			const Length = Interfacer.Signal(0)
			const function ReadView()
				const ScaleLocal = CurrentScale()
				const PositionLocal = Scroller.CanvasPosition
				const Window = Scroller.AbsoluteWindowSize
				OffsetLocal:Set((if Horizontal then PositionLocal.X else PositionLocal.Y) / ScaleLocal)
				Length:Set((if Horizontal then Window.X else Window.Y) / ScaleLocal)
			end
			const function ReadOffset()
				const ScaleLocal = CurrentScale()
				const PositionLocal = Scroller.CanvasPosition
				OffsetLocal:Set((if Horizontal then PositionLocal.X else PositionLocal.Y) / ScaleLocal)
			end
			local AdjustDepth = 0
			-- Scrolls to `target` in the rows' units.
			const function ScrollTo(TargetLocal: number)
				const ScaleLocal = CurrentScale()
				const PositionLocal = Scroller.CanvasPosition
				AdjustDepth += 1
				const Succeeded, Failure = pcall(function()
					Scroller.CanvasPosition = if Horizontal
						then Vector2.new(TargetLocal * ScaleLocal, PositionLocal.Y)
						else Vector2.new(PositionLocal.X, TargetLocal * ScaleLocal)
				end)
				AdjustDepth -= 1
				if not Succeeded then
					error(Failure, 0)
				end
			end
			ReadView()
			Geometry.OnSync(function()
				ScaleDirty = true
				ReadView()
			end)
			const AncestrySig = (Scroller :: any).AncestryChanged
			if AncestrySig ~= nil then
				Interfacer.Cleanup(AncestrySig:Connect(function()
					ScaleDirty = true
					if
						not Destroyed
						and (
							if IS_ROBLOX and typeof(Scroller) == "Instance"
								then Scroller:IsDescendantOf(game)
								else (Scroller :: any).Parent ~= nil
						)
					then
						ReadView()
					end
				end))
			end

			local LayoutGen = 0
			local PlacedLayoutGen = -1

			--- @ignore
			type SizeSegment = {
				FromRow: number,
				ToRow: number,
				Watch: Interfacer.Node<number>,
				SeenVersion: number,
			}
			const Segments: { SizeSegment } = {}
			const CachedLengths: { number } = {}
			const function CachedSizeOfRow(RowLocal: number): number
				return CachedLengths[RowLocal] or 0
			end
			const function DestroySegments()
				for I = #Segments, 1, -1 do
					const Seg = table.remove(Segments, I) :: SizeSegment
					Seg.Watch:Destroy()
				end
			end
			const function CreateSegment(FromRow: number, ToRow: number): SizeSegment
				const SizeFn = RowSizeOption :: (row: number) -> number
				local Version = 0
				const Watch = Interfacer.WithOwner(MountOwner, function(): Interfacer.Node<number>
					return Interfacer.Computed(function(): number
						for RowLocal = FromRow, ToRow do
							CachedLengths[RowLocal] = math.max(0, FiniteOr(SizeFn(RowLocal), 0))
						end
						Version += 1
						return Version
					end)
				end)
				const Seg: SizeSegment = {
					FromRow = FromRow,
					ToRow = ToRow,
					Watch = Watch,
					SeenVersion = 0,
				}
				Seg.SeenVersion = Watch:Get()
				return Seg
			end
			const function MergeSmallestSegments(PrevRows: number, Invalidated: boolean): boolean
				local NextInvalidated = Invalidated
				while #Segments >= 24 do
					local BestIndex = 1
					local BestSpan = math.huge
					for I = 1, #Segments - 1 do
						const Span = (Segments[I + 1].ToRow - Segments[I].FromRow) + 1
						if Span < BestSpan then
							BestSpan = Span
							BestIndex = I
						end
					end
					const LeftSeg = Segments[BestIndex]
					const RightSeg = Segments[BestIndex + 1]
					const FromRow, ToRow = LeftSeg.FromRow, RightSeg.ToRow
					const CheckEnd = math.min(ToRow, PrevRows)
					local PriorLengths: { number }? = nil
					if not NextInvalidated and CheckEnd >= FromRow then
						const CheckCount = CheckEnd - FromRow + 1
						const Snapshot = table.create(CheckCount) :: { number }
						for OffsetIndex = 1, CheckCount do
							Snapshot[OffsetIndex] = CachedLengths[FromRow + OffsetIndex - 1]
						end
						PriorLengths = Snapshot
					end
					LeftSeg.Watch:Destroy()
					RightSeg.Watch:Destroy()
					table.remove(Segments, BestIndex + 1)
					Segments[BestIndex] = CreateSegment(FromRow, ToRow)
					if PriorLengths ~= nil then
						for OffsetIndex = 1, #PriorLengths do
							if CachedLengths[FromRow + OffsetIndex - 1] ~= PriorLengths[OffsetIndex] then
								NextInvalidated = true
								break
							end
						end
					end
				end
				return NextInvalidated
			end

			const function ShrinkSegments(Rows: number, PrevRows: number, Invalidated: boolean): boolean
				for RowLocal = Rows + 1, PrevRows do
					CachedLengths[RowLocal] = nil
				end
				local NextInvalidated = Invalidated
				local I = #Segments
				while I >= 1 do
					const Seg = Segments[I]
					if Seg.FromRow > Rows then
						table.remove(Segments, I)
						Seg.Watch:Destroy()
					elseif Seg.ToRow > Rows then
						const FromRow = Seg.FromRow
						const CountInSeg = Rows - FromRow + 1
						local PriorLengths: { number }? = nil
						if not NextInvalidated then
							const Snapshot = table.create(CountInSeg) :: { number }
							for OffsetIndex = 1, CountInSeg do
								Snapshot[OffsetIndex] = CachedLengths[FromRow + OffsetIndex - 1]
							end
							PriorLengths = Snapshot
						end
						table.remove(Segments, I)
						Seg.Watch:Destroy()
						table.insert(Segments, CreateSegment(FromRow, Rows))
						if PriorLengths ~= nil then
							for OffsetIndex = 1, CountInSeg do
								if CachedLengths[FromRow + OffsetIndex - 1] ~= PriorLengths[OffsetIndex] then
									NextInvalidated = true
									break
								end
							end
						end
					else
						break
					end
					I -= 1
				end
				return NextInvalidated
			end

			Interfacer.Cleanup(function()
				DestroySegments()
				table.clear(CachedLengths)
			end)

			const LayoutLocal = Interfacer.Computed(function(Previous: any): Layout
				LayoutGen += 1
				const Count = Interfacer.Read(OptionsLocal.Count) or 0
				const Gap = Interfacer.Read(OptionsLocal.Gap)
				const PaddingStart = Interfacer.Read(OptionsLocal.PaddingStart)
				const PaddingEnd = Interfacer.Read(OptionsLocal.PaddingEnd)
				const Columns = Interfacer.Read(OptionsLocal.Columns)
				if RowSizeOption == nil then
					return Virtualizer.Layout({
						Count = Count,
						Size = (if SizeOption ~= nil then Interfacer.Read(SizeOption) else 0) :: number,
						Gap = Gap,
						PaddingStart = PaddingStart,
						PaddingEnd = PaddingEnd,
						Columns = Columns,
					})
				end
				-- Variable row heights via `rowSize`: track row ranges in segments so growing `count` preserves prior rows.
				const NormCount = math.max(0, math.floor(FiniteOr(Count, 0)))
				const NormCols = math.max(1, math.floor(FiniteOr(Columns, 1)))
				const Rows = math.ceil(NormCount / NormCols)

				const PrevLayout = Previous :: Layout?
				local Invalidated = PrevLayout == nil
				const PrevRows = if PrevLayout ~= nil then PrevLayout.Rows else 0

				for _, Seg in Segments do
					const Ver = Seg.Watch:Get()
					if Ver ~= Seg.SeenVersion then
						Seg.SeenVersion = Ver
						Invalidated = true
					end
				end

				if Rows == 0 then
					DestroySegments()
					table.clear(CachedLengths)
				elseif #Segments == 0 then
					table.insert(Segments, CreateSegment(1, Rows))
				elseif Rows < PrevRows then
					Invalidated = ShrinkSegments(Rows, PrevRows, Invalidated)
				elseif Rows > PrevRows then
					table.insert(Segments, CreateSegment(PrevRows + 1, Rows))
					Invalidated = MergeSmallestSegments(PrevRows, Invalidated)
				end

				return Virtualizer.Layout({
					Count = Count,
					Size = CachedSizeOfRow,
					Gap = Gap,
					PaddingStart = PaddingStart,
					PaddingEnd = PaddingEnd,
					Columns = Columns,
					Previous = if Invalidated then nil else PrevLayout,
				})
			end)
			const RangeLocal = Interfacer.Computed(function(Previous: any): Range
				const FirstLocal, LastLocal =
					ComputeRange(LayoutLocal:Get(), OffsetLocal:Get(), Length:Get(), Overscan:Get())
				const PrevRange = Previous :: Range?
				if PrevRange ~= nil and PrevRange.First == FirstLocal and PrevRange.Last == LastLocal then
					return PrevRange
				end
				return if LastLocal < FirstLocal then EMPTY_RANGE else { First = FirstLocal, Last = LastLocal }
			end)

			-- The canvas: the list's length along the axis, the given size across it.
			const Canvas = Interfacer.Computed(function(): UDim2
				const TotalLocal = LayoutLocal:Get().Total
				const Cross = Interfacer.Read(OptionsLocal.CrossSize) or UDim.new(0, 0)
				return if Horizontal
					then UDim2.new(0, TotalLocal, Cross.Scale, Cross.Offset)
					else UDim2.new(Cross.Scale, Cross.Offset, 0, TotalLocal)
			end)
			const function SyncCanvasSize()
				Scroller.CanvasSize = Canvas:Peek()
			end
			SyncCanvasSize()
			Interfacer.Edit(Scroller) {
				AutomaticCanvasSize = Enum.AutomaticSize.None,
				CanvasSize = Canvas,
			}

			-- Items by the index they show, and the ones waiting in the pool.
			const Shown: { [number]: Slot } = {}
			const Pool: { Slot } = {}
			const Evicted: { Slot } = {}
			const MaxPoolOption: number? = if OptionsLocal.MaxPool ~= nil
				then math.max(0, math.floor(FiniteOr(OptionsLocal.MaxPool, 0)))
				else nil

			const function DestroySlot(SlotLocal: Slot)
				SlotLocal.Scope:Destroy()
				SlotLocal.Index:Destroy()
				SlotLocal.Element:Destroy()
			end

			const function PlaceSlot(SlotLocal: Slot, Index: number, Current: Layout, Gap: number)
				const Columns = Current.Columns
				const Along = Current.OffsetOf(Index)
				const LengthAlong = Current.SizeOf(Index)
				const Element = SlotLocal.Element
				if Columns == 1 then
					Element.Position = if Horizontal then UDim2.new(0, Along, 0, 0) else UDim2.new(0, 0, 0, Along)
					if SlotLocal.LastLength ~= LengthAlong or SlotLocal.LastColumns ~= 1 then
						SlotLocal.LastLength = LengthAlong
						SlotLocal.LastColumns = 1
						SlotLocal.LastGap = Gap
						Element.Size = if Horizontal
							then UDim2.new(0, LengthAlong, 1, 0)
							else UDim2.new(1, 0, 0, LengthAlong)
					end
				else
					const Column = (Index - 1) % Columns
					-- Shares of the cross axis: each column is 1/columns of it, less its part of the gaps.
					const CrossScale = Column / Columns
					const CrossOffset = Column * Gap / Columns
					Element.Position = if Horizontal
						then UDim2.new(0, Along, CrossScale, CrossOffset)
						else UDim2.new(CrossScale, CrossOffset, 0, Along)
					if
						SlotLocal.LastLength ~= LengthAlong
						or SlotLocal.LastColumns ~= Columns
						or SlotLocal.LastGap ~= Gap
					then
						SlotLocal.LastLength = LengthAlong
						SlotLocal.LastColumns = Columns
						SlotLocal.LastGap = Gap
						const SizeScale = 1 / Columns
						const SizeOffset = -Gap * (Columns - 1) / Columns
						Element.Size = if Horizontal
							then UDim2.new(0, LengthAlong, SizeScale, SizeOffset)
							else UDim2.new(SizeScale, SizeOffset, 0, LengthAlong)
					end
				end
				if not SlotLocal.Visible then
					SlotLocal.Visible = true
					Element.Visible = true
				end
			end

			const function Acquire(Index: number, Current: Layout, Gap: number, EvictedCount: number): number
				local SlotLocal: Slot? = nil
				if EvictedCount > 0 then
					SlotLocal = Evicted[EvictedCount]
					Evicted[EvictedCount] = nil
					EvictedCount -= 1
					(SlotLocal :: Slot).Index:Set(Index)
				else
					SlotLocal = table.remove(Pool)
					if SlotLocal ~= nil then
						SlotLocal.Index:Set(Index)
					else
						const SlotScope, Element, IndexNode = Interfacer.Untrack(
							function(): (Interfacer.Scope, GuiObject, Interfacer.State<number?>)
								return Interfacer.WithOwner(
									SlotOwner,
									function(): (Interfacer.Scope, GuiObject, Interfacer.State<number?>)
										local CreatedIndex: Interfacer.State<number?>
										local CreatedElement: GuiObject
										const ChildScope = Interfacer.Scope(function()
											CreatedIndex = Interfacer.Signal(Index :: number?)
											CreatedElement = OptionsLocal.Render(CreatedIndex)
											CreatedElement.Parent = Scroller
										end)
										return ChildScope, CreatedElement, CreatedIndex
									end
								)
							end
						)
						SlotLocal = {
							Scope = SlotScope,
							Element = Element,
							Index = IndexNode,
							LastLength = nil,
							LastColumns = nil,
							LastGap = nil,
							Visible = false,
						}
					end
				end
				const Resolved = SlotLocal :: Slot
				PlaceSlot(Resolved, Index, Current, Gap)
				Shown[Index] = Resolved
				return EvictedCount
			end

			-- The key and position of the first item in view, to hold the view when items arrive above it.
			local AnchorKey: any = nil
			local AnchorIndex = 0
			local AnchorDelta = 0
			const KeyOf = OptionsLocal.Key
			local LastCount = 0
			local LastTotal = 0

			const function HoldAnchor(Current: Layout): boolean
				if KeyOf == nil then
					const IsPaused = Interfacer.Read(OptionsLocal.Paused) == true
					if
						OptionsLocal.AnchorPrepend == true
						and LastCount > 0
						and Current.Count > LastCount
						and (OffsetLocal:Peek() > 0 or IsPaused)
					then
						const Delta = Current.Total - LastTotal
						if Delta > 0 then
							SyncCanvasSize()
							ScrollTo(OffsetLocal:Peek() + Delta)
							ReadView()
							return true
						end
					end
					return false
				end
				if AnchorKey == nil then
					return false
				end
				if AnchorIndex < 1 or AnchorIndex > Current.Count or KeyOf(AnchorIndex) ~= AnchorKey then
					-- Search outward from where it was.
					local Found: number? = nil
					const Reach = math.min(MAX_ANCHOR_SCAN, math.max(AnchorIndex, Current.Count - AnchorIndex))
					for Step = 1, Reach do
						const Above, Below = AnchorIndex - Step, AnchorIndex + Step
						if Below <= Current.Count and KeyOf(Below) == AnchorKey then
							Found = Below
							break
						elseif Above >= 1 and Above <= Current.Count and KeyOf(Above) == AnchorKey then
							Found = Above
							break
						end
					end
					if Found then
						SyncCanvasSize()
						ScrollTo(Current.OffsetOf(Found) + AnchorDelta)
						ReadView()
						return true
					end
				end
				return false
			end

			-- The first item in view is the anchor; at the very top there is none, so new items above show.
			const function RecordAnchor(Current: Layout)
				if KeyOf and Current.Count > 0 and OffsetLocal:Peek() > 0 then
					const Top =
						math.clamp((Current.RowAt(OffsetLocal:Peek()) - 1) * Current.Columns + 1, 1, Current.Count)
					AnchorIndex = Top
					AnchorKey = KeyOf(Top)
					AnchorDelta = OffsetLocal:Peek() - Current.OffsetOf(Top)
				else
					AnchorKey = nil
				end
			end

			const function CommitOverscan()
				Overscan:Set(Wanted)
			end

			local PendingLayout: Layout? = nil
			local PendingRange: Range? = nil
			const function SyncVisibleSlots()
				const Current = PendingLayout :: Layout
				const Now = PendingRange :: Range
				const Held = HoldAnchor(Current)
				LastCount = Current.Count
				LastTotal = Current.Total
				local FirstLocal: number, LastLocal: number
				if Held then
					FirstLocal, LastLocal = ComputeRange(Current, OffsetLocal:Peek(), Length:Peek(), Overscan:Peek())
				else
					FirstLocal, LastLocal = Now.First, Now.Last
				end
				const Gap = FiniteOr(Interfacer.Raw(OptionsLocal.Gap), 0)
				const NeedsPlace = PlacedLayoutGen ~= LayoutGen
				PlacedLayoutGen = LayoutGen
				local EvictedCount = 0
				for Index, SlotLocal in Shown do
					if Index < FirstLocal or Index > LastLocal then
						Shown[Index] = nil
						EvictedCount += 1
						Evicted[EvictedCount] = SlotLocal
					end
				end
				for Index = FirstLocal, LastLocal do
					const Existing = Shown[Index]
					if Existing == nil then
						EvictedCount = Acquire(Index, Current, Gap, EvictedCount)
					elseif NeedsPlace then
						PlaceSlot(Existing, Index, Current, Gap)
					end
				end
				const ActiveCount = if LastLocal >= FirstLocal then (LastLocal - FirstLocal + 1) else 0
				const PoolCap = if MaxPoolOption ~= nil then MaxPoolOption else math.max(DEFAULT_MIN_POOL, ActiveCount)
				if EvictedCount > 0 then
					for I = 1, EvictedCount do
						const Leftover = Evicted[I]
						Evicted[I] = nil
						if #Pool < PoolCap then
							Leftover.Visible = false
							Leftover.Element.Visible = false
							Leftover.Index:Set(nil)
							Pool[#Pool + 1] = Leftover
						else
							DestroySlot(Leftover)
						end
					end
				end
				while #Pool > PoolCap do
					DestroySlot(table.remove(Pool) :: Slot)
				end
				RecordAnchor(Current)
				-- The rows in view are in: the overscan follows on the next clock tick.
				if LastLocal >= FirstLocal and not OverscanSlot.Active() and Overscan:Peek() ~= Wanted then
					OverscanSlot.Defer(CommitOverscan)
				end
			end

			Interfacer.Effect(function()
				PendingLayout = LayoutLocal:Get()
				PendingRange = RangeLocal:Get()
				Interfacer.Untrack(SyncVisibleSlots)
			end)

			Interfacer.Cleanup(Scroller:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
				if AdjustDepth > 0 then
					return
				end
				ReadOffset()
				-- Place the new rows before this frame draws.
				Interfacer.Flush()
				RecordAnchor(LayoutLocal:Peek())
			end))
			Interfacer.Cleanup(Scroller:GetPropertyChangedSignal("AbsoluteWindowSize"):Connect(function()
				-- Let the scheduled pass settle a resize outside Roblox's layout callback.
				ReadView()
			end))
			Interfacer.Cleanup(function()
				OverscanSlot.Cancel()
				for _, SlotLocal in Shown do
					DestroySlot(SlotLocal)
				end
				for _, SlotLocal in Pool do
					DestroySlot(SlotLocal)
				end
				table.clear(Shown)
				table.clear(Pool)
			end)

			const function ScrollToIndex(Index: number, AlignLocal: Align?)
				if Destroyed then
					return
				end
				const Current = LayoutLocal:Peek()
				if Current.Count <= 0 or math.isnan(Index) then
					return
				end
				const TargetLocal = Virtualizer.ScrollOffset(
					Current,
					math.clamp(Index, 1, Current.Count),
					OffsetLocal:Peek(),
					Length:Peek(),
					AlignLocal or "nearest"
				)
				SyncCanvasSize()
				ScrollTo(TargetLocal)
				ReadView()
				Interfacer.Flush()
				RecordAnchor(LayoutLocal:Peek())
			end

			return table.freeze({
				Layout = LayoutLocal,
				Range = RangeLocal,
				Offset = OffsetLocal,
				Length = Length,
				ScrollToIndex = ScrollToIndex,
				ElementOf = function(Index: number): GuiObject?
					if Destroyed then
						return nil
					end
					const SlotLocal = Shown[Index]
					return if SlotLocal then SlotLocal.Element else nil
				end,
				Destroy = DestroyLocal,
			})
		end)
	end)

	const DestroySig = (Scroller :: any).Destroying
	if DestroySig ~= nil then
		const OnceFn = DestroySig.Once
		DestroyingConn = if type(OnceFn) == "function"
			then (OnceFn :: (any, () -> ()) -> any)(DestroySig, DestroyLocal)
			else DestroySig:Connect(DestroyLocal)
	end
	if OuterOwner ~= nil then
		Interfacer.Cleanup(DestroyLocal)
	end
	return HandleLocal
end

return table.freeze(Virtualizer)
