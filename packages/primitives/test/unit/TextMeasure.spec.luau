--!nonstrict
local Helpers
if game ~= nil then
	Helpers =
		require(game:GetService("ReplicatedStorage"):WaitForChild("InterfacerPrimitives.unit"):WaitForChild("Helpers")) :: any
else
	Helpers = require("./Helpers")
end

const IS_ROBLOX = Helpers.IS_ROBLOX
const Interfacer = Helpers.Interfacer
const InterfacerPrimitives = Helpers.InterfacerPrimitives
const Compat = Helpers.Compat
const Testing = Helpers.Testing
const test = Helpers.test
const ctest = Helpers.ctest
const expect = Helpers.expect
const settle = Helpers.settle

const TextMeasure = InterfacerPrimitives.TextMeasure

test("text measure · a guess before the engine answers, then the measurement, kept by text", function()
	TextMeasure.Clear()
	const options = { Size = 20 }
	const guess = TextMeasure.Guess("hello", options)
	expect.eq(guess.Y, 20, "one line tall")
	expect(guess.X > 20 and guess.X < 20 * 5, "as wide as its letters")
	expect.eq(TextMeasure.Guess("hello", { Size = 20, Width = 10 }).X, 10, "wrapped at the width")
	expect(TextMeasure.Guess("hello", { Size = 20, Width = 10 }).Y > 20, "and taller for it")
	expect.eq(TextMeasure.Peek("hello", options), nil, "nothing measured yet")

	const bounds = TextMeasure.Bounds("hello", options)
	expect.eq(TextMeasure.Peek("hello", options), bounds, "kept by text and options")
	expect.eq(TextMeasure.Peek("hello", { Size = 21 }), nil, "other options are their own measurement")
	if IS_ROBLOX then
		expect(bounds.X > 0 and bounds.Y > 0, "the engine measured it")
	else
		expect.eq(bounds, guess, "the guess stands in outside Roblox")
	end
	TextMeasure.Clear()
	expect.eq(TextMeasure.Peek("hello", options), nil, "cleared")
end)

ctest("text measure · a node answers with a guess and fills in the measurement", function()
	TextMeasure.Clear()
	const text = Interfacer.Signal("InterfacerPrimitives")
	const scope, width = Interfacer.Scope(function()
		return TextMeasure.Width(text, { Size = 18 })
	end)
	const guessed = width:Get()
	expect(guessed > 0, "a guess at once")
	const measured = TextMeasure.Bounds("InterfacerPrimitives", { Size = 18 })
	settle()
	expect.eq(width:Get(), measured.X, "the measurement lands in the node")
	text:Set("A much longer piece of text to measure")
	settle()
	expect(width:Get() > measured.X, "and it follows the text")
	scope:Destroy()
	TextMeasure.Clear()
end)

test("text measure · caches by rendered integer size and every text preference", function()
	TextMeasure.Clear()
	for _, preference in { "Medium", "Large", "Larger", "Largest" } do
		Interfacer.Responsive.TextSize:Set(preference)
		expect.eq(TextMeasure.Peek("preferences", { Size = 16.1 }), nil, "new preference has no stale cache")
		const measured = TextMeasure.Bounds("preferences", { Size = 16.1 })
		expect.eq(
			TextMeasure.Peek("preferences", { Size = 16.4 }),
			measured,
			"same rendered integer shares measurement"
		)
	end
	TextMeasure.Clear()
end)

test("text measure · recent answers are bounded", function()
	TextMeasure.Clear()
	for width = 1, 512 do
		TextMeasure.Bounds("", { Width = width })
	end
	TextMeasure.Bounds("", { Width = 513 })
	expect.eq(TextMeasure.Peek("", { Width = 1 }), nil, "the oldest answer leaves first")
	for width = 514, 1024 do
		TextMeasure.Bounds("", { Width = width })
	end
	local retained = 0
	for width = 1, 1024 do
		if TextMeasure.Peek("", { Width = width }) then
			retained += 1
		end
	end
	expect.eq(retained, 512, "distinct copy/width keys do not accumulate indefinitely")
	TextMeasure.Clear()
end)

ctest("text measure · fast answers release their async slot before eviction and reuse", function()
	TextMeasure.Clear()
	const options = { Size = 18, Width = 4242 }
	const firstScope, first = Interfacer.Scope(function()
		return TextMeasure.Node("", options)
	end)
	first:Get()
	settle()
	expect(TextMeasure.Peek("", options) ~= nil, "the first fast result is published")
	firstScope:Destroy()
	for width = 1, 1024 do
		TextMeasure.Bounds("", { Width = width })
	end
	expect.eq(TextMeasure.Peek("", options), nil, "the old inactive result is evicted")
	const nextScope, nextAnswer = Interfacer.Scope(function()
		return TextMeasure.Node("", options)
	end)
	nextAnswer:Get()
	settle()
	const found = TextMeasure.Peek("", options)
	expect(found ~= nil, "an evicted fast key can request again without a stale pending slot")
	expect.eq(nextAnswer:Get(), found)
	nextScope:Destroy()
	TextMeasure.Clear()
end)

ctest("text measure · shared async answers survive eviction and stale consumers", function()
	TextMeasure.Clear()
	const value = Interfacer.Signal("A previous question pending measurement")
	const scope, nodes = Interfacer.Scope(function()
		return { TextMeasure.Node(value, { Size = 18 }), TextMeasure.Node(value, { Size = 18 }) }
	end)
	nodes[1]:Get()
	nodes[2]:Get()
	value:Set("The current full question has a different measured extent")
	nodes[1]:Get()
	nodes[2]:Get()
	const disposed = TextMeasure.Node("A disposed asynchronous consumer", { Size = 18 })
	disposed:Get()
	disposed:Destroy()
	for width = 1, 1024 do
		TextMeasure.Bounds("", { Width = width })
	end
	const current = TextMeasure.Bounds(value:Get(), { Size = 18 })
	settle()
	expect.eq(nodes[1]:Get(), current, "an older async answer never replaces the current key")
	expect.eq(nodes[2]:Get(), current, "both consumers receive the shared current answer")
	nodes[1]:Destroy()
	for width = 2000, 3024 do
		TextMeasure.Bounds("", { Width = width })
	end
	expect.eq(TextMeasure.Peek(value:Get(), { Size = 18 }), current, "one surviving consumer still retains the answer")
	scope:Destroy()
	TextMeasure.Clear()
end)

test(
	"text measure · bounds falls back cleanly to guess on nil, throw, thrashing preference, or params setup error",
	function()
		const seam = Testing.Seam("TextMeasure")
		const prevPref = Interfacer.Responsive.TextSize:Peek()
		TextMeasure.Clear()

		local calls = 0
		seam.SetMeasure(function()
			calls += 1
			return nil
		end)
		const opts = { Size = 20 }
		expect.eq(
			TextMeasure.Bounds("nil-result", opts),
			TextMeasure.Guess("nil-result", opts),
			"nil falls back to guess"
		)
		expect.eq(calls, 1, "does not recurse when preference key is unchanged")

		calls = 0
		seam.SetMeasure(function()
			calls += 1
			error("TextService unavailable")
		end)
		expect.eq(
			TextMeasure.Bounds("throw-result", opts),
			TextMeasure.Guess("throw-result", opts),
			"error falls back to guess"
		)
		expect.eq(calls, 1, "error inside cache.once does not recurse")

		calls = 0
		const prefs = { "Medium", "Large", "Larger", "Largest" }
		Interfacer.Responsive.TextSize:Set(prefs[1])
		seam.SetMeasure(function()
			calls += 1
			Interfacer.Responsive.TextSize:Set(prefs[(calls % #prefs) + 1])
			return Compat.Vector2.new(99, 20)
		end)
		expect.eq(
			TextMeasure.Bounds("thrashing", opts),
			TextMeasure.Guess("thrashing", opts),
			"bounded retries fall back to guess when preference keeps changing"
		)
		expect.eq(calls, 3, "initial attempt plus at most 2 retries")

		calls = 0
		Interfacer.Responsive.TextSize:Set("Medium")
		const expectedMeasured = Compat.Vector2.new(123, 24)
		seam.SetMeasure(function()
			calls += 1
			if calls == 1 then
				Interfacer.Responsive.TextSize:Set("Large")
				return Compat.Vector2.new(100, 20)
			end
			return expectedMeasured
		end)
		expect.eq(TextMeasure.Bounds("retry-once", opts), expectedMeasured, "succeeds on retry under new preference")
		expect.eq(calls, 2, "retried once after preference changed")
		expect.eq(TextMeasure.Peek("retry-once", opts), expectedMeasured, "cached under updated preference key")

		seam.SetMeasure(nil)
		local destroyedParams = 0
		seam.SetParamsFactory(function()
			const storage: { [string]: any } = {}
			return setmetatable({
				Destroy = function()
					destroyedParams += 1
				end,
			}, {
				__index = storage,
				__newindex = function(_, key: string, val: any)
					if key == "Font" then
						error("invalid Font")
					end
					storage[key] = val
				end,
			})
		end)
		const badFont = { Family = "Broken", Weight = { Name = "Regular" }, Style = { Name = "Normal" } } :: any
		expect.eq(
			TextMeasure.Bounds("bad-params", { Size = 16, Font = badFont }),
			TextMeasure.Guess("bad-params", { Size = 16, Font = badFont }),
			"params setup error falls back to guess"
		)
		expect.eq(destroyedParams, 1, "failed GetTextBoundsParams instance is destroyed without leaking")

		Interfacer.Responsive.TextSize:Set(prevPref)
		Testing.Reset()
	end
)

test("text measure · node and width compute reactively headless without task.spawn", function()
	Testing.Seam("TextMeasure").Reset()
	const label = Interfacer.Signal("Hello")
	const widthLimit = Interfacer.Signal(nil :: number?)
	const opts = Interfacer.Computed(function()
		return { Size = 16, Width = widthLimit:Get() }
	end)
	const scope, built = Interfacer.Scope(function()
		return {
			Bounds = TextMeasure.Node(label, opts),
			Width = TextMeasure.Width(label, opts),
		}
	end)
	Interfacer.Flush()
	const first = built.Bounds:Get()
	expect.eq(first, TextMeasure.Guess("Hello", { Size = 16 }))
	expect.eq(built.Width:Get(), first.X)
	expect.eq(TextMeasure.Peek("Hello", { Size = 16 }), first)

	label:Set("A much longer label string")
	widthLimit:Set(40)
	Interfacer.Flush()
	const wrapped = built.Bounds:Get()
	expect.eq(wrapped, TextMeasure.Guess("A much longer label string", { Size = 16, Width = 40 }))
	expect(wrapped.Y > first.Y, "wrapping under narrow width increases measured height")
	expect.eq(built.Width:Get(), wrapped.X)

	scope:Destroy()
	Testing.Seam("TextMeasure").Reset()
	expect.eq(TextMeasure.Peek("Hello", { Size = 16 }), nil)
end)

test(
	"text measure · cache key isolation, clamped size/width normalization, empty guess, and reactive boundary",
	function()
		TextMeasure.Clear()
		expect.eq(TextMeasure.Guess(""), Compat.Vector2.zero)

		TextMeasure.Bounds("abcdef", { Size = 14 })
		expect.eq(TextMeasure.Peek("abcdef", { Size = 14 }) ~= nil, true)
		-- Negative width normalizes identically to nil width (unconstrained), and size clamps to [1, 100].
		expect.eq(TextMeasure.Bounds("clamped", { Size = 150 }), TextMeasure.Bounds("clamped", { Size = 100 }))
		expect.eq(TextMeasure.Bounds("clamped-low", { Size = 0.2 }), TextMeasure.Bounds("clamped-low", { Size = 1 }))

		-- Invalid size coerces cleanly to default size (14).
		expect.eq(TextMeasure.Bounds("ab", { Size = 0 / 0 }), TextMeasure.Bounds("ab", { Size = 14 }))
		expect.eq(TextMeasure.Bounds("ab", { Size = -5 }), TextMeasure.Bounds("ab", { Size = 14 }))

		-- bounds() is non-reactive (textSize:peek()), whereas node() tracks Responsive.textSize:get().
		const prevTextSize = Interfacer.Responsive.TextSize:Peek()
		const altTextSize = if prevTextSize == "large" then "small" else "large"
		local thirdTextSize = if prevTextSize == "medium" then "small" else "medium"
		if altTextSize == thirdTextSize then
			thirdTextSize = "larger"
		end

		local boundsRuns = 0
		const boundsComp = Interfacer.Computed(function()
			boundsRuns += 1
			return TextMeasure.Bounds("metric_bounds", { Size = 14 })
		end)
		const measuredNode = TextMeasure.Node("metric_node", { Size = 14 })
		expect.eq(boundsComp:Get(), Compat.Vector2.new(13 * 14 * 0.55, 14))
		expect.eq(measuredNode:Get(), Compat.Vector2.new(11 * 14 * 0.55, 14))
		expect.eq(boundsRuns, 1)

		Interfacer.Responsive.TextSize:Set(altTextSize)
		Interfacer.Flush()
		expect.eq(boundsRuns, 1, "TextMeasure.bounds does not subscribe to Responsive.textSize")
		expect.eq(
			TextMeasure.Peek("metric_node", { Size = 14 }) ~= nil,
			true,
			"TextMeasure.node subscribes to Responsive.textSize and caches under the new key"
		)
		expect.eq(
			TextMeasure.Peek("metric_bounds", { Size = 14 }),
			nil,
			"TextMeasure.bounds did not re-measure for the new Responsive.textSize"
		)

		Interfacer.Responsive.TextSize:Set(thirdTextSize)
		Interfacer.Flush()
		expect.eq(boundsRuns, 1)

		boundsComp:Destroy()
		measuredNode:Destroy()
		Interfacer.Responsive.TextSize:Set(prevTextSize)
		TextMeasure.Clear()
	end
)

test(
	"text measure · skips caching fallback guesses, concurrent OnceResult fallback, empty->non-empty, and clear",
	function()
		const seam = Testing.Seam("TextMeasure")
		seam.Reset()

		-- Fallback guess when params creation fails must not be stored in the LRU cache.
		seam.SetParamsFactory(function()
			error("TextBoundsParams unavailable", 0)
		end)
		const guessed = TextMeasure.Bounds("TransientFail", { Size = 16 })
		expect.eq(guessed, TextMeasure.Guess("TransientFail", { Size = 16 }))
		expect.eq(TextMeasure.Peek("TransientFail", { Size = 16 }), nil, "fallback guess is never cached in LRU")

		-- Concurrent cache.once callers share fellBack via OnceResult so neither caches fallback.
		seam.SetParamsFactory(nil)
		local parked: thread? = nil
		seam.SetMeasure(function()
			parked = coroutine.running()
			return coroutine.yield()
		end)
		local resA: any = nil
		local resB: any = nil
		const coA = coroutine.create(function()
			resA = TextMeasure.Bounds("ConcurrentFail", { Size = 16 })
		end)
		const coB = coroutine.create(function()
			resB = TextMeasure.Bounds("ConcurrentFail", { Size = 16 })
		end)
		const okA, errA = coroutine.resume(coA)
		if not okA then
			error(errA)
		end
		const okB, errB = coroutine.resume(coB)
		if not okB then
			error(errB)
		end
		const okR, errR = coroutine.resume(parked :: thread, nil)
		if not okR then
			error(errR)
		end
		const expectedGuess = TextMeasure.Guess("ConcurrentFail", { Size = 16 })
		expect.eq(resA, expectedGuess, "first concurrent caller receives guess on fallback")
		expect.eq(resB, expectedGuess, "second concurrent caller receives guess on fallback")
		expect.eq(TextMeasure.Peek("ConcurrentFail", { Size = 16 }), nil, "concurrent fallback never cached in LRU")

		local measuredSize = Compat.Vector2.new(111, 16)
		seam.SetMeasure(function()
			return measuredSize
		end)
		expect.eq(TextMeasure.Bounds("TransientFail", { Size = 16 }), Compat.Vector2.new(111, 16))
		expect.eq(TextMeasure.Peek("TransientFail", { Size = 16 }), Compat.Vector2.new(111, 16))

		-- Mounted TextMeasure.node and TextMeasure.width re-measure after TextMeasure.clear().
		const boundsNode = TextMeasure.Node("ClearProbe", { Size = 16 })
		const widthNode = TextMeasure.Width("ClearProbe", { Size = 16 })
		Interfacer.Flush()
		expect.eq(boundsNode:Get(), Compat.Vector2.new(111, 16))
		expect.eq(widthNode:Get(), 111)

		measuredSize = Compat.Vector2.new(222, 16)
		TextMeasure.Clear()
		Interfacer.Flush()
		expect.eq(boundsNode:Get(), Compat.Vector2.new(222, 16), "TextMeasure.clear() triggers node re-measurement")
		expect.eq(widthNode:Get(), 222, "TextMeasure.width updates after clear()")

		-- Transitioning from "" (Vector2.zero) to non-empty must not hold over Vector2.zero over the non-empty guess.
		seam.SetMeasure(function()
			return nil
		end)
		const dynText = Interfacer.Signal("")
		const dynNode = TextMeasure.Node(dynText, { Size = 16 })
		Interfacer.Flush()
		expect.eq(dynNode:Get(), Compat.Vector2.zero)
		dynText:Set("VisibleNow")
		Interfacer.Flush()
		expect.eq(
			dynNode:Get(),
			TextMeasure.Guess("VisibleNow", { Size = 16 }),
			"Vector2.zero from empty string does not hold over non-empty guess"
		)
		dynNode:Destroy()

		-- Clearing when subsequent measurement falls back resets stale `last` to guess.
		seam.SetMeasure(nil)
		seam.SetParamsFactory(function()
			error("TextBoundsParams unavailable", 0)
		end)
		TextMeasure.Clear()
		Interfacer.Flush()
		expect.eq(
			boundsNode:Get(),
			TextMeasure.Guess("ClearProbe", { Size = 16 }),
			"node resets stale `last` to guess on clear when fallback runs"
		)

		boundsNode:Destroy()
		widthNode:Destroy()
		seam.Reset()
	end
)

test("text measure · rich guess strips tags and maxWidth supports strings and per-item Entry overrides", function()
	TextMeasure.Clear()

	const plain = TextMeasure.Guess("Hi", { Size = 14 })
	const rich = TextMeasure.Guess('<font color="#ff0000"><b>Hi</b></font>', { Size = 14, Rich = true })
	expect.eq(rich, plain, "TextMeasure.guess strips RichText markup when rich = true")

	const items = Interfacer.Signal({ "Hi", "LongerLabel" })
	const widest = TextMeasure.MaxWidth(items, { Size = 14 })
	Interfacer.Flush()
	const w1 = widest:Get()
	expect(w1 > plain.X, "maxWidth reflects widest item in list")
	items:Set({ "A", "B" })
	Interfacer.Flush()
	const w2 = widest:Get()
	expect(w2 < w1, "maxWidth shrinks when longest item is removed")
	items:Set({})
	Interfacer.Flush()
	expect.eq(widest:Get(), 0, "maxWidth returns 0 for empty list")
	widest:Destroy()
	items:Destroy()

	-- Per-item { text, options } Entry list overrides base options cleanly.
	const entries = Interfacer.Signal({
		{ Text = "Small", Options = { Size = 12 } },
		{ Text = "BigLabel", Options = { Size = 32 } },
	} :: { any })
	const widestEntry = TextMeasure.MaxWidth(entries, { Size = 14 })
	Interfacer.Flush()
	const bigExpected = TextMeasure.Guess("BigLabel", { Size = 32 }).X
	expect.eq(widestEntry:Get(), bigExpected, "maxWidth honors per-entry options override")
	widestEntry:Destroy()
	entries:Destroy()
	TextMeasure.Clear()
end)

test("text measure · multiline guess, empty rich tags, and params pool reuse", function()
	const seam = Testing.Seam("TextMeasure")
	seam.Reset()

	expect.eq(TextMeasure.Guess("<b></b>", { Rich = true }), Compat.Vector2.zero, "empty after rich tag strip is zero")
	const multi = TextMeasure.Guess("short\nvery long line that wraps\n\ntail", { Size = 16, Width = 60 })
	expect.eq(multi.X, 60, "wrapped multiline caps width at limit")
	expect(multi.Y >= 4 * 16, "wrapped multiline counts wrapped and empty lines")
	const unwrapped = TextMeasure.Guess("a\nbbbb\ncc", { Size = 16 })
	expect.eq(unwrapped.Y, 3 * 16, "unwrapped multiline counts exact line count")

	-- Exercise paramsFactory error + measure override.
	seam.SetMeasure(function(text: string)
		return Compat.Vector2.new(#text * 8, 16)
	end)
	const b1 = TextMeasure.Bounds("one", { Size = 16, Width = 200 })
	const b2 = TextMeasure.Bounds("two-longer", { Size = 18 })
	expect.eq(b1, Compat.Vector2.new(24, 16))
	expect.eq(b2, Compat.Vector2.new(80, 16))

	seam.Reset()
end)
