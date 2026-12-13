--!strict
--[[
Tracks Roblox's touch controls (`TouchGui` and Input Action System `InputBinding.UIButton` controls) and on-screen
keyboard as screen-pixel rectangles so floating UI can avoid overlapping them.

```luau
local areas = TouchControls.areas() -- caller-owned node of { Area }, in screen pixels
local keyboard = TouchControls.keyboard() -- caller-owned node of Area?, while the keyboard is up
```
]]

const Interfacer = require("../Core")
const LayerHost = require("./LayerHost")
const Testing = require("./Testing")
const Visible = require("./Visible")

const Enum = Interfacer.Compat.Enum
const Vector2 = Interfacer.Compat.Vector2

--[[
Screen-pixel bounding rectangle (`left`, `top`, `right`, `bottom` edges).
]]
export type Area = { Left: number, Top: number, Right: number, Bottom: number }

const TouchControls = {}

const JUMP = "JumpButton"
const THUMBSTICK = "ThumbstickFrame"
const DYNAMIC = "DynamicThumbstickFrame"
const DYNAMIC_RING = "ThumbstickStart"
const STATIC_CONTROLS = table.freeze({ JUMP, THUMBSTICK })

const function SameArea(A: Area?, B: Area?): boolean
	if A == B then
		return true
	elseif A == nil or B == nil then
		return false
	end
	return A.Left == B.Left and A.Top == B.Top and A.Right == B.Right and A.Bottom == B.Bottom
end

const function SameAreas(A: { Area }, B: { Area }): boolean
	if A == B then
		return true
	elseif #A ~= #B then
		return false
	end
	for Index = 1, #A do
		if not SameArea(A[Index], B[Index]) then
			return false
		end
	end
	return true
end

const Version = Interfacer.WithOwner(nil, function(): Interfacer.State<number>
	return Interfacer.Signal(0)
end)
local Watching = false
local WaitingPlayer: Player? = nil
local TouchGuiLocal: ScreenGui? = nil
const GuiConns: { RBXScriptConnection } = {}
const DescendantConns: { [Instance]: { RBXScriptConnection } } = {}
const PlayerGuiConns: { RBXScriptConnection } = {}
const BindingConns: { [Instance]: { RBXScriptConnection } } = {}
const BindingButtonConns: { [Instance]: { RBXScriptConnection } } = {}
const TrackedBindings: { [Instance]: true } = {}
local WaitConn: RBXScriptConnection? = nil

const function Bump()
	Version:Update(function(Count)
		return Count + 1
	end)
end

const function ClearDescendant(InstanceLocal: Instance)
	const List = DescendantConns[InstanceLocal]
	if List ~= nil then
		DescendantConns[InstanceLocal] = nil
		for _, Connection in List do
			Connection:Disconnect()
		end
	end
end

const function ClearTouchGuiConns()
	for _, Connection in GuiConns do
		Connection:Disconnect()
	end
	table.clear(GuiConns)
	for InstanceLocal, List in DescendantConns do
		for _, Connection in List do
			Connection:Disconnect()
		end
		DescendantConns[InstanceLocal] = nil
	end
end

const function ClearBindingButton(Binding: Instance)
	const List = BindingButtonConns[Binding]
	if List ~= nil then
		BindingButtonConns[Binding] = nil
		for _, Connection in List do
			Connection:Disconnect()
		end
	end
end

const function ClearBinding(Binding: Instance)
	TrackedBindings[Binding] = nil
	ClearBindingButton(Binding)
	const List = BindingConns[Binding]
	if List ~= nil then
		BindingConns[Binding] = nil
		for _, Connection in List do
			Connection:Disconnect()
		end
	end
end

const function ClearAllBindings()
	for Binding in table.clone(TrackedBindings) do
		ClearBinding(Binding)
	end
	table.clear(TrackedBindings)
end

const function ReadBindingUIButton(Binding: Instance): GuiButton?
	const Succeeded, Button = pcall(function(): any
		return (Binding :: any).UIButton
	end)
	if Succeeded and Button ~= nil and typeof(Button) == "Instance" and (Button :: Instance):IsA("GuiButton") then
		return Button :: GuiButton
	end
	return nil
end

const function IsBindingActive(Binding: Instance): boolean
	const ParentLocal = Binding.Parent
	if ParentLocal ~= nil and ParentLocal:IsA("InputAction") and not (ParentLocal :: any).Enabled then
		return false
	end
	const Context = Binding:FindFirstAncestorOfClass("InputContext")
	if Context ~= nil and not (Context :: any).Enabled then
		return false
	end
	return true
end

const function WatchBindingButton(Binding: Instance)
	ClearBindingButton(Binding)
	const Button = ReadBindingUIButton(Binding)
	if Button == nil then
		return
	end
	const List: { RBXScriptConnection } = {
		Button:GetPropertyChangedSignal("Visible"):Connect(Bump),
		Button:GetPropertyChangedSignal("AbsolutePosition"):Connect(Bump),
		Button:GetPropertyChangedSignal("AbsoluteSize"):Connect(Bump),
	}
	const Collector = Button:FindFirstAncestorWhichIsA("LayerCollector")
	if Collector ~= nil then
		table.insert(List, Collector:GetPropertyChangedSignal("Enabled"):Connect(Bump))
	end
	table.insert(
		List,
		Button.AncestryChanged:Connect(function()
			if TrackedBindings[Binding] ~= nil then
				WatchBindingButton(Binding)
				Bump()
			end
		end)
	)
	BindingButtonConns[Binding] = List
end

local FollowBinding: (instance: Instance) -> ()
FollowBinding = function(InstanceLocal: Instance)
	if not InstanceLocal:IsA("InputBinding") or TrackedBindings[InstanceLocal] ~= nil then
		return
	end
	TrackedBindings[InstanceLocal] = true
	const List: { RBXScriptConnection } = {}
	const OkSig, UiButtonSig = pcall(InstanceLocal.GetPropertyChangedSignal, InstanceLocal, "UIButton")
	if OkSig and UiButtonSig ~= nil then
		table.insert(
			List,
			UiButtonSig:Connect(function()
				WatchBindingButton(InstanceLocal)
				Bump()
			end)
		)
	end
	const ParentLocal = InstanceLocal.Parent
	if ParentLocal ~= nil and ParentLocal:IsA("InputAction") then
		const OkAct, ActSig = pcall(ParentLocal.GetPropertyChangedSignal, ParentLocal, "Enabled")
		if OkAct and ActSig ~= nil then
			table.insert(List, ActSig:Connect(Bump))
		end
	end
	const Context = InstanceLocal:FindFirstAncestorOfClass("InputContext")
	if Context ~= nil then
		const OkCtx, CtxSig = pcall(Context.GetPropertyChangedSignal, Context, "Enabled")
		if OkCtx and CtxSig ~= nil then
			table.insert(List, CtxSig:Connect(Bump))
		end
	end
	table.insert(
		List,
		InstanceLocal.AncestryChanged:Connect(function()
			if TrackedBindings[InstanceLocal] ~= nil then
				ClearBinding(InstanceLocal)
				if InstanceLocal.Parent ~= nil then
					FollowBinding(InstanceLocal)
				end
				Bump()
			end
		end)
	)
	BindingConns[InstanceLocal] = List
	WatchBindingButton(InstanceLocal)
end

const function WatchBindingRoot(Container: Instance)
	for _, Descendant in Container:GetDescendants() do
		if Descendant:IsA("InputBinding") then
			FollowBinding(Descendant)
		end
	end
	table.insert(
		PlayerGuiConns,
		Container.DescendantAdded:Connect(function(Descendant: Instance)
			if Descendant:IsA("InputBinding") then
				FollowBinding(Descendant)
				Bump()
			end
		end)
	)
	table.insert(
		PlayerGuiConns,
		Container.DescendantRemoving:Connect(function(Descendant: Instance)
			if TrackedBindings[Descendant] ~= nil then
				ClearBinding(Descendant)
				Bump()
			end
		end)
	)
end

const function IsTrackedControl(NameLocal: string): boolean
	return NameLocal == JUMP or NameLocal == THUMBSTICK or NameLocal == DYNAMIC_RING
end

const function Watch()
	if Watching or game == nil then
		return
	end
	const PlayerLocal = game:GetService("Players").LocalPlayer
	if PlayerLocal == nil then
		return
	end
	const function Attach(PlayerGuiLocal: PlayerGui)
		if Watching then
			return
		end
		Watching = true
		const function Adopt(Gui: Instance?)
			ClearTouchGuiConns()
			TouchGuiLocal = if Gui ~= nil and Gui:IsA("ScreenGui") then Gui else nil
			const Current = TouchGuiLocal
			if Current ~= nil then
				table.insert(GuiConns, Current:GetPropertyChangedSignal("Enabled"):Connect(Bump))
				const function Follow(Object: Instance)
					if Object:IsA("GuiObject") and DescendantConns[Object] == nil then
						const List = { Object:GetPropertyChangedSignal("Visible"):Connect(Bump) }
						if IsTrackedControl(Object.Name) then
							table.insert(List, Object:GetPropertyChangedSignal("AbsolutePosition"):Connect(Bump))
							table.insert(List, Object:GetPropertyChangedSignal("AbsoluteSize"):Connect(Bump))
						end
						DescendantConns[Object] = List
					end
				end
				for _, Object in Current:GetDescendants() do
					Follow(Object)
				end
				table.insert(
					GuiConns,
					Current.DescendantAdded:Connect(function(Object: Instance)
						Follow(Object)
						Bump()
					end)
				)
				table.insert(
					GuiConns,
					Current.DescendantRemoving:Connect(function(Object: Instance)
						ClearDescendant(Object)
						Bump()
					end)
				)
			end
			Bump()
		end
		Adopt(PlayerGuiLocal:FindFirstChild("TouchGui"))
		table.insert(
			PlayerGuiConns,
			PlayerGuiLocal.ChildAdded:Connect(function(Child: Instance)
				if Child.Name == "TouchGui" then
					Adopt(Child)
				end
			end)
		)
		table.insert(
			PlayerGuiConns,
			PlayerGuiLocal.ChildRemoved:Connect(function(Child: Instance)
				if Child == TouchGuiLocal then
					Adopt(nil)
				end
			end)
		)
		WatchBindingRoot(PlayerGuiLocal)
		const PlayerScriptsLocal = PlayerLocal:FindFirstChild("PlayerScripts")
		if PlayerScriptsLocal ~= nil then
			WatchBindingRoot(PlayerScriptsLocal)
		end
	end
	const PlayerGuiLocal = PlayerLocal:FindFirstChildOfClass("PlayerGui")
	if PlayerGuiLocal ~= nil then
		Attach(PlayerGuiLocal)
		return
	end
	if WaitingPlayer == PlayerLocal then
		return
	end
	WaitingPlayer = PlayerLocal
	WaitConn = PlayerLocal.ChildAdded:Connect(function(Child: Instance)
		if Child:IsA("PlayerGui") then
			if WaitConn ~= nil then
				WaitConn:Disconnect()
				WaitConn = nil
			end
			if WaitingPlayer == PlayerLocal then
				WaitingPlayer = nil
			end
			Attach(Child)
		end
	end)
end

const function VisibleLocal(Object: Instance?): GuiObject?
	if Object ~= nil and Object:IsA("GuiObject") and Object.Visible then
		return Object
	end
	return nil
end

const function AreaOf(Object: GuiObject, Corner: Vector2): Area
	const At, Size = Object.AbsolutePosition, Object.AbsoluteSize
	return {
		Left = At.X + Corner.X,
		Top = At.Y + Corner.Y,
		Right = At.X + Size.X + Corner.X,
		Bottom = At.Y + Size.Y + Corner.Y,
	}
end

local EnabledNode: Interfacer.Node<boolean>? = nil
const function EnabledLocal(): boolean
	if game == nil then
		return true
	end
	if EnabledNode == nil then
		EnabledNode = Interfacer.WithOwner(nil, function(): Interfacer.Node<boolean>
			return Interfacer.Property(game:GetService("GuiService"), "TouchControlsEnabled")
		end)
	end
	return (EnabledNode :: Interfacer.Node<boolean>):Get()
end

const function EnabledPeek(): boolean
	if game == nil then
		return true
	end
	if EnabledNode ~= nil then
		return EnabledNode:Peek()
	end
	return game:GetService("GuiService").TouchControlsEnabled
end

const function ScreenOffsetFor(Object: GuiObject, DefaultCorner: Vector2): Vector2
	const Collector = Object:FindFirstAncestorWhichIsA("LayerCollector")
	if Collector ~= nil and Collector:IsA("ScreenGui") then
		if Collector.IgnoreGuiInset or (Enum ~= nil and Collector.ScreenInsets == Enum.ScreenInsets.None) then
			return Vector2.zero
		end
	end
	return DefaultCorner
end

const function ReadRealAreas(On: boolean): { Area }
	if not On or game == nil then
		return {}
	end
	const Corner = game:GetService("GuiService"):GetGuiInset()
	const Out: { Area } = {}
	const Seen: { [GuiObject]: true } = {}
	const Gui = TouchGuiLocal
	if Gui ~= nil and Gui.Enabled then
		const Frame = VisibleLocal(Gui:FindFirstChild("TouchControlFrame"))
		if Frame ~= nil then
			for _, NameLocal in STATIC_CONTROLS do
				const Control = VisibleLocal(Frame:FindFirstChild(NameLocal))
				if Control ~= nil and Control.AbsoluteSize.X > 0 and Control.AbsoluteSize.Y > 0 then
					Seen[Control] = true
					table.insert(Out, AreaOf(Control, Corner))
				end
			end
			const Dynamic = VisibleLocal(Frame:FindFirstChild(DYNAMIC))
			const Ring = if Dynamic then VisibleLocal(Dynamic:FindFirstChild(DYNAMIC_RING)) else nil
			if Ring ~= nil and Ring.AbsoluteSize.X > 0 and Ring.AbsoluteSize.Y > 0 then
				Seen[Ring] = true
				table.insert(Out, AreaOf(Ring, Corner))
			end
		end
	end
	for Binding in TrackedBindings do
		if IsBindingActive(Binding) then
			const Button = ReadBindingUIButton(Binding)
			if
				Button ~= nil
				and Seen[Button] == nil
				and Visible.Now(Button)
				and Button.AbsoluteSize.X > 0
				and Button.AbsoluteSize.Y > 0
			then
				Seen[Button] = true
				table.insert(Out, AreaOf(Button, ScreenOffsetFor(Button, Corner)))
			end
		end
	end
	return Out
end

const function ReadRealKeyboard(): Area?
	if game == nil then
		return nil
	end
	const Uis = game:GetService("UserInputService")
	if not Uis.OnScreenKeyboardVisible then
		return nil
	end
	const Corner, Extent = Uis.OnScreenKeyboardPosition, Uis.OnScreenKeyboardSize
	if Extent.X <= 0 or Extent.Y <= 0 then
		return nil
	end
	return { Left = Corner.X, Top = Corner.Y, Right = Corner.X + Extent.X, Bottom = Corner.Y + Extent.Y }
end

--[[
Returns the pixel offset to add to a `GuiObject.AbsolutePosition` when comparing against `Area` rectangles.
Uses `-root.AbsolutePosition` for a `GuiBase2d` host (falling back to `LayerHost.currentRoot()`), `Vector2.zero`
headless or on non-2D hosts, and `GuiService:GetGuiInset()` on the default viewport.
]]
function TouchControls.Origin(Root: Instance?): Vector2
	const Resolved = Root or LayerHost.CurrentRoot()
	if Resolved ~= nil then
		return if Resolved:IsA("GuiBase2d") then -(Resolved :: GuiBase2d).AbsolutePosition else Vector2.zero
	end
	if game == nil then
		return Vector2.zero
	end
	return (game:GetService("GuiService"):GetGuiInset())
end

--[[
Reads active touch control bounding rectangles without allocating Interfacer nodes.
]]
function TouchControls.AreasNow(Root: Instance?): { Area }
	const On = EnabledPeek()
	const Resolved = Root or Interfacer.Untrack(LayerHost.CurrentRoot)
	const Display = Interfacer.Untrack(Testing.CurrentDisplay)
	if Display ~= nil and Display.TouchAreas ~= nil then
		return if On then Display.TouchAreas else {}
	elseif Resolved ~= nil then
		return {}
	end
	Watch()
	return ReadRealAreas(On)
end

--[[
Reads the active on-screen keyboard rectangle without allocating Interfacer nodes, or `nil` when hidden.
]]
function TouchControls.KeyboardNow(Root: Instance?): Area?
	const Resolved = Root or Interfacer.Untrack(LayerHost.CurrentRoot)
	const Display = Interfacer.Untrack(Testing.CurrentDisplay)
	if Display ~= nil then
		return Display.Keyboard
	elseif Resolved ~= nil then
		return nil
	end
	return ReadRealKeyboard()
end

--[[
Creates a caller-owned `Interfacer.Node<{ Area }>` tracking active touch control rectangles.
]]
function TouchControls.Areas(): Interfacer.Node<{ Area }>
	Watch()
	const ScopedRoot = LayerHost.ScopedRoot()
	const ScopedDisplay = Testing.CurrentDisplaySource()
	return Interfacer.Computed(function(): { Area }
		const On = EnabledLocal()
		const Display: Testing.DisplayOverride? = if ScopedDisplay ~= nil then Interfacer.Read(ScopedDisplay) else nil
		if Display ~= nil and Display.TouchAreas ~= nil then
			return if On then Display.TouchAreas else {}
		elseif ScopedRoot ~= nil or LayerHost.Root:Get() ~= nil then
			return {}
		end
		Version:Get()
		Interfacer.Responsive.Viewport:Get()
		return ReadRealAreas(On)
	end, SameAreas)
end

--- @ignore
type Keys = { Shown: Interfacer.Node<boolean>, At: Interfacer.Node<Vector2>, Size: Interfacer.Node<Vector2> }
local KeyboardKeys: Keys? = nil

const function GetKeyboardKeys(): Keys?
	if game == nil then
		return nil
	end
	if KeyboardKeys == nil then
		KeyboardKeys = Interfacer.WithOwner(nil, function(): Keys
			const InputLocal = game:GetService("UserInputService")
			return {
				Shown = Interfacer.Property(InputLocal, "OnScreenKeyboardVisible"),
				At = Interfacer.Property(InputLocal, "OnScreenKeyboardPosition"),
				Size = Interfacer.Property(InputLocal, "OnScreenKeyboardSize"),
			}
		end)
	end
	return KeyboardKeys
end

--[[
Creates a caller-owned `Interfacer.Node<Area?>` tracking the active on-screen keyboard rectangle (or `nil` when closed).
]]
function TouchControls.Keyboard(): Interfacer.Node<Area?>
	const KeysLocal = GetKeyboardKeys()
	const ScopedRoot = LayerHost.ScopedRoot()
	const ScopedDisplay = Testing.CurrentDisplaySource()
	return Interfacer.Computed(function(): Area?
		const Display: Testing.DisplayOverride? = if ScopedDisplay ~= nil then Interfacer.Read(ScopedDisplay) else nil
		if Display ~= nil then
			return Display.Keyboard
		elseif ScopedRoot ~= nil or LayerHost.Root:Get() ~= nil then
			return nil
		end
		const Own = KeysLocal
		if Own == nil or not Own.Shown:Get() then
			return nil
		end
		const Corner, Extent = Own.At:Get(), Own.Size:Get()
		if Extent.X <= 0 or Extent.Y <= 0 then
			return nil
		end
		return { Left = Corner.X, Top = Corner.Y, Right = Corner.X + Extent.X, Bottom = Corner.Y + Extent.Y }
	end, SameArea)
end

Testing.Register("TouchControls", {
	Reset = function()
		ClearTouchGuiConns()
		ClearAllBindings()
		for _, Connection in PlayerGuiConns do
			Connection:Disconnect()
		end
		table.clear(PlayerGuiConns)
		if WaitConn ~= nil then
			WaitConn:Disconnect()
			WaitConn = nil
		end
		Watching = false
		WaitingPlayer = nil
		TouchGuiLocal = nil
		Version:Set(0)
		if EnabledNode ~= nil then
			EnabledNode:Destroy()
			EnabledNode = nil
		end
		if KeyboardKeys ~= nil then
			KeyboardKeys.Shown:Destroy()
			KeyboardKeys.At:Destroy()
			KeyboardKeys.Size:Destroy()
			KeyboardKeys = nil
		end
	end,
})

return table.freeze(TouchControls)
