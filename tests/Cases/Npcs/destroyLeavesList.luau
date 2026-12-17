--[[
    Destroying an NPC takes it out of the list the npcs stage steps, so a
    destroyed body is not kept there, and the NPCs left stay in slot order
--]]

--!strict
local Environment = require("../../Environment")

local STAGE: string = "tests/Fixtures/Npcs/Stage.luau"
local STORE: string = "src/Server/Npcs/Store.luau"
local STORE_PATH: string = "ReplicatedStorage.Packages.Tread.Server.Npcs.Store"

return function (): (boolean, string | nil)
	-- The real store, handed to the stage so the case reads the list Npcs and its methods share
	local store: any = Environment.load(STORE)
	local stage: any = Environment.load(STAGE, { [STORE_PATH] = store })
	stage.start()

	local resting: number = stage.resting
	local first: any = stage.Npcs.create(vector.create(-20, resting, -10), 0)
	local middle: any = stage.Npcs.create(vector.create(-20, resting, 0), 0)
	local last: any = stage.Npcs.create(vector.create(-20, resting, 10), 0)

	local bodies: { any } = store.bodies
	if #bodies ~= 3 or bodies[1] ~= first or bodies[2] ~= middle or bodies[3] ~= last then
		return false, `Three NPCs made a stepping list of {#bodies}, not the three in slot order`
	end

	middle:destroy()

	if table.find(bodies, middle) then
		return false, `The destroyed NPC in slot {middle.slot} was still in the stepping list`
	elseif #bodies ~= 2 then
		return false, `After one of three was destroyed the stepping list held {#bodies} NPCs, not 2`
	elseif bodies[1] ~= first or bodies[2] ~= last then
		return false, `The NPCs left were not the first and last in slot order: {bodies[1].slot} and {bodies[2].slot}`
	end

	return true, nil
end
