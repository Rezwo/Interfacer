--!nonstrict
const env = if game ~= nil
	then require(game:GetService("ReplicatedStorage"):WaitForChild("Interfacer.lib"):WaitForChild("env")) :: any
	else require("../lib/env") :: any
const Interfacer, sert = env.Interfacer, env.sert

const test = sert.test
const expect = sert
const flush = Interfacer.Flush
const Color3 = env.Color3
const ColorSequence = env.ColorSequence
const NumberSequence = env.NumberSequence
const Enum = env.Enum
const UDim = env.UDim
const UDim2 = env.UDim2
const Vector2 = env.Vector2

test("layout · padding (number, table, struct node)", function()
	const insets = Interfacer({ Top = 10, Bottom = 0, Left = 5, Right = 5 })
	local all, sided, bound
	const s = Interfacer.Scope(function()
		all = Interfacer.Padding(8)
		sided = Interfacer.Padding({ x = 16, Top = 4 })
		bound = Interfacer.Padding(insets)
	end)

	expect(all:IsA("UIPadding"), "padding returns a UIPadding")
	expect(all.PaddingTop == UDim.new(0, 8), "number → offset top")
	expect(
		all.PaddingLeft == UDim.new(0, 8) and all.PaddingRight == UDim.new(0, 8) and all.PaddingBottom == UDim.new(0, 8),
		"all four sides set"
	)

	expect(sided.PaddingLeft == UDim.new(0, 16) and sided.PaddingRight == UDim.new(0, 16), "x → left/right")
	expect(sided.PaddingTop == UDim.new(0, 4), "top override")
	expect(sided.PaddingBottom == UDim.new(0, 0), "unset side stays default")

	flush()
	expect(bound.PaddingTop == UDim.new(0, 10), "struct node bound reactively")
	insets({ Top = 20, Bottom = 0, Left = 5, Right = 5 })
	flush()
	expect(bound.PaddingTop == UDim.new(0, 20), "struct node update tracked")

	s:Destroy()
end)

test("layout · list maps friendly strings, gap & sets SortOrder explicitly", function()
	local l, l2
	const s = Interfacer.Scope(function()
		l = Interfacer.List({ Gap = 12, Direction = "x", Align = "center" })
		-- justify is the main axis (horizontal here); raw enums go through the
		-- axis-pinned horizontalAlign/verticalAlign.
		l2 = Interfacer.List({ Direction = "x", Justify = "end", VerticalAlign = Enum.VerticalAlignment.Top })
	end)

	expect(l:IsA("UIListLayout"), "list returns a UIListLayout")
	expect(l.Padding == UDim.new(0, 12), "gap → Padding offset")
	expect(l.FillDirection == Enum.FillDirection.Horizontal, "direction x → Horizontal")
	expect(l.VerticalAlignment == Enum.VerticalAlignment.Center, "align → cross-axis (vertical) center")
	expect(l.SortOrder == Enum.SortOrder.LayoutOrder, "SortOrder is LayoutOrder")

	expect(l2.HorizontalAlignment == Enum.HorizontalAlignment.Right, "justify → main-axis (horizontal) end")
	expect(l2.VerticalAlignment == Enum.VerticalAlignment.Top, "verticalAlign accepts a raw Enum")

	-- Set by the helper itself, not the per-class defaults: an engine-default UIListLayout sorts by Name.
	const wereDefaultsOn = Interfacer.Flags.Defaults
	Interfacer.Flags.Defaults = false
	local bare, grid
	const s2 = Interfacer.Scope(function()
		bare = Interfacer.List({ Direction = "y" })
		grid = Interfacer.Grid({ Cell = 32 })
	end)
	Interfacer.Flags.Defaults = wereDefaultsOn
	expect(bare.SortOrder == Enum.SortOrder.LayoutOrder, "a list orders by LayoutOrder with the defaults off")
	expect(grid.SortOrder == Enum.SortOrder.LayoutOrder, "and so does a grid")
	s2:Destroy()

	s:Destroy()
end)

test("layout · grid and aspectRatio", function()
	local g, ar
	const s = Interfacer.Scope(function()
		g = Interfacer.Grid({ Cell = Vector2.new(80, 80), Gap = 4, Fill = "y", MaxCells = 3 })
		ar = Interfacer.AspectRatio(1.6, "scale", "height")
	end)

	expect(g:IsA("UIGridLayout"), "grid returns a UIGridLayout")
	expect(g.CellSize == UDim2.fromOffset(80, 80), "cell Vector2 → offset UDim2")
	expect(g.CellPadding == UDim2.fromOffset(4, 4), "gap number → offset UDim2")
	expect(g.FillDirection == Enum.FillDirection.Vertical, "fill y → Vertical")
	expect(g.FillDirectionMaxCells == 3, "maxCells set")

	sert.near(ar.AspectRatio, 1.6, nil, "ratio set")
	expect(ar.AspectType == Enum.AspectType.ScaleWithParentSize, "aspectType friendly string")
	expect(ar.DominantAxis == Enum.DominantAxis.Height, "dominantAxis friendly string")

	s:Destroy()
end)

test("layout · corner and stroke", function()
	const radius = Interfacer(4)
	local c, defaulted, st, inner
	const s = Interfacer.Scope(function()
		c = Interfacer.Corner(radius)
		defaulted = Interfacer.Corner()
		st = Interfacer.Stroke({ Thickness = 2, Color = Color3.new(1, 0, 0), Mode = "border", Joins = "miter" })
		inner = Interfacer.Stroke({ Mode = "border", Position = "inner", Offset = -1 })
	end)
	flush()
	expect(c:IsA("UICorner"), "corner returns a UICorner")
	expect(c.CornerRadius == UDim.new(0, 4), "reactive radius bound")
	radius(12)
	flush()
	expect(c.CornerRadius == UDim.new(0, 12), "reactive radius tracks")
	expect(defaulted.CornerRadius == UDim.new(0, 8), "corner() keeps the engine default")

	expect(st:IsA("UIStroke"), "stroke returns a UIStroke")
	expect(st.Thickness == 2 and st.Color == Color3.new(1, 0, 0), "stroke props set")
	expect(st.ApplyStrokeMode == Enum.ApplyStrokeMode.Border, "stroke mode friendly string")
	expect(st.LineJoinMode == Enum.LineJoinMode.Miter, "stroke joins friendly string")
	expect(st.BorderStrokePosition == Enum.BorderStrokePosition.Outer, "position left at the engine default")
	expect(inner.BorderStrokePosition == Enum.BorderStrokePosition.Inner, "stroke position friendly string")
	expect(inner.BorderOffset == UDim.new(0, -1), "stroke offset in pixels")

	const sizingMode = Interfacer("scaled")
	local sized
	const s3 = Interfacer.Scope(function()
		sized = Interfacer.Stroke({ Sizing = sizingMode })
	end)
	flush()
	expect(sized.StrokeSizingMode == Enum.StrokeSizingMode.ScaledSize, "stroke sizing friendly string")
	sizingMode("fixed")
	flush()
	expect(sized.StrokeSizingMode == Enum.StrokeSizingMode.FixedSize, "stroke sizing tracks reactively")
	s3:Destroy()

	local sides
	const s2 = Interfacer.Scope(function()
		sides = Interfacer.Corner({ Top = radius, BottomLeft = 2 })
	end)
	flush()
	expect(
		sides.TopLeftRadius == UDim.new(0, 12) and sides.TopRightRadius == UDim.new(0, 12),
		"a side names two corners"
	)
	expect(sides.BottomLeftRadius == UDim.new(0, 2), "a corner on its own")
	expect(sides.BottomRightRadius == UDim.new(0, 0), "an unnamed corner defaults to zero")
	radius(6)
	flush()
	expect(sides.TopLeftRadius == UDim.new(0, 6), "per-corner radii track")
	s2:Destroy()
	s:Destroy()
end)

test("layout · flex defaults to fill and accepts reactive modes", function()
	const mode = Interfacer("shrink")
	local fill, reactive
	const s = Interfacer.Scope(function()
		fill = Interfacer.Flex()
		reactive = Interfacer.Flex(mode)
	end)
	flush()
	expect(fill.FlexMode == Enum.UIFlexMode.Fill, "flex() → Fill")
	expect(reactive.FlexMode == Enum.UIFlexMode.Shrink, "reactive mode bound")
	mode("grow")
	flush()
	expect(reactive.FlexMode == Enum.UIFlexMode.Grow, "reactive mode tracks")
	mode:Set(nil) -- `mode(nil)` would be a read, not a write
	flush()
	expect(reactive.FlexMode == Enum.UIFlexMode.Fill, "a reactive nil reads as fill, like flex()")
	mode(Enum.UIFlexMode.Shrink)
	flush()
	expect(reactive.FlexMode == Enum.UIFlexMode.Shrink, "a reactive raw enum passes through")
	env.warnings(function() -- an unknown mode warns (once per session)
		mode("bogus")
		flush()
	end)
	expect(reactive.FlexMode == Enum.UIFlexMode.None, "a reactive unknown value writes the engine default")
	mode("grow")
	flush()
	expect(reactive.FlexMode == Enum.UIFlexMode.Grow, "and recovers once the value is valid")
	s:Destroy()
end)

test("layout · list flex distribution strings and lineAlign", function()
	local l
	const s = Interfacer.Scope(function()
		l = Interfacer.List({ Direction = "x", Justify = "evenly", Align = "stretch", Wraps = true, LineAlign = "center" })
	end)
	expect(l.HorizontalFlex == Enum.UIFlexAlignment.SpaceEvenly, "justify evenly → main-axis flex")
	expect(l.VerticalFlex == Enum.UIFlexAlignment.Fill, "align stretch → cross-axis flex")
	expect(l.ItemLineAlignment == Enum.ItemLineAlignment.Center, "lineAlign → ItemLineAlignment")
	expect(l.Wraps == true, "wraps set")
	s:Destroy()
end)

test("layout · fully reactive list: direction re-routes align/justify", function()
	const dir = Interfacer("x")
	local l
	const s = Interfacer.Scope(function()
		l = Interfacer.List({ Direction = dir, Align = "center", Justify = "between" })
	end)
	flush()
	expect(l.FillDirection == Enum.FillDirection.Horizontal, "reactive direction bound")
	expect(l.HorizontalFlex == Enum.UIFlexAlignment.SpaceBetween, "justify → main-axis flex (horizontal)")
	expect(l.VerticalAlignment == Enum.VerticalAlignment.Center, "align → cross axis (vertical)")

	dir("y")
	flush()
	expect(l.FillDirection == Enum.FillDirection.Vertical, "direction tracked")
	expect(l.VerticalFlex == Enum.UIFlexAlignment.SpaceBetween, "justify follows the main-axis flip")
	expect(l.HorizontalAlignment == Enum.HorizontalAlignment.Center, "align follows the cross-axis flip")
	expect(l.HorizontalFlex == Enum.UIFlexAlignment.None, "stale main-axis flex cleared")
	expect(l.VerticalAlignment == Enum.VerticalAlignment.Top, "stale cross alignment resets to engine default")
	s:Destroy()
end)

test("layout · reactive enum props (aspectType, grid fill)", function()
	const at = Interfacer("fit")
	const fill = Interfacer("x")
	local ar, g
	const s = Interfacer.Scope(function()
		ar = Interfacer.AspectRatio(1, at)
		g = Interfacer.Grid({ Fill = fill })
	end)
	flush()
	expect(ar.AspectType == Enum.AspectType.FitWithinMaxSize, "reactive aspectType bound")
	expect(g.FillDirection == Enum.FillDirection.Horizontal, "reactive grid fill bound")
	at("scale")
	fill("y")
	flush()
	expect(ar.AspectType == Enum.AspectType.ScaleWithParentSize, "reactive aspectType tracks")
	expect(g.FillDirection == Enum.FillDirection.Vertical, "reactive grid fill tracks")
	s:Destroy()
end)

test("layout · a reactive pinned override that yields nil falls through to routing", function()
	const pin = Interfacer.Signal(nil)
	local l
	const s = Interfacer.Scope(function()
		l = Interfacer.List({ Direction = "x", HorizontalAlign = pin, Justify = "end" })
	end)
	flush()
	expect(l.HorizontalAlignment == Enum.HorizontalAlignment.Right, "nil override routes justify to the main axis")
	pin("center")
	flush()
	expect(l.HorizontalAlignment == Enum.HorizontalAlignment.Center, "a value pins the axis")
	pin:Set(nil, true)
	flush()
	expect(l.HorizontalAlignment == Enum.HorizontalAlignment.Right, "back to nil routes again")
	s:Destroy()
end)

test("layout · padding follows a source that changes shape or starts empty", function()
	const compact = Interfacer(true)
	const late = Interfacer.Signal(nil)
	local pad, lazy
	const s = Interfacer.Scope(function()
		pad = Interfacer.Padding(function()
			return if compact() then { Top = 8 } else 4
		end)
		lazy = Interfacer.Padding(late)
	end)
	flush()
	expect(pad.PaddingTop == UDim.new(0, 8) and pad.PaddingLeft == UDim.new(0, 0), "struct shape")
	compact(false)
	flush()
	expect(pad.PaddingTop == UDim.new(0, 4) and pad.PaddingLeft == UDim.new(0, 4), "length shape after the flip")
	compact(true)
	flush()
	expect(pad.PaddingTop == UDim.new(0, 8) and pad.PaddingLeft == UDim.new(0, 0), "struct shape again")
	expect(lazy.PaddingTop == UDim.new(0, 0), "a nil source reads as no padding")
	late(6)
	flush()
	expect(lazy.PaddingTop == UDim.new(0, 6), "the source filling in later binds")
	s:Destroy()
end)

test("layout · a gap function binds reactively", function()
	const inset = Interfacer(10)
	local l
	const s = Interfacer.Scope(function()
		l = Interfacer.List({
			Gap = function()
				return inset() // 2
			end,
		})
	end)
	flush()
	expect(l.Padding == UDim.new(0, 5), "gap fn → Padding")
	inset(30)
	flush()
	expect(l.Padding == UDim.new(0, 15), "gap fn tracks its deps")
	s:Destroy()
end)

test("layout · UDim lengths pass through untouched (scale preserved)", function()
	local pad, l
	const s = Interfacer.Scope(function()
		pad = Interfacer.Padding(UDim.new(0.5, 4))
		l = Interfacer.List({ Gap = UDim.new(0.1, 0) })
	end)
	expect(pad.PaddingTop == UDim.new(0.5, 4), "padding UDim as-is")
	expect(l.Padding == UDim.new(0.1, 0), "gap UDim as-is")
	s:Destroy()
end)

test("layout · unknown friendly strings warn and leave engine defaults", function()
	local l, fx, ar, s
	const direction = env.fresh("diagonal")
	const warned = env.warnings(function()
		s = Interfacer.Scope(function()
			l = Interfacer.List({ Direction = direction })
			fx = Interfacer.Flex("bogus")
			ar = Interfacer.AspectRatio(2, "cover", "depth")
		end)
	end)
	-- Each unknown string warns once per session (and a Studio --repeat reruns the session's suite): a fresh one warns.
	expect.eq(warned[1], `[Interfacer] unknown direction "{direction}"; falling back to default`)
	expect(l.FillDirection == Enum.FillDirection.Vertical, "bad direction → engine default (Vertical)")
	expect(fx.FlexMode == Enum.UIFlexMode.None, "bad flex mode → engine default (None)")
	expect(ar.AspectType == Enum.AspectType.FitWithinMaxSize, "bad aspectType → engine default")
	expect(ar.DominantAxis == Enum.DominantAxis.Width, "bad dominantAxis → engine default")
	s:Destroy()
end)

test("layout · an instance built inside a scope is destroyed with the scope", function()
	-- The shared constructor now registers an owner onDestroy (like Interfacer.New), so a layout
	-- instance built in a scope is torn down with it, not only via its parent's cascade.
	-- (Destroying fires deferred, so assert the synchronous signal: a destroyed instance's
	-- Parent is locked and re-parenting it errors.)
	local pad
	const s = Interfacer.Scope(function()
		pad = Interfacer.Padding(8)
	end)
	expect(pad:IsA("UIPadding"), "instance created inside the scope")
	s:Destroy()
	expect(not pcall(function()
		pad.Parent = env.Instance.new("Folder")
	end), "Parent locked (destroyed) on scope teardown")
end)

test("layout · gradient converts colors and transparencies", function()
	const stops = Interfacer({ Color3.new(1, 0, 0), Color3.new(0, 0, 1) })
	local solid, ramp, passthrough
	const s = Interfacer.Scope(function()
		solid = Interfacer.Gradient({ Color = Color3.new(1, 0, 0), Transparency = 0.5, Rotation = 90 })
		ramp = Interfacer.Gradient({
			Color = stops,
			Transparency = { 0, 0.5, 1 },
			Offset = Vector2.new(0.1, 0),
			Enabled = false,
		})
		passthrough = Interfacer.Gradient({ Color = ColorSequence.new(Color3.new(0, 1, 0)) })
	end)
	flush()

	expect(solid:IsA("UIGradient"), "gradient returns a UIGradient")
	expect(solid.Color == ColorSequence.new(Color3.new(1, 0, 0)), "a Color3 becomes a solid sequence")
	expect(solid.Transparency == NumberSequence.new(0.5) and solid.Rotation == 90, "number transparency and rotation")

	const colors = ramp.Color.Keypoints
	expect(#colors == 2 and colors[2].Time == 1 and colors[2].Value == Color3.new(0, 0, 1), "color stops spread evenly")
	const alphas = ramp.Transparency.Keypoints
	expect(#alphas == 3 and alphas[2].Time == 0.5 and alphas[3].Value == 1, "number stops spread evenly")
	expect(ramp.Offset == Vector2.new(0.1, 0) and ramp.Enabled == false, "offset and enabled map through")
	expect(passthrough.Color == ColorSequence.new(Color3.new(0, 1, 0)), "a ColorSequence passes through")

	stops({ Color3.new(0, 1, 0), Color3.new(1, 1, 1), Color3.new(0, 0, 0) })
	flush()
	expect(#ramp.Color.Keypoints == 3, "a reactive stop array re-spreads")

	const gradType = Interfacer("conical")
	const tileMode = Interfacer("repeat")
	const radialGrad = Interfacer.Gradient({
		Type = gradType,
		Scale = 0.75,
		TileMode = tileMode,
	})
	flush()
	expect(radialGrad.Type == Enum.GradientType.Conical, "gradient type conical maps through")
	expect(radialGrad.Scale == 0.75, "gradient scale maps through")
	expect(radialGrad.TileMode == Enum.GradientTileMode.Repeat, "gradient tileMode repeat maps through")
	gradType("radial")
	tileMode("mirror")
	flush()
	expect(radialGrad.Type == Enum.GradientType.Radial, "gradient type tracks reactively")
	expect(radialGrad.TileMode == Enum.GradientTileMode.Mirror, "gradient tileMode tracks reactively")
	s:Destroy()
end)

test("layout · sizeConstraint and textSizeConstraint", function()
	const maxWidth = Interfacer(256)
	local capped, boxed, free, text
	const s = Interfacer.Scope(function()
		capped = Interfacer.SizeConstraint({ MaxWidth = maxWidth })
		boxed = Interfacer.SizeConstraint({ Min = Vector2.new(10, 20), Max = Vector2.new(300, 200), MinHeight = 40 })
		free = Interfacer.SizeConstraint()
		text = Interfacer.TextSizeConstraint({ Max = 24 })
	end)
	flush()

	expect(capped.MaxSize == Vector2.new(256, math.huge), "a width cap leaves the height unconstrained")
	expect(capped.MinSize == Vector2.zero, "and the minimum untouched")
	expect(boxed.MinSize == Vector2.new(10, 40), "a per-axis minimum wins over the vector component")
	expect(boxed.MaxSize == Vector2.new(300, 200), "a whole max vector applies")
	expect(free.MaxSize == Vector2.new(math.huge, math.huge), "sizeConstraint() keeps the engine defaults")
	expect(text:IsA("UITextSizeConstraint") and text.MaxTextSize == 24 and text.MinTextSize == 1, "text size capped")

	maxWidth(512)
	flush()
	expect(capped.MaxSize.X == 512, "a reactive width cap tracks")
	s:Destroy()
end)

test("layout · reactive padding supports x and y axis shorthands", function()
	const insets = Interfacer.Signal({ x = 12, y = 8 } :: any)
	local pad
	const s = Interfacer.Scope(function()
		pad = Interfacer.Padding(insets)
	end)
	flush()
	expect(
		pad.PaddingLeft == UDim.new(0, 12)
			and pad.PaddingRight == UDim.new(0, 12)
			and pad.PaddingTop == UDim.new(0, 8)
			and pad.PaddingBottom == UDim.new(0, 8),
		"reactive padding table resolves x and y shorthands"
	)
	insets({ x = 20, Top = 4, y = 10 })
	flush()
	expect(
		pad.PaddingLeft == UDim.new(0, 20) and pad.PaddingTop == UDim.new(0, 4) and pad.PaddingBottom == UDim.new(0, 10),
		"explicit side overrides axis shorthand on reactive update"
	)
	s:Destroy()
end)

test("layout · sert.roblox.Layout geometry, visibility, clipping and settle on Interfacer layout tree", function()
	const RobloxLayout = sert.roblox.Layout
	const width = Interfacer(180)
	const gap = Interfacer(8)
	local screen, panel, rowA, rowB, listConstraint, padConstraint
	const s = Interfacer.Scope(function()
		rowA = Interfacer.New("Frame")({
			Name = "RowA",
			LayoutOrder = 1,
			Position = UDim2.fromOffset(0, 0),
			Size = function()
				return UDim2.fromOffset(width(), 32)
			end,
		})
		rowB = Interfacer.New("Frame")({
			Name = "RowB",
			LayoutOrder = 2,
			Position = UDim2.fromOffset(0, 40),
			Size = UDim2.fromOffset(260, 32),
		})
		listConstraint = Interfacer.List({ Direction = "y", Gap = gap })
		padConstraint = Interfacer.Padding(12)
		panel = Interfacer.New("Frame")({
			Name = "Panel",
			ClipsDescendants = true,
			Position = UDim2.fromOffset(20, 30),
			Size = UDim2.fromOffset(200, 120),
			padConstraint,
			listConstraint,
			rowA,
			rowB,
		})
		screen = Interfacer.New("ScreenGui")({
			Enabled = true,
			panel,
		})
	end)
	flush()

	const frames = RobloxLayout.settle(panel, {
		maxFrames = 10,
		stableFrames = 2,
	})
	expect(frames <= 10, "Interfacer layout tree settles within frame budget")
	expect.eq(RobloxLayout.geometry.visible(panel), true, "panel is visible under enabled ScreenGui")
	expect.eq(RobloxLayout.geometry.visible(rowA), true, "rowA is visible inside panel")

	const rA = RobloxLayout.geometry.rect(rowA)
	expect.eq(rA.w, 180, "rowA initial width matches reactive signal")
	expect.eq(rA.h, 32, "rowA height matches UDim2")
	expect.eq(rA.x == 32 and rA.y == 42 and rA.w == 180 and rA.h == 32, true, "rect matches padded offset and size")

	width(140)
	gap(16)
	flush()
	expect.eq(RobloxLayout.geometry.rect(rowA).w, 140, "rowA width updates reactively")
	expect.eq(listConstraint.Padding, UDim.new(0, 16), "list gap updates reactively")
	expect.eq(RobloxLayout.geometry.rect(rowB).y, 42 + 32 + 16, "rowB Y position reflects updated list gap")

	RobloxLayout.within(rowA, panel)
	sert.throws(function()
		RobloxLayout.within(rowB, panel)
	end)

	screen.Enabled = false
	expect.eq(RobloxLayout.geometry.visible(rowA), false, "disabling ancestor ScreenGui hides descendant")

	s:Destroy()
	screen:Destroy()
end)

sert.roblox.Layout.matrix(
	"layout · vstack and hstack with padding, flex, sizeConstraint and aspectRatio",
	function(container, preset)
		const viewport = preset.size
		const hostParent, cleanHost = env.mountUi(container, viewport)
		const cardW = math.min(viewport.X - 24, 480)
		const cardH = math.min(viewport.Y - 24, 320)
		local root: Frame
		const scope = Interfacer.Scope(function()
			root = Interfacer.New("Frame")({
				Name = "Card",
				Parent = hostParent,
				Position = UDim2.fromOffset(12, 12),
				Size = UDim2.fromOffset(cardW, cardH),
				Interfacer.Padding(12),
				Interfacer.SizeConstraint({ Min = Vector2.new(200, 160), Max = Vector2.new(600, 480) }),
				Interfacer.List({ Direction = "y", Gap = 8 }),
				Interfacer.New("Frame")({
					Name = "Header",
					LayoutOrder = 1,
					Size = UDim2.new(1, 0, 0, 32),
					Interfacer.List({ Direction = "x", Gap = 8, Align = "center" }),
					Interfacer.New("Frame")({
						Name = "Icon",
						LayoutOrder = 1,
						Size = UDim2.fromOffset(28, 28),
						Interfacer.AspectRatio(1, "fit", "height"),
					}),
					Interfacer.New("TextLabel")({
						Name = "Title",
						LayoutOrder = 2,
						Size = UDim2.fromOffset(120, 24),
						Text = "Inventory",
						TextSize = 14,
						TextScaled = true,
					}),
					Interfacer.New("Frame")({
						Name = "Spacer",
						LayoutOrder = 3,
						Size = UDim2.fromOffset(16, 8),
						Interfacer.Flex("fill"),
					}),
					Interfacer.New("TextLabel")({
						Name = "Badge",
						LayoutOrder = 4,
						Size = UDim2.fromOffset(48, 22),
						Text = "PRO",
						TextSize = 12,
						TextScaled = true,
					}),
				}),
				Interfacer.New("Frame")({
					Name = "BodyRow1",
					LayoutOrder = 2,
					Size = UDim2.new(1, 0, 0, 36),
					Interfacer.Padding({ x = 8, y = 4 }),
					Interfacer.New("TextLabel")({
						Name = "Label1",
						Size = UDim2.fromScale(1, 1),
						Text = "Primary slot configured",
						TextSize = 14,
						TextScaled = true,
					}),
				}),
				Interfacer.New("Frame")({
					Name = "BodyRow2",
					LayoutOrder = 3,
					Size = UDim2.new(1, 0, 0, 36),
					Interfacer.Padding({ x = 8, y = 4 }),
					Interfacer.New("TextLabel")({
						Name = "Label2",
						Size = UDim2.fromScale(1, 1),
						Text = "Secondary slot ready",
						TextSize = 14,
						TextScaled = true,
					}),
				}),
			})
		end)
		flush()
		return {
			root = root,
			cleanup = function()
				scope:Destroy()
				root:Destroy()
				cleanHost()
				flush()
			end,
		}
	end,
	{
		audit = { textOverflow = not env.IS_ROBLOX },
		check = function(root)
			const RobloxLayout = sert.roblox.Layout
			RobloxLayout.fitsParent(root :: GuiObject)
			const header = root:FindFirstChild("Header") :: Frame
			const row1 = root:FindFirstChild("BodyRow1") :: Frame
			const row2 = root:FindFirstChild("BodyRow2") :: Frame
			const icon = header:FindFirstChild("Icon") :: Frame
			const title = header:FindFirstChild("Title") :: TextLabel
			const spacer = header:FindFirstChild("Spacer") :: Frame
			const badge = header:FindFirstChild("Badge") :: TextLabel

			RobloxLayout.aligned({ header, row1, row2 }, "left")
			env.expectSpacing({ header, row1, row2 }, "Y", 8)
			RobloxLayout.aligned({ icon, title, spacer, badge }, "centerY")
			env.expectSpacing({ icon, title, spacer, badge }, "X", 8)
			sert.near(icon.AbsoluteSize.X / icon.AbsoluteSize.Y, 1, 0.05, "icon maintains 1:1 aspect ratio")
			RobloxLayout.within(icon, header)
			RobloxLayout.visible(title)
		end,
	}
)

local lastGridState: {
	gapSig: any,
	cellSig: any,
	gridInst: UIGridLayout,
} = nil :: any

sert.roblox.Layout.matrix(
	"layout · grid and scrolling frame with AutomaticCanvasSize and reactive gap",
	function(container, preset)
		const viewport = preset.size
		const hostParent, cleanHost = env.mountUi(container, viewport)
		const gapSig = Interfacer.Signal(6)
		const cellSig = Interfacer.Signal(Vector2.new(72, 44))
		local scroll: ScrollingFrame
		local gridInst: UIGridLayout
		const scope = Interfacer.Scope(function()
			gridInst = Interfacer.Grid({ Cell = cellSig, Gap = gapSig, Fill = "x" })
			const cells: { any } = {
				Name = "GridScroll",
				Parent = hostParent,
				Position = UDim2.fromOffset(10, 10),
				Size = UDim2.fromOffset(math.min(viewport.X - 20, 420), math.min(viewport.Y - 20, 260)),
				CanvasSize = UDim2.fromScale(0, 0),
				AutomaticCanvasSize = Enum.AutomaticSize.Y,
				ScrollingDirection = Enum.ScrollingDirection.Y,
				ClipsDescendants = true,
				Interfacer.Padding(8),
				gridInst,
			}
			for i = 1, 8 do
				table.insert(
					cells,
					Interfacer.New("Frame")({
						Name = `Cell_{i}`,
						LayoutOrder = i,
						Interfacer.New("TextLabel")({
							Name = "Caption",
							Size = UDim2.fromScale(1, 1),
							Text = `Item {i}`,
							TextSize = 12,
							TextScaled = true,
						}),
					})
				)
			end
			scroll = Interfacer.New("ScrollingFrame")(cells)
		end)
		flush()
		lastGridState = {
			gapSig = gapSig,
			cellSig = cellSig,
			gridInst = gridInst,
		}
		return {
			root = scroll,
			cleanup = function()
				scope:Destroy()
				scroll:Destroy()
				cleanHost()
				flush()
			end,
		}
	end,
	{
		audit = { textOverflow = not env.IS_ROBLOX },
		check = function(root, vp)
			const RobloxLayout = sert.roblox.Layout
			const checkText = not env.IS_ROBLOX
			RobloxLayout.fitsParent(root :: GuiObject)
			const gridInst = lastGridState.gridInst
			expect(gridInst.AbsoluteContentSize.Y > 0, "UIGridLayout computes non-zero AbsoluteContentSize.Y")
			if not env.IS_ROBLOX or (root :: ScrollingFrame).AbsoluteCanvasSize.Y > 0 then
				expect(
					(root :: ScrollingFrame).AbsoluteCanvasSize.Y >= gridInst.AbsoluteContentSize.Y + 16 - 0.5,
					"AutomaticCanvasSize.Y expands to fit UIGridLayout content plus padding"
				)
			end

			const gapSig = lastGridState.gapSig
			const cellSig = lastGridState.cellSig
			gapSig:Set(10)
			cellSig:Set(Vector2.new(80, 52))
			flush()
			RobloxLayout.audit(root, { viewport = vp.size, textOverflow = checkText })
		end,
	}
)

test("layout · AutomaticSize, UIScale, TextBounds and RobloxLayout.audit checks", function()
	const RobloxLayout = sert.roblox.Layout
	local screen, rootFrame, badge, autoBox, scaledPanel, scaledChild
	const labelText = Interfacer.Signal("Ready")
	const scaleFactor = Interfacer.Signal(1)
	const s = Interfacer.Scope(function()
		badge = Interfacer.New("TextLabel")({
			Name = "Badge",
			LayoutOrder = 1,
			Size = UDim2.fromOffset(120, 24),
			Text = labelText,
			TextSize = 14,
			TextWrapped = true,
		})
		autoBox = Interfacer.New("Frame")({
			Name = "AutoBox",
			Position = UDim2.fromOffset(16, 16),
			Size = UDim2.fromOffset(0, 0),
			AutomaticSize = Enum.AutomaticSize.XY,
			Interfacer.Padding(8),
			Interfacer.List({ Direction = "y", Gap = 6 }),
			badge,
			Interfacer.New("Frame")({
				Name = "Swatch",
				LayoutOrder = 2,
				Size = UDim2.fromOffset(120, 20),
			}),
		})
		scaledChild = Interfacer.New("Frame")({
			Name = "ScaledChild",
			Size = UDim2.fromScale(0.5, 0.4),
		})
		scaledPanel = Interfacer.New("Frame")({
			Name = "ScaledPanel",
			Position = UDim2.fromOffset(200, 16),
			Size = UDim2.fromOffset(160, 100),
			Interfacer.New("UIScale")({
				Scale = scaleFactor,
			}),
			scaledChild,
		})
		rootFrame = Interfacer.New("Frame")({
			Name = "RootSurface",
			Size = UDim2.fromOffset(800, 600),
			autoBox,
			scaledPanel,
		})
		screen = Interfacer.New("ScreenGui")({
			Name = "AutoSizeGui",
			rootFrame,
		})
	end)
	flush()

	-- AutoBox has padding 8 on each side (16 total) + children (width 120, heights 24 + 6 + 20 = 50) -> 136 x 66
	sert.near(autoBox.AbsoluteSize.X, 136, 1, "AutomaticSize.XY computes width from children + padding")
	sert.near(autoBox.AbsoluteSize.Y, 66, 1, "AutomaticSize.XY computes height from UIListLayout + padding")
	const hasTextMetrics = not env.IS_ROBLOX or badge.TextBounds.X > 0
	if hasTextMetrics then
		expect.eq(badge.TextFits, true, "short text fits inside 120x24 TextLabel")
		expect(badge.TextBounds.X > 0 and badge.TextBounds.Y > 0, "TextBounds are non-zero for non-empty text")
		RobloxLayout.noTextOverflow(autoBox)
	end

	RobloxLayout.noOverlap(autoBox)
	RobloxLayout.fitsParent(badge)
	RobloxLayout.fitsViewport(autoBox, { viewport = Vector2.new(800, 600) })
	RobloxLayout.audit(rootFrame, {
		viewport = Vector2.new(800, 600),
		textOverflow = hasTextMetrics,
	})

	scaleFactor:Set(0.5)
	flush()
	sert.near(scaledPanel.AbsoluteSize.X, 80, 1, "UIScale scales container AbsoluteSize.X")
	sert.near(scaledPanel.AbsoluteSize.Y, 50, 1, "UIScale scales container AbsoluteSize.Y")
	sert.near(scaledChild.AbsoluteSize.X, 40, 1, "UIScale propagates to descendant AbsoluteSize.X")
	sert.near(scaledChild.AbsoluteSize.Y, 20, 1, "UIScale propagates to descendant AbsoluteSize.Y")

	s:Destroy()
	screen:Destroy()
	flush()
end)

const ctest = sert.test.client
ctest("layout · sert.roblox.Layout.settle, geometry and Flicker.steady verify non-flickering list layout", function()
	const RobloxLayout = sert.roblox.Layout
	const Flicker = sert.roblox.Flicker
	const gap = Interfacer(8)
	local gui, container, first, second, third
	const s = Interfacer.Scope(function()
		first = Interfacer.New("Frame")({
			Name = "First",
			LayoutOrder = 1,
			Size = UDim2.fromOffset(120, 28),
		})
		second = Interfacer.New("Frame")({
			Name = "Second",
			LayoutOrder = 2,
			Size = UDim2.fromOffset(120, 28),
			Interfacer.Flex("fill"),
		})
		third = Interfacer.New("Frame")({
			Name = "Third",
			LayoutOrder = 3,
			Size = UDim2.fromOffset(120, 28),
		})
		container = Interfacer.New("Frame")({
			Name = "Container",
			Position = UDim2.fromOffset(24, 24),
			Size = UDim2.fromOffset(200, 180),
			Interfacer.Padding(10),
			Interfacer.List({ Direction = "y", Gap = gap, Align = "center" }),
			third,
			first,
			second,
		})
		const player = game:GetService("Players").LocalPlayer
		gui = Interfacer.New("ScreenGui")({
			Parent = if player then player:WaitForChild("PlayerGui") else workspace,
			DisplayOrder = 1000,
			container,
		})
	end)
	flush()

	expect(RobloxLayout.settle(container) <= 30, "Studio UIListLayout + UIPadding settles")
	expect.eq(RobloxLayout.geometry.visible(first), true, "first item is visible")
	expect.eq(RobloxLayout.geometry.visible(second), true, "second item is visible")
	expect.eq(RobloxLayout.geometry.visible(third), true, "third item is visible")

	const r1 = RobloxLayout.geometry.rect(first)
	const r2 = RobloxLayout.geometry.rect(second)
	const r3 = RobloxLayout.geometry.rect(third)
	expect(r1.y < r2.y and r2.y < r3.y and r1.w == 120, "children lay out in LayoutOrder vertically")

	gap(14)
	flush()
	Flicker.steady(second, { stableFrames = 2 })

	s:Destroy()
	gui:Destroy()
end)

test("layout · flex accepts nil, number, preset, config, or reactive node; scale creates UIScale", function()
	const mode = Interfacer.Signal(2 :: any)
	const fill = Interfacer.Signal(true)
	const scaleVal = Interfacer.Signal(1.25)

	local flexDefault, flexNum, flexCustom, flexCfg, flexGrowCfg, flexSig, flexFn
	local scaleDefault, scaleNum, scaleDyn
	const s = Interfacer.Scope(function()
		flexDefault = Interfacer.Flex()
		flexNum = Interfacer.Flex(2)
		flexCustom = Interfacer.Flex("custom")
		flexCfg = Interfacer.Flex({ Grow = 3, Shrink = 0.5, LineAlign = "center" })
		flexGrowCfg = Interfacer.Flex({ Mode = "grow", Shrink = 0 })
		flexSig = Interfacer.Flex(mode)
		flexFn = Interfacer.Flex(function()
			return if fill() then 4 else "none"
		end)

		scaleDefault = Interfacer.Scale()
		scaleNum = Interfacer.Scale(1.5)
		scaleDyn = Interfacer.Scale(scaleVal)
	end)

	expect(flexDefault:IsA("UIFlexItem") and flexDefault.FlexMode == Enum.UIFlexMode.Fill, "flex() defaults to Fill")
	expect(
		flexNum.FlexMode == Enum.UIFlexMode.Custom and flexNum.GrowRatio == 2,
		"flex(number) enables Custom + GrowRatio"
	)
	expect(flexCustom.FlexMode == Enum.UIFlexMode.Custom, 'flex("custom") maps to UIFlexMode.Custom')
	expect(
		flexCfg.FlexMode == Enum.UIFlexMode.Custom
			and flexCfg.GrowRatio == 3
			and flexCfg.ShrinkRatio == 0.5
			and flexCfg.ItemLineAlignment == Enum.ItemLineAlignment.Center,
		"flex(config) applies grow/shrink/lineAlign and defaults mode to Custom"
	)
	expect(
		flexGrowCfg.FlexMode == Enum.UIFlexMode.Grow and flexGrowCfg.ShrinkRatio == 0,
		"flex(config) honors explicit mode alongside shrink"
	)

	expect(
		flexSig.FlexMode == Enum.UIFlexMode.Custom and flexSig.GrowRatio == 2,
		"reactive flex initializes from number"
	)
	mode:Set("shrink")
	flush()
	expect(
		flexSig.FlexMode == Enum.UIFlexMode.Shrink and flexSig.GrowRatio == 0,
		"reactive flex switches from number to preset string and resets GrowRatio"
	)
	mode:Set(nil)
	flush()
	expect(flexSig.FlexMode == Enum.UIFlexMode.Fill, "reactive flex falls back to Fill on nil")

	expect(flexFn.FlexMode == Enum.UIFlexMode.Custom and flexFn.GrowRatio == 4, "function flex initializes")
	fill:Set(false)
	flush()
	expect(flexFn.FlexMode == Enum.UIFlexMode.None and flexFn.GrowRatio == 0, "function flex updates")

	expect(scaleDefault:IsA("UIScale") and scaleDefault.Scale == 1, "scale() defaults to 1")
	expect(scaleNum.Scale == 1.5, "scale(number) sets static Scale")
	expect(scaleDyn.Scale == 1.25, "scale(node) binds initial Scale")
	scaleVal:Set(2)
	flush()
	expect(scaleDyn.Scale == 2, "scale(node) updates reactively")

	flexSig:Destroy()
	mode:Set(5)
	flush()
	expect(mode:Peek() == 5, "destroying UIFlexItem does not destroy the user's signal")

	s:Destroy()
end)

test("layout · flex resolves unknown mode in static or reactive config with grow to Custom", function()
	const staticBad = env.fresh("bogusFlexStatic")
	const dynBad = env.fresh("bogusFlexDyn")
	const modeSig = Interfacer.Signal(dynBad :: any)
	const noGrowSig = Interfacer.Signal(env.fresh("bogusFlexNoGrow") :: any)

	local fxStatic, fxDyn, fxNoGrow, sc
	const warned = env.warnings(function()
		sc = Interfacer.Scope(function()
			fxStatic = Interfacer.Flex({ Mode = staticBad, Grow = 2 })
			fxDyn = Interfacer.Flex({ Mode = modeSig, Grow = 2 })
			fxNoGrow = Interfacer.Flex({ Mode = noGrowSig })
		end)
		flush()
	end)

	expect(#warned >= 3, `unknown flex mode warns for static and reactive configs (got {#warned})`)
	expect(
		fxStatic.FlexMode == Enum.UIFlexMode.Custom and fxStatic.GrowRatio == 2,
		"static flex config with unknown mode and grow falls back to UIFlexMode.Custom"
	)
	expect(
		fxDyn.FlexMode == Enum.UIFlexMode.Custom and fxDyn.GrowRatio == 2,
		"reactive flex config with unknown mode and grow falls back to UIFlexMode.Custom"
	)
	expect(fxNoGrow.FlexMode == Enum.UIFlexMode.Fill, "reactive flex config without grow falls back to UIFlexMode.Fill")

	sc:Destroy()
	modeSig:Destroy()
	noGrowSig:Destroy()
end)

test("layout · reactive FlexConfig, nil reactive fallbacks, and sequence keypoint passthrough", function()
	const ColorSequenceKeypoint = env.Compat.ColorSequenceKeypoint
	const NumberSequenceKeypoint = env.Compat.NumberSequenceKeypoint

	const modeSig = Interfacer.Signal("custom" :: any)
	const growSig = Interfacer.Signal(3 :: any)
	const shrinkSig = Interfacer.Signal(1 :: any)
	const cornerSig = Interfacer.Signal(12 :: any)
	const gapSig = Interfacer.Signal(10 :: any)
	const gridGapSig = Interfacer.Signal(Vector2.new(8, 8) :: any)

	local flexItem, cornerInst, listInst, gridInst, gradInst
	const s = Interfacer.Scope(function()
		flexItem = Interfacer.Flex({ Mode = modeSig, Grow = growSig, Shrink = shrinkSig })
		cornerInst = Interfacer.Corner(cornerSig)
		listInst = Interfacer.List({ Gap = gapSig })
		gridInst = Interfacer.Grid({ Gap = gridGapSig })
		gradInst = Interfacer.Gradient({
			Color = {
				ColorSequenceKeypoint.new(0, Color3.new(1, 0, 0)),
				ColorSequenceKeypoint.new(1, Color3.new(0, 0, 1)),
			},
			Transparency = {
				NumberSequenceKeypoint.new(0, 0),
				NumberSequenceKeypoint.new(1, 0.5),
			},
		})
	end)
	flush()

	expect(flexItem.FlexMode == Enum.UIFlexMode.Custom and flexItem.GrowRatio == 3, "reactive FlexConfig initializes")
	modeSig:Set("fill")
	growSig:Set(0)
	shrinkSig:Set(0)
	flush()
	expect(flexItem.FlexMode == Enum.UIFlexMode.Fill, "reactive FlexConfig mode updates")

	cornerSig:Set(nil)
	gapSig:Set(nil)
	gridGapSig:Set(nil)
	flush()
	expect(cornerInst.CornerRadius == UDim.new(0, 8), "reactive corner falls back to UDim(0, 8) on nil")
	expect(listInst.Padding == UDim.new(), "reactive list gap falls back to zero UDim on nil")
	expect(gridInst.CellPadding == UDim2.fromOffset(5, 5), "reactive grid gap falls back to (5,5) on nil")

	expect(
		#gradInst.Color.Keypoints == 2 and gradInst.Color.Keypoints[1].Value == Color3.new(1, 0, 0),
		"gradient keeps ColorSequenceKeypoint array"
	)
	expect(
		#gradInst.Transparency.Keypoints == 2 and gradInst.Transparency.Keypoints[2].Value == 0.5,
		"gradient keeps NumberSequenceKeypoint array"
	)

	s:Destroy()
	modeSig:Destroy()
	growSig:Destroy()
	shrinkSig:Destroy()
	cornerSig:Destroy()
	gapSig:Destroy()
	gridGapSig:Destroy()
end)

test(
	"layout · grid Q6 axis routing, corner fallbacks, stroke offset nil reset, and dynamic flex/gradient paths",
	function()
		-- 1. Q6: Layout.grid routes justify to fill axis and align to cross axis (static + reactive)
		const gx = Interfacer.Grid({
			Fill = "x",
			Justify = "end",
			Align = "start",
		})
		expect(
			gx.HorizontalAlignment == Enum.HorizontalAlignment.Right
				and gx.VerticalAlignment == Enum.VerticalAlignment.Top,
			"grid fill='x' maps justify->HorizontalAlignment and align->VerticalAlignment"
		)

		const gy = Interfacer.Grid({
			Fill = "y",
			Justify = "end",
			Align = "start",
		})
		expect(
			gy.HorizontalAlignment == Enum.HorizontalAlignment.Left
				and gy.VerticalAlignment == Enum.VerticalAlignment.Bottom,
			"grid fill='y' maps justify->VerticalAlignment and align->HorizontalAlignment"
		)

		const fillSig = Interfacer.Signal("x" :: any)
		const alignSig = Interfacer.Signal("start" :: any)
		const justifySig = Interfacer.Signal("end" :: any)
		const maxSig = Interfacer.Signal(3 :: any)
		const wrapsSig = Interfacer.Signal(true)
		const offsetSig = Interfacer.Signal(6 :: any)
		const vCorner = Interfacer.Signal(nil :: any)
		const hCorner = Interfacer.Signal(10 :: any)
		const rCorner = Interfacer.Signal(nil :: any)
		const flexSrc = Interfacer.Signal({
			Mode = "not-a-mode",
			Grow = 2,
			Shrink = 0.5,
			LineAlign = "end",
		} :: any)

		local dynGrid, dynList, dynStroke, dynFlex, gradOneKp
		local cornerParent: any = nil
		const sc = Interfacer.Scope(function()
			dynGrid = Interfacer.Grid({
				Fill = fillSig,
				Align = alignSig,
				Justify = justifySig,
				MaxCells = maxSig,
			})
			dynList = Interfacer.List({
				Wraps = wrapsSig,
			})
			dynStroke = Interfacer.Stroke({
				Offset = offsetSig,
			})
			dynFlex = Interfacer.Flex(flexSrc)
			gradOneKp = Interfacer.Gradient({
				Color = { env.Compat.ColorSequenceKeypoint.new(0, Color3.new(1, 0, 0)) },
			})
			cornerParent = Interfacer.New("Frame")({
				Interfacer.Corner({
					vertical = vCorner,
					Horizontal = hCorner,
					Radius = rCorner,
				}),
			})
		end)
		flush()
		expect(
			dynGrid.HorizontalAlignment == Enum.HorizontalAlignment.Right
				and dynGrid.VerticalAlignment == Enum.VerticalAlignment.Top
				and dynGrid.FillDirectionMaxCells == 3,
			"reactive grid initial fill='x' alignment and maxCells"
		)
		expect(dynList.Wraps == true, "reactive list wraps")
		expect(dynStroke.BorderOffset == UDim.new(0, 6), "initial stroke offset")
		expect(gradOneKp:IsA("UIGradient"), "single keypoint ColorSequence works")
		expect(
			dynFlex.FlexMode == Enum.UIFlexMode.Custom and dynFlex.GrowRatio == 2,
			"reactive flex falls back to custom on unknown mode with grow"
		)

		-- Flip reactive fill -> "y", clear align/justify/maxCells/wraps/offset to nil, flip corner fallbacks & flex nil ratios
		fillSig:Set("y")
		alignSig:Set("end")
		justifySig:Set("start")
		maxSig:Set(nil)
		wrapsSig:Set(false)
		offsetSig:Set(nil)
		vCorner:Set(14)
		hCorner:Set(nil)
		rCorner:Set(5)
		flexSrc:Set({ Mode = nil, Grow = nil, Shrink = nil, LineAlign = "start" })
		flush()
		expect(
			dynGrid.HorizontalAlignment == Enum.HorizontalAlignment.Right
				and dynGrid.VerticalAlignment == Enum.VerticalAlignment.Top
				and dynGrid.FillDirectionMaxCells == 0,
			"reactive grid fill='y' swaps align/justify axes and resets nil maxCells to 0"
		)
		expect(dynList.Wraps == false, "reactive list wraps updates to false")
		expect(dynStroke.BorderOffset == UDim.new(0, 0), "reactive stroke nil offset resets to 0")
		expect(
			dynFlex.FlexMode == Enum.UIFlexMode.Fill and dynFlex.GrowRatio == 0,
			"reactive flex resets nil grow/shrink to Fill/0"
		)

		fillSig:Set(nil)
		alignSig:Set(nil)
		justifySig:Set(nil)
		vCorner:Set(nil)
		rCorner:Set(nil)
		flush()
		expect(
			dynGrid.FillDirection == Enum.FillDirection.Horizontal
				and dynGrid.HorizontalAlignment == Enum.HorizontalAlignment.Left
				and dynGrid.VerticalAlignment == Enum.VerticalAlignment.Top,
			"nil fill/align/justify reset to defaults"
		)

		sc:Destroy()
		if cornerParent then
			cornerParent:Destroy()
		end
		dynGrid:Destroy()
		dynList:Destroy()
		dynStroke:Destroy()
		dynFlex:Destroy()
		gradOneKp:Destroy()
		fillSig:Destroy()
		alignSig:Destroy()
		justifySig:Destroy()
		maxSig:Destroy()
		wrapsSig:Destroy()
		offsetSig:Destroy()
		vCorner:Destroy()
		hCorner:Destroy()
		rCorner:Destroy()
		flexSrc:Destroy()
	end
)

test(
	"layout · padding bottom, corner horizontal fallthrough, grid invalid/empty fill, and dynamic flex shapes",
	function()
		-- 1. Padding bottom + y shorthand
		const pad = Interfacer.Padding({ Bottom = 12, y = 4 })
		expect(
			pad.PaddingBottom == UDim.new(0, 12) and pad.PaddingTop == UDim.new(0, 4),
			"padding resolves explicit bottom and y axis fallback"
		)
		pad:Destroy()

		-- 2. Reactive corner side fallthrough: topLeft -> top -> horizontal -> radius -> 8
		const tl = Interfacer.Signal(20 :: any)
		const vert = Interfacer.Signal(16 :: any)
		const horiz = Interfacer.Signal(12 :: any)
		const rad = Interfacer.Signal(4 :: any)
		const corner = Interfacer.Corner({ TopLeft = tl, Top = vert, Left = horiz, Radius = rad })
		const radius = Interfacer.Property(corner, "TopLeftRadius")
		expect(radius:Get() == UDim.new(0, 20), "corner uses specific corner first")
		tl:Set(nil)
		vert:Set(nil)
		flush()
		expect(radius:Get() == UDim.new(0, 12), "corner falls through nil vertical to horizontal")
		horiz:Set(nil)
		flush()
		expect(radius:Get() == UDim.new(0, 4), "corner falls through nil horizontal to radius")
		rad:Set(nil)
		flush()
		expect(radius:Get() == UDim.new(0, 0), "corner falls back to default 0 when all nil")
		radius:Destroy()
		corner:Destroy()
		tl:Destroy()
		vert:Destroy()
		horiz:Destroy()
		rad:Destroy()

		-- 3. Grid empty config, invalid fill fallback, and reactive fill cleanup with scope
		const emptyGrid = Interfacer.Grid({})
		expect(emptyGrid.FillDirection == Enum.FillDirection.Horizontal, "empty grid uses defaults")
		emptyGrid:Destroy()

		const fillWarned = env.warnings(function()
			const badGrid = Interfacer.Grid({ Fill = "diagonal" :: any, Align = "center" })
			expect(
				badGrid.FillDirection == Enum.FillDirection.Horizontal
					and badGrid.VerticalAlignment == Enum.VerticalAlignment.Center,
				"invalid grid fill falls back to horizontal"
			)
			badGrid:Destroy()
		end)
		expect(#fillWarned == 1, "unknown grid fill warns once")

		local scopedGrid: any = nil
		local fillReads = 0
		const sigFill = Interfacer.Signal("y")
		const gridScope = Interfacer.Scope(function()
			scopedGrid = Interfacer.Grid({
				Fill = function()
					fillReads += 1
					return sigFill:Get()
				end,
				Justify = "end",
			})
		end)
		flush()
		expect(
			fillReads >= 1 and scopedGrid.VerticalAlignment == Enum.VerticalAlignment.Bottom,
			"reactive fill routes axis"
		)
		const beforeDestroy = fillReads
		gridScope:Destroy()
		sigFill:Set("x")
		flush()
		expect(fillReads == beforeDestroy, "destroying grid cleans internal fill computed")
		sigFill:Destroy()

		-- 4. Dynamic flex switching across mode, shrink, lineAlign, EnumItem, and number
		const flexCfg = Interfacer.Signal({ Mode = "grow", Shrink = 3, LineAlign = "end" } :: any)
		const flex = Interfacer.Flex(flexCfg)
		flush()
		expect(
			flex.FlexMode == Enum.UIFlexMode.Grow
				and flex.ShrinkRatio == 3
				and flex.ItemLineAlignment == Enum.ItemLineAlignment.End,
			"reactive flex config sets mode, shrink, and lineAlign"
		)
		flexCfg:Set({ Shrink = 0.5, LineAlign = "stretch" })
		flush()
		expect(
			flex.FlexMode == Enum.UIFlexMode.Custom
				and flex.GrowRatio == 0
				and flex.ShrinkRatio == 0.5
				and flex.ItemLineAlignment == Enum.ItemLineAlignment.Stretch,
			"reactive flex with shrink defaults to Custom mode"
		)
		flexCfg:Set(Enum.UIFlexMode.Shrink)
		flush()
		expect(
			flex.FlexMode == Enum.UIFlexMode.Shrink and flex.ShrinkRatio == 0,
			"reactive flex accepts EnumItem and resets ShrinkRatio"
		)
		flexCfg:Set(2.5)
		flush()
		expect(
			flex.FlexMode == Enum.UIFlexMode.Custom and flex.GrowRatio == 2.5,
			"reactive flex switches cleanly to numeric weight"
		)
		flex:Destroy()
		flexCfg:Destroy()
	end
)

test("Interfacer.Shadow creates and binds UIShadow shape/text/inset options", function()
	const sh = Interfacer.Shadow({
		BlurRadius = 6,
		Color = Color3.new(0, 0, 0),
		Transparency = 0.25,
		Offset = Vector2.new(1, 3),
		Spread = 2,
		Mode = "text",
		Inset = true,
		ShowBehindParent = false,
		ZIndex = 2,
		Enabled = true,
	})
	expect(sh:IsA("UIShadow"), "Interfacer.Shadow creates a UIShadow")
	expect.eq(sh.BlurRadius, UDim.new(0, 6), "shadow blurRadius number converts to UDim")
	expect.eq(sh.Offset, UDim2.fromOffset(1, 3), "shadow offset Vector2 converts to UDim2")
	expect.eq(sh.Spread, UDim2.fromOffset(2, 2), "shadow spread number converts to UDim2")
	expect.eq(sh.Transparency, 0.25, "shadow transparency applied")
	expect.eq(sh.Inset, true, "shadow inset applied")
	expect.eq(sh.ShowBehindParent, false, "shadow showBehindParent applied")
	expect.eq(sh.ZIndex, 2, "shadow zIndex applied")
	expect.eq(sh.Enabled, true, "shadow enabled applied")
	if (Enum :: any).ApplyShadowMode ~= nil then
		expect.eq(sh.Mode, (Enum :: any).ApplyShadowMode.Text, "shadow mode='text' resolves Enum.ApplyShadowMode.Text")
	end
	sh:Destroy()

	const blurSig = Interfacer.Signal(2)
	const modeSig = Interfacer.Signal("shape" :: "shape" | "text")
	const reactiveShadow = Interfacer.Shadow({
		BlurRadius = blurSig,
		Mode = modeSig,
	})
	expect.eq(reactiveShadow.BlurRadius, UDim.new(0, 2), "reactive blur initializes")
	blurSig:Set(10)
	modeSig:Set("text")
	flush()
	expect.eq(reactiveShadow.BlurRadius, UDim.new(0, 10), "reactive blur updates")
	if (Enum :: any).ApplyShadowMode ~= nil then
		expect.eq(reactiveShadow.Mode, (Enum :: any).ApplyShadowMode.Text, "reactive mode updates")
	end

	-- Default empty config
	const defaultShadow = Interfacer.Shadow()
	expect.eq(defaultShadow.BlurRadius, UDim.new(0, 0), "default shadow blurRadius is 0")
	expect.eq(defaultShadow.Offset, UDim2.new(), "default shadow offset is 0")
	expect.eq(defaultShadow.ShowBehindParent, false, "default shadow ShowBehindParent is false")
	defaultShadow:Destroy()
	const behindShadow = Interfacer.Shadow({ ShowBehindParent = true })
	expect.eq(behindShadow.ShowBehindParent, true, "explicit showBehindParent = true is honored")
	behindShadow:Destroy()
	reactiveShadow:Destroy()
	blurSig:Destroy()
	modeSig:Destroy()
end)

test(
	"layout · nil-config defaults, reactive nil fallbacks, static corner precedence, gradient arrays, and y-only sizeConstraint",
	function()
		-- 1. Calling config-based helpers with nil config uses EMPTY defaults safely
		const nilStroke = Interfacer.Stroke()
		const nilList = Interfacer.List()
		const nilGrid = Interfacer.Grid()
		const nilGrad = Interfacer.Gradient()
		const nilSize = Interfacer.SizeConstraint()
		const nilTextSize = Interfacer.TextSizeConstraint()
		const nilShadow = Interfacer.Shadow()
		expect(nilStroke:IsA("UIStroke"), "stroke() with nil config creates UIStroke")
		expect(
			nilList:IsA("UIListLayout") and nilList.SortOrder == Enum.SortOrder.LayoutOrder,
			"list() with nil config creates UIListLayout sorted by LayoutOrder"
		)
		expect(
			nilGrid:IsA("UIGridLayout") and nilGrid.SortOrder == Enum.SortOrder.LayoutOrder,
			"grid() with nil config creates UIGridLayout sorted by LayoutOrder"
		)
		expect(nilGrad:IsA("UIGradient"), "gradient() with nil config creates UIGradient")
		expect(nilSize:IsA("UISizeConstraint"), "sizeConstraint() with nil config creates UISizeConstraint")
		expect(
			nilTextSize:IsA("UITextSizeConstraint"),
			"textSizeConstraint() with nil config creates UITextSizeConstraint"
		)
		expect(nilShadow:IsA("UIShadow"), "shadow() with nil config creates UIShadow")
		nilStroke:Destroy()
		nilList:Destroy()
		nilGrid:Destroy()
		nilGrad:Destroy()
		nilSize:Destroy()
		nilTextSize:Destroy()
		nilShadow:Destroy()

		-- 2. Reactive props transitioning from non-nil to nil restore exact default constants
		const gapSig = Interfacer.Signal(12 :: any)
		const padSig = Interfacer.Signal(10 :: any)
		const offSig = Interfacer.Signal(Vector2.new(4, 5) :: any)
		const radSig = Interfacer.Signal(16 :: any)
		const cellSig = Interfacer.Signal(40 :: any)
		const gridGapSig = Interfacer.Signal(12 :: any)

		const rList = Interfacer.List({ Gap = gapSig })
		const rPad = Interfacer.Padding(padSig)
		const rShadow = Interfacer.Shadow({ Offset = offSig })
		const rCorner = Interfacer.Corner(radSig)
		const rGrid = Interfacer.Grid({ Cell = cellSig, Gap = gridGapSig })
		flush()

		expect.eq(rList.Padding, UDim.new(0, 12), "reactive list gap initializes")
		expect.eq(rPad.PaddingTop, UDim.new(0, 10), "reactive padding initializes")
		expect.eq(rShadow.Offset, UDim2.fromOffset(4, 5), "reactive shadow offset initializes")
		expect.eq(rCorner.CornerRadius, UDim.new(0, 16), "reactive corner radius initializes")
		expect.eq(rGrid.CellSize, UDim2.fromOffset(40, 40), "reactive grid cell initializes")
		expect.eq(rGrid.CellPadding, UDim2.fromOffset(12, 12), "reactive grid gap initializes")

		gapSig:Set(nil)
		padSig:Set(nil)
		offSig:Set(nil)
		radSig:Set(nil)
		cellSig:Set(nil)
		gridGapSig:Set(nil)
		flush()

		expect.eq(rList.Padding, UDim.new(0, 0), "reactive list gap resets to ZERO_UDIM on nil")
		expect.eq(rPad.PaddingTop, UDim.new(0, 0), "reactive padding resets to ZERO_UDIM on nil")
		expect.eq(rShadow.Offset, UDim2.new(0, 0, 0, 0), "reactive shadow offset resets to ZERO_UDIM2 on nil")
		expect.eq(rCorner.CornerRadius, UDim.new(0, 8), "reactive corner radius resets to DEFAULT_CORNER on nil")
		expect.eq(rGrid.CellSize, UDim2.fromOffset(100, 100), "reactive grid cell resets to DEFAULT_CELL_SIZE on nil")
		expect.eq(rGrid.CellPadding, UDim2.fromOffset(5, 5), "reactive grid gap resets to DEFAULT_CELL_PADDING on nil")

		rList:Destroy()
		rPad:Destroy()
		rShadow:Destroy()
		rCorner:Destroy()
		rGrid:Destroy()
		gapSig:Destroy()
		padSig:Destroy()
		offSig:Destroy()
		radSig:Destroy()
		cellSig:Destroy()
		gridGapSig:Destroy()

		-- 3. Static per-corner precedence: corner -> vertical -> horizontal -> radius
		const staticCorner = Interfacer.Corner({ Top = 12, Left = 6, Radius = 4 })
		expect.eq(staticCorner.TopLeftRadius, UDim.new(0, 12), "static vertical wins over horizontal and radius")
		expect.eq(staticCorner.TopRightRadius, UDim.new(0, 12), "static vertical applies to both top corners")
		expect.eq(staticCorner.BottomLeftRadius, UDim.new(0, 6), "static horizontal wins over radius")
		expect.eq(staticCorner.BottomRightRadius, UDim.new(0, 4), "static radius applies as fallback")
		staticCorner:Destroy()

		const explicitCorner = Interfacer.Corner({ TopLeft = 20, Top = 12, Left = 6, Radius = 4 })
		expect.eq(explicitCorner.TopLeftRadius, UDim.new(0, 20), "static explicit corner wins over side/radius")
		explicitCorner:Destroy()

		-- 4. Gradient single-stop arrays and empty-table fallbacks
		const singleGrad = Interfacer.Gradient({
			Color = { Color3.new(1, 0, 0) },
			Transparency = { 0.5 },
		})
		expect.eq(
			singleGrad.Color.Keypoints[1].Value,
			Color3.new(1, 0, 0),
			"single-element color array builds sequence"
		)
		sert.near(
			singleGrad.Transparency.Keypoints[1].Value,
			0.5,
			1e-4,
			"single-element transparency array builds sequence"
		)
		singleGrad:Destroy()

		const emptyGrad = Interfacer.Gradient({
			Color = {},
			Transparency = {},
		})
		expect(
			#emptyGrad.Color.Keypoints >= 2 and emptyGrad.Color.Keypoints[1].Value == Color3.new(1, 1, 1),
			"empty color table falls back to solid white ColorSequence"
		)
		expect(
			#emptyGrad.Transparency.Keypoints >= 2 and emptyGrad.Transparency.Keypoints[1].Value == 0,
			"empty transparency table falls back to 0 NumberSequence"
		)
		emptyGrad:Destroy()

		-- 5. sizeConstraint with only y bounds (minHeight / maxHeight)
		const yBounds = Interfacer.SizeConstraint({ MinHeight = 50, MaxHeight = 200 })
		expect.eq(yBounds.MinSize, Vector2.new(0, 50), "minHeight-only sets MinSize with x fallback 0")
		expect.eq(yBounds.MaxSize, Vector2.new(math.huge, 200), "maxHeight-only sets MaxSize with x fallback math.huge")
		yBounds:Destroy()
	end
)

test(
	"layout · list flex EnumItems, pinned-only alignment, reactive nil fallbacks, and Interfacer.Clean ownership",
	function()
		-- 1. Raw Enum.UIFlexAlignment values route to HorizontalFlex/VerticalFlex
		const staticFlex = Interfacer.List({
			Direction = "x",
			Justify = Enum.UIFlexAlignment.SpaceBetween,
		})
		expect.eq(
			staticFlex.HorizontalFlex,
			Enum.UIFlexAlignment.SpaceBetween,
			"raw Enum.UIFlexAlignment routes to HorizontalFlex"
		)
		expect.eq(
			staticFlex.HorizontalAlignment,
			Enum.HorizontalAlignment.Left,
			"flex justify keeps HorizontalAlignment at start"
		)
		staticFlex:Destroy()

		const flexSig = Interfacer.Signal(Enum.UIFlexAlignment.SpaceEvenly :: any)
		const reactiveFlex = Interfacer.List({ Direction = "x", Justify = flexSig })
		flush()
		expect.eq(
			reactiveFlex.HorizontalFlex,
			Enum.UIFlexAlignment.SpaceEvenly,
			"reactive raw Enum.UIFlexAlignment routes to HorizontalFlex"
		)
		expect.eq(
			reactiveFlex.HorizontalAlignment,
			Enum.HorizontalAlignment.Left,
			"reactive flex alignment keeps start alignment"
		)
		flexSig:Set("end")
		flush()
		expect.eq(
			reactiveFlex.HorizontalFlex,
			Enum.UIFlexAlignment.None,
			"switching away from flex clears HorizontalFlex"
		)
		expect.eq(reactiveFlex.HorizontalAlignment, Enum.HorizontalAlignment.Right, "switching to 'end' sets Right")
		reactiveFlex:Destroy()
		flexSig:Destroy()

		-- 2. Pinned-only horizontalAlign/verticalAlign without align or justify
		const pinnedOnly = Interfacer.List({ HorizontalAlign = "center", VerticalAlign = "end" })
		expect.eq(
			pinnedOnly.HorizontalAlignment,
			Enum.HorizontalAlignment.Center,
			"pinned-only horizontalAlign applies"
		)
		expect.eq(pinnedOnly.VerticalAlignment, Enum.VerticalAlignment.Bottom, "pinned-only verticalAlign applies")
		pinnedOnly:Destroy()

		-- 3. Reactive list justify and direction nil fallbacks
		const dirSig = Interfacer.Signal("x" :: any)
		const justSig = Interfacer.Signal("end" :: any)
		const fallList = Interfacer.List({ Direction = dirSig, Justify = justSig })
		flush()
		expect.eq(fallList.FillDirection, Enum.FillDirection.Horizontal, "reactive list direction starts horizontal")
		expect.eq(fallList.HorizontalAlignment, Enum.HorizontalAlignment.Right, "reactive list justify starts Right")
		justSig:Set(nil)
		flush()
		expect.eq(
			fallList.HorizontalAlignment,
			Enum.HorizontalAlignment.Left,
			"reactive list justify nil falls back to map.start"
		)
		dirSig:Set(nil)
		flush()
		expect.eq(
			fallList.FillDirection,
			Enum.FillDirection.Vertical,
			"reactive list direction nil falls back to Vertical"
		)
		fallList:Destroy()
		dirSig:Destroy()
		justSig:Destroy()

		-- 4. Caller-owned signal passed to Interfacer.Padding is NOT destroyed when UIPadding is destroyed
		const ownedPadSig = Interfacer.Signal(8)
		const ownedPad = Interfacer.Padding(ownedPadSig)
		flush()
		expect.eq(ownedPad.PaddingTop, UDim.new(0, 8), "signal-backed padding applies")
		ownedPad:Destroy()
		expect.eq(ownedPadSig:Get(), 8, "destroying padding leaves caller-owned signal intact")
		ownedPadSig:Set(16)
		expect.eq(ownedPadSig:Get(), 16, "caller-owned signal remains writable after padding destroy")
		ownedPadSig:Destroy()

		-- 5. Function-backed padding cleans its internal computed via Interfacer.Clean on scope teardown
		local scopedPad: any = nil
		local padReads = 0
		const padSrc = Interfacer.Signal(6)
		const padScope = Interfacer.Scope(function()
			scopedPad = Interfacer.Padding(function()
				padReads += 1
				return padSrc:Get()
			end)
		end)
		flush()
		expect(padReads >= 1 and scopedPad.PaddingTop == UDim.new(0, 6), "function-backed padding tracks source")
		const padReadsBefore = padReads
		padScope:Destroy()
		padSrc:Set(14)
		flush()
		expect.eq(padReads, padReadsBefore, "destroying padding scope cleans internal source computed")
		scopedPad:Destroy()
		padSrc:Destroy()

		-- 6. Function-backed list direction cleans its internal computed via Interfacer.Clean on scope teardown
		local scopedList: any = nil
		local dirReads = 0
		const dirSrc = Interfacer.Signal("x")
		const listScope = Interfacer.Scope(function()
			scopedList = Interfacer.List({
				Direction = function()
					dirReads += 1
					return dirSrc:Get()
				end,
				Justify = "end",
			})
		end)
		flush()
		expect(
			dirReads >= 1 and scopedList.HorizontalAlignment == Enum.HorizontalAlignment.Right,
			"function-backed list direction routes axis"
		)
		const dirReadsBefore = dirReads
		listScope:Destroy()
		dirSrc:Set("y")
		flush()
		expect.eq(dirReads, dirReadsBefore, "destroying list scope cleans internal direction computed")
		scopedList:Destroy()
		dirSrc:Destroy()
	end
)
