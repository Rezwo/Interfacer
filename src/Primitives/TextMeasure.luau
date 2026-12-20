--!strict
--!optimize 2
--[[
Cached text measurement via `TextService:GetTextBoundsAsync` with character-width estimation before the async result lands.

```luau
local width = TextMeasure.Width("Ctrl+Shift+K", { Font = font, Size = 14 })
```
]]

const Interfacer = require("../Core")
const LookupCache = require("./LookupCache")
const Testing = require("./Testing")

const Vector2 = Interfacer.Compat.Vector2

--[[
Measurement options controlling font face, text size, wrap width, and rich-text parsing.
]]
export type Options = {
	-- Font face to measure with; defaults to the engine's default `GetTextBoundsParams.Font`.
	read Font: Font?,
	-- Text size in pixels (clamped to 1..100 for `TextService`); defaults to `14`.
	read Size: number?,
	-- Maximum line width before wrapping; measures as a single unwrapped line when omitted.
	read Width: number?,
	-- Whether `text` contains Roblox rich-text markup tags.
	read Rich: boolean?,
}

--[[
Per-item text and optional measurement options accepted by `TextMeasure.MaxWidth`.
]]
export type Entry = {
	-- Text string to measure.
	read Text: string,
	-- Optional measurement options for this item, overriding the shared `options` passed to `TextMeasure.maxWidth`.
	read Options: Options?,
}

--- @ignore
type OnceResult = {
	Bounds: Vector2,
	FellBack: boolean,
}

const IS_ROBLOX = game ~= nil
const DEFAULT_SIZE = 14
-- A guess before the measurement lands: most faces sit near this share of the text size per character.
const GUESS_RATIO = 0.55
const RETRY_DELAYS = { 0.5, 1.5 }
const MAX_KEY_RETRIES = 2
const CAPACITY = 512
const MAX_PARAMS_POOL = 16
const EMPTY_OPTIONS: Options = {}
table.freeze(EMPTY_OPTIONS)
local WarnedFallback = false

const TextMeasure = {}

const CacheLocal: LookupCache.Cache<string, Vector2> = LookupCache.New<<string, Vector2>>(CAPACITY)
const ClearEpoch = Interfacer.WithOwner(nil, function(): Interfacer.State<number>
	return Interfacer.Signal(0)
end)
const ParamsPool: { GetTextBoundsParams } = {}
local DefaultFont: Font? = nil
local PoolGeneration = 0
local MeasureOverride: ((text: string, options: Options?) -> Vector2?)? = nil
local ParamsFactoryOverride: (() -> any)? = nil

const function SpawnAsync(Callback: (...any) -> ...any, ...: any)
	if (task :: any) ~= nil and (task :: any).Spawn ~= nil then
		task.spawn(Callback, ...)
	else
		Callback(...)
	end
end

@native
const function NormalizeSize(Raw: number?): number
	if Raw ~= nil and math.isfinite(Raw) and Raw > 0 then
		return math.clamp(math.round(Raw), 1, 100)
	end
	return DEFAULT_SIZE
end

const function WidthKeyOf(WidthLocal: number?): any
	if WidthLocal == nil or math.isnan(WidthLocal) or WidthLocal < 0 or WidthLocal >= math.huge then
		return "inf"
	end
	return if WidthLocal == 0 then 0 else WidthLocal
end

const function KeyOf(TextLocal: string, OptionsLocal: Options?, TextSize: any): string
	const Opts: Options = OptionsLocal or EMPTY_OPTIONS
	const FontLocal = Opts.Font
	const Face = if FontLocal then `{FontLocal.Family}|{FontLocal.Weight.Name}|{FontLocal.Style.Name}` else "default"
	-- TextService applies this preference itself. It belongs in the key, not in a second size multiplier.
	return `{TextSize}|{Face}|{NormalizeSize(Opts.Size)}|{WidthKeyOf(Opts.Width)}|{Opts.Rich == true}|{TextLocal}`
end

--[[
Estimates `text` bounds synchronously from UTF-8 character count and `options.Size` (wrapping at `options.Width`) before
engine measurement completes.
]]
@native
function TextMeasure.Guess(TextLocal: string, OptionsLocal: Options?): Vector2
	if TextLocal == "" then
		return Vector2.zero
	end
	const Opts: Options = OptionsLocal or EMPTY_OPTIONS
	const Plain = if Opts.Rich == true then (string.gsub(TextLocal, "<[^>]->", "")) else TextLocal
	if Plain == "" then
		return Vector2.zero
	end
	const SizeLocal = NormalizeSize(Opts.Size)
	const Limit = Opts.Width
	const HasLimit = Limit ~= nil and Limit > 0
	const FirstNl = string.find(Plain, "\n", 1, true)
	if FirstNl == nil then
		const WidthLocal = (utf8.len(Plain) or #Plain) * SizeLocal * GUESS_RATIO
		if HasLimit and WidthLocal > (Limit :: number) then
			return Vector2.new(Limit :: number, math.ceil(WidthLocal / (Limit :: number)) * SizeLocal)
		end
		return Vector2.new(WidthLocal, SizeLocal)
	end
	const TextLen = #Plain
	local Widest, Lines = 0, 0
	local Position = 1
	local Nl: number? = FirstNl
	while true do
		const LineEnd = if Nl ~= nil then Nl - 1 else TextLen
		local CharCount = 0
		if LineEnd >= Position then
			const Count = utf8.len(Plain, Position, LineEnd)
			CharCount = if Count ~= nil then Count else (LineEnd - Position + 1)
		end
		local WidthLocal = CharCount * SizeLocal * GUESS_RATIO
		if HasLimit and WidthLocal > (Limit :: number) then
			Lines += math.ceil(WidthLocal / (Limit :: number))
			WidthLocal = Limit :: number
		else
			Lines += 1
		end
		if WidthLocal > Widest then
			Widest = WidthLocal
		end
		if Nl == nil then
			break
		end
		Position = Nl + 1
		Nl = string.find(Plain, "\n", Position, true)
	end
	return Vector2.new(Widest, Lines * SizeLocal)
end

--[[
Returns the cached `Vector2` bounds for `text` and `options` if already measured, or `nil` on cache miss.
]]
function TextMeasure.Peek(TextLocal: string, OptionsLocal: Options?): Vector2?
	return CacheLocal.Get(KeyOf(TextLocal, OptionsLocal, Interfacer.Responsive.TextSize:Peek()))
end

const function CreateBoundsParams(): GetTextBoundsParams
	if ParamsFactoryOverride ~= nil then
		return ParamsFactoryOverride()
	end
	return Instance.new("GetTextBoundsParams")
end

const function ReadBoundsFont(Params: GetTextBoundsParams): Font
	return Params.Font
end

const function ResetBoundsParams(Params: GetTextBoundsParams)
	Params.Text = ""
	if DefaultFont ~= nil then
		Params.Font = DefaultFont
	end
end

const function AcquireParams(): (GetTextBoundsParams?, any)
	const PoolCount = #ParamsPool
	if PoolCount > 0 then
		const Params = ParamsPool[PoolCount]
		ParamsPool[PoolCount] = nil
		return Params, nil
	end
	const Succeeded, Created = pcall(CreateBoundsParams)
	const CreatedVal: any = Created
	if not Succeeded or CreatedVal == nil then
		return nil, Created
	end
	const Params = CreatedVal :: GetTextBoundsParams
	if DefaultFont == nil then
		const OkFont, FontLocal = pcall(ReadBoundsFont, Params)
		if OkFont then
			DefaultFont = FontLocal
		end
	end
	return Params, nil
end

const function ReleaseParams(Params: GetTextBoundsParams, Generation: number)
	if Generation == PoolGeneration and #ParamsPool < MAX_PARAMS_POOL then
		if pcall(ResetBoundsParams, Params) then
			table.insert(ParamsPool, Params)
			return
		end
	end
	pcall(Params.Destroy, Params)
end

const function WarnMeasureFallback(Failure: any)
	if IS_ROBLOX and not WarnedFallback then
		WarnedFallback = true
		warn(
			`[InterfacerPrimitives] TextService:GetTextBoundsAsync failed; falling back to TextMeasure.guess: {Failure}`
		)
	end
end

const function ConfigureBoundsParams(Params: GetTextBoundsParams, TextLocal: string, Opts: Options): TextService
	Params.Text = TextLocal
	Params.Size = NormalizeSize(Opts.Size)
	const RawWidth = Opts.Width
	Params.Width = if RawWidth ~= nil and not math.isnan(RawWidth) and RawWidth >= 0 then RawWidth else math.huge
	Params.RichText = Opts.Rich == true
	if Opts.Font ~= nil then
		Params.Font = Opts.Font
	elseif DefaultFont ~= nil then
		Params.Font = DefaultFont
	end
	return game:GetService("TextService")
end

const function MeasureNow(TextLocal: string, OptionsLocal: Options?): (Vector2, boolean)
	const Opts: Options = OptionsLocal or EMPTY_OPTIONS
	const Params, CreateErr = AcquireParams()
	if Params == nil then
		WarnMeasureFallback(CreateErr)
		return TextMeasure.Guess(TextLocal, OptionsLocal), true
	end
	const Generation = PoolGeneration
	const OkSetup, ServiceOrErr = pcall(ConfigureBoundsParams, Params, TextLocal, Opts)
	if not OkSetup or ServiceOrErr == nil then
		pcall(Params.Destroy, Params)
		WarnMeasureFallback(ServiceOrErr)
		return TextMeasure.Guess(TextLocal, OptionsLocal), true
	end
	const TextService = ServiceOrErr :: TextService
	local Attempt = 0
	while true do
		const Succeeded, Bounds = pcall(TextService.GetTextBoundsAsync, TextService, Params)
		if Succeeded then
			ReleaseParams(Params, Generation)
			return Bounds, false
		end
		Attempt += 1
		const WaitSeconds = RETRY_DELAYS[Attempt]
		if WaitSeconds == nil then
			pcall(Params.Destroy, Params)
			WarnMeasureFallback(Bounds)
			return TextMeasure.Guess(TextLocal, OptionsLocal), true
		end
		-- real time: backs off from the engine's text service, which answers on its own clock.
		if (task :: any) ~= nil and (task :: any).Wait ~= nil then
			task.wait(WaitSeconds)
		else
			Interfacer.Clock.Wait(WaitSeconds)
		end
	end
end

const function BoundsForKey(
	TextLocal: string,
	OptionsLocal: Options?,
	Key: string,
	OnFallback: ((fallback: Vector2) -> ())?
): Vector2
	local CurrentKey = Key
	for _ = 0, MAX_KEY_RETRIES do
		const Known = CacheLocal.Get(CurrentKey)
		if Known ~= nil then
			return Known
		elseif (not IS_ROBLOX and MeasureOverride == nil and ParamsFactoryOverride == nil) or TextLocal == "" then
			const Guessed = TextMeasure.Guess(TextLocal, OptionsLocal)
			CacheLocal.Set(CurrentKey, Guessed)
			return Guessed
		end
		const Result = CacheLocal.Once(CurrentKey, function(): OnceResult?
			local Bounds: Vector2?
			local IsFallback = false
			if MeasureOverride ~= nil then
				Bounds = MeasureOverride(TextLocal, OptionsLocal)
			else
				Bounds, IsFallback = MeasureNow(TextLocal, OptionsLocal)
			end
			if Bounds == nil then
				return nil
			end
			-- The engine preference changed while its yielding measurement ran. Never publish it under the old key.
			if KeyOf(TextLocal, OptionsLocal, Interfacer.Responsive.TextSize:Peek()) ~= CurrentKey then
				return nil
			end
			if not IsFallback then
				CacheLocal.Set(CurrentKey, Bounds)
			end
			return { Bounds = Bounds, FellBack = IsFallback }
		end)
		if Result ~= nil then
			if Result.FellBack and OnFallback ~= nil then
				OnFallback(Result.Bounds)
			end
			return Result.Bounds
		end
		const NextKey = KeyOf(TextLocal, OptionsLocal, Interfacer.Responsive.TextSize:Peek())
		if NextKey == CurrentKey then
			break
		end
		CurrentKey = NextKey
	end
	const Guessed = TextMeasure.Guess(TextLocal, OptionsLocal)
	if OnFallback ~= nil then
		OnFallback(Guessed)
	end
	return Guessed
end

--[[
Returns the measured `Vector2` size of `text` via `TextService:GetTextBoundsAsync` and caches the result.
Yields on the first cache miss for a key in Roblox; returns `TextMeasure.Guess` headless or if `TextService` fails after retries.
]]
function TextMeasure.Bounds(TextLocal: string, OptionsLocal: Options?): Vector2
	const Key = KeyOf(TextLocal, OptionsLocal, Interfacer.Responsive.TextSize:Peek())
	return BoundsForKey(TextLocal, OptionsLocal, Key)
end

--[[
Creates a reactive `Interfacer.Node<Vector2>` holding the size of `text`, re-measuring whenever `text`, `options`, or
`Interfacer.Responsive.TextSize` changes. Starts with the cached size or `TextMeasure.Guess`, and retains the prior measured
size during subsequent re-measurements to avoid layout flicker on changing text.
]]
function TextMeasure.Node(
	TextLocal: Interfacer.Reactive<string>,
	OptionsLocal: Interfacer.Reactive<Options>?
): Interfacer.Node<Vector2>
	const Revision = Interfacer.Signal(0)
	local Last: Vector2? = nil
	local Evaluated = false
	local WatchedKey: string? = nil
	local StopWatch: (() -> ())? = nil
	local SeenKey: string? = nil
	local Destroyed = false
	local CurValue = ""
	local CurOpts: Options? = nil

	const SpecKey = Interfacer.WithOwner(nil, function(): Interfacer.Node<string>
		return Interfacer.Computed(function(): string
			const Value = Interfacer.Read(TextLocal) or ""
			const Opts = Interfacer.Read(OptionsLocal)
			CurValue = Value
			CurOpts = Opts
			return KeyOf(Value, Opts, Interfacer.Responsive.TextSize:Get())
		end)
	end)

	const function Bump()
		if not Destroyed then
			Revision:Update(function(Count)
				return Count + 1
			end)
		end
	end

	const function StopWaiting()
		WatchedKey = nil
		if StopWatch ~= nil then
			const Stop = StopWatch
			StopWatch = nil
			Stop()
		end
	end

	local LastFallbackKey: string? = nil
	local LastFallbackBounds: Vector2? = nil
	local RequestId = 0

	const NodeLocal = Interfacer.Computed(function(): Vector2
		Revision:Get()
		Evaluated = true
		const Key = SpecKey:Get()
		const Known = CacheLocal.Get(Key)
		if Known ~= nil then
			Last = Known
			LastFallbackKey = nil
			LastFallbackBounds = nil
			return Known
		end
		if LastFallbackKey == Key and LastFallbackBounds ~= nil then
			return LastFallbackBounds
		end
		if Last ~= nil and (CurValue == "" or Last.X > 0 or Last.Y > 0) then
			return Last
		end
		return TextMeasure.Guess(CurValue, CurOpts)
	end)

	local SeenEpoch = ClearEpoch:Peek()
	const Watcher = Interfacer.Effect(function()
		if Destroyed then
			return
		end
		const Epoch = ClearEpoch:Get()
		if Epoch ~= SeenEpoch then
			SeenEpoch = Epoch
			LastFallbackKey = nil
			LastFallbackBounds = nil
			if Last ~= nil then
				Last = nil
				Bump()
			end
		end
		const Key = SpecKey:Get()
		if WatchedKey ~= Key then
			StopWaiting()
			WatchedKey = Key
			StopWatch = Interfacer.WithOwner(nil, function(): () -> ()
				return CacheLocal.Watch(Key, Bump)
			end)
		end
		const Known = CacheLocal.Get(Key)
		if Known ~= nil then
			const ShouldBump = (Evaluated and Last ~= Known) or (SeenKey ~= nil and Last ~= nil and Last ~= Known)
			SeenKey = Key
			if ShouldBump then
				Bump()
			end
		else
			SeenKey = Key
			RequestId += 1
			const MyId = RequestId
			const ReqText, ReqOpts = CurValue, CurOpts
			SpawnAsync(function()
				if Destroyed or RequestId ~= MyId then
					return
				end
				BoundsForKey(ReqText, ReqOpts, Key, function(Fallback: Vector2)
					if not Destroyed and RequestId == MyId and WatchedKey == Key then
						Last = nil
						LastFallbackKey = Key
						LastFallbackBounds = Fallback
						Bump()
					end
				end)
			end)
		end
	end)

	NodeLocal:OnDestroy(function()
		Destroyed = true
		RequestId += 1
		Watcher:Destroy()
		SpecKey:Destroy()
		StopWaiting()
		Revision:Destroy()
	end)
	return NodeLocal
end

--[[
Creates a reactive `Interfacer.Node<number>` tracking only the measured pixel width (`X`) of `text`; see `TextMeasure.Node`.
]]
function TextMeasure.Width(
	TextLocal: Interfacer.Reactive<string>,
	OptionsLocal: Interfacer.Reactive<Options>?
): Interfacer.Node<number>
	const Bounds = TextMeasure.Node(TextLocal, OptionsLocal)
	const WidthLocal = Interfacer.Computed(function(): number
		return Bounds:Get().X
	end)
	WidthLocal:OnDestroy(function()
		Bounds:Destroy()
	end)
	return WidthLocal
end

--[[
Creates a reactive `Interfacer.Node<number>` tracking the widest measured pixel width (`X`) across `items` (returns `0` when
empty). Items may be strings (measured with the shared `options`) or `Entry` records with per-item `options`. Shares
one watcher and cache subscription set across the whole list instead of creating a node per item.
]]
function TextMeasure.MaxWidth(
	ItemsLocal: Interfacer.Reactive<{ string } | { Entry }>,
	OptionsLocal: Interfacer.Reactive<Options>?
): Interfacer.Node<number>
	const Revision = Interfacer.Signal(0)
	local Destroyed = false
	local RequestId = 0
	const Watched: { [string]: () -> () } = {}

	const function Bump()
		if not Destroyed then
			Revision:Update(function(Count: number): number
				return Count + 1
			end)
		end
	end

	const function ClearWatches()
		for KLocal, Stop in Watched do
			Watched[KLocal] = nil
			Stop()
		end
	end

	type ResolvedEntry = { Text: string, Key: string, Options: Options? }
	const EntriesNode = Interfacer.WithOwner(nil, function(): Interfacer.Node<{ ResolvedEntry }>
		return Interfacer.Computed(function(): { ResolvedEntry }
			const List = Interfacer.Read(ItemsLocal) :: { any }?
			const SharedOpts: Options? = if OptionsLocal ~= nil then Interfacer.Read(OptionsLocal) else nil
			const Pref = Interfacer.Responsive.TextSize:Get()
			const Out: { ResolvedEntry } = {}
			if List == nil then
				return Out
			end
			const Seen: { [string]: boolean } = {}
			for _, Item in List do
				local TextLocal: string
				local ItemOpts: Options?
				if type(Item) == "string" then
					TextLocal = Item
					ItemOpts = SharedOpts
				else
					TextLocal = Item.Text
					ItemOpts = Item.Options or SharedOpts
				end
				const Key = KeyOf(TextLocal, ItemOpts, Pref)
				if not Seen[Key] then
					Seen[Key] = true
					table.insert(Out, { Text = TextLocal, Key = Key, Options = ItemOpts })
				end
			end
			return Out
		end)
	end)

	const NodeLocal = Interfacer.Computed(function(): number
		Revision:Get()
		ClearEpoch:Get()
		const Entries = EntriesNode:Get()
		local Widest = 0
		for _, EntryLocal in Entries do
			const Known = CacheLocal.Get(EntryLocal.Key)
			const W = if Known ~= nil then Known.X else TextMeasure.Guess(EntryLocal.Text, EntryLocal.Options).X
			if W > Widest then
				Widest = W
			end
		end
		return Widest
	end)

	const Watcher = Interfacer.Effect(function()
		if Destroyed then
			return
		end
		ClearEpoch:Get()
		const Entries = EntriesNode:Get()
		const NextKeys: { [string]: boolean } = {}
		const Missing: { ResolvedEntry } = {}
		for _, EntryLocal in Entries do
			NextKeys[EntryLocal.Key] = true
			if Watched[EntryLocal.Key] == nil then
				Watched[EntryLocal.Key] = Interfacer.WithOwner(nil, function(): () -> ()
					return CacheLocal.Watch(EntryLocal.Key, Bump)
				end)
			end
			if CacheLocal.Get(EntryLocal.Key) == nil then
				table.insert(Missing, EntryLocal)
			end
		end
		for Key, Stop in Watched do
			if not NextKeys[Key] then
				Watched[Key] = nil
				Stop()
			end
		end
		if #Missing > 0 then
			RequestId += 1
			const MyId = RequestId
			for _, EntryLocal in Missing do
				SpawnAsync(function()
					if Destroyed or RequestId ~= MyId then
						return
					end
					BoundsForKey(EntryLocal.Text, EntryLocal.Options, EntryLocal.Key)
				end)
			end
		end
	end)

	NodeLocal:OnDestroy(function()
		Destroyed = true
		RequestId += 1
		Watcher:Destroy()
		EntriesNode:Destroy()
		ClearWatches()
		Revision:Destroy()
	end)
	return NodeLocal
end

--[[
Clears all cached text measurements and destroys pooled `GetTextBoundsParams` instances.
]]
function TextMeasure.Clear()
	WarnedFallback = false
	PoolGeneration += 1
	for Index = #ParamsPool, 1, -1 do
		pcall(ParamsPool[Index].Destroy, ParamsPool[Index])
		ParamsPool[Index] = nil
	end
	CacheLocal.Clear()
	ClearEpoch:Update(function(Count: number): number
		return Count + 1
	end)
end

Testing.Register("TextMeasure", {
	Reset = function()
		MeasureOverride = nil
		ParamsFactoryOverride = nil
		TextMeasure.Clear()
	end,
	SetMeasure = function(Callback: ((text: string, options: Options?) -> Vector2?)?)
		MeasureOverride = Callback
	end,
	SetParamsFactory = function(Callback: (() -> any)?)
		ParamsFactoryOverride = Callback
	end,
})

return table.freeze(TextMeasure)
