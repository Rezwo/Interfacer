--!strict
--!optimize 2
--!native
--[[
Perceptual `Color3` utilities in Oklab (`lighten`, `saturate`, `mix`, `rotateHue`, and WCAG `contrast`/`readable`).

```luau
const lighter = Interfacer.Color.Lighten(Color3.fromHex("#6750A4"), 0.1)
```
]]

const Compat, Math_max, Math_clamp = require("./Compat"), math.max, math.clamp
const INV_2_4, INV_3, GAMUT_SLACK = 1 / 2.4, 1 / 3, 1e-5
local CachedColor3: any = Compat.Color3
local CachedColor3New: ((number, number, number) -> Color3)? = if CachedColor3 ~= nil then CachedColor3.new else nil

const function RequireColor3(Level: number): (number, number, number) -> Color3
	const C3 = Compat.Color3
	if C3 == nil then
		CachedColor3, CachedColor3New = nil, nil
		error("Interfacer.Color requires Roblox Color3", Level)
	elseif C3 ~= CachedColor3 or CachedColor3New == nil then
		CachedColor3, CachedColor3New = C3, (C3 :: any).new
	end
	return CachedColor3New :: (number, number, number) -> Color3
end
const function Vec3(XLocal: number, YLocal: number, ZLocal: number): Vector3
	return if Compat.Vector3 ~= nil
		then (Compat.Vector3 :: any).new(XLocal, YLocal, ZLocal)
		else (vector.create(XLocal, YLocal, ZLocal) :: any) :: Vector3
end
const function FromLinear(C: number): number
	return if C < 0.0031308 then C * 12.92 else C ^ INV_2_4 * 1.055 - 0.055
end
const function ToLinear(C: number): number
	return if C < 0.04045 then C / 12.92 else ((C + 0.055) / 1.055) ^ 2.4
end
const function Cbrt(XLocal: number): number
	return if XLocal >= 0 then XLocal ^ INV_3 else -((-XLocal) ^ INV_3)
end
const function LinearToOklab(R: number, G: number, B: number): (number, number, number)
	const L_, M_, S_ =
		Cbrt(R * 0.4122214708 + G * 0.5363325363 + B * 0.0514459929),
		Cbrt(R * 0.2119034982 + G * 0.6806995451 + B * 0.1073969566),
		Cbrt(R * 0.0883024619 + G * 0.2817188376 + B * 0.6299787005)
	return L_ * 0.2104542553 + M_ * 0.7936177850 - S_ * 0.0040720468,
		L_ * 1.9779984951 - M_ * 2.4285922050 + S_ * 0.4505937099,
		L_ * 0.0259040371 + M_ * 0.7827717662 - S_ * 0.8086757660
end
const function LmsToRgb(L_: number, M_: number, S_: number): (number, number, number)
	const LLocal, M, S = L_ * L_ * L_, M_ * M_ * M_, S_ * S_ * S_
	return 4.0767416621 * LLocal - 3.3077115913 * M + 0.2309699292 * S,
		-1.2684380046 * LLocal + 2.6097574011 * M - 0.3413193965 * S,
		-0.0041960863 * LLocal - 0.7034186147 * M + 1.7076147010 * S
end
const function RgbToOklab(Rgb: Color3, Level: number?): (number, number, number)
	if Compat.Color3 ~= CachedColor3 or CachedColor3New == nil then
		RequireColor3(Level or 4)
	end
	return LinearToOklab(ToLinear(Rgb.R), ToLinear(Rgb.G), ToLinear(Rgb.B))
end
const function SaturateAB(ALocal: number, BLocal: number, Amount: number): (number, number)
	const C = math.sqrt(ALocal * ALocal + BLocal * BLocal)
	const S = if C < 1e-6 then 1 else Math_max(C + Amount, 0) / C
	return ALocal * S, BLocal * S
end
const function RotateAB(ALocal: number, BLocal: number, Deg: number): (number, number)
	const RLocal = math.rad(Deg)
	const Cs, Sn = math.cos(RLocal), math.sin(RLocal)
	return ALocal * Cs - BLocal * Sn, ALocal * Sn + BLocal * Cs
end
const function LuminanceAt(C: Color3): number
	RequireColor3(4)
	return Math_max(
		0.2126 * ToLinear(Math_max(C.R, 0)) + 0.7152 * ToLinear(Math_max(C.G, 0)) + 0.0722 * ToLinear(Math_max(C.B, 0)),
		0
	)
end
const function ContrastLum(La: number, Lb: number): number
	const ALocal, BLocal = Math_max(La, 0), Math_max(Lb, 0)
	return (Math_max(ALocal, BLocal) + 0.05) / (math.min(ALocal, BLocal) + 0.05)
end

const function OklabToLinear(L: number, A: number, B: number, Clamped: boolean?): (number, number, number)
	const DL, DM, DS =
		0.3963377774 * A + 0.2158037573 * B, -0.1055613458 * A - 0.0638541728 * B, -0.0894841775 * A - 1.2914855480 * B
	const RLocal, GLocal, BLocal = LmsToRgb(L + DL, L + DM, L + DS)
	if
		Clamped == false
		or (RLocal >= 0 and GLocal >= 0 and BLocal >= 0 and RLocal <= 1 and GLocal <= 1 and BLocal <= 1)
	then
		return RLocal, GLocal, BLocal
	elseif
		RLocal >= -GAMUT_SLACK
		and GLocal >= -GAMUT_SLACK
		and BLocal >= -GAMUT_SLACK
		and RLocal <= 1 + GAMUT_SLACK
		and GLocal <= 1 + GAMUT_SLACK
		and BLocal <= 1 + GAMUT_SLACK
	then
		return Math_clamp(RLocal, 0, 1), Math_clamp(GLocal, 0, 1), Math_clamp(BLocal, 0, 1)
	end
	const L0 = Math_clamp(L, 0, 1)
	local Lo, Hi = 0, 1
	for _ = 1, 12 do
		const Mid = (Lo + Hi) * 0.5
		const Mr, Mg, Mb = LmsToRgb(L0 + DL * Mid, L0 + DM * Mid, L0 + DS * Mid)
		const Succeeded = Mr >= 0 and Mg >= 0 and Mb >= 0 and Mr <= 1 and Mg <= 1 and Mb <= 1
		Lo, Hi = if Succeeded then Mid else Lo, if Succeeded then Hi else Mid
	end
	return LmsToRgb(L0 + DL * Lo, L0 + DM * Lo, L0 + DS * Lo)
end
const function OklabToSRGB(L: number, A: number, B: number, Clamped: boolean?): Color3
	const C3 = if Compat.Color3 == CachedColor3 and CachedColor3New ~= nil then CachedColor3New else RequireColor3(4)
	const RLocal, GLocal, BLocal = OklabToLinear(L, A, B, Clamped)
	return if Clamped ~= false
		then C3(
			Math_clamp(FromLinear(RLocal), 0, 1),
			Math_clamp(FromLinear(GLocal), 0, 1),
			Math_clamp(FromLinear(BLocal), 0, 1)
		)
		else C3(FromLinear(RLocal), FromLinear(GLocal), FromLinear(BLocal))
end

--[[
Linear and gamma sRGB conversion utilities under `Interfacer.Color.SRGB`.
]]
const SRGB = table.freeze({
	--[[
	Converts `c` from linear sRGB to gamma-encoded sRGB space.
	]]
	FromLinear = function(C: Color3): Color3
		return RequireColor3(3)(FromLinear(C.R), FromLinear(C.G), FromLinear(C.B))
	end,
	--[[
	Converts `c` from gamma-encoded sRGB to linear sRGB space.
	]]
	ToLinear = function(C: Color3): Color3
		return RequireColor3(3)(ToLinear(C.R), ToLinear(C.G), ToLinear(C.B))
	end,
})

--[[
Perceptual Oklab color-space helpers (`Vector3(L, a, b)`) under `Interfacer.Color.Oklab`.
]]
const Oklab = table.freeze({
	--[[
	Converts linear sRGB `c` to an Oklab `(L, a, b)` vector.
	]]
	FromLinear = function(C: Color3): Vector3
		RequireColor3(3)
		return Vec3(LinearToOklab(C.R, C.G, C.B))
	end,
	--[[
	Converts Oklab `(L, a, b)` vector `c` to linear sRGB. Clamps out-of-gamut chroma unless `clamped` is `false`.
	]]
	ToLinear = function(C: Vector3, Clamped: boolean?): Color3
		return RequireColor3(3)(OklabToLinear(C.X, C.Y, C.Z, Clamped))
	end,
	--[[
	Converts sRGB `rgb` to an Oklab `(L, a, b)` vector.
	]]
	FromRGB = function(Rgb: Color3): Vector3
		return Vec3(RgbToOklab(Rgb))
	end,
	--[[
	Converts Oklab `(L, a, b)` vector `lab` to gamma-encoded sRGB. Clamps out-of-gamut chroma unless `clamped` is `false`.
	]]
	ToRGB = function(Lab: Vector3, Clamped: boolean?): Color3
		return OklabToSRGB(Lab.X, Lab.Y, Lab.Z, Clamped)
	end,
	--[[
	Raises Oklab lightness of `lab` by `amount` (negative darkens) and clamps `L` to `[0, 1]`.
	]]
	Lighten = function(Lab: Vector3, Amount: number): Vector3
		return Vec3(Math_clamp(Lab.X + Amount, 0, 1), Lab.Y, Lab.Z)
	end,
	--[[
	Raises Oklab chroma of `lab` by `amount` while preserving hue and lightness (negative desaturates).
	]]
	Saturate = function(Lab: Vector3, Amount: number): Vector3
		const ALocal, BLocal = SaturateAB(Lab.Y, Lab.Z, Amount)
		return if ALocal == Lab.Y and BLocal == Lab.Z then Lab else Vec3(Lab.X, ALocal, BLocal)
	end,
	--[[
	Rotates Oklab hue of `lab` by `deg` degrees while preserving chroma and lightness.
	]]
	RotateHue = function(Lab: Vector3, Deg: number): Vector3
		return Vec3(Lab.X, RotateAB(Lab.Y, Lab.Z, Deg))
	end,
	--[[
	Removes all chroma from `lab` and preserves Oklab lightness.
	]]
	Grayscale = function(Lab: Vector3): Vector3
		return Vec3(Lab.X, 0, 0)
	end,
	--[[
	Linearly interpolates between `l1` and `l2` in Oklab space by fraction `t`.
	]]
	Mix = function(L1Local: Vector3, L2Local: Vector3, T: number): Vector3
		return Vec3(
			L1Local.X + (L2Local.X - L1Local.X) * T,
			L1Local.Y + (L2Local.Y - L1Local.Y) * T,
			L1Local.Z + (L2Local.Z - L1Local.Z) * T
		)
	end,
})

--[[
Perceptual `Color3` utilities in Oklab (`lighten`, `saturate`, `mix`, `rotateHue`, and WCAG `contrast`/`readable`).
]]
const Color = table.freeze({
	Oklab = Oklab,
	SRGB = SRGB,
	--[[
	Raises the perceptual lightness of `c` in Oklab space by `amount` (negative darkens).
	]]
	Lighten = function(C: Color3, Amount: number): Color3
		const L, ALocal, BLocal = RgbToOklab(C)
		return OklabToSRGB(Math_clamp(L + Amount, 0, 1), ALocal, BLocal)
	end,
	--[[
	Raises the chroma of `c` in Oklab space by `amount` while preserving hue and lightness (negative desaturates).
	]]
	Saturate = function(C: Color3, Amount: number): Color3
		const L, ALocal, BLocal = RgbToOklab(C)
		return OklabToSRGB(L, SaturateAB(ALocal, BLocal, Amount))
	end,
	--[[
	Rotates the hue of `c` by `deg` degrees around the Oklab color wheel while preserving chroma and lightness.
	]]
	RotateHue = function(C: Color3, Deg: number): Color3
		const L, ALocal, BLocal = RgbToOklab(C)
		return OklabToSRGB(L, RotateAB(ALocal, BLocal, Deg))
	end,
	--[[
	Strips all chroma from `c` and returns a neutral gray with the same Oklab perceptual lightness.
	]]
	Grayscale = function(C: Color3): Color3
		return OklabToSRGB((RgbToOklab(C)), 0, 0)
	end,
	--[[
	Blends `a` and `b` in Oklab space by unclamped fraction `t` (`0` = `a`, `1` = `b`).
	]]
	Mix = function(ALocal: Color3, BLocal: Color3, T: number): Color3
		const L1, A1, B1 = RgbToOklab(ALocal)
		const L2, A2, B2 = RgbToOklab(BLocal)
		return OklabToSRGB(L1 + (L2 - L1) * T, A1 + (A2 - A1) * T, B1 + (B2 - B1) * T)
	end,
	--[[
	Returns the WCAG relative luminance of `c` from `0` (black) to `1` (white).
	]]
	Luminance = LuminanceAt,
	--[[
	Returns the WCAG contrast ratio between `a` and `b` from `1` (identical) to `21` (black on white).
	]]
	Contrast = function(ALocal: Color3, BLocal: Color3): number
		return ContrastLum(LuminanceAt(ALocal), LuminanceAt(BLocal))
	end,
	--[[
	Returns whichever of `dark` (default black) or `light` (default white) has the higher WCAG contrast ratio against `bg`.
	]]
	Readable = function(Bg: Color3, Dark: Color3?, Light: Color3?): Color3
		const C3, LBg = RequireColor3(3), LuminanceAt(Bg)
		const D, LLocal = Dark or C3(0, 0, 0), Light or C3(1, 1, 1)
		return if ContrastLum(LBg, if Dark ~= nil then LuminanceAt(D) else 0)
				>= ContrastLum(LBg, if Light ~= nil then LuminanceAt(LLocal) else 1)
			then D
			else LLocal
	end,
	--[[
	Adjusts the Oklab lightness of `color` while preserving its hue and proportional chroma until its WCAG contrast
	ratio against `background` reaches `minContrast` (default `4.5`). Returns `color` unchanged when already readable.
	]]
	EnsureContrast = function(ColorLocal: Color3, Background: Color3, MinContrast: number?): Color3
		const C3 = RequireColor3(3)
		const Target = if MinContrast ~= nil and MinContrast > 1 then MinContrast else 4.5
		const BgLum = LuminanceAt(Background)
		if ContrastLum(LuminanceAt(ColorLocal), BgLum) >= Target then
			return ColorLocal
		end
		const BaseL, BaseA, BaseB = RgbToOklab(ColorLocal, 3)
		const BgIsLight = BgLum > 0.1791287847 -- WCAG midpoint where black & white have equal contrast
		local Lo = if BgIsLight then 0 else BaseL
		local Hi = if BgIsLight then BaseL else 1
		local Best = if BgIsLight then C3(0, 0, 0) else C3(1, 1, 1)
		for _ = 1, 14 do
			const Mid = (Lo + Hi) * 0.5
			local Scale = if BaseL > 0.01 then math.min(1, Mid / BaseL) else 1
			if not BgIsLight then
				Scale = if BaseL < 0.99 then math.min(1, (1 - Mid) / (1 - BaseL)) else 1
			end
			const Candidate = OklabToSRGB(Mid, BaseA * Scale, BaseB * Scale)
			if ContrastLum(LuminanceAt(Candidate), BgLum) >= Target then
				Best = Candidate
				if BgIsLight then
					Lo = Mid
				else
					Hi = Mid
				end
			else
				if BgIsLight then
					Hi = Mid
				else
					Lo = Mid
				end
			end
		end
		return Best
	end,
})
return table.freeze({
	Color = Color,
	--- @ignore
	_internal = table.freeze({
		RgbToOklab = RgbToOklab,
		Oklab_toRGB = OklabToSRGB,
		IsHDRColor3 = function(C: Color3): boolean
			return C.R < 0 or C.G < 0 or C.B < 0 or C.R > 1 or C.G > 1 or C.B > 1
		end,
	}),
})
