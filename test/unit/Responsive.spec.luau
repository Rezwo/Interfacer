--!nonstrict
const env = if game ~= nil
	then require(game:GetService("ReplicatedStorage"):WaitForChild("Interfacer.lib"):WaitForChild("env")) :: any
	else require("../lib/env") :: any
const Interfacer, sert, IS_ROBLOX = env.Interfacer, env.sert, env.IS_ROBLOX

const test = sert.test
const expect = sert
const Responsive = Interfacer.Responsive
const Vector2 = env.Vector2

-- Derivation math is tested through the factories with a private viewport source,
-- the same seam container queries use: a Vector2 node stands in for a surface.
test("responsive · scaleOf fits the tighter axis by default, honors mode and clamps", function()
	const bogus = env.fresh("wat")
	const cases = {
		{ Vector2.new(1920, 1080), {}, 1 },
		{ Vector2.new(960, 540), {}, 0.5 },
		{ Vector2.new(800, 600), {}, 800 / 1920 }, -- the tighter (width) axis
		{ Vector2.new(3840, 2160), {}, 2 }, -- above the reference, unclamped
		{ Vector2.new(960, 1080), { Mode = "width" }, 0.5 },
		{ Vector2.new(1920, 540), { Mode = "height" }, 0.5 },
		{ Vector2.new(800, 1080), { Mode = "max" }, 1 }, -- the looser axis
		{ Vector2.new(384, 216), { Min = 0.5 }, 0.5 },
		{ Vector2.new(3840, 2160), { Max = 1.5 }, 1.5 },
		{ Vector2.new(960, 540), { Mode = bogus }, 0.5 },
		{ Vector2.new(960, 540), { Mode = bogus }, 0.5 },
	}
	const warned = env.warnings(function()
		for _, case in cases do
			const options = table.clone(case[2]) :: any
			options.Viewport = Interfacer(case[1])
			const s = Responsive.ScaleOf(options)
			sert.near(s:Get(), case[3], nil, `{case[1].X}x{case[1].Y} with {next(case[2])}: got {s:Get()}`)
			s:Destroy()
		end
	end)
	expect.eq(#warned, 1, "unknown scale mode warns once per mode")
	expect.eq(warned[1], `[Interfacer] unknown scale mode "{bogus}"; falling back to "min"`, "the unknown mode warns")
end)

test("responsive · breakpointOf thresholds", function()
	const vp = Interfacer(Vector2.new(599, 1080))
	const b = Responsive.BreakpointOf({ Viewport = vp })
	expect(b:Get() == "phone", "< 600 → phone")
	vp(Vector2.new(600, 1080))
	expect(b:Get() == "tablet", "600 boundary → tablet")
	vp(Vector2.new(1023, 1080))
	expect(b:Get() == "tablet", "< 1024 → tablet")
	vp(Vector2.new(1024, 1080))
	expect(b:Get() == "desktop", "1024 boundary → desktop")
	b:Destroy()

	const custom = Responsive.BreakpointOf({
		Viewport = Interfacer(Vector2.new(700, 0)),
		Breakpoints = { Phone = 800, Tablet = 1600 },
	})
	expect(custom:Get() == "phone", "custom thresholds")
	custom:Destroy()
end)

test("responsive · scale & breakpoint nodes start at the reference and react to viewport writes", function()
	sert.near(Interfacer.Responsive.Scale:Get(), 1, nil, "default scale at reference is 1.0")
	expect(Responsive.Breakpoint:Get() == "desktop", "default breakpoint is desktop")
	-- The viewport node is the write seam.
	Interfacer.Responsive.Viewport:Set(Vector2.new(800, 600))
	sert.near(Interfacer.Responsive.Scale:Get(), 800 / 1920, nil, "scale recomputes from viewport (pull-based)")
	expect(Responsive.Breakpoint:Get() == "tablet", "800 wide → tablet")
	Interfacer.Responsive.Viewport:Set(Vector2.new(500, 900))
	expect(Responsive.Breakpoint:Get() == "phone", "500 wide → phone")
end)

test("responsive · scaleOf / breakpointOf escape hatches use merged config", function()
	Interfacer.Responsive.Viewport:Set(Vector2.new(1280, 720))
	const s = Responsive.ScaleOf({ Mode = "width" })
	sert.near(s:Get(), 1280 / 1920, nil, "scaleOf overrides mode")
	const b = Responsive.BreakpointOf({ Breakpoints = { Phone = 400, Tablet = 800 } })
	expect(b:Get() == "desktop", "breakpointOf overrides thresholds (1280 ≥ 800)")
	s:Destroy()
	b:Destroy()
end)

test("responsive · scaleOf/breakpointOf take a reference and a function viewport source", function()
	-- e.g. a plugin dock: Interfacer(dock, "AbsoluteSize"); here a plain node stands in for the surface size.
	const container = Interfacer(Vector2.new(400, 300))
	const s = Responsive.ScaleOf({ Viewport = container, Reference = Vector2.new(800, 600) })
	const fn = Responsive.BreakpointOf({
		Viewport = function()
			return Vector2.new(container().X / 2, 0)
		end,
	})
	sert.near(s:Get(), 0.5, nil, "scale derives against the given reference")
	expect(fn:Get() == "phone", "a function source works too")
	container(Vector2.new(1600, 1200))
	sert.near(s:Get(), 2, nil, "and both track the source")
	expect(fn:Get() == "tablet", "and both track the source (function)")
	s:Destroy()
	fn:Destroy()
end)

test("responsive · platform and display size resolve to known classes", function()
	const platform = Responsive.Platform:Get()
	expect(
		platform == "pc" or platform == "mobile" or platform == "console" or platform == "vr",
		"platform is a known device class"
	)
	const display = Responsive.DisplaySize:Get()
	expect(display == "Small" or display == "Medium" or display == "Large", "displaySize is a known size")
	if not IS_ROBLOX then
		expect(platform == "pc", "headless defaults to pc")
		expect(display == "Medium", "headless displays are Medium")
	end
end)

test("responsive · input and accessibility nodes hold known values", function()
	const mode = Responsive.Input:Get()
	expect(mode == "keyboard" or mode == "touch" or mode == "gamepad", "input is a known mode")
	const size = Responsive.TextSize:Get()
	expect(size == "Medium" or size == "Large" or size == "Larger" or size == "Largest", "textSize is a known size")
	expect(type(Responsive.ReducedMotion:Get()) == "boolean", "reducedMotion is a boolean")
	const transparency = Responsive.PreferredTransparency:Get()
	expect(
		type(transparency) == "number" and transparency >= 0 and transparency <= 1,
		"preferredTransparency is within [0, 1]"
	)
	if not IS_ROBLOX then
		expect(mode == "keyboard", "headless input matches the pc platform")
		expect(
			size == "Medium" and Responsive.ReducedMotion:Get() == false and transparency == 1,
			"headless preferences are the engine defaults"
		)
	end
end)

test("responsive · input modes map every gamepad slot, and sensors leave the mode alone", function()
	const inputFor = (if IS_ROBLOX
		then require((game :: any).ReplicatedStorage.Interfacer.Responsive) :: any
		else require("../../src/Responsive") :: any)._internal.InputFor
	expect(
		inputFor("Gamepad1") == "gamepad"
			and inputFor("Gamepad8") == "gamepad"
			and inputFor("MicroGamepad") == "gamepad",
		"every gamepad slot including MicroGamepad"
	)
	expect(inputFor("Accelerometer") == nil and inputFor("Focus") == nil, "sensors and focus leave the mode alone")
end)

-- Headless only: the sert.env engine's services are writable, so a spec can play the player changing a setting.
const engineTest = if env.engine ~= nil then test else sert.test.skip
engineTest("responsive · the live nodes follow the engine's services", function()
	const services = env.Compat.services
	const Enum = env.Enum
	const GuiService, UserInputService = services.GuiService, services.UserInputService
	const obsScope = Interfacer.Scope(function()
		Interfacer.Effect(function()
			Responsive.Viewport()
			Responsive.TextSize()
			Responsive.ReducedMotion()
			Responsive.PreferredTransparency()
			Responsive.Input()
			Responsive.Platform()
		end)
	end)
	Interfacer.Flush()

	GuiService.PreferredTextSize = Enum.PreferredTextSize.Larger
	GuiService.ReducedMotionEnabled = true
	GuiService.PreferredTransparency = 0.5
	UserInputService.PreferredInput = Enum.PreferredInput.Gamepad
	UserInputService.KeyboardEnabled = false
	env.settle()
	const seen = {
		Responsive.TextSize:Get(),
		Responsive.ReducedMotion:Get(),
		Responsive.PreferredTransparency:Get(),
		Responsive.Input:Get(),
		Responsive.Platform:Get(),
	}
	GuiService.PreferredTextSize = Enum.PreferredTextSize.Medium
	GuiService.ReducedMotionEnabled = false
	GuiService.PreferredTransparency = 1
	UserInputService.PreferredInput = Enum.PreferredInput.KeyboardAndMouse
	UserInputService.KeyboardEnabled = true
	env.settle()
	expect.eq(seen[1], "Larger", "textSize follows PreferredTextSize")
	expect.eq(seen[2], true, "reducedMotion follows ReducedMotionEnabled")
	expect.eq(seen[3], 0.5, "preferredTransparency follows PreferredTransparency")
	expect.eq(seen[4], "gamepad", "input follows PreferredInput")
	expect.eq(seen[5], "mobile", "platform re-derives without a keyboard")
	expect.eq(Responsive.Platform:Get(), "pc", "and back")

	const oldCam = env.workspace.CurrentCamera
	const altCam = env.Instance.new("Camera")
	rawset(altCam._props, "ViewportSize", Vector2.new(1280, 720))
	env.workspace.CurrentCamera = altCam
	env.settle()
	expect.eq(Responsive.Viewport:Get(), Vector2.new(1280, 720), "CurrentCamera swap updates viewport immediately")
	rawset(oldCam._props, "ViewportSize", Vector2.new(640, 480))
	oldCam:GetPropertyChangedSignal("ViewportSize"):Fire()
	env.settle()
	expect.eq(Responsive.Viewport:Get(), Vector2.new(1280, 720), "previous camera signal was disconnected")
	env.workspace.CurrentCamera = nil :: any
	env.settle()
	rawset(altCam._props, "ViewportSize", Vector2.new(800, 600))
	altCam:GetPropertyChangedSignal("ViewportSize"):Fire()
	env.settle()
	expect.eq(Responsive.Viewport:Get(), Vector2.new(1280, 720), "nil CurrentCamera disconnects active camera")
	rawset(oldCam._props, "ViewportSize", Vector2.new(1920, 1080))
	env.workspace.CurrentCamera = oldCam
	env.settle()
	obsScope:Destroy()
	altCam:Destroy()
end)

sert.roblox.Layout.matrix(
	"responsive · adaptive layout across Phone, Tablet, Desktop, and Console viewports",
	function(container, preset)
		const viewport = preset.size
		const UDim2 = env.UDim2
		const Enum = env.Enum
		const hostParent, cleanHost = env.mountUi(container, viewport)
		Responsive.Viewport:Set(viewport)
		Interfacer.Flush()

		local root: Frame
		const scope = Interfacer.Scope(function()
			const cols = Interfacer.Computed(function()
				const bp = Responsive.Breakpoint()
				return if bp == "phone" then 1 elseif bp == "tablet" then 2 else 3
			end)
			const pad = Interfacer.Computed(function()
				return if Responsive.Breakpoint() == "phone" then 8 else 16
			end)
			const cellW = Interfacer.Computed(function()
				const bp = Responsive.Breakpoint()
				const avail = math.min(viewport.X - 24, 960) - (if bp == "phone" then 16 else 32)
				const n = cols()
				return math.floor((avail - (n - 1) * 8) / n)
			end)
			const cellSize = Interfacer.Computed(function()
				return Vector2.new(math.max(80, cellW()), 44)
			end)

			root = Interfacer.New("Frame")({
				Name = "ResponsiveShell",
				Parent = hostParent,
				Position = UDim2.fromOffset(12, 12),
				Size = UDim2.fromOffset(math.min(viewport.X - 24, 960), math.min(viewport.Y - 24, 540)),
				Interfacer.Padding(pad),
				Interfacer.List({ Direction = "y", Gap = 10 }),
				Interfacer.New("Frame")({
					Name = "TopBar",
					LayoutOrder = 1,
					Size = UDim2.new(1, 0, 0, 36),
					Interfacer.List({ Direction = "x", Gap = 8, Align = "center" }),
					Interfacer.New("TextLabel")({
						Name = "ModeBadge",
						LayoutOrder = 1,
						Size = UDim2.fromOffset(120, 28),
						Text = function()
							return `BP:{Responsive.Breakpoint()}`
						end,
						TextSize = 14,
						TextScaled = true,
					}),
					Interfacer.Switch(Responsive.Breakpoint)({
						phone = function()
							return Interfacer.New("TextLabel")({
								Name = "NavCompact",
								LayoutOrder = 2,
								Size = UDim2.fromOffset(96, 28),
								Text = "Menu",
								TextSize = 14,
								TextScaled = true,
							})
						end,
						tablet = function()
							return Interfacer.New("TextLabel")({
								Name = "NavMedium",
								LayoutOrder = 2,
								Size = UDim2.fromOffset(160, 28),
								Text = "Home · Shop",
								TextSize = 14,
								TextScaled = true,
							})
						end,
						desktop = function()
							return Interfacer.New("TextLabel")({
								Name = "NavFull",
								LayoutOrder = 2,
								Size = UDim2.fromOffset(220, 28),
								Text = "Home · Shop · Guild · Ranks",
								TextSize = 14,
								TextScaled = true,
							})
						end,
					}),
				}),
				Interfacer.New("ScrollingFrame")({
					Name = "CardGrid",
					LayoutOrder = 2,
					Size = UDim2.new(1, 0, 0, 180),
					CanvasSize = UDim2.fromScale(0, 0),
					AutomaticCanvasSize = Enum.AutomaticSize.Y,
					ScrollingDirection = Enum.ScrollingDirection.Y,
					ClipsDescendants = true,
					Interfacer.Grid({ Cell = cellSize, Gap = 8, Fill = "x" }),
					Interfacer.New("Frame")({
						Name = "Card1",
						LayoutOrder = 1,
						Interfacer.New("TextLabel")({
							Size = UDim2.fromScale(1, 1),
							Text = "Slot 1",
							TextSize = 12,
							TextScaled = true,
						}),
					}),
					Interfacer.New("Frame")({
						Name = "Card2",
						LayoutOrder = 2,
						Interfacer.New("TextLabel")({
							Size = UDim2.fromScale(1, 1),
							Text = "Slot 2",
							TextSize = 12,
							TextScaled = true,
						}),
					}),
					Interfacer.New("Frame")({
						Name = "Card3",
						LayoutOrder = 3,
						Interfacer.New("TextLabel")({
							Size = UDim2.fromScale(1, 1),
							Text = "Slot 3",
							TextSize = 12,
							TextScaled = true,
						}),
					}),
				}),
			})
		end)
		Interfacer.Flush()
		return {
			root = root,
			cleanup = function()
				scope:Destroy()
				root:Destroy()
				cleanHost()
				Responsive.Viewport:Set(Vector2.new(1920, 1080))
				Interfacer.Flush()
			end,
		}
	end,
	{
		audit = { textOverflow = not env.IS_ROBLOX },
		check = function(root, vp)
			const RobloxLayout = sert.roblox.Layout
			RobloxLayout.fitsParent(root :: GuiObject)

			const expectedBp = if vp.size.X < 600 then "phone" elseif vp.size.X < 1024 then "tablet" else "desktop"
			expect.eq(Responsive.Breakpoint:Get(), expectedBp, `breakpoint at {vp.name} ({vp.size.X}x{vp.size.Y})`)

			const topBar = root:FindFirstChild("TopBar") :: Frame
			const badge = topBar:FindFirstChild("ModeBadge") :: TextLabel
			expect.eq(badge.Text, `BP:{expectedBp}`, "ModeBadge text reflects active breakpoint")

			const hasCompact = topBar:FindFirstChild("NavCompact") ~= nil
			const hasMedium = topBar:FindFirstChild("NavMedium") ~= nil
			const hasFull = topBar:FindFirstChild("NavFull") ~= nil
			expect.eq(hasCompact, expectedBp == "phone", "NavCompact mounted iff phone")
			expect.eq(hasMedium, expectedBp == "tablet", "NavMedium mounted iff tablet")
			expect.eq(hasFull, expectedBp == "desktop", "NavFull mounted iff desktop")
		end,
	}
)

engineTest(
	"responsive · env:setViewport relayouts live ScreenGui across Phone, Tablet, Desktop, and Console",
	function()
		const RobloxLayout = sert.roblox.Layout
		const UDim2 = env.UDim2
		local screen: ScreenGui
		local panel: Frame
		const scope = Interfacer.Scope(function()
			panel = Interfacer.New("Frame")({
				Name = "AdaptivePanel",
				Size = UDim2.fromScale(1, 1),
				Interfacer.Padding(12),
				Interfacer.List({
					Direction = function()
						return if Responsive.Breakpoint() == "phone" then "y" else "x"
					end,
					Gap = 10,
				}),
				Interfacer.New("Frame")({
					Name = "PaneA",
					LayoutOrder = 1,
					Size = UDim2.fromOffset(150, 80),
				}),
				Interfacer.New("Frame")({
					Name = "PaneB",
					LayoutOrder = 2,
					Size = UDim2.fromOffset(150, 80),
				}),
			})
			screen = Interfacer.New("ScreenGui")({
				Name = "ViewportGui",
				IgnoreGuiInset = true,
				Parent = env.Compat.services.Players.LocalPlayer.PlayerGui,
				panel,
			})
		end)
		Interfacer.Flush()

		const viewports = {
			{ name = "Phone", size = Vector2.new(390, 844), bp = "phone", Axis = "Y" },
			{ name = "Tablet", size = Vector2.new(820, 1180), bp = "tablet", Axis = "X" },
			{ name = "Desktop", size = Vector2.new(1920, 1080), bp = "desktop", Axis = "X" },
			{ name = "Console", size = Vector2.new(1920, 1080), bp = "desktop", Axis = "X" },
		}
		for _, vp in viewports do
			env.engine:setViewport(vp.size)
			Responsive.Viewport:Set(vp.size)
			Interfacer.Flush()
			expect.eq(Responsive.Breakpoint:Get(), vp.bp, `breakpoint matches {vp.name}`)
			expect.eq(screen.AbsoluteSize, vp.size, `ScreenGui AbsoluteSize matches {vp.name} viewport`)
			RobloxLayout.audit(panel, { viewport = vp.size })
			RobloxLayout.fitsParent(panel)
			const paneA = panel:FindFirstChild("PaneA") :: Frame
			const paneB = panel:FindFirstChild("PaneB") :: Frame
			env.expectSpacing({ paneA, paneB }, vp.Axis :: any, 10)
		end

		scope:Destroy()
		screen:Destroy()
		env.engine:setViewport(Vector2.new(1920, 1080))
		Responsive.Viewport:Set(Vector2.new(1920, 1080))
		Interfacer.Flush()
	end
)

test("responsive · scaleOf/breakpointOf edge inputs and platform/input service combinations", function()
	-- Edge inputs: zero/negative reference, nil viewport reactive source, min > max
	const nilVp = Interfacer(nil :: any)
	const sNil = Responsive.ScaleOf({ Viewport = nilVp, Reference = Vector2.new(0, 0) })
	expect(type(sNil:Get()) == "number" and sNil:Get() >= 0, "nil viewport and zero reference degrade safely")
	const bNil = Responsive.BreakpointOf({ Viewport = nilVp })
	expect(
		bNil:Get() == "phone" or bNil:Get() == "tablet" or bNil:Get() == "desktop",
		"nil viewport picks a valid breakpoint"
	)
	sNil:Destroy()
	bNil:Destroy()

	const clamped = Responsive.ScaleOf({
		Viewport = Interfacer(Vector2.new(1920, 1080)),
		Min = 0.8,
		Max = 0.5,
	})
	expect(type(clamped:Get()) == "number", "inverted min/max bounds remain numeric")
	clamped:Destroy()

	const inputFor = (if IS_ROBLOX
		then require((game :: any).ReplicatedStorage.Interfacer.Responsive) :: any
		else require("../../src/Responsive") :: any)._internal.InputFor
	expect(inputFor("MouseMovement") == "keyboard" and inputFor("Touch") == "touch", "pointer & touch map accurately")

	if not IS_ROBLOX and env.engine ~= nil then
		const services = env.Compat.services
		const Enum = env.Enum
		const UserInputService = services.UserInputService
		const VRService = services.VRService
		const obsScope = Interfacer.Scope(function()
			Interfacer.Effect(function()
				Responsive.Platform()
				Responsive.Input()
				Responsive.DisplaySize()
			end)
		end)
		Interfacer.Flush()

		-- Console / VR / Touch combinations
		UserInputService.KeyboardEnabled = false
		UserInputService.MouseEnabled = false
		UserInputService.TouchEnabled = true
		UserInputService.GamepadEnabled = false
		env.settle()
		expect.eq(Responsive.Platform:Get(), "mobile", "touch without keyboard resolves mobile")

		UserInputService.TouchEnabled = false
		UserInputService.GamepadEnabled = true
		env.settle()
		expect.eq(Responsive.Platform:Get(), "console", "gamepad without keyboard/touch/mouse resolves console")

		rawset(VRService, "_replicating", true)
		VRService.VREnabled = true
		env.settle()
		expect.eq(Responsive.Platform:Get(), "vr", "VR enabled resolves vr platform")

		rawset(VRService, "_replicating", true)
		VRService.VREnabled = false
		UserInputService.GamepadEnabled = false
		UserInputService.KeyboardEnabled = true
		UserInputService.MouseEnabled = true
		UserInputService.PreferredInput = Enum.PreferredInput.Touch
		env.settle()
		expect.eq(Responsive.Input:Get(), "touch", "PreferredInput.Touch sets touch input")
		UserInputService.PreferredInput = Enum.PreferredInput.KeyboardAndMouse
		env.settle()
		expect.eq(Responsive.Platform:Get(), "pc", "platform restores to pc")
		obsScope:Destroy()
	end
end)

test("responsive · config mutations reactively invalidate scale and breakpoint nodes", function()
	local seenScale, seenBp = 0, ""
	const s = Interfacer.Scope(function()
		Interfacer.Effect(function()
			seenScale = Responsive.Scale()
			seenBp = Responsive.Breakpoint()
		end)
	end)
	Interfacer.Flush()
	sert.near(seenScale, 1, nil, "initial scale 1 at 1920x1080")
	expect.eq(seenBp, "desktop", "initial breakpoint desktop")

	Responsive.Configuration.Reference = Vector2.new(960, 540)
	Responsive.Configuration.Breakpoints.Tablet = 2500
	Interfacer.Flush()
	sert.near(seenScale, 2, nil, "scale recomputes reactively when config.reference mutates")
	expect.eq(seenBp, "tablet", "breakpoint recomputes reactively when config.breakpoints mutates")
	s:Destroy()
end)

engineTest(
	"responsive · lazy service listeners skip background connections while unobserved and refresh on read",
	function()
		const cam = env.workspace.CurrentCamera
		rawset(cam._props, "ViewportSize", Vector2.new(1000, 600))
		cam:GetPropertyChangedSignal("ViewportSize"):Fire()
		env.settle()
		expect.eq(
			Responsive.Viewport:Peek(),
			Vector2.new(1000, 600),
			"unobserved viewport:peek() refreshes fresh from CurrentCamera"
		)

		local seenVp = Responsive.Viewport:Peek()
		const obs = Interfacer.Effect(function()
			seenVp = Responsive.Viewport()
		end)
		Interfacer.Flush()
		expect.eq(seenVp, Vector2.new(1000, 600), "observed effect receives live ViewportSize")
		rawset(cam._props, "ViewportSize", Vector2.new(1280, 720))
		cam:GetPropertyChangedSignal("ViewportSize"):Fire()
		env.settle()
		Interfacer.Flush()
		expect.eq(seenVp, Vector2.new(1280, 720), "observed effect updates reactively on camera change")
		obs:Destroy()

		rawset(cam._props, "ViewportSize", Vector2.new(1920, 1080))
		cam:GetPropertyChangedSignal("ViewportSize"):Fire()
		env.settle()
		Interfacer.Flush()
		expect.eq(seenVp, Vector2.new(1280, 720), "onUnobserved disconnects camera listener so dead effect stops")
		expect.eq(Responsive.Viewport:Peek(), Vector2.new(1920, 1080), "subsequent unobserved peek reads latest camera")
	end
)

engineTest("responsive · onObserved preserves programmatic overrides when engine state did not change", function()
	Responsive.Platform:Set("vr")
	Responsive.Input:Set("gamepad")
	const obs = Interfacer.Effect(function()
		Responsive.Platform()
		Responsive.Input()
	end)
	Interfacer.Flush()
	expect.eq(Responsive.Platform:Peek(), "vr", "onObserved preserves programmatic platform override")
	expect.eq(Responsive.Input:Peek(), "gamepad", "onObserved preserves programmatic input override")
	obs:Destroy()
	Responsive.Platform:Set("pc")
	Responsive.Input:Set("keyboard")
end)

test(
	"responsive · config.breakpoints merges partial tables, restores on nil, and rejects non-finite values",
	function()
		const savedRef = Responsive.Configuration.Reference
		Responsive.Configuration.Breakpoints = nil :: any
		expect.eq(Responsive.Configuration.Breakpoints.Phone, 600, "nil breakpoints restores default phone")
		expect.eq(Responsive.Configuration.Breakpoints.Tablet, 1024, "nil breakpoints restores default tablet")

		Responsive.Configuration.Breakpoints = { Phone = 480 } :: any
		expect.eq(Responsive.Configuration.Breakpoints.Phone, 480, "partial breakpoints updates phone")
		expect.eq(Responsive.Configuration.Breakpoints.Tablet, 1024, "partial breakpoints preserves default tablet")

		const vp = Interfacer.Signal(Vector2.new(700, 1080))
		const bp = Responsive.BreakpointOf({ Viewport = vp })
		expect.eq(bp:Get(), "tablet", "partial global breakpoints evaluates tablet cleanly")

		Responsive.Configuration.Breakpoints.Tablet = nil :: any
		expect.eq(Responsive.Configuration.Breakpoints.Tablet, 1024, "nil tablet field restores default 1024")

		const partialLocal = Responsive.BreakpointOf({
			Viewport = Interfacer.Signal(Vector2.new(800, 600)),
			Breakpoints = { Phone = 500 },
		})
		expect.eq(partialLocal:Get(), "tablet", "partial per-surface breakpoints falls back to default tablet")
		partialLocal:Destroy()
		bp:Destroy()
		vp:Destroy()

		for _, badVal in { 0 / 0, math.huge, -math.huge, "bad" :: any } do
			expect(not pcall(function()
				Responsive.Configuration.Breakpoints = { Phone = badVal, Tablet = 1024 }
			end), `rejects invalid breakpoints.phone ({badVal})`)
			expect(not pcall(function()
				Responsive.Configuration.Breakpoints.Tablet = badVal
			end), `rejects invalid breakpoints.tablet ({badVal})`)
			expect(not pcall(function()
				Responsive.Configuration.Min = badVal
			end), `rejects invalid config.min ({badVal})`)
		end
		expect(not pcall(function()
			Responsive.Configuration.Reference = Vector2.new(0 / 0, 1080)
		end), "rejects non-finite config.reference")

		Responsive.Configuration.Breakpoints = nil :: any
		Responsive.Configuration.Reference = savedRef
		Responsive.Configuration.Min = nil
		Responsive.Configuration.Max = nil
	end
)

test("responsive · 0.6.0 regressions: PartialConfig validation and IsTenFootInterface platform priority", function()
	expect(not pcall(function()
		Responsive.ScaleOf({ Min = 0 / 0 })
	end), "scaleOf rejects NaN min")
	expect(not pcall(function()
		Responsive.ScaleOf({ Max = math.huge })
	end), "scaleOf rejects Inf max")
	expect(not pcall(function()
		Responsive.ScaleOf({ Reference = Vector2.new(0 / 0, 1080) })
	end), "scaleOf rejects NaN reference")
	expect(not pcall(function()
		Responsive.BreakpointOf({ Breakpoints = { Phone = 0 / 0, Tablet = 1024 } })
	end), "breakpointOf rejects NaN breakpoints")

	if not env.IS_ROBLOX then
		const services = env.Compat.services
		const GuiService, UserInputService = services.GuiService, services.UserInputService
		const prevTenFoot = rawget(GuiService, "IsTenFootInterface")
		const prevKb, prevMouse = UserInputService.KeyboardEnabled, UserInputService.MouseEnabled
		UserInputService.KeyboardEnabled = true
		UserInputService.MouseEnabled = true
		rawset(GuiService, "IsTenFootInterface", function()
			return true
		end)
		expect.eq(
			Responsive.Platform:Peek(),
			"console",
			"IsTenFootInterface takes console priority even with keyboard + mouse attached"
		)
		rawset(GuiService, "IsTenFootInterface", prevTenFoot)
		UserInputService.KeyboardEnabled = prevKb
		UserInputService.MouseEnabled = prevMouse
		expect.eq(Responsive.Platform:Peek(), "pc", "platform restores to pc after ten-foot flag clears")
	end
end)

engineTest(
	"responsive · unobserved viewport refreshes through Interfacer.Read, Interfacer.Raw, scale:peek, and breakpoint:peek",
	function()
		const cam = env.workspace.CurrentCamera
		rawset(cam._props, "ViewportSize", Vector2.new(960, 540))
		sert.near(Responsive.Scale:Peek(), 0.5, nil, "unobserved scale:peek() refreshes from CurrentCamera")
		expect.eq(Responsive.Breakpoint:Peek(), "tablet", "unobserved breakpoint:peek() refreshes from CurrentCamera")

		rawset(cam._props, "ViewportSize", Vector2.new(480, 800))
		expect.eq(
			Interfacer.Read(Responsive.Viewport),
			Vector2.new(480, 800),
			"Interfacer.Read(Responsive.viewport) refreshes unobserved viewport"
		)
		expect.eq(Responsive.Breakpoint:Peek(), "phone", "breakpoint:peek() reflects phone width after read refresh")

		rawset(cam._props, "ViewportSize", Vector2.new(1280, 720))
		expect.eq(
			Interfacer.Raw(Responsive.Viewport),
			Vector2.new(1280, 720),
			"Interfacer.Raw(Responsive.viewport) refreshes unobserved viewport"
		)
		sert.near(Responsive.Scale:Peek(), 1280 / 1920, nil, "scale:peek() reflects refreshed 1280x720 viewport")

		rawset(cam._props, "ViewportSize", Vector2.new(1920, 1080))
		expect.eq(Responsive.Viewport:Peek(), Vector2.new(1920, 1080), "restored viewport refreshes back to 1920x1080")
	end
)

engineTest("responsive · Interfacer.Listen on lazy viewport does not fire spuriously for unobserved prior resize", function()
	const cam = env.workspace.CurrentCamera
	rawset(cam._props, "ViewportSize", Vector2.new(800, 600))

	const seen: { Vector2 } = {}
	const disconnect = Interfacer.Listen(Responsive.Viewport, function(size)
		table.insert(seen, size)
	end)
	Interfacer.Flush()
	env.settle()
	expect.eq(#seen, 0, "listen does not fire spuriously for viewport resize that occurred while unobserved")
	expect.eq(Responsive.Viewport:Peek(), Vector2.new(800, 600), "viewport synced to latest camera size upon listen")

	rawset(cam._props, "ViewportSize", Vector2.new(1024, 768))
	cam:GetPropertyChangedSignal("ViewportSize"):Fire()
	Interfacer.Flush()
	env.settle()
	expect.eq(#seen, 1, "listen fires for subsequent live viewport resize")
	expect.eq(seen[1], Vector2.new(1024, 768), "listener receives live resized viewport")

	disconnect()
end)

test("responsive · breakpointOf partial overrides inherit reactive Responsive.config.breakpoints updates", function()
	const vp = Interfacer.Signal(Vector2.new(850, 600))
	const bpPhoneOnly = Responsive.BreakpointOf({
		Viewport = vp,
		Breakpoints = { Phone = 500 },
	})
	const bpTabletOnly = Responsive.BreakpointOf({
		Viewport = vp,
		Breakpoints = { Tablet = 900 },
	})

	expect.eq(bpPhoneOnly:Get(), "tablet", "850px with phone=500 and default tablet=1024 is tablet")
	expect.eq(bpTabletOnly:Get(), "tablet", "850px with default phone=600 and tablet=900 is tablet")

	Responsive.Configuration.Breakpoints.Tablet = 800
	expect.eq(
		bpPhoneOnly:Get(),
		"desktop",
		"breakpointOf({ breakpoints = { phone = 500 } }) inherits reactive config.breakpoints.tablet update"
	)
	expect.eq(bpTabletOnly:Get(), "tablet", "explicit tablet override stays 900")

	vp:Set(Vector2.new(550, 600))
	expect.eq(bpPhoneOnly:Get(), "tablet", "explicit phone=500 override still applies at 550px")
	expect.eq(bpTabletOnly:Get(), "phone", "550px with default config phone=600 is phone")

	Responsive.Configuration.Breakpoints.Phone = 520
	expect.eq(
		bpTabletOnly:Get(),
		"tablet",
		"breakpointOf({ breakpoints = { tablet = 900 } }) inherits reactive config.breakpoints.phone update"
	)

	bpPhoneOnly:Destroy()
	bpTabletOnly:Destroy()
	vp:Destroy()
end)
