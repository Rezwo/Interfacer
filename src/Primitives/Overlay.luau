--!strict
--[[
Global overlay coordinator: tracks open modal surfaces and overlay groups, hides `CoreGui` touch controls while modals
are open, tracks open floats so modals or newer floats can dismiss older ones, and retires transient watches.

```luau
Overlay.hold(exiting, function()
	local layer = DismissableLayer.new(surface, { onDismiss = close })
	return function()
		layer:Destroy()
	end
end)
```
]]

const CoreGui = require("./CoreGui")
const DismissableLayer = require("./DismissableLayer")
const Interfacer = require("../Core")
const Testing = require("./Testing")

const Warn: (string) -> () = (warn :: any) or print

--[[
Handle returned by `Overlay.group()` for coordinating and dismissing a set of related overlays together.
]]
export type Group = {
	--[[
	Invokes each grouped overlay's close callback, newest first.
	]]
	read CloseAll: () -> (),
	--[[
	Returns the number of overlays currently registered in the group.
	]]
	read Count: () -> number,
}

--[[
Configuration passed to `Overlay.holdModal`.
]]
export type HoldModalOptions = {
	--[[
	Callback invoked on outside press, Escape, gamepad B, or `group.closeAll()`.
	]]
	Close: () -> (),
	--[[
	Whether Escape, gamepad B, and outside clicks may call `close` (default `true`); when `false`, the modal still holds
	its place on the layer stack.
	]]
	Dismissable: boolean?,
	--[[
	Whether an outside pointer press dismisses the modal (default `true`).
	]]
	OutsidePress: boolean?,
	--[[
	Group to join while open (defaults to `Overlay.currentGroup()`).
	]]
	Group: Group?,
	--[[
	Open stamp (`Overlay.openStamp()`); closes only floats opened before this stamp.
	]]
	Opened: number?,
	--[[
	Reactive gate controlling when gamepad focus traps inside the modal surface.
	]]
	Ready: Interfacer.Reactive<boolean>?,
}

--- @ignore
type Member = { Close: () -> () }
--- @ignore
type Float = { Owner: () -> Instance?, Close: () -> (), Tooltip: boolean, Opened: number }

const Overlay = {}

const GroupContext = Interfacer.Context(nil :: Group?)
const GroupMembers: { [Group]: { Member } } = setmetatable({}, { __mode = "k" }) :: any

const ModalSurfaces = Interfacer.WithOwner(nil, function(): Interfacer.State<{ GuiObject }>
	return Interfacer.Signal({} :: { GuiObject })
end)
--[[
Read-only boolean node that is `true` while at least one modal surface is open.
]]
Overlay.ModalOpen = Interfacer.WithOwner(nil, function(): Interfacer.Node<boolean>
	return Interfacer.Computed(function(): boolean
		return #ModalSurfaces:Get() > 0
	end)
end) :: Interfacer.Node<boolean>

--[[
Read-only node holding the topmost currently open modal `GuiObject`, or `nil` when none are open.
]]
Overlay.ForemostModal = Interfacer.WithOwner(nil, function(): Interfacer.Node<GuiObject?>
	return Interfacer.Computed(function(): GuiObject?
		const Surfaces = ModalSurfaces:Get()
		return Surfaces[#Surfaces]
	end)
end) :: Interfacer.Node<GuiObject?>

const Floats: { Float } = {}
const ModalReleases: { () -> () } = {}
local Opens = 0

--[[
Returns a monotonically increasing open stamp so same-frame overlays close older floats without dismissing newer ones.
]]
function Overlay.OpenStamp(): number
	Opens += 1
	return Opens
end

--[[
Creates an overlay `Group` whose registered members close together newest-first when `closeAll()` runs.
]]
function Overlay.Group(): Group
	const List: { Member } = {}
	const GroupLocal: Group = table.freeze({
		CloseAll = function()
			const OpenLocal = table.clone(List)
			for Index = #OpenLocal, 1, -1 do
				const Succeeded, Problem = pcall(OpenLocal[Index].Close)
				if not Succeeded then
					Warn(`[InterfacerPrimitives] Overlay couldn't close a grouped overlay: {Problem}`)
				end
			end
		end,
		Count = function(): number
			return #List
		end,
	})
	GroupMembers[GroupLocal] = List
	return GroupLocal
end

--[[
Sets `group` as the active overlay group context for the duration of `fn()`.
]]
function Overlay.ProvideGroup<R>(GroupLocal: Group, Fn: () -> R): R
	return GroupContext:Provide(GroupLocal, Fn)
end

--[[
Returns the active overlay `Group` from `Overlay.provideGroup`, or `nil` when none is provided.
]]
function Overlay.CurrentGroup(): Group?
	return GroupContext:Get()
end

--[[
Registers `close` in `group` (defaulting to `Overlay.currentGroup()`) and returns a leave callback (also cleaned up
with the caller's scope if present).
]]
function Overlay.JoinGroup(Close: () -> (), GroupLocal: Group?): () -> ()
	const Target = GroupLocal or GroupContext:Get()
	const List = if Target ~= nil then GroupMembers[Target] else nil
	if List == nil then
		return function() end
	end
	const MemberLocal: Member = { Close = Close }
	table.insert(List, MemberLocal)
	local Joined = true
	const function Leave()
		if not Joined then
			return
		end
		Joined = false
		const Index = table.find(List, MemberLocal)
		if Index ~= nil then
			table.remove(List, Index)
		end
	end
	if Interfacer.GetOwner() ~= nil then
		Interfacer.Cleanup(Leave)
	end
	return Leave
end

--[[
Runs `fn` once, deferred by one frame, after `element` has held a non-nil value and returned to `nil`.
]]
function Overlay.WhenGone<T>(Element: Interfacer.Node<T>, Fn: () -> ()): Interfacer.Node<nil>
	const Slot = Interfacer.Clock.Slot()
	local Shown = false
	local Fired = false
	local Ended = false
	local Watch: Interfacer.Node<nil>
	Watch = Interfacer.Effect(function()
		if Element:Get() ~= nil then
			Shown = true
			Fired = false
			Slot.Cancel()
		elseif Shown and not Fired then
			Fired = true
			Slot.Defer(function()
				if Ended or Element:Peek() ~= nil then
					Fired = false
					return
				end
				Watch:Destroy()
				Fn()
			end)
		end
	end)
	Watch:OnDestroy(function()
		Ended = true
		Slot.Cancel()
	end)
	return Watch
end

--[[
Registers `surface` as an open modal until the returned release callback runs (hiding Roblox's CoreGui touch controls
while any modal is counted).
]]
function Overlay.CountModal(Surface: GuiObject): () -> ()
	const Surfaces = table.clone(ModalSurfaces:Peek())
	table.insert(Surfaces, Surface)
	ModalSurfaces:Set(Surfaces)
	const HoldTouch = Interfacer.WithOwner(nil, function(): () -> ()
		return CoreGui.Hide({ TouchControls = true })
	end)
	local Counted = true
	const function Release()
		if Counted then
			Counted = false
			const Remaining = table.clone(ModalSurfaces:Peek())
			const Index = table.find(Remaining, Surface)
			if Index then
				table.remove(Remaining, Index)
			end
			ModalSurfaces:Set(Remaining)
			HoldTouch()
		end
	end
	if Interfacer.GetOwner() ~= nil then
		Interfacer.Cleanup(Release)
	end
	return Release
end

--[[
Runs `attach()` immediately when `exiting` is `false` and invokes its returned release callback once as soon as `exiting`
turns `true` or the owning scope disposes.
]]
function Overlay.Hold(Exiting: Interfacer.Reactive<boolean>, Attach: () -> () -> ())
	if Interfacer.Raw(Exiting) == true then
		return
	end
	local Release: (() -> ())? = Attach()
	local Watch: Interfacer.Node<nil>? = nil
	local Finished = false
	const function Finish()
		Finished = true
		if Watch ~= nil then
			const W = Watch
			Watch = nil
			Interfacer.Dispose(W)
		end
		const Pending = Release
		Release = nil
		if Pending then
			Pending()
		end
	end
	Watch = Interfacer.Effect(function()
		if Interfacer.Read(Exiting) == true then
			Finish()
		end
	end)
	if Finished and Watch ~= nil then
		const W = Watch
		Watch = nil
		Interfacer.Dispose(W)
	end
	if Interfacer.GetOwner() ~= nil then
		Interfacer.Cleanup(Finish)
	end
end

--[[
Registers an open float with an `owner()` lookup, `close` callback, optional `tooltip` flag, and `opened` stamp,
returning an unregister callback (also cleaned up with the caller's scope if present).
]]
function Overlay.Float(Owner: () -> Instance?, Close: () -> (), Tooltip: boolean?, Opened: number?): () -> ()
	const Entry: Float = {
		Owner = Owner,
		Close = Close,
		Tooltip = Tooltip == true,
		Opened = Opened or Overlay.OpenStamp(),
	}
	table.insert(Floats, Entry)
	local Active = true
	const function Unfloat()
		if not Active then
			return
		end
		Active = false
		const Index = table.find(Floats, Entry)
		if Index ~= nil then
			table.remove(Floats, Index)
		end
	end
	if Interfacer.GetOwner() ~= nil then
		Interfacer.Cleanup(Unfloat)
	end
	return Unfloat
end

--[[
Closes open floats whose owner is `nil` or outside `over` (restricting to tooltips when `tooltipsOnly` is `true`, and
skipping floats opened after `opened`).
]]
function Overlay.CloseFloats(Over: GuiObject, TooltipsOnly: boolean?, Opened: number?)
	for _, Entry in table.clone(Floats) do
		if table.find(Floats, Entry) == nil then
			continue
		end
		if TooltipsOnly and not Entry.Tooltip then
			continue
		end
		if Opened and Entry.Opened > Opened then
			continue
		end
		const Owner = Entry.Owner()
		const Descendant = Owner ~= nil
			and type((Owner :: any).IsDescendantOf) == "function"
			and Owner:IsDescendantOf(Over)
		if Owner == nil or not (Owner == Over or Descendant) then
			pcall(Entry.Close)
		end
	end
end

--[[
Coordinates a modal surface across `Overlay.hold`: closes older floats, pushes a `DismissableLayer` with focus trapping,
joins the active or provided `Overlay.Group`, and increments `Overlay.countModal`.
]]
function Overlay.HoldModal(Exiting: Interfacer.Reactive<boolean>, Surface: GuiObject, Options: HoldModalOptions)
	const Close = Options.Close
	const Dismissable = Options.Dismissable ~= false
	Overlay.Hold(Exiting, function(): () -> ()
		Overlay.CloseFloats(Surface, false, Options.Opened)
		const Layer = DismissableLayer.New(Surface, {
			OnDismiss = function()
				if Dismissable then
					Close()
				end
			end,
			OutsidePress = Dismissable and Options.OutsidePress ~= false,
			Escape = Dismissable,
			PassThrough = false,
			Focus = { Ready = Options.Ready },
		})
		const Leave = Overlay.JoinGroup(Close, Options.Group)
		const Uncount = Overlay.CountModal(Surface)
		const function Release()
			const Idx = table.find(ModalReleases, Release)
			if Idx ~= nil then
				table.remove(ModalReleases, Idx)
			end
			Uncount()
			Leave()
			Layer:Destroy()
		end
		table.insert(ModalReleases, Release)
		return Release
	end)
end

Testing.Register("Overlay", {
	Reset = function()
		for _, Release in table.clone(ModalReleases) do
			Release()
		end
		table.clear(ModalReleases)
		ModalSurfaces:Set({})
		table.clear(Floats)
		Opens = 0
	end,
})

return table.freeze(Overlay)
