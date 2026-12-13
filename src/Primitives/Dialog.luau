--!strict
-- Dialog owns the CanvasGroup returned by Render. Presence retains it while
-- fading out. Input and focus belong only to the non-exiting branch.
const Interfacer = require("../Core")
const Overlay = require("./Overlay")
const LayerHost = require("./LayerHost")

export type Options = {
	ExitDuration: number?,
	Dismissable: boolean?,
	OutsidePress: boolean?,
}
export type Render = (close: () -> ()) -> CanvasGroup
export type Dialog = {
	read Open: (self: Dialog) -> (),
	read Close: (self: Dialog) -> (),
	read IsOpen: (self: Dialog) -> boolean,
	read GetContent: (self: Dialog) -> CanvasGroup?,
	read Destroy: (self: Dialog) -> (),
}
export type Stack = {
	read GetTop: (self: Stack) -> Dialog?,
	read CloseAll: (self: Stack) -> (),
	read Destroy: (self: Stack) -> (),
}
type Registry = {
	Open: { Dialog },
	Owned: { [Dialog]: boolean },
	Group: Overlay.Group,
}
local Stacks: { [Stack]: Registry } = {}

const function ModalStack(): Stack
	assert(Interfacer.GetOwner(), "ModalStack requires a scope")
	const Registry: Registry = { Open = {}, Owned = {}, Group = Overlay.Group() }
	const Stack: Stack = table.freeze({
		GetTop = function(_self: Stack)
			return Registry.Open[#Registry.Open]
		end,
		CloseAll = function(_self: Stack)
			for Index = #Registry.Open, 1, -1 do
				Registry.Open[Index]:Close()
			end
		end,
		Destroy = function(Self: Stack)
			if not Stacks[Self] then
				return
			end
			Stacks[Self] = nil
			for Handle in table.clone(Registry.Owned) do
				Handle:Destroy()
			end
		end,
	})
	Stacks[Stack] = Registry
	Interfacer.Cleanup(Stack)
	return Stack
end

const function New(Stack: Stack, Render: Render, Options: Options?): Dialog
	assert(Interfacer.GetOwner(), "Dialog requires a scope")
	const Registry = assert(Stacks[Stack], "Dialog requires a live modal stack")
	const Duration = if Options and Options.ExitDuration then Options.ExitDuration else 0.15
	assert(Duration >= 0 and Duration < math.huge, "Invalid dialog exit duration")
	local Content: CanvasGroup? = nil
	local Disposed = false
	local Handle: Dialog
	const Open = Interfacer.Signal(false)

	const function Close()
		local Index = table.find(Registry.Open, Handle)
		if Index then
			table.remove(Registry.Open, Index)
		end
		if not Disposed then
			Open:Set(false)
		end
	end

	const Owner = Interfacer.Scope(function()
		Interfacer.Cleanup(function()
			Close()
			Disposed = true
			Registry.Owned[Handle] = nil
			Open:Destroy()
			Content = nil
		end)
		Interfacer.Presence(Open, function(Exiting, Finish)
			const Success, Surface = pcall(Render, Close)
			if not Success then
				Close()
				error(Surface, 0)
			end
			Content = Surface
			Interfacer.Cleanup(Surface)
			Interfacer.Cleanup(function()
				if Content == Surface then
					Content = nil
				end
			end)
			Interfacer.Cleanup(Surface.Destroying:Connect(function()
				if Content == Surface then
					Close()
				end
			end))
			Interfacer.Mount(function()
				return LayerHost.Portal("modal", Surface)
			end)
			const Fade = Interfacer.Tween(function()
				return if Exiting() then 1 else 0
			end, { Time = Duration })
			Interfacer.Edit(Surface)({
				GroupTransparency = Fade,
				Interactable = function()
					return not Exiting()
				end,
			})
			Interfacer.Effect(function()
				if Exiting() then
					if Duration == 0 or Fade() >= 1 then
						Finish()
					end
					return
				end
				Interfacer.Untrack(function()
					Overlay.HoldModal(false, Surface, {
						Close = Close,
						Dismissable = if Options then Options.Dismissable else nil,
						OutsidePress = if Options then Options.OutsidePress else nil,
						Group = Registry.Group,
					})
				end)
			end)
			return Surface
		end)
	end)
	Handle = table.freeze({
		Open = function(Self: Dialog)
			assert(not Disposed, "Dialog has been destroyed")
			if not Open:Peek() then
				table.insert(Registry.Open, Self)
				Open:Set(true)
			end
		end,
		Close = function(_self: Dialog)
			Close()
		end,
		GetContent = function(_self: Dialog)
			return Content
		end,
		IsOpen = function(_self: Dialog)
			return not Disposed and Open()
		end,
		Destroy = function(_self: Dialog)
			Owner:Destroy()
		end,
	})
	Registry.Owned[Handle] = true
	return Handle
end

return table.freeze({ New = New, ModalStack = ModalStack })
