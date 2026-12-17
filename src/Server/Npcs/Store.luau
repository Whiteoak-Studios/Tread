--[[
    The NPCs' shared state: every live NPC in slot order, the landing
    callback and the clock start was handed, and the waits a budget has
    made, each a field the Npcs files read and write here
--]]

--!strict
--!native
local Types = require(script.Parent.Parent.Config.Types.Npc)

type Landed = Types.Landed
type Npc = Types.Npc

local Store = {
	bodies = {} :: { Npc }, -- Every live NPC, in slot order
	onLanded = nil :: Landed?,
	clock = os.clock, -- Seconds, which a budgeted walk is timed on
	waited = 0, -- The NPC steps a budget has made wait since start
}

return Store
