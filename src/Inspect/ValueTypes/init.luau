--!strict
--[[
Pure Roblox value schema, codecs, parsers, formatters, equality, defaults, parts, flag sets, and `CFrame` helpers.

```luau
local valueType = ValueTypes.TypeFor("float")
```
]]

const CFrameHelpers = require("@self/CFrame")
const Codecs = require("@self/Codecs")

--[[
Opaque value accepted and returned by `ValueTypes` formatters, parsers, defaults, and equality checks.
]]
export type Value = Codecs.Value
--[[
Asset kind hint (`"image"`, `"audio"`, `"mesh"`, `"animation"`, or `"other"`) attached to asset-backed `ValueType` entries.
]]
export type AssetKind = Codecs.AssetKind
--[[
Numeric validation constraints (`integer`, `min`, `max`) shared by number codecs and `Parts<T>` descriptors.
]]
export type Bounds = Codecs.Bounds
--[[
Optional schema metadata (enum reference, class constraint, asset kind, numeric bounds, and string/nullability hints) on a `ValueType`.
]]
export type ValueTypeOptions = Codecs.ValueTypeOptions
--[[
Schema descriptor for a Roblox datatype or primitive (`kind` plus optional constraints from `ValueTypeOptions`).
]]
export type ValueType = Codecs.ValueType
--[[
Formatting, text parsing, default construction, and equality contract for a single `ValueType` kind `T`.
]]
export type Codec<T> = Codecs.Codec<T>
--[[
Component splitter and joiner for multi-number datatypes (`Vector3`, `UDim2`, `Rect`, `Ray`, `Region3`).
]]
export type Parts<T> = Codecs.Parts<T>
--[[
Bitmask and flag-set inspection and construction contract for `Faces`, `Axes`, and `SecurityCapabilities`.
]]
export type Flags<T> = Codecs.Flags<T>

const CODECS = Codecs.Codecs
const PARTS = Codecs.Parts
const FLAGS = Codecs.Flags

const ValueTypes = {
	--[[
	Orthonormal `CFrame` construction, axis replacement, and finiteness helpers.
	]]
	CFrame = CFrameHelpers,
	--[[
	Ordered list of Roblox datatype kind names supported for Instance attributes.
	]]
	ATTRIBUTE_KINDS = Codecs.ATTRIBUTE_KINDS,
	--[[
	Parses `text` for exactly `count` finite numbers matching optional `bounds`, returning `(numbers, nil)` or `(nil, reason)`.
	]]
	Exactly = Codecs.Exactly,
	--[[
	Builds a `ValueType` from a Roblox engine or script type name (`"float"`, `"int"`, `"bool"`, `"Vector3"`, `"Content"`) with optional overrides.
	]]
	TypeFor = Codecs.TypeFor,
	--[[
	Infers a `ValueType` from a runtime value (`typeof`, attaching `enum` for `EnumItem`).
	]]
	TypeOf = Codecs.TypeOf,
	--[[
	Resolves an `EnumItem` `ValueType`'s `Enum` from either an `Enum` reference or its string name, returning `nil` if unknown.
	]]
	EnumOf = Codecs.EnumOf,
	--[[
	Returns all `EnumItem` entries of `enum`, or `{}` when `enum` is `nil` or invalid.
	]]
	ItemsOf = Codecs.ItemsOf,
	--[[
	Formats a number cleanly, handling `0`/`-0`, `nan`/`inf`/`-inf`, `>= 1e15` scientific notation, small magnitudes (`< 0.001`), and integers.
	]]
	number = Codecs.Number,
	--[[
	Parses all finite numbers from `text` separated by commas, whitespace, brackets, or semicolons; returns `nil` if any token is non-numeric or non-finite.
	]]
	Numbers = Codecs.Numbers,
	--[[
	Parses a `#RRGGBB` hex string or three `0..255` RGB channels into a `Color3`, returning `nil` on invalid input.
	]]
	Color = Codecs.Color,
	--[[
	Formats a `Font` into a readable `"Family, Weight Style"` label, omitting `"Regular"` weight and `"Normal"` style.
	]]
	FontName = Codecs.FontName,
	--[[
	Coerces `value` to a `Font`, falling back to `Enum.Font.SourceSans` when `value` is not a `Font`.
	]]
	FontOf = Codecs.FontOf,
	--[[
	Normalizes numeric asset ids, `rbx*://` URIs, or Roblox catalog URLs into a content URI (`""` for blank input), returning `nil` if unrecognized.
	]]
	AssetUri = Codecs.AssetUri,
	--[[
	Converts a normalized URI string to a `Content` (`Content.none` when empty). Errors outside Roblox if `Content` is unavailable.
	]]
	Content = Codecs.Content,
	--[[
	Returns `start` when it is already a `PhysicalProperties` instance, or default `Plastic` `PhysicalProperties`. Errors outside Roblox if unavailable.
	]]
	PhysicsStart = Codecs.PhysicsStart,
}

--[[
Returns the registered codec for `kind`, or `nil` for read-only engine kinds (`ProtectedString`, `BinaryString`, etc.).
]]
function ValueTypes.Codec(Kind: string): Codec<Value>?
	return CODECS[Kind]
end

--[[
Returns component part splitters and joiners for multi-number kinds (`Vector3`, `UDim2`, `Rect`, etc.), or `nil`.
]]
function ValueTypes.Parts(Kind: string): Parts<Value>?
	return PARTS[Kind]
end

--[[
Returns flag metadata (`names`, `holds`, `make`) for bitmask and set kinds (`Faces`, `Axes`, `SecurityCapabilities`), or `nil`.
]]
function ValueTypes.FlagKind(Kind: string): Flags<Value>?
	return FLAGS[Kind]
end

--[[
Returns whether `valueType.Kind` has both a registered codec and runtime constructor support in the current environment.
]]
function ValueTypes.Editable(ValueTypeLocal: ValueType): boolean
	return CODECS[ValueTypeLocal.Kind] ~= nil and Codecs.IsAvailable(ValueTypeLocal.Kind)
end

--[[
Returns whether `valueType.Kind` supports direct typed text input editing in the current environment.
]]
function ValueTypes.Typed(ValueTypeLocal: ValueType): boolean
	const CodecLocal = CODECS[ValueTypeLocal.Kind]
	return CodecLocal ~= nil and CodecLocal.Typed == true and Codecs.IsAvailable(ValueTypeLocal.Kind)
end

--[[
Formats `value` using `valueType.Kind`'s codec when compatible, falling back to its runtime tag codec or `tostring`.
For `nil`, returns `codec.none` when defined or `""`.
]]
function ValueTypes.Format(
	ValueLocal: Value,
	ValueTypeLocal: ValueType?,
	Describe: ((instance: Instance) -> string)?
): string
	if ValueLocal == nil then
		const CodecLocal = CODECS[if ValueTypeLocal ~= nil then ValueTypeLocal.Kind else "nil"]
		return if CodecLocal ~= nil and CodecLocal.none ~= nil then CodecLocal.none else ""
	end
	if ValueTypeLocal ~= nil then
		const Preferred = CODECS[ValueTypeLocal.Kind]
		if Preferred ~= nil then
			const Succeeded, Text = pcall(Preferred.Format, ValueLocal, Describe)
			if Succeeded and type(Text) == "string" then
				return Text
			end
		end
	end
	const Tag = Codecs.TypeTag(ValueLocal)
	const CodecLocal = CODECS[Tag]
	if CodecLocal ~= nil then
		const Succeeded, Text = pcall(CodecLocal.Format, ValueLocal, Describe)
		if Succeeded and type(Text) == "string" then
			return Text
		end
	end
	const Succeeded, Text = pcall(tostring, ValueLocal)
	return if Succeeded then Text else Tag
end

--[[
Parses typed `text` into a value of `valueType`, using `current` when preserving partial fields such as `CFrame` rotation.
Returns `(true, value)` on success or `(false, reason)` on failure.
]]
function ValueTypes.Parse(Text: string, ValueTypeLocal: ValueType, Current: Value?): (boolean, (Value | string)?)
	if not Codecs.IsAvailable(ValueTypeLocal.Kind) then
		return false, "Datatype unavailable outside Roblox"
	end
	const CodecLocal = CODECS[ValueTypeLocal.Kind]
	const Parse = if CodecLocal ~= nil then CodecLocal.Parse else nil
	if Parse == nil then
		return false, "Value cannot be parsed from text"
	end
	const Succeeded, Parsed, ValueLocal = pcall(Parse, Text, ValueTypeLocal, Current)
	if not Succeeded then
		return false, tostring(Parsed)
	end
	return Parsed == true, ValueLocal
end

--[[
Returns a starting value for a newly created attribute or optional property, or `nil` when unavailable or unsupported.
]]
function ValueTypes.Default(ValueTypeLocal: ValueType): Value
	if not Codecs.IsAvailable(ValueTypeLocal.Kind) then
		return nil
	end
	const CodecLocal = CODECS[ValueTypeLocal.Kind]
	const Start = if CodecLocal ~= nil then CodecLocal.Default else nil
	if Start == nil then
		return nil
	end
	const Succeeded, ValueLocal = pcall(Start, ValueTypeLocal)
	return if Succeeded then ValueLocal else nil
end

--[[
Returns whether `a` and `b` match, including `NaN` self-equality and `Content` URI/Object equality via registered codecs.
]]
function ValueTypes.Equal(A: Value, B: Value): boolean
	if A == B then
		return true
	end
	const Kind = Codecs.TypeTag(A)
	if Kind ~= Codecs.TypeTag(B) then
		return false
	end
	const CodecLocal = CODECS[Kind]
	const Same = if CodecLocal ~= nil then CodecLocal.Equal else nil
	return Same ~= nil and Same(A, B)
end

return table.freeze(ValueTypes)
