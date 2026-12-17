--[[
    What this screen shows of the rig pool: where a slot's drawn rig stands,
    the spectated target's rig, the spectate outline over the rigs drawn in
    it, and which parts of the local player's own body show
--]]

--!strict
local View = {}

local FirstPerson = require(script.Parent.FirstPerson)
local Types = require(script.Parent.Parent.Config.Types.Rigs)

local OUTLINED: string = "TreadOutlined" -- The model the outlined rigs are drawn in, under the one Highlight
local THROUGH_WALLS: Enum.HighlightDepthMode = Enum.HighlightDepthMode.AlwaysOnTop -- The outline shows through walls

type Entry = Types.Entry
type Rigs = Types.Rigs
type Spectate = Types.Spectate

--[[
    Where a slot's drawn rig stands in the world: the feet its last pose
    inside the draw distance put it at. A rider's is on its platform's copy
    as that pose drew it, where the state it was posed from may be back in
    its platform's space. A rig no pose has drawn for its slot has none, or
    the place the slot it was pooled from left it
--]]

function View.placeOf(self: Rigs, slot: number): vector?
	return self:_entry(slot, "placeOf").placed
end

--[[
    Names the spectated target's slot, whose world rig takes the local
    player's own "rig" setting on this screen as their own does, its look
    and held item included; nil for none. Its rig must be checked out, and
    the slot is let go of when the rig is released or becomes a body
--]]

function View.watch(self: Rigs, slot: number?)
	if slot == nil then
		self._watched = nil
		self._firstPerson:watch(nil)

		return
	end

	local entry: Entry = self:_entry(slot, "watch")
	self._watched = slot
	self._firstPerson:watch(entry.rig)
end

--[[
    Draws a slot's rig under the spectate outline, one Highlight over the
    model every outlined rig is drawn in, seen through walls in the client
    settings' spectate.outline, or back out of it. A body is never outlined
--]]

function View.outline(self: Rigs, slot: number, outlined: boolean)
	local entry: Entry = self:_entry(slot, "outline")
	if type(outlined) ~= "boolean" then
		error(`Rigs.outline takes outlined as a boolean, not a {typeof(outlined)}`, 2)
	elseif outlined and self._settings.spectate == nil then
		error("Rigs.outline needs the client settings' spectate.outline, and the pool was given none", 2)
	elseif entry.outlined == outlined or entry.body or entry.dying then
		return
	end

	entry.outlined = outlined
	if entry.drawn then
		entry.rig.Parent = self:_holder(entry)
	end
end

-- What a drawn rig is parented to: the outlined model while it is outlined, the pool's folder otherwise
function View._holder(self: Rigs, entry: Entry): Instance
	if not entry.outlined then
		return self._folder
	end

	local container: Model? = self._container
	if container then
		return container
	end

	-- One Highlight over a model, since Roblox is reported to draw only so many at once. Outline has checked
	-- the pool was given its settings
	local outline: index<Spectate, "outline"> = (self._settings.spectate :: Spectate).outline
	local made: Model = Instance.new("Model")
	made.Name = OUTLINED

	local highlight: Highlight = Instance.new("Highlight")
	highlight.Adornee = made
	highlight.DepthMode = THROUGH_WALLS
	highlight.FillColor = outline.fill
	highlight.FillTransparency = outline.fillTransparency
	highlight.OutlineColor = outline.outline
	highlight.OutlineTransparency = outline.outlineTransparency
	highlight.Parent = made

	made.Parent = self._folder
	self._container = made

	return made
end

--[[
    Shows or hides part of the local player's own body on this screen: the
    first-person copy's arms or chest, the whole copy, or the world rig,
    each setting kept from one body to the next
--]]

function View.show(self: Rigs, part: FirstPerson.Part, shown: boolean)
	local problem: string? = FirstPerson.refuse(part, shown)
	if problem then
		error(`Rigs.show {problem}`, 2)
	end

	self._firstPerson:show(part, shown)
end

return View
