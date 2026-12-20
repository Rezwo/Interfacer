--!strict
--!optimize 2
--[[
Roblox datatype schema types, codecs, parsers, formatters, part splitters, flag sets, equality, and defaults.
]]

const CFrameHelpers = require("./CFrame")
const Interfacer = require("../../Core")
const Testing = require("../Testing")

const CFrame = Interfacer.Compat.CFrame
const Color3 = Interfacer.Compat.Color3
const ColorSequence = Interfacer.Compat.ColorSequence
const Enum = Interfacer.Compat.Enum
const Font = Interfacer.Compat.Font
const NumberRange = Interfacer.Compat.NumberRange
const NumberSequence = Interfacer.Compat.NumberSequence
const Rect = Interfacer.Compat.Rect
const TweenInfo = Interfacer.Compat.TweenInfo
const UDim = Interfacer.Compat.UDim
const UDim2 = Interfacer.Compat.UDim2
const Vector2 = Interfacer.Compat.Vector2
const Vector3 = Interfacer.Compat.Vector3

const function ResolveGlobal<T>(NameLocal: string, Fallback: T): T
	const CompatLocal: any = Interfacer.Compat
	if CompatLocal[NameLocal] ~= nil then
		return CompatLocal[NameLocal] :: T
	end
	if game == nil and Testing.Has("Globals") then
		const Seam = Testing.Seam("Globals")
		if Seam[NameLocal] ~= nil then
			return Seam[NameLocal] :: T
		end
	end
	return Fallback
end

const Axes = ResolveGlobal("Axes", Axes)
const BrickColor = ResolveGlobal("BrickColor", BrickColor)
const Content = ResolveGlobal("Content", Content)
const DateTime = ResolveGlobal("DateTime", DateTime)
const Faces = ResolveGlobal("Faces", Faces)
const Path2DControlPoint = ResolveGlobal("Path2DControlPoint", Path2DControlPoint)
const PhysicalProperties = ResolveGlobal("PhysicalProperties", PhysicalProperties)
const Ray = ResolveGlobal("Ray", Ray)
const Region3 = ResolveGlobal("Region3", Region3)
const Region3int16 = ResolveGlobal("Region3int16", Region3int16)
const SecurityCapabilities = ResolveGlobal("SecurityCapabilities", SecurityCapabilities)
const Vector2int16 = ResolveGlobal("Vector2int16", Vector2int16)
const Vector3int16 = ResolveGlobal("Vector3int16", Vector3int16)

--[[
Opaque value accepted and returned by codec formatters, parsers, defaults, and equality checks.
]]
export type Value = unknown
--[[
Asset kind hint (`"image"`, `"audio"`, `"mesh"`, `"animation"`, or `"other"`) attached to asset-backed `ValueType` entries.
]]
export type AssetKind = "image" | "audio" | "mesh" | "animation" | "other"

--[[
Optional schema metadata (enum reference, class constraint, asset kind, numeric bounds, and string/nullability hints) on a `ValueType`.
]]
export type ValueTypeOptions = {
	Enum: (Enum | string)?,
	ClassName: string?,
	Asset: AssetKind?,
	Integer: boolean?,
	Min: number?,
	Max: number?,
	Step: number?,
	Multiline: boolean?,
	MaxLength: number?,
	Optional: boolean?,
	Name: string?,
}

--[[
Schema descriptor for a Roblox datatype or primitive (`kind` plus optional constraints from `ValueTypeOptions`).
]]
export type ValueType = {
	Kind: string,
} & ValueTypeOptions

--[[
Formatting, text parsing, default construction, and equality contract for a single `ValueType` kind `T`.
]]
export type Codec<T> = {
	--[[
	Formats `value` as display text, optionally using `describe` for referenced `Instance` values.
	]]
	Format: (value: T, describe: ((instance: Instance) -> string)?) -> string,
	--[[
	Display label returned by `ValueTypes.Format` when `value` is `nil` (for example `"None"` or `"Default"`).
	]]
	none: string?,
	--[[
	Parses typed `text` into `(true, value)` or `(false, reason)`, using `current` when preserving partial fields.
	]]
	Parse: ((text: string, valueType: ValueType, current: Value) -> (boolean, (T | string)?))?,
	--[[
	Whether the datatype supports direct typed text editing in property inputs.
	]]
	Typed: boolean?,
	--[[
	Returns a default starting value for `valueType`, or `nil` if none applies.
	]]
	Default: ((valueType: ValueType) -> T?)?,
	--[[
	Custom equality predicate (for `NaN`-safe numeric comparisons, `Content`, or composite datatypes).
	]]
	Equal: ((a: T, b: T) -> boolean)?,
}

--[[
Numeric validation constraints (`integer`, `min`, `max`) shared by number codecs and `Parts<T>` descriptors.
]]
export type Bounds = { read Integer: boolean?, read Min: number?, read Max: number? }

--[[
Component splitter and joiner for multi-number datatypes (`Vector3`, `UDim2`, `Rect`, `Ray`, `Region3`).
]]
export type Parts<T> = {
	--[[
	Number of numeric components returned by `split` and expected by `join`.
	]]
	Count: number,
	--[[
	Numeric range and integer constraints enforced across components.
	]]
	Bounds: Bounds?,
	--[[
	Extracts the numeric components of `value` in order.
	]]
	Split: (value: T) -> { number },
	--[[
	Reconstructs a `T` from `parts` in the order produced by `split`.
	]]
	Join: (parts: { number }) -> T,
}

--- @ignore
type Numeric<T> = Parts<T> & {
	Format: ((value: T) -> string)?,
	Parse: (((text: string, valueType: ValueType) -> (boolean, (T | string)?)) | false)?,
	Default: (() -> T)?,
}

--[[
Bitmask and flag-set inspection and construction contract for `Faces`, `Axes`, and `SecurityCapabilities`.
]]
export type Flags<T> = {
	--[[
	Returns the ordered list of flag names supported by `T`.
	]]
	Names: () -> { string },
	--[[
	Returns whether `value` has the named flag set.
	]]
	Holds: (value: T, name: string) -> boolean,
	--[[
	Constructs a `T` value with only `names` enabled.
	]]
	Make: (names: { string }) -> T,
}

const INT16 = 32768
const INT32 = 2 ^ 31
const INT32_MAX = INT32 - 1
const INT53 = 2 ^ 53
const FLOAT32_MAX = 3.4028234663852886e38
const INT16_BOUNDS: Bounds = table.freeze({ Integer = true, Min = -INT16, Max = INT16 - 1 })
const FLOAT32_BOUNDS: Bounds = { Min = -FLOAT32_MAX, Max = FLOAT32_MAX }
table.freeze(FLOAT32_BOUNDS)

const DEFAULT_AVAILABLE: { [string]: boolean } = table.freeze({
	Axes = (Axes :: any) ~= nil and (Enum :: any) ~= nil,
	BrickColor = (BrickColor :: any) ~= nil,
	CFrame = (CFrame :: any) ~= nil and (Vector3 :: any) ~= nil,
	Color3 = (Color3 :: any) ~= nil,
	ColorSequence = (ColorSequence :: any) ~= nil and (Color3 :: any) ~= nil,
	Content = (Content :: any) ~= nil,
	DateTime = (DateTime :: any) ~= nil,
	EnumItem = (Enum :: any) ~= nil,
	Faces = (Faces :: any) ~= nil and (Enum :: any) ~= nil,
	Font = (Font :: any) ~= nil and (Enum :: any) ~= nil,
	NumberRange = (NumberRange :: any) ~= nil,
	NumberSequence = (NumberSequence :: any) ~= nil,
	Path2DControlPoint = (Path2DControlPoint :: any) ~= nil and (UDim2 :: any) ~= nil,
	PhysicalProperties = (PhysicalProperties :: any) ~= nil and (Enum :: any) ~= nil,
	Ray = (Ray :: any) ~= nil and (Vector3 :: any) ~= nil,
	Rect = (Rect :: any) ~= nil,
	Region3 = (Region3 :: any) ~= nil and (Vector3 :: any) ~= nil,
	Region3int16 = (Region3int16 :: any) ~= nil and (Vector3int16 :: any) ~= nil,
	SecurityCapabilities = (SecurityCapabilities :: any) ~= nil and (Enum :: any) ~= nil,
	TweenInfo = (TweenInfo :: any) ~= nil,
	UDim = (UDim :: any) ~= nil,
	UDim2 = (UDim2 :: any) ~= nil,
	Vector2 = (Vector2 :: any) ~= nil,
	Vector2int16 = (Vector2int16 :: any) ~= nil,
	Vector3 = (Vector3 :: any) ~= nil,
	Vector3int16 = (Vector3int16 :: any) ~= nil,
} :: { [string]: boolean })
const AvailableOverrides: { [string]: boolean } = {}

const ATTRIBUTE_KINDS = table.freeze({
	"string",
	"boolean",
	"number",
	"UDim",
	"UDim2",
	"BrickColor",
	"Color3",
	"Vector2",
	"Vector3",
	"CFrame",
	"NumberSequence",
	"ColorSequence",
	"NumberRange",
	"Rect",
	"Font",
	"EnumItem",
	"TweenInfo",
})

const ALIASES: { [string]: ValueType } = {
	bool = { Kind = "boolean" },
	boolean = { Kind = "boolean" },
	string = { Kind = "string" },
	int = { Kind = "number", Integer = true, Min = -INT32, Max = INT32 - 1 },
	int64 = { Kind = "number", Integer = true, Min = -INT53, Max = INT53 },
	float = { Kind = "number" },
	double = { Kind = "number" },
	number = { Kind = "number" },
	OptionalCoordinateFrame = { Kind = "CFrame", Optional = true },
	Object = { Kind = "Instance", Optional = true },
	Instance = { Kind = "Instance", Optional = true },
	Enum = { Kind = "EnumItem" },
	EnumItem = { Kind = "EnumItem" },
}

const function Trim(Text: string): string
	return string.match(Text, "^%s*(.-)%s*$") :: string
end

const function SameNumber(A: number, BLocal: number): boolean
	return A == BLocal or (math.isnan(A) and math.isnan(BLocal))
end

const function SameColor3(A: Color3, BLocal: Color3): boolean
	return SameNumber(A.R, BLocal.R) and SameNumber(A.G, BLocal.G) and SameNumber(A.B, BLocal.B)
end

const function WithinFloat32(ValuesLocal: { number }): boolean
	for _, ValueLocal in ValuesLocal do
		if math.abs(ValueLocal) > FLOAT32_MAX then
			return false
		end
	end
	return true
end

const Codecs = {}

--[[
Ordered list of Roblox datatype kind names supported for Instance attributes.
]]
Codecs.ATTRIBUTE_KINDS = ATTRIBUTE_KINDS

--[[
Returns whether Roblox datatype constructors for `kind` are available in the current runtime (honoring test overrides).
]]
function Codecs.IsAvailable(Kind: string): boolean
	const Override = AvailableOverrides[Kind]
	if Override ~= nil then
		return Override
	end
	const Flag = DEFAULT_AVAILABLE[Kind]
	return Flag == nil or Flag == true
end

--[[
Returns the runtime datatype tag of `value` via `Interfacer.Compat.Typeof`.
]]
function Codecs.TypeTag(ValueLocal: Value): string
	return Interfacer.Compat.TypeOf(ValueLocal)
end

--[[
Builds a `ValueType` from a Roblox engine or script type name (`"float"`, `"int"`, `"bool"`, `"Vector3"`, `"Content"`),
applying any overrides in `extra` and preserving alias `name` when normalized.
]]
function Codecs.TypeFor(NameLocal: string, Extra: ValueTypeOptions?): ValueType
	const Base = ALIASES[NameLocal]
	const Out: ValueType = if Base ~= nil then table.clone(Base) else { Kind = NameLocal }
	if Base ~= nil and NameLocal ~= Out.Kind then
		Out.Name = NameLocal
	end
	if Extra ~= nil then
		for Key, ValueLocal in Extra :: { [string]: unknown } do
			(Out :: any)[Key] = ValueLocal
		end
	end
	return Out
end

const function ReadEnum(NameLocal: string): Enum?
	return (Enum :: any)[NameLocal]
end

const function CallGetEnumItems(EnumLocal: Enum): { EnumItem }
	return EnumLocal:GetEnumItems()
end

--[[
Infers a `ValueType` from a runtime value (`typeTag`, attaching `enum` for `EnumItem`).
]]
function Codecs.TypeOf(ValueLocal: Value): ValueType
	const Tag = Codecs.TypeTag(ValueLocal)
	if Tag == "EnumItem" then
		return { Kind = "EnumItem", Enum = (ValueLocal :: EnumItem).EnumType }
	end
	return { Kind = Tag }
end

--[[
Resolves an `EnumItem` `ValueType`'s `Enum` from an `Enum` reference or string name, returning `nil` if unknown.
]]
function Codecs.EnumOf(ValueTypeLocal: ValueType): Enum?
	const EnumLocal = ValueTypeLocal.Enum
	if type(EnumLocal) == "string" then
		const Succeeded, Found = pcall(ReadEnum, EnumLocal)
		return if Succeeded then Found else nil
	end
	return EnumLocal
end

--[[
Returns an `Enum`'s items via `GetEnumItems()`, or `{}` when `enum` is `nil` or invalid.
]]
function Codecs.ItemsOf(EnumLocal: Enum?): { EnumItem }
	if EnumLocal == nil then
		return {}
	end
	const Succeeded, Items = pcall(CallGetEnumItems, EnumLocal)
	return if Succeeded then Items else {}
end

--[[
Formats a number cleanly, handling `0`/`-0`, `nan`/`inf`/`-inf`, `>= 1e15` scientific notation, small magnitudes (`< 0.001`),
and integers. Errors when `value` is not a number.
]]
@native
function Codecs.Number(ValueLocal: number): string
	if type(ValueLocal) ~= "number" then
		error("Expected a number", 2)
	end
	if ValueLocal == 0 then
		return "0"
	elseif math.isnan(ValueLocal) then
		return "nan"
	elseif ValueLocal == math.huge then
		return "inf"
	elseif ValueLocal == -math.huge then
		return "-inf"
	elseif math.abs(ValueLocal) >= 1e15 then
		return string.format("%.6g", ValueLocal)
	elseif math.abs(ValueLocal) < 0.001 then
		return string.format("%.3g", ValueLocal)
	elseif ValueLocal == math.floor(ValueLocal) then
		return string.format("%d", ValueLocal)
	end
	const Text = string.format("%.3f", ValueLocal)
	local Last = #Text
	while Last > 1 and string.byte(Text, Last) == 48 do
		Last -= 1
	end
	if Last > 1 and string.byte(Text, Last) == 46 then
		Last -= 1
	end
	return if Last == #Text then Text else string.sub(Text, 1, Last)
end

const function FormatList(ValuesLocal: { number }): string
	const Out = table.create(#ValuesLocal)
	for Index, ValueLocal in ValuesLocal do
		Out[Index] = Codecs.Number(ValueLocal)
	end
	return table.concat(Out, ", ")
end

const function FormatVector3(ValueLocal: Vector3 | Vector3int16): string
	return `{Codecs.Number(ValueLocal.X)}, {Codecs.Number(ValueLocal.Y)}, {Codecs.Number(ValueLocal.Z)}`
end

const function FormatUDim2(ValueLocal: UDim2): string
	const XLocal = ValueLocal.X
	const YLocal = ValueLocal.Y
	return `\{{Codecs.Number(XLocal.Scale)}, {Codecs.Number(XLocal.Offset)}}, \{{Codecs.Number(YLocal.Scale)}, {Codecs.Number(
		YLocal.Offset
	)}}`
end

const function Vector3Parts(ValueLocal: Vector3 | Vector3int16): { number }
	return { ValueLocal.X, ValueLocal.Y, ValueLocal.Z }
end

--[[
Parses finite numbers from `text` separated by commas, whitespace, brackets, or semicolons.
Returns `nil` if any token fails `tonumber` or is non-finite.
]]
function Codecs.Numbers(Text: string): { number }?
	const Out: { number } = {}
	for Token in string.gmatch(Text, "[^,%s{}%[%]();]+") do
		const ValueLocal = tonumber(Token)
		if ValueLocal == nil or not math.isfinite(ValueLocal) then
			return nil
		end
		table.insert(Out, ValueLocal)
	end
	return Out
end

--[[
Parses `text` for exactly `count` finite numbers satisfying optional `options` (`integer`, `min`, `max`),
returning `(numbers, nil)` or `(nil, reason)`.
]]
function Codecs.Exactly(Text: string, Count: number, Options: Bounds?): ({ number }?, string?)
	const Found = Codecs.Numbers(Text)
	if Found == nil or #Found ~= Count then
		return nil, `Expected {Count} finite number{if Count == 1 then "" else "s"}`
	end
	const Opts: Bounds = Options or {}
	const Low: number = Opts.Min or -math.huge
	const High: number = Opts.Max or math.huge
	for _, ValueLocal in Found do
		if Opts.Integer == true and ValueLocal ~= math.floor(ValueLocal) then
			return nil, "Expected whole numbers"
		end
		if ValueLocal < Low or ValueLocal > High then
			return nil, `Values must be between {Codecs.Number(Low)} and {Codecs.Number(High)}`
		end
	end
	return Found, nil
end

--[[
Parses a `#RRGGBB` hex string or three `0..255` RGB channels into a `Color3`, returning `nil` on invalid input.
]]
function Codecs.Color(Text: string): Color3?
	if (Color3 :: any) == nil then
		return nil
	end
	const Hex = string.match(Trim(Text), "^#?(%x%x%x%x%x%x)$")
	if Hex ~= nil then
		return Color3.fromRGB(
			tonumber(string.sub(Hex, 1, 2), 16) :: number,
			tonumber(string.sub(Hex, 3, 4), 16) :: number,
			tonumber(string.sub(Hex, 5, 6), 16) :: number
		)
	end
	const Channels = Codecs.Exactly(Text, 3, { Min = 0, Max = 255 })
	return if Channels ~= nil then Color3.fromRGB(Channels[1], Channels[2], Channels[3]) else nil
end

--[[
Formats a `Font` into a readable `"Family, Weight Style"` label, omitting `"Regular"` weight and `"Normal"` style.
]]
function Codecs.FontName(FontLocal: Font): string
	const FamilyLocal = tostring(FontLocal.Family)
	const NameLocal = string.match(FamilyLocal, "([^/]+)%.json$") or FamilyLocal
	const WeightLocal: EnumItem? = FontLocal.Weight
	const StyleLocal: EnumItem? = FontLocal.Style
	const Extra: { string } = {}
	const WeightName = if WeightLocal ~= nil then WeightLocal.Name else "Regular"
	const StyleName = if StyleLocal ~= nil then StyleLocal.Name else "Normal"
	if WeightName ~= "Regular" then
		table.insert(Extra, WeightName)
	end
	if StyleName ~= "Normal" then
		table.insert(Extra, StyleName)
	end
	return if #Extra > 0 then `{NameLocal}, {table.concat(Extra, " ")}` else NameLocal
end

--[[
Coerces `value` to a `Font`, falling back to `Enum.Font.SourceSans` when `value` is not a `Font`.
]]
function Codecs.FontOf(ValueLocal: Value): Font
	if Codecs.TypeTag(ValueLocal) == "Font" then
		return ValueLocal :: Font
	end
	if (Font :: any) == nil or (Enum :: any) == nil then
		error("Datatype unavailable outside Roblox", 2)
	end
	return Font.fromEnum(Enum.Font.SourceSans)
end

--[[
Normalizes digits, `rbx*://` URIs, or Roblox catalog URLs into a content URI (`""` for blank input), or `nil` if invalid.
]]
function Codecs.AssetUri(Text: string): string?
	const Clean = Trim(Text)
	if Clean == "" then
		return ""
	elseif string.match(Clean, "^%d+$") then
		return `rbxassetid://{Clean}`
	elseif string.match(Clean, "^rbx%a*://.+") then
		return Clean
	end
	const Id = string.match(Clean, "[?&]id=(%d+)")
		or string.match(Clean, "/(%d+)[/?#]")
		or string.match(Clean, "/(%d+)$")
	return if Id ~= nil then `rbxassetid://{Id}` else nil
end

--[[
Converts a normalized URI string to a `Content` (`Content.none` when empty). Errors outside Roblox when `Content` is unavailable.
]]
function Codecs.Content(UriLocal: string): Content
	if (Content :: any) == nil then
		error("Datatype unavailable outside Roblox", 2)
	end
	return if UriLocal == "" then Content.none else Content.fromUri(UriLocal)
end

--[[
Returns `start` when it is already a `PhysicalProperties` value, or default `Plastic` `PhysicalProperties`.
Errors outside Roblox when `PhysicalProperties` is unavailable.
]]
function Codecs.PhysicsStart(Start: Value): PhysicalProperties
	if Codecs.TypeTag(Start) == "PhysicalProperties" then
		return Start :: PhysicalProperties
	end
	if (PhysicalProperties :: any) == nil then
		error("Datatype unavailable outside Roblox", 2)
	end
	return PhysicalProperties.new(Enum.Material.Plastic)
end

const CodecsLocal: { [string]: Codec<Value> } = {}
const PartsLocal: { [string]: Parts<Value> } = {}
const FlagsLocal: { [string]: Flags<Value> } = {}

const function RegisterCodec<T>(Kind: string, CodecLocal: Codec<T>)
	CodecsLocal[Kind] = CodecLocal :: any
end

const function NumbersParse<T>(Count: number, BoundsLocal: Bounds?, Make: (found: { number }) -> T)
	return function(Text: string): (boolean, (T | string)?)
		const Found, Why = Codecs.Exactly(Text, Count, BoundsLocal)
		if Found == nil then
			return false, Why
		end
		return true, Make(Found)
	end
end

const function RegisterNumeric<T>(Kind: string, Shape: Numeric<T>)
	PartsLocal[Kind] = Shape :: any
	const CustomFormat, CustomParse, CustomDefault = Shape.Format, Shape.Parse, Shape.Default
	const TypedParse = if CustomParse then CustomParse else NumbersParse(Shape.Count, Shape.Bounds, Shape.Join)
	RegisterCodec(Kind, {
		Format = function(ValueLocal: T): string
			return if CustomFormat then CustomFormat(ValueLocal) else FormatList(Shape.Split(ValueLocal))
		end,
		Typed = CustomParse ~= false,
		Parse = if CustomParse == false
			then nil
			else function(Text: string, ValueTypeLocal: ValueType): (boolean, (T | string)?)
				return TypedParse(Text, ValueTypeLocal)
			end,
		Default = if CustomDefault
			then function(): T
				return CustomDefault()
			end
			else nil,
		Equal = function(A: T, BLocal: T): boolean
			const Pa, Pb = Shape.Split(A), Shape.Split(BLocal)
			for Index = 1, #Pa do
				if not SameNumber(Pa[Index], Pb[Index]) then
					return false
				end
			end
			return true
		end,
	})
end

const function NamedFlags(Text: string, Names: { string }): ({ string }?, string?)
	const Picked: { string } = {}
	const Clean = Trim(Text)
	if Clean == "" or string.lower(Clean) == "none" then
		return Picked, nil
	end
	for Token in string.gmatch(Clean, "[^,%s]+") do
		local Found: string? = nil
		for _, NameLocal in Names do
			if string.lower(NameLocal) == string.lower(Token) then
				Found = NameLocal
				break
			end
		end
		if Found == nil then
			return nil, `Unknown flag '{Token}'`
		end
		table.insert(Picked, Found)
	end
	return Picked, nil
end

const function RegisterFlags<T>(Kind: string, Def: Flags<T>)
	FlagsLocal[Kind] = Def :: any
	RegisterCodec(Kind, {
		Format = function(ValueLocal: T): string
			const Held = {}
			for _, NameLocal in Def.Names() do
				if Def.Holds(ValueLocal, NameLocal) then
					table.insert(Held, NameLocal)
				end
			end
			return if #Held == 0 then "None" else table.concat(Held, ", ")
		end,
		Typed = true,
		Parse = function(Text: string): (boolean, (T | string)?)
			const Picked, Why = NamedFlags(Text, Def.Names())
			if Picked == nil then
				return false, Why
			end
			return true, Def.Make(Picked)
		end,
		Default = function(): T
			return Def.Make({})
		end,
		Equal = function(A: T, BLocal: T): boolean
			for _, NameLocal in Def.Names() do
				if Def.Holds(A, NameLocal) ~= Def.Holds(BLocal, NameLocal) then
					return false
				end
			end
			return true
		end,
	})
end

-- Scalars and flag sets --------------------------------------------------------------------------------------------

RegisterCodec("boolean", {
	Format = function(ValueLocal: boolean): string
		if type(ValueLocal) ~= "boolean" then
			error("Expected a boolean", 2)
		end
		return if ValueLocal then "true" else "false"
	end,
	Parse = function(Text: string): (boolean, (boolean | string)?)
		const Lower = string.lower(Trim(Text))
		if Lower == "true" or Lower == "yes" or Lower == "on" or Lower == "1" then
			return true, true
		elseif Lower == "false" or Lower == "no" or Lower == "off" or Lower == "0" then
			return true, false
		end
		return false, "Expected boolean value"
	end,
	Default = function(): boolean
		return false
	end,
})

RegisterCodec("string", {
	Format = function(ValueLocal: string): string
		return ValueLocal
	end,
	Typed = true,
	Parse = function(Text: string, ValueTypeLocal: ValueType): (boolean, (string | string)?)
		const Limit = ValueTypeLocal.MaxLength
		if Limit ~= nil and #Text > Limit then
			return false, `String exceeds {Limit} character limit`
		end
		return true, Text
	end,
	Default = function(): string
		return ""
	end,
})

RegisterCodec("number", {
	Format = Codecs.Number,
	Typed = true,
	Parse = function(Text: string, ValueTypeLocal: ValueType): (boolean, (number | string)?)
		const ValueLocal = tonumber(Trim(Text))
		if ValueLocal == nil or not math.isfinite(ValueLocal) then
			return false, "Expected a finite number"
		elseif ValueTypeLocal.Integer and ValueLocal ~= math.floor(ValueLocal) then
			return false, "Expected a whole number"
		elseif ValueTypeLocal.Name == "float" and math.abs(ValueLocal) > FLOAT32_MAX then
			return false, "Value exceeds 32-bit float range"
		elseif ValueTypeLocal.Min ~= nil and ValueLocal < ValueTypeLocal.Min then
			return false, `Value must be at least {Codecs.Number(ValueTypeLocal.Min)}`
		elseif ValueTypeLocal.Max ~= nil and ValueLocal > ValueTypeLocal.Max then
			return false, `Value must be at most {Codecs.Number(ValueTypeLocal.Max)}`
		end
		return true, ValueLocal
	end,
	Default = function(ValueTypeLocal: ValueType): number
		local ValueLocal = 0
		if ValueTypeLocal.Min ~= nil and ValueLocal < ValueTypeLocal.Min then
			ValueLocal = ValueTypeLocal.Min
		end
		if ValueTypeLocal.Max ~= nil and ValueLocal > ValueTypeLocal.Max then
			ValueLocal = ValueTypeLocal.Max
		end
		return ValueLocal
	end,
	Equal = SameNumber,
})

RegisterCodec("EnumItem", {
	Format = function(ValueLocal: EnumItem): string
		return ValueLocal.Name
	end,
	Parse = function(Text: string, ValueTypeLocal: ValueType): (boolean, (EnumItem | string)?)
		const Wanted = string.lower(Trim(Text))
		const NumberLocal = tonumber(Wanted)
		for _, Item in Codecs.ItemsOf(Codecs.EnumOf(ValueTypeLocal)) do
			if string.lower(Item.Name) == Wanted or Item.Value == NumberLocal then
				return true, Item
			end
		end
		return false, "Unknown enum item"
	end,
	Default = function(ValueTypeLocal: ValueType): EnumItem?
		return Codecs.ItemsOf(Codecs.EnumOf(ValueTypeLocal))[1]
	end,
})

const function ItemsNamed(EnumLocal: Enum, Names: { string }): { any }
	const Items: { any } = {}
	const FromNameLocal: ((any, string) -> any)? = (EnumLocal :: any).FromName
	if FromNameLocal == nil then
		return Items
	end
	for _, NameLocal in Names do
		if type(NameLocal) ~= "string" then
			continue
		end
		const Succeeded, Item = pcall(FromNameLocal, EnumLocal, NameLocal)
		if Succeeded and Item ~= nil then
			table.insert(Items, Item)
		end
	end
	return Items
end

local CachedCapNames: { string }? = nil
local CachedCapByName: { [string]: any }? = nil

const function EnsureCapabilities(): ({ string }, { [string]: any })
	if CachedCapNames ~= nil and CachedCapByName ~= nil then
		return CachedCapNames, CachedCapByName
	end
	const Succeeded, Items = pcall(function(): { Enum.SecurityCapability }
		return Enum.SecurityCapability:GetEnumItems()
	end)
	const Names: { string } = {}
	const ByName: { [string]: any } = {}
	if Succeeded and type(Items) == "table" then
		for _, Item in Items do
			table.insert(Names, Item.Name)
			ByName[Item.Name] = Item
		end
	end
	table.sort(Names)
	table.freeze(Names)
	table.freeze(ByName)
	CachedCapNames = Names
	CachedCapByName = ByName
	return Names, ByName
end

const function CapabilityNames(): { string }
	const Names = EnsureCapabilities()
	return Names
end

const function CapabilityContains(ValueLocal: any, Capability: any): boolean
	return ValueLocal:Contains(Capability) == true
end

const FACES = table.freeze({ "Right", "Top", "Back", "Left", "Bottom", "Front" })
const AXES = table.freeze({ "X", "Y", "Z" })

RegisterFlags("Faces", {
	Names = function(): { string }
		return FACES
	end,
	Holds = function(ValueLocal: Faces, NameLocal: string): boolean
		return (ValueLocal :: any)[NameLocal] == true
	end,
	Make = function(Names: { string }): Faces
		return Faces.new(table.unpack(ItemsNamed(Enum.NormalId, Names)))
	end,
})

RegisterFlags("Axes", {
	Names = function(): { string }
		return AXES
	end,
	Holds = function(ValueLocal: Axes, NameLocal: string): boolean
		return (ValueLocal :: any)[NameLocal] == true
	end,
	Make = function(Names: { string }): Axes
		return Axes.new(table.unpack(ItemsNamed(Enum.Axis, Names)))
	end,
})

RegisterFlags("SecurityCapabilities", {
	Names = CapabilityNames,
	Holds = function(ValueLocal: SecurityCapabilities, NameLocal: string): boolean
		const _, ByName = EnsureCapabilities()
		const Capability = ByName[NameLocal]
		if Capability == nil then
			return false
		end
		const Succeeded, ContainsLocal = pcall(CapabilityContains, ValueLocal, Capability)
		return Succeeded and ContainsLocal == true
	end,
	Make = function(Names: { string }): SecurityCapabilities
		const _, ByName = EnsureCapabilities()
		const Items: { any } = {}
		for _, NameLocal in Names do
			const Cap = ByName[NameLocal]
			if Cap ~= nil then
				table.insert(Items, Cap)
			end
		end
		return SecurityCapabilities.new(table.unpack(Items))
	end,
})

-- Spatial and coordinates ------------------------------------------------------------------------------------------

RegisterNumeric("Vector2", {
	Count = 2,
	Bounds = FLOAT32_BOUNDS,
	Split = function(ValueLocal: Vector2): { number }
		return { ValueLocal.X, ValueLocal.Y }
	end,
	Join = function(N: { number }): Vector2
		return Vector2.new(N[1], N[2])
	end,
	Default = function(): Vector2
		return Vector2.zero
	end,
})

RegisterNumeric("Vector3", {
	Count = 3,
	Bounds = FLOAT32_BOUNDS,
	Split = Vector3Parts,
	Join = function(N: { number }): Vector3
		return Vector3.new(N[1], N[2], N[3])
	end,
	Default = function(): Vector3
		return Vector3.zero
	end,
})

RegisterNumeric("Vector2int16", {
	Count = 2,
	Bounds = INT16_BOUNDS,
	Split = function(ValueLocal: Vector2int16): { number }
		return { ValueLocal.X, ValueLocal.Y }
	end,
	Join = function(N: { number }): Vector2int16
		return Vector2int16.new(N[1], N[2])
	end,
	Default = function(): Vector2int16
		return Vector2int16.new(0, 0)
	end,
})

RegisterNumeric("Vector3int16", {
	Count = 3,
	Bounds = INT16_BOUNDS,
	Split = Vector3Parts,
	Join = function(N: { number }): Vector3int16
		return Vector3int16.new(N[1], N[2], N[3])
	end,
	Default = function(): Vector3int16
		return Vector3int16.new(0, 0, 0)
	end,
})

RegisterCodec("CFrame", {
	Format = function(ValueLocal: CFrame): string
		return FormatVector3(ValueLocal.Position)
	end,
	Typed = true,
	Parse = function(Text: string, ValueTypeLocal: ValueType, Current: Value): (boolean, (CFrame | string)?)
		if Trim(Text) == "" and ValueTypeLocal.Optional then
			return true, nil
		end
		const Found = Codecs.Numbers(Text)
		if Found ~= nil and (#Found == 3 or #Found == 12) and not WithinFloat32(Found) then
			return false, "Values exceed 32-bit float range"
		end
		if Found ~= nil and #Found == 3 then
			const Base = if Codecs.TypeTag(Current) == "CFrame" and CFrameHelpers.IsFinite(Current :: CFrame)
				then Current :: CFrame
				else CFrame.identity
			const NextFrame = CFrameHelpers.WithPosition(Base, Vector3.new(Found[1], Found[2], Found[3]))
			if NextFrame == nil then
				return false, "Expected finite position coordinates"
			end
			return true, NextFrame
		elseif Found ~= nil and #Found == 12 then
			const Pos = Vector3.new(Found[1], Found[2], Found[3])
			const RightLocal = Vector3.new(Found[4], Found[7], Found[10])
			const Up = Vector3.new(Found[5], Found[8], Found[11])
			const NextFrame = CFrameHelpers.Orthonormalize(Pos, RightLocal, Up)
			if NextFrame == nil then
				return false, "Basis vectors must be non-zero and non-parallel"
			end
			return true, NextFrame
		end
		return false, "Expected 3 position values or 12 matrix components"
	end,
	Default = function(): CFrame
		return CFrame.identity
	end,
	Equal = function(A: CFrame, BLocal: CFrame): boolean
		const Ca = { A:GetComponents() }
		const CallbackFunction = { BLocal:GetComponents() }
		for Index = 1, 12 do
			if not SameNumber(Ca[Index], CallbackFunction[Index]) then
				return false
			end
		end
		return true
	end,
})

const function ClampOffset(ValueLocal: number): number
	return math.clamp(math.round(ValueLocal), -INT32_MAX, INT32_MAX)
end

const function WithinInt32Offset(ValueLocal: number): boolean
	return ValueLocal >= -INT32_MAX and ValueLocal <= INT32_MAX
end

RegisterNumeric("UDim", {
	Count = 2,
	Bounds = FLOAT32_BOUNDS,
	Split = function(ValueLocal: UDim): { number }
		return { ValueLocal.Scale, ValueLocal.Offset }
	end,
	Join = function(N: { number }): UDim
		return UDim.new(N[1], ClampOffset(N[2]))
	end,
	Parse = function(Text: string): (boolean, (UDim | string)?)
		const Found, Why = Codecs.Exactly(Text, 2, FLOAT32_BOUNDS)
		if Found == nil then
			return false, Why
		elseif not WithinInt32Offset(Found[2]) then
			return false, `Offset must be between {-INT32_MAX} and {INT32_MAX}`
		end
		return true, UDim.new(Found[1], math.round(Found[2]))
	end,
	Default = function(): UDim
		return UDim.new(0, 0)
	end,
})

RegisterNumeric("UDim2", {
	Count = 4,
	Bounds = FLOAT32_BOUNDS,
	Format = FormatUDim2,
	Split = function(ValueLocal: UDim2): { number }
		return { ValueLocal.X.Scale, ValueLocal.X.Offset, ValueLocal.Y.Scale, ValueLocal.Y.Offset }
	end,
	Join = function(N: { number }): UDim2
		return UDim2.new(N[1], ClampOffset(N[2]), N[3], ClampOffset(N[4]))
	end,
	Parse = function(Text: string): (boolean, (UDim2 | string)?)
		const Found, Why = Codecs.Exactly(Text, 4, FLOAT32_BOUNDS)
		if Found == nil then
			return false, Why
		elseif not WithinInt32Offset(Found[2]) or not WithinInt32Offset(Found[4]) then
			return false, `Offset must be between {-INT32_MAX} and {INT32_MAX}`
		end
		return true, UDim2.new(Found[1], math.round(Found[2]), Found[3], math.round(Found[4]))
	end,
	Default = function(): UDim2
		return UDim2.new(0, 0, 0, 0)
	end,
})

RegisterNumeric("Rect", {
	Count = 4,
	Bounds = FLOAT32_BOUNDS,
	Split = function(ValueLocal: Rect): { number }
		return { ValueLocal.Min.X, ValueLocal.Min.Y, ValueLocal.Max.X, ValueLocal.Max.Y }
	end,
	Join = function(N: { number }): Rect
		return Rect.new(N[1], N[2], N[3], N[4])
	end,
	Default = function(): Rect
		return Rect.new(0, 0, 0, 0)
	end,
})

RegisterNumeric("Path2DControlPoint", {
	Count = 12,
	Bounds = FLOAT32_BOUNDS,
	Format = function(ValueLocal: Path2DControlPoint): string
		return FormatUDim2(ValueLocal.Position)
	end,
	Split = function(ValueLocal: Path2DControlPoint): { number }
		const Out = {}
		for _, Part in { ValueLocal.Position, ValueLocal.LeftTangent, ValueLocal.RightTangent } do
			table.insert(Out, Part.X.Scale)
			table.insert(Out, Part.X.Offset)
			table.insert(Out, Part.Y.Scale)
			table.insert(Out, Part.Y.Offset)
		end
		return Out
	end,
	Join = function(N: { number }): Path2DControlPoint
		const function At(First: number): UDim2
			return UDim2.new(N[First], ClampOffset(N[First + 1]), N[First + 2], ClampOffset(N[First + 3]))
		end
		return Path2DControlPoint.new(At(1), At(5), At(9))
	end,
	Parse = false,
})

RegisterNumeric("Ray", {
	Count = 6,
	Bounds = FLOAT32_BOUNDS,
	Split = function(ValueLocal: Ray): { number }
		const O, D = ValueLocal.Origin, ValueLocal.Direction
		return { O.X, O.Y, O.Z, D.X, D.Y, D.Z }
	end,
	Join = function(N: { number }): Ray
		return Ray.new(Vector3.new(N[1], N[2], N[3]), Vector3.new(N[4], N[5], N[6]))
	end,
	Format = function(ValueLocal: Ray): string
		return `{FormatVector3(ValueLocal.Origin)}; {FormatVector3(ValueLocal.Direction)}`
	end,
	Default = function(): Ray
		return Ray.new(Vector3.zero, Vector3.new(0, 0, -1))
	end,
})

RegisterNumeric("Region3", {
	Count = 6,
	Bounds = FLOAT32_BOUNDS,
	Format = function(ValueLocal: Region3): string
		const Center, SizeLocal = ValueLocal.CFrame.Position, ValueLocal.Size
		return `{FormatVector3(Center - SizeLocal / 2)}; {FormatVector3(Center + SizeLocal / 2)}`
	end,
	Split = function(ValueLocal: Region3): { number }
		const Center, SizeLocal = ValueLocal.CFrame.Position, ValueLocal.Size
		const Low, High = Center - SizeLocal / 2, Center + SizeLocal / 2
		return { Low.X, Low.Y, Low.Z, High.X, High.Y, High.Z }
	end,
	Join = function(N: { number }): Region3
		const A, BLocal = Vector3.new(N[1], N[2], N[3]), Vector3.new(N[4], N[5], N[6])
		return Region3.new(A:Min(BLocal), A:Max(BLocal))
	end,
})

RegisterNumeric("Region3int16", {
	Count = 6,
	Bounds = INT16_BOUNDS,
	Format = function(ValueLocal: Region3int16): string
		return `{FormatVector3(ValueLocal.Min)}; {FormatVector3(ValueLocal.Max)}`
	end,
	Split = function(ValueLocal: Region3int16): { number }
		const Low, High = ValueLocal.Min, ValueLocal.Max
		return { Low.X, Low.Y, Low.Z, High.X, High.Y, High.Z }
	end,
	Join = function(N: { number }): Region3int16
		const Low = Vector3int16.new(math.min(N[1], N[4]), math.min(N[2], N[5]), math.min(N[3], N[6]))
		const High = Vector3int16.new(math.max(N[1], N[4]), math.max(N[2], N[5]), math.max(N[3], N[6]))
		return Region3int16.new(Low, High)
	end,
})

-- Colors -----------------------------------------------------------------------------------------------------------

const function Byte(Channel: number): number
	if Channel ~= Channel or Channel <= 0 then
		return 0
	elseif Channel >= 1 then
		return 255
	end
	return math.clamp(math.round(Channel * 255), 0, 255)
end

RegisterCodec("Color3", {
	Format = function(ValueLocal: Color3): string
		return `{Byte(ValueLocal.R)}, {Byte(ValueLocal.G)}, {Byte(ValueLocal.B)}`
	end,
	Typed = true,
	Parse = function(Text: string): (boolean, (Color3 | string)?)
		const Color = Codecs.Color(Text)
		if Color == nil then
			return false, "Expected #RRGGBB or three numbers from 0 to 255"
		end
		return true, Color
	end,
	Default = function(): Color3
		return Color3.new(1, 1, 1)
	end,
	Equal = SameColor3,
})

local BrickByLower: { [string]: BrickColor }? = nil
const function BrickLookup(): { [string]: BrickColor }
	if BrickByLower ~= nil then
		return BrickByLower
	end
	if (BrickColor :: any) == nil then
		return {}
	end
	const Map: { [string]: BrickColor } = {}
	for Index = 0, 127 do
		const Succeeded, Bc = pcall(BrickColor.palette, Index)
		if Succeeded and Bc ~= nil then
			Map[string.lower(Bc.Name)] = Bc
		end
	end
	for Num = 1, 1032 do
		const Succeeded, Bc = pcall(BrickColor.new, Num)
		if Succeeded and Bc ~= nil and Bc.Number == Num then
			const Key = string.lower(Bc.Name)
			if Map[Key] == nil then
				Map[Key] = Bc
			end
		end
	end
	BrickByLower = Map
	return Map
end

RegisterCodec("BrickColor", {
	Format = function(ValueLocal: BrickColor): string
		return ValueLocal.Name
	end,
	Typed = true,
	Parse = function(Text: string): (boolean, (BrickColor | string)?)
		const Clean = Trim(Text)
		const NumberLocal = tonumber(Clean)
		if NumberLocal ~= nil then
			const Succeeded, Brick = pcall(BrickColor.new, NumberLocal)
			if Succeeded and Brick.Number == NumberLocal then
				return true, Brick
			end
			return false, "Unknown BrickColor number"
		end
		const Lower = string.lower(Clean)
		const Succeeded, Brick = pcall(BrickColor.new :: (name: string) -> BrickColor, Clean)
		if Succeeded and string.lower(Brick.Name) == Lower then
			return true, Brick
		end
		const Fallback = BrickLookup()[Lower]
		if Fallback ~= nil then
			return true, Fallback
		end
		return false, "Unknown BrickColor name"
	end,
	Default = function(): BrickColor
		return BrickColor.new("Medium stone grey")
	end,
	Equal = function(A: BrickColor, BLocal: BrickColor): boolean
		return A.Number == BLocal.Number and A.Name == BLocal.Name
	end,
})

-- Ranges, physics, dates, and TweenInfo ----------------------------------------------------------------------------

RegisterNumeric("NumberRange", {
	Count = 2,
	Bounds = FLOAT32_BOUNDS,
	Format = function(ValueLocal: NumberRange): string
		return if ValueLocal.Min == ValueLocal.Max
			then Codecs.Number(ValueLocal.Min)
			else FormatList({ ValueLocal.Min, ValueLocal.Max })
	end,
	Split = function(ValueLocal: NumberRange): { number }
		return { ValueLocal.Min, ValueLocal.Max }
	end,
	Join = function(N: { number }): NumberRange
		return NumberRange.new(math.min(N[1], N[2]), math.max(N[1], N[2]))
	end,
	Parse = function(Text: string): (boolean, (NumberRange | string)?)
		const Found = Codecs.Numbers(Text)
		if Found ~= nil and (#Found == 1 or #Found == 2) then
			if not WithinFloat32(Found) then
				return false, "Values exceed 32-bit float range"
			end
			return true,
				if #Found == 1
					then NumberRange.new(Found[1])
					else NumberRange.new(math.min(Found[1], Found[2]), math.max(Found[1], Found[2]))
		end
		return false, "Expected 1 or 2 finite numbers"
	end,
	Default = function(): NumberRange
		return NumberRange.new(0, 1)
	end,
})

const function ReadAcousticAbsorption(ValueLocal: PhysicalProperties): number?
	const Succeeded, Absorption = pcall(function(): any
		return (ValueLocal :: any).AcousticAbsorption
	end)
	return if Succeeded and type(Absorption) == "number" then Absorption else nil
end

RegisterCodec("PhysicalProperties", {
	Format = function(ValueLocal: PhysicalProperties): string
		const ValuesLocal = {
			ValueLocal.Density,
			ValueLocal.Friction,
			ValueLocal.Elasticity,
			ValueLocal.FrictionWeight,
			ValueLocal.ElasticityWeight,
		}
		const Absorption = ReadAcousticAbsorption(ValueLocal)
		if Absorption ~= nil and Absorption ~= 0 then
			table.insert(ValuesLocal, Absorption)
		end
		return FormatList(ValuesLocal)
	end,
	none = "Default",
	Parse = function(Text: string): (boolean, (PhysicalProperties | string)?)
		const Lower = string.lower(Trim(Text))
		if Lower == "" or Lower == "default" then
			return true, nil
		end
		const F = Codecs.Numbers(Text)
		if F == nil or (#F ~= 3 and #F ~= 5 and #F ~= 6) then
			return false, "Expected 3, 5, or 6 physical property numbers"
		end
		if not WithinFloat32(F) then
			return false, "PhysicalProperties values are out of range"
		end
		const Nums = F
		local Succeeded, Physics = pcall(function(): PhysicalProperties
			if #Nums == 3 then
				return PhysicalProperties.new(Nums[1], Nums[2], Nums[3])
			elseif #Nums == 6 then
				return (PhysicalProperties.new :: any)(Nums[1], Nums[2], Nums[3], Nums[4], Nums[5], Nums[6])
			end
			return PhysicalProperties.new(Nums[1], Nums[2], Nums[3], Nums[4], Nums[5])
		end)
		if
			not Succeeded
			and #Nums == 6
			and string.find(string.lower(tostring(Physics)), "argument", 1, true) ~= nil
		then
			Succeeded, Physics = pcall(function(): PhysicalProperties
				return PhysicalProperties.new(Nums[1], Nums[2], Nums[3], Nums[4], Nums[5])
			end)
		end
		if not Succeeded then
			return false, "PhysicalProperties values are out of range"
		end
		return true, Physics
	end,
	Equal = function(A: PhysicalProperties, BLocal: PhysicalProperties): boolean
		const Aa = ReadAcousticAbsorption(A)
		const Ab = ReadAcousticAbsorption(BLocal)
		return SameNumber(A.Density, BLocal.Density)
			and SameNumber(A.Friction, BLocal.Friction)
			and SameNumber(A.Elasticity, BLocal.Elasticity)
			and SameNumber(A.FrictionWeight, BLocal.FrictionWeight)
			and SameNumber(A.ElasticityWeight, BLocal.ElasticityWeight)
			and (if Aa ~= nil or Ab ~= nil then SameNumber(Aa or 0, Ab or 0) else true)
	end,
})

RegisterCodec("DateTime", {
	Format = function(ValueLocal: DateTime): string
		return ValueLocal:ToIsoDate()
	end,
	Typed = true,
	Parse = function(Text: string): (boolean, (DateTime | string)?)
		const Clean = Trim(Text)
		if string.lower(Clean) == "now" then
			return true, DateTime.fromUnixTimestampMillis(math.floor(Interfacer.Clock.Wall() * 1000))
		end
		local Iso = string.gsub(Clean, "%s+", "T", 1)
		Iso = string.gsub(Iso, "(%d)[tT](%d)", "%1T%2", 1)
		Iso = string.gsub(Iso, "[zZ]$", "Z")
		if not string.find(Iso, "T", 1, true) then
			Iso ..= "T00:00:00"
		end
		if not string.find(Iso, "Z$") and not string.find(Iso, "[+-]%d%d:?%d%d$") then
			Iso ..= "Z"
		end
		const Succeeded, Date = pcall(DateTime.fromIsoDate, Iso)
		if Succeeded and Date ~= nil then
			return true, Date
		end
		return false, "Expected ISO date/time or 'now'"
	end,
	Default = function(): DateTime
		return DateTime.fromUnixTimestampMillis(math.floor(Interfacer.Clock.Wall() * 1000))
	end,
	Equal = function(A: DateTime, BLocal: DateTime): boolean
		return A.UnixTimestampMillis == BLocal.UnixTimestampMillis
	end,
})

RegisterCodec("TweenInfo", {
	Format = function(ValueLocal: TweenInfo): string
		const Out =
			{ `{Codecs.Number(ValueLocal.Time)} s`, ValueLocal.EasingStyle.Name, ValueLocal.EasingDirection.Name }
		if ValueLocal.RepeatCount ~= 0 then
			table.insert(
				Out,
				if ValueLocal.RepeatCount < 0 then "repeats forever" else `repeats {ValueLocal.RepeatCount}`
			)
		end
		if ValueLocal.Reverses then
			table.insert(Out, "reverses")
		end
		if ValueLocal.DelayTime > 0 then
			table.insert(Out, `after {Codecs.Number(ValueLocal.DelayTime)} s`)
		end
		return table.concat(Out, ", ")
	end,
	Default = function(): TweenInfo
		return TweenInfo.new(1)
	end,
	Equal = function(A: TweenInfo, BLocal: TweenInfo): boolean
		return SameNumber(A.Time, BLocal.Time)
			and A.EasingStyle == BLocal.EasingStyle
			and A.EasingDirection == BLocal.EasingDirection
			and SameNumber(A.RepeatCount, BLocal.RepeatCount)
			and A.Reverses == BLocal.Reverses
			and SameNumber(A.DelayTime, BLocal.DelayTime)
	end,
})

-- Sequences --------------------------------------------------------------------------------------------------------

const function Ends(First: string, Last: string): string
	return if First == Last then First else `{First} → {Last}`
end

RegisterCodec("NumberSequence", {
	Format = function(ValueLocal: NumberSequence): string
		const Points = ValueLocal.Keypoints
		return Ends(Codecs.Number(Points[1].Value), Codecs.Number(Points[#Points].Value))
	end,
	Typed = true,
	Parse = function(Text: string): (boolean, (NumberSequence | string)?)
		const ValueLocal = tonumber(Trim(Text))
		if ValueLocal == nil or not math.isfinite(ValueLocal) then
			return false, "Expected a finite number"
		elseif math.abs(ValueLocal) > FLOAT32_MAX then
			return false, "Value exceeds 32-bit float range"
		end
		return true, NumberSequence.new(ValueLocal)
	end,
	Default = function(): NumberSequence
		return NumberSequence.new(0)
	end,
	Equal = function(A: NumberSequence, BLocal: NumberSequence): boolean
		const Ka, Kb = A.Keypoints, BLocal.Keypoints
		if #Ka ~= #Kb then
			return false
		end
		for Index = 1, #Ka do
			const Pa, Pb = Ka[Index], Kb[Index]
			if
				not (
					SameNumber(Pa.Time, Pb.Time)
					and SameNumber(Pa.Value, Pb.Value)
					and SameNumber(Pa.Envelope, Pb.Envelope)
				)
			then
				return false
			end
		end
		return true
	end,
})

RegisterCodec("ColorSequence", {
	Format = function(ValueLocal: ColorSequence): string
		const Points = ValueLocal.Keypoints
		const function Hex(Color: Color3): string
			return "#" .. string.upper(Color:ToHex())
		end
		return Ends(Hex(Points[1].Value), Hex(Points[#Points].Value))
	end,
	Typed = true,
	Parse = function(Text: string): (boolean, (ColorSequence | string)?)
		const Color = Codecs.Color(Text)
		if Color == nil then
			return false, "Expected #RRGGBB or three numbers from 0 to 255"
		end
		return true, ColorSequence.new(Color)
	end,
	Default = function(): ColorSequence
		return ColorSequence.new(Color3.new(1, 1, 1))
	end,
	Equal = function(A: ColorSequence, BLocal: ColorSequence): boolean
		const Ka, Kb = A.Keypoints, BLocal.Keypoints
		if #Ka ~= #Kb then
			return false
		end
		for Index = 1, #Ka do
			const Pa, Pb = Ka[Index], Kb[Index]
			if not (SameNumber(Pa.Time, Pb.Time) and SameColor3(Pa.Value, Pb.Value)) then
				return false
			end
		end
		return true
	end,
})

-- References, fonts, and content -----------------------------------------------------------------------------------

const function AssetParse<T>(Make: (uri: string) -> T)
	return function(Text: string): (boolean, (T | string)?)
		const UriLocal = Codecs.AssetUri(Text)
		if UriLocal == nil then
			return false, "Expected asset id, content URI, or asset URL"
		end
		return true, Make(UriLocal)
	end
end

RegisterCodec("Font", {
	Format = Codecs.FontName,
	Default = function(): Font
		return Font.fromEnum(Enum.Font.SourceSans)
	end,
	Equal = function(A: Font, BLocal: Font): boolean
		return A.Family == BLocal.Family and A.Weight == BLocal.Weight and A.Style == BLocal.Style
	end,
})

RegisterCodec("ContentId", {
	Format = function(ValueLocal: string): string
		if type(ValueLocal) ~= "string" then
			error("Expected content URI string", 2)
		end
		return ValueLocal
	end,
	Typed = true,
	Parse = AssetParse(function(UriLocal: string): string
		return UriLocal
	end),
	Default = function(): string
		return ""
	end,
})

RegisterCodec("Content", {
	Format = function(ValueLocal: Content): string
		const UriLocal = ValueLocal.Uri
		if UriLocal ~= nil then
			return UriLocal
		end
		const ObjectLocal = ValueLocal.Object
		return if ObjectLocal ~= nil then `{ObjectLocal.ClassName} (in memory)` else ""
	end,
	Typed = true,
	Parse = AssetParse(Codecs.Content),
	Default = function(): Content
		return Content.none
	end,
	Equal = function(A: Content, BLocal: Content): boolean
		return A.Uri == BLocal.Uri and A.Object == BLocal.Object
	end,
})

RegisterCodec("Instance", {
	Format = function(ValueLocal: Instance, Describe: ((instance: Instance) -> string)?): string
		if Codecs.TypeTag(ValueLocal) ~= "Instance" and type(ValueLocal) ~= "table" then
			error("Expected an Instance", 2)
		end
		if Describe ~= nil then
			const Succeeded, Text = pcall(Describe, ValueLocal)
			if Succeeded and type(Text) == "string" then
				return Text
			end
		end
		const Succeeded, NameLocal = pcall(function(): string
			return ValueLocal.Name
		end)
		return if Succeeded then NameLocal else "?"
	end,
	none = "None",
})

--[[
Frozen map of datatype kind names to registered `Codec<Value>` descriptors.
]]
Codecs.Codecs = table.freeze(CodecsLocal)
--[[
Frozen map of multi-number datatype kind names (`Vector2`, `Vector3`, `UDim`, `UDim2`, `Rect`, `Ray`, `Region3`, etc.) to `Parts<Value>` descriptors.
]]
Codecs.Parts = table.freeze(PartsLocal)
--[[
Frozen map of bitmask and flag-set datatype kind names (`Faces`, `Axes`, `SecurityCapabilities`) to `Flags<Value>` descriptors.
]]
Codecs.Flags = table.freeze(FlagsLocal)

Testing.Register("ValueTypes", {
	Reset = function()
		BrickByLower = nil
		CachedCapNames = nil
		CachedCapByName = nil
		table.clear(AvailableOverrides)
	end,
	SetAvailable = function(Kind: string, Available: boolean?)
		AvailableOverrides[Kind] = Available
	end,
})

return table.freeze(Codecs)
