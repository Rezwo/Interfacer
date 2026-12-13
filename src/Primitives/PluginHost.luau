--!strict
--!optimize 2
--[[
	Internal helper for discovering an element's hosting `PluginGui`, syncing `Input.watchPluginGui` across
	reparenting, and checking Roblox gamepad selection eligibility.
]]

const Interfacer = require("../Core")
const Input = require("./Input")

const PluginHost = {}

const function IsInstanceLike(Object: unknown): boolean
	return type(Object) == "table" or typeof(Object) == "Instance"
end

const function IsPluginGui(Object: any): boolean
	if not IsInstanceLike(Object) then
		return false
	end
	const IsALocal = Object.IsA
	if type(IsALocal) ~= "function" then
		return false
	end
	const Succeeded, Result = pcall(IsALocal, Object, "PluginGui")
	return Succeeded and Result == true
end

-- Returns whether `object` is a `PluginGui` instance or mock table.
function PluginHost.IsPluginGui(Object: unknown): boolean
	return IsPluginGui(Object)
end

-- Returns `object` if it is a `PluginGui`, or its nearest ancestor `PluginGui`, or `nil`.
function PluginHost.Of(Object: unknown): PluginGui?
	if not IsInstanceLike(Object) then
		return nil
	end
	if IsPluginGui(Object) then
		return Object :: PluginGui
	end
	const Find = (Object :: any).FindFirstAncestorWhichIsA
	if type(Find) == "function" then
		const Succeeded, Ancestor = pcall(Find, Object, "PluginGui")
		if Succeeded and Ancestor ~= nil and IsPluginGui(Ancestor) then
			return Ancestor
		end
	end
	return nil
end

-- Returns `true` if `object == ancestor` or `object` is a descendant of `ancestor` (mock-safe).
function PluginHost.IsDescendantOrSelf(Object: Instance, Ancestor: Instance): boolean
	if Object == Ancestor then
		return true
	end
	const IsDesc: any = (Object :: any).IsDescendantOf
	if type(IsDesc) == "function" then
		if typeof(Object) == "Instance" and typeof(Ancestor) ~= "Instance" then
			return false
		end
		return (IsDesc :: (any, any) -> boolean)(Object, Ancestor) == true
	end
	return false
end

-- Returns `object.SelectionChanged` for a `GuiBase2d` instance or mock table, or `nil`.
function PluginHost.SelectionChangedSignal(Object: unknown): any
	if Object == nil then
		return nil
	end
	if typeof(Object) == "Instance" then
		const TargetInstance = Object :: Instance
		if not TargetInstance:IsA("GuiBase2d") then
			return nil
		end
		const Succeeded, SignalValue = pcall(function()
			return (TargetInstance :: any).SelectionChanged
		end)
		return if Succeeded then SignalValue else nil
	end
	if type(Object) == "table" then
		return (Object :: any).SelectionChanged
	end
	return nil
end

-- Watches `target`'s `PluginGui` host, returning `(sync, stop)` where `sync` updates the watch after reparenting.
function PluginHost.Watch(Target: unknown): (() -> (), () -> ())
	local CurrentPlugin: PluginGui? = nil
	local PluginWatch: (() -> ())? = nil
	const function Sync()
		const NextPlugin = PluginHost.Of(Target)
		if NextPlugin ~= CurrentPlugin then
			if PluginWatch ~= nil then
				PluginWatch()
				PluginWatch = nil
			end
			CurrentPlugin = NextPlugin
			if NextPlugin ~= nil then
				PluginWatch = Interfacer.WithOwner(nil, function(): () -> ()
					return Input.WatchPluginGui(NextPlugin)
				end)
			end
		end
	end
	const function Stop()
		if PluginWatch ~= nil then
			PluginWatch()
			PluginWatch = nil
		end
		CurrentPlugin = nil
	end
	Sync()
	return Sync, Stop
end

-- Watches `target`'s `PluginGui` host and automatically resyncs on `target.AncestryChanged`, returning an idempotent
-- stop callback.
function PluginHost.WatchAncestry(Target: unknown): () -> ()
	const Sync, StopWatch = PluginHost.Watch(Target)
	local AncestryConn: RBXScriptConnection? = nil
	if IsInstanceLike(Target) then
		const SignalValue = (Target :: any).AncestryChanged
		if SignalValue ~= nil then
			AncestryConn = SignalValue:Connect(Sync) :: RBXScriptConnection
		end
	end
	local Stopped = false
	return function()
		if Stopped then
			return
		end
		Stopped = true
		const Connection = AncestryConn
		if Connection ~= nil then
			AncestryConn = nil
			Connection:Disconnect()
		end
		StopWatch()
	end
end

-- Returns whether `object` sits inside a `LayerCollector` that `GuiService.SelectedObject` accepts
-- (`PlayerGui`, `CoreGui`, or a Studio `PluginGui`; not `Workspace`).
function PluginHost.CanSelectHost(Object: Instance): boolean
	if game == nil or not Object:IsDescendantOf(game) then
		return false
	end
	const Layer: Instance? = if Object:IsA("LayerCollector")
		then Object
		else Object:FindFirstAncestorWhichIsA("LayerCollector")
	if Layer == nil then
		return false
	end
	if Layer:IsA("PluginGui") then
		return true
	end
	const LocalPlayerLocal = game:GetService("Players").LocalPlayer
	if LocalPlayerLocal ~= nil then
		const PlayerGuiLocal = LocalPlayerLocal:FindFirstChildOfClass("PlayerGui")
		if PlayerGuiLocal ~= nil and Layer:IsDescendantOf(PlayerGuiLocal) then
			return true
		end
	end
	const OkCore, InCore = pcall(function(): boolean
		return Layer:IsDescendantOf(game:GetService("CoreGui"))
	end)
	return OkCore and InCore
end

-- Returns whether `object` can be assigned to `GuiService.SelectedObject` without engine warnings:
-- visible, selectable, interactable, non-empty size through its ancestor chain, hosted in a selectable enabled
-- `LayerCollector`, and intersecting any non-scrolling `ClipsDescendants` / `CanvasGroup` frames and the viewport.
function PluginHost.CanSelect(Object: GuiObject): boolean
	if
		game == nil
		or not Object.Visible
		or not Object.Selectable
		or not Object.Interactable
		or not Object:IsDescendantOf(game)
	then
		return false
	end
	const Size = Object.AbsoluteSize
	if Size.X <= 0 or Size.Y <= 0 then
		return false
	end
	local Layer: LayerCollector? = nil
	const Position = Object.AbsolutePosition
	local Left, Top, Right, Bottom = Position.X, Position.Y, Position.X + Size.X, Position.Y + Size.Y
	local Current: Instance? = Object.Parent
	while Current ~= nil do
		if Current:IsA("LayerCollector") then
			Layer = Current
			break
		elseif Current:IsA("GuiObject") then
			if not Current.Visible or not Current.Interactable then
				return false
			end
			if Current:IsA("ScrollingFrame") then
				const FrameSize = Current.AbsoluteSize
				const Win = Current.AbsoluteWindowSize
				if FrameSize.X <= 0 or FrameSize.Y <= 0 or Win.X <= 0 or Win.Y <= 0 then
					return false
				end
				-- A ScrollingFrame scrolls off-canvas children into view on selection, so outer clips test the scroll window.
				const At = Current.AbsolutePosition
				Left = At.X
				Top = At.Y
				Right = At.X + math.min(FrameSize.X, Win.X)
				Bottom = At.Y + math.min(FrameSize.Y, Win.Y)
			elseif Current.ClipsDescendants or Current:IsA("CanvasGroup") then
				const FrameSize = Current.AbsoluteSize
				if FrameSize.X <= 0 or FrameSize.Y <= 0 then
					return false
				end
				const At = Current.AbsolutePosition
				Left = math.max(Left, At.X)
				Top = math.max(Top, At.Y)
				Right = math.min(Right, At.X + FrameSize.X)
				Bottom = math.min(Bottom, At.Y + FrameSize.Y)
				if Right <= Left or Bottom <= Top then
					return false
				end
			end
		end
		Current = Current.Parent
	end
	if Layer == nil or not Layer.Enabled or not PluginHost.CanSelectHost(Layer) then
		return false
	end
	const LayerSize = Layer.AbsoluteSize
	if LayerSize.X > 0 and LayerSize.Y > 0 then
		const LayerPos = Layer.AbsolutePosition
		-- ScreenGui selection includes the topbar/safe-inset band above `AbsolutePosition` down to `AbsolutePosition + AbsoluteSize`.
		const MinX = if Layer:IsA("ScreenGui") then 0 else LayerPos.X
		const MinY = if Layer:IsA("ScreenGui") then 0 else LayerPos.Y
		Left = math.max(Left, MinX)
		Top = math.max(Top, MinY)
		Right = math.min(Right, LayerPos.X + LayerSize.X)
		Bottom = math.min(Bottom, LayerPos.Y + LayerSize.Y)
		if Right <= Left or Bottom <= Top then
			return false
		end
	end
	return true
end

return table.freeze(PluginHost)
