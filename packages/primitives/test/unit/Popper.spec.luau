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

const Geometry = InterfacerPrimitives.Geometry
const Popper = InterfacerPrimitives.Popper

const VIEWPORT = { x = 0, y = 0, Width = 1000, Height = 600 }
const SIZE = { Width = 200, Height = 100 }

const function placement(anchor, overrides)
	const opts = { Anchor = anchor, Size = SIZE, Viewport = VIEWPORT }
	for key, value in overrides or {} do
		opts[key] = value
	end
	return Popper.Compute(opts)
end

test("popper · places on every side and alignment", function()
	const anchor = { x = 400, y = 300, Width = 100, Height = 40 }
	const bottom = placement(anchor, { Side = "bottom", Align = "start", Offset = 8 })
	expect.eq({ bottom.x, bottom.y, bottom.Side, bottom.Align }, { 400, 348, "bottom", "start" })
	const top = placement(anchor, { Side = "top", Align = "end", Offset = 8 })
	expect.eq({ top.x, top.y, top.Side }, { 300, 192, "top" })
	const right = placement(anchor, { Side = "right", Align = "center" })
	expect.eq({ right.x, right.y, right.Side }, { 500, 270, "right" })
	const left = placement(anchor, { Side = "left", Align = "start", AlignOffset = 10 })
	expect.eq({ left.x, left.y, left.Side }, { 200, 310, "left" })
	const default = placement(anchor)
	expect.eq({ default.x, default.y, default.Side, default.Align }, { 350, 340, "bottom", "center" })
	expect.eq(default.Fits, true)
	expect.eq(default.Arrow, nil, "no arrow unless asked")
end)

test("popper · flips when the side overflows and shifts to stay inside", function()
	const bottomEdge = { x = 400, y = 560, Width = 100, Height = 40 }
	const flipped = placement(bottomEdge, { Side = "bottom", Offset = 4 })
	expect.eq(flipped.Side, "top", "bottom would leave the viewport")
	expect.eq(flipped.y, 456)
	expect.eq(
		placement(bottomEdge, { Side = "bottom", Offset = 4, Flip = false }).Side,
		"bottom",
		"unless flipping is off"
	)

	const tall = { Width = 200, Height = 340 }
	const squeezed = placement(
		{ x = 400, y = 250, Width = 100, Height = 40 },
		{ Side = "top", Size = tall, Padding = 8 }
	)
	expect.eq(squeezed.Side, "bottom", "both sides overflow; the one with more room wins (302 px below, 242 above)")
	expect.eq(squeezed.y, 252, "then it moves up over the anchor to stay inside, 8 px from the bottom")
	expect.eq(squeezed.Fits, true)
	const squeezedLow = placement(
		{ x = 400, y = 320, Width = 100, Height = 40 },
		{ Side = "top", Size = tall, Padding = 8 }
	)
	expect.eq(squeezedLow.Side, "top", "312 px above, 232 below")
	expect.eq(squeezedLow.y, 8, "moved down to 8 px from the top")
	expect.eq(squeezedLow.Fits, true)
	const huge = placement({ x = 400, y = 250, Width = 100, Height = 40 }, { Size = { Width = 200, Height = 700 } })
	expect.eq({ huge.y, huge.Fits }, { 0, false }, "taller than the viewport, it starts at the top")

	const edge = { x = 950, y = 300, Width = 40, Height = 40 }
	const shifted = placement(edge, { Side = "bottom", Align = "center", Padding = 8 })
	expect.eq(shifted.x, 792, "shifted left to keep 8 px from the edge")
	expect.eq(shifted.Fits, true)
	const unshifted = placement(edge, { Side = "bottom", Align = "center", Shift = false })
	expect.eq(unshifted.x, 870)
	expect.eq(unshifted.Fits, false)
	const low = placement({ x = 4, y = 560, Width = 40, Height = 40 }, { Side = "right", Align = "end", Padding = 8 })
	expect.eq(low.y, 492, "shift works on the cross axis of horizontal sides too")
	const wide = placement(edge, { Side = "top", Size = { Width = 1200, Height = 50 }, Padding = 8 })
	expect.eq(wide.x, 8, "an element wider than the viewport aligns to its start")
end)

test("popper · arrow points at the anchor and stays off the corners", function()
	const anchor = { x = 400, y = 300, Width = 100, Height = 40 }
	const bottom = placement(anchor, { Side = "bottom", Align = "start", Arrow = 8 })
	expect.eq(bottom.Arrow, { x = 50, y = 0 }, "under the anchor's center, on the top edge")
	const top = placement(anchor, { Side = "top", Align = "end", Arrow = 8 })
	expect.eq(top.Arrow, { x = 150, y = 100 }, "on the bottom edge")
	const right = placement(anchor, { Side = "right", Align = "start", Arrow = 8 })
	expect.eq(right.Arrow, { x = 0, y = 20 })
	const left = placement(anchor, { Side = "left", Align = "center", Arrow = 8 })
	expect.eq(left.Arrow, { x = 200, y = 50 })

	const edge = { x = 970, y = 300, Width = 20, Height = 40 }
	const shifted = placement(edge, { Side = "bottom", Align = "center", Arrow = 8 })
	expect.eq(shifted.x, 800)
	expect.eq(shifted.Arrow, { x = 180, y = 0 }, "the arrow follows the anchor to the element's corner")
	const far = placement({ x = 1200, y = 300, Width = 20, Height = 40 }, { Side = "bottom", Arrow = 8 })
	expect.eq(far.Arrow.x, 192, "and never crosses it")
end)

ctest("popper · a popup waits for layout before its first visible placement", function()
	const gui = Helpers.screen("InterfacerPrimitives.PlacementSpec")
	const scope, built = Interfacer.Scope(function()
		const anchor = Interfacer.New "Frame" {
			Parent = gui,
			Position = UDim2.fromOffset(320, 180),
			Size = UDim2.fromOffset(80, 32),
		}
		const popup = Interfacer.New "Frame" {
			Parent = gui,
			Size = UDim2.fromOffset(200, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			Visible = false,
			Interfacer.List({ Direction = "y" }),
			Interfacer.New "Frame" { Size = UDim2.fromOffset(200, 24) },
		}
		const attached = Popper.Attach(anchor, popup, { Side = "bottom", Align = "start" })
		Interfacer.Edit(popup) { Position = attached.Position, Visible = attached.Ready }
		return { Anchor = anchor, popup = popup, attached = attached }
	end)
	Interfacer.Flush()
	expect.eq(built.popup.Visible, false, "a provisional nonzero size is not ready")
	const row = Instance.new("Frame")
	row.Size = UDim2.fromOffset(200, 40)
	row.Parent = built.popup
	expect(
		Helpers.advanceUntil(function()
			return built.popup.Visible
		end),
		"stable layout becomes visible"
	)
	const first = built.popup.AbsolutePosition
	expect.near(first.X, built.Anchor.AbsolutePosition.X, 1, "aligned before becoming visible")
	expect.near(first.Y, built.Anchor.AbsolutePosition.Y + built.Anchor.AbsoluteSize.Y, 1, "below its anchor")
	settle()
	expect.eq(built.popup.AbsolutePosition, first, "the next frame does not correct the first visible position")
	expect(built.popup.AbsoluteSize.Y >= 64, "all rows were measured")
	scope:Destroy()
	gui:Destroy()
end)

ctest("popper · attach cleans up on destroy and does not leak watchers across refreshes", function()
	const gui = Helpers.screen("InterfacerPrimitives.PopperLeakSpec")
	const anchor = Interfacer.New "Frame" {
		Position = UDim2.fromOffset(100, 100),
		Size = UDim2.fromOffset(80, 32),
		Parent = gui,
	}
	const popup = Interfacer.New "Frame" {
		Size = UDim2.fromOffset(120, 48),
		Parent = gui,
	}
	const scope, attached = Interfacer.Scope(function()
		return Popper.Attach(anchor, popup, { Side = "bottom", Align = "start" })
	end)
	settle()
	const firstPos = attached.Placement:Get()
	anchor.Position = UDim2.fromOffset(220, 160)
	Geometry.Sync()
	settle()
	const movedPos = attached.Placement:Get()
	expect(movedPos.x > firstPos.x and movedPos.y > firstPos.y, "placement tracks anchor updates")

	scope:Destroy()
	anchor.Position = UDim2.fromOffset(40, 40)
	Geometry.Sync()
	settle()
	const afterDestroy = attached.Placement:Get()
	expect(
		afterDestroy == nil or (afterDestroy.x == movedPos.x and afterDestroy.y == movedPos.y),
		"destroyed scope stops updating placement"
	)
	const rect = Popper.Viewport(popup)
	expect(rect.Width > 0 and rect.Height > 0, "Popper.viewport returns finite dimensions")
	gui:Destroy()
end)

test(
	"popper · attach observes AbsoluteSize, rebinds on AncestryChanged, lazily mounts anchorVisible, and suppresses redundant placements",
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
			const function makeGui(className: string, x: number, y: number, w: number, h: number, parent: any?)
				const posSig = Helpers.fakeSignal()
				const sizeSig = Helpers.fakeSignal()
				const visSig = Helpers.fakeSignal()
				const ancestrySig = Helpers.fakeSignal()
				const destroyingSig = Helpers.fakeSignal()
				const obj: any = {
					ClassName = className,
					Parent = parent,
					Visible = true,
					Enabled = true,
					AbsolutePosition = Compat.Vector2.new(x, y),
					AbsoluteSize = Compat.Vector2.new(w, h),
					AncestryChanged = ancestrySig,
					Destroying = destroyingSig,
					_posSig = posSig,
					_sizeSig = sizeSig,
					_visSig = visSig,
				}
				function obj:IsA(cls: string): boolean
					if cls == className or cls == "Instance" or cls == "GuiBase2d" then
						return true
					end
					if className == "ScreenGui" or className == "DockWidgetPluginGui" then
						return cls == "LayerCollector"
					end
					return cls == "GuiObject"
				end
				function obj:GetPropertyChangedSignal(prop: string)
					if prop == "AbsolutePosition" then
						return posSig
					elseif prop == "AbsoluteSize" then
						return sizeSig
					elseif prop == "Visible" then
						return visSig
					end
					return Helpers.fakeSignal()
				end
				function obj:FindFirstAncestorWhichIsA(cls: string)
					local cur = self.Parent
					while cur ~= nil do
						if cur:IsA(cls) then
							return cur
						end
						cur = cur.Parent
					end
					return nil
				end
				return obj
			end

			const collectorA = makeGui("DockWidgetPluginGui", 0, 0, 800, 600, nil)
			const parentFrame = makeGui("Frame", 0, 0, 800, 600, collectorA)
			const anchor = makeGui("Frame", 100, 460, 80, 32, parentFrame)
			const popup = makeGui("Frame", 0, 0, 120, 80, parentFrame)

			const scope, attached = Interfacer.Scope(function()
				return Popper.Attach(anchor, popup, { Side = "bottom", Align = "start" })
			end)
			expect.eq(attached.Placement:Get().Side, "bottom", "fits below anchor in initial 600px viewport")
			expect.eq(parentFrame._sizeSig:listeners(), 1, "watches parent AbsoluteSize")
			expect.eq(collectorA._sizeSig:listeners(), 1, "watches distinct viewport host AbsoluteSize")

			-- Lazy anchorVisible: zero Visible listeners until anchorVisible is read; reading inside a reactive effect
			-- initializes Visible.clipped untracked with exclusive scope disposal (no duplicate teardown or spurious outer re-run).
			expect.eq(anchor._visSig:listeners(), 0, "anchorVisible attaches zero visibility listeners until read")
			local visEffectRuns = 0
			const visEffect = Interfacer.Effect(function()
				attached.AnchorVisible:Get()
				visEffectRuns += 1
			end)
			Interfacer.Flush()
			expect.eq(visEffectRuns, 1, "lazy anchorVisible initialization does not re-trigger outer reactive effect")
			expect.eq(attached.AnchorVisible:Get(), true, "reading anchorVisible resolves live visibility")
			expect.eq(anchor._visSig:listeners(), 1, "reading anchorVisible attaches visibility watcher lazily")
			anchor.Visible = false
			anchor._visSig:Fire()
			Interfacer.Flush()
			expect.eq(attached.AnchorVisible:Get(), false, "anchorVisible tracks anchor Visible changes")
			expect.eq(visEffectRuns, 2)
			anchor.Visible = true
			anchor._visSig:Fire()
			Interfacer.Flush()
			expect.eq(attached.AnchorVisible:Get(), true)
			visEffect:Destroy()

			-- samePlacement suppresses redundant downstream effect runs when placement values do not change.
			local placementRuns = 0
			const sub = Interfacer.Effect(function()
				attached.Placement:Get()
				placementRuns += 1
			end)
			Interfacer.Flush()
			expect.eq(placementRuns, 1)
			anchor._posSig:Fire()
			Interfacer.Flush()
			expect.eq(placementRuns, 1, "samePlacement suppresses downstream re-run on identical placement")
			sub:Destroy()

			-- Resizing the viewport host/collector flips placement immediately without Geometry.sync().
			collectorA.AbsoluteSize = Compat.Vector2.new(800, 520)
			collectorA._sizeSig:Fire()
			expect.eq(attached.Placement:Get().Side, "top", "flips to top when viewport collector shrinks")

			collectorA.AbsoluteSize = Compat.Vector2.new(800, 640)
			collectorA._sizeSig:Fire()
			expect.eq(attached.Placement:Get().Side, "bottom", "returns to bottom when viewport collector grows")

			-- Reparenting popup directly under a second collector rebinds listeners without duplicating host == parent.
			-- (Note: anchor remains under collectorA so lazy anchorVisible keeps 1 listener on collectorA until scope destroy.)
			const collectorB = makeGui("ScreenGui", 0, 0, 800, 600, nil)
			popup.Parent = collectorB
			popup.AncestryChanged:Fire(popup, collectorB)
			expect.eq(parentFrame._posSig:listeners(), 0, "disconnects old parent AbsolutePosition on reparent")
			expect.eq(parentFrame._sizeSig:listeners(), 0, "disconnects old parent AbsoluteSize on reparent")
			expect.eq(
				collectorA._posSig:listeners(),
				1,
				"only lazy anchorVisible remains on old collector AbsolutePosition"
			)
			expect.eq(
				collectorA._sizeSig:listeners(),
				1,
				"only lazy anchorVisible remains on old collector AbsoluteSize"
			)
			expect.eq(collectorB._posSig:listeners(), 1, "connects new parent/host AbsolutePosition once")
			expect.eq(collectorB._sizeSig:listeners(), 1, "connects new parent/host AbsoluteSize once")

			collectorB.AbsoluteSize = Compat.Vector2.new(800, 500)
			collectorB._sizeSig:Fire()
			expect.eq(attached.Placement:Get().Side, "top", "updates placement when new parent/host resizes")

			scope:Destroy()
			expect.eq(
				collectorA._posSig:listeners(),
				0,
				"cleans up anchorVisible collectorA AbsolutePosition on destroy"
			)
			expect.eq(collectorA._sizeSig:listeners(), 0, "cleans up anchorVisible collectorA AbsoluteSize on destroy")
			expect.eq(collectorB._posSig:listeners(), 0, "cleans up parent/host AbsolutePosition on destroy")
			expect.eq(collectorB._sizeSig:listeners(), 0, "cleans up parent/host AbsoluteSize on destroy")
			expect.eq(anchor._posSig:listeners(), 0, "cleans up anchor AbsolutePosition on destroy")
			expect.eq(anchor._sizeSig:listeners(), 0, "cleans up anchor AbsoluteSize on destroy")
			expect.eq(anchor._visSig:listeners(), 0, "cleans up lazy anchorVisible listener on destroy")
			expect.eq(popup._sizeSig:listeners(), 0, "cleans up popup AbsoluteSize on destroy")
			expect.eq(popup.AncestryChanged:listeners(), 0, "cleans up AncestryChanged on destroy")
		end)

		fluxCompat.Instance = prevInst
		simEnv:shutdown()
		if not ok then
			error(err, 0)
		end
	end
)
