--[[
    The NPCs' refusals of a call before start, a command they can't hold and
    a destroyed NPC's calls name the line that called the member
--]]

--!strict
local Environment = require("../../Environment")

local STAGE: string = "tests/Fixtures/Npcs/Stage.luau"
local DOOMED_Z: number = 10 -- Studs along z the NPC destroyed stands from the live one

-- A member's call, its one statement on the line after its function opens, and the words its refusal opens with
type Row = { call: () -> (), says: string }

--[[
    Why the first row whose refusal names another line than its call did,
    or nil
--]]

local function misplaced(rows: { Row }): string?
	for _, row: Row in rows do
		local passed: boolean, message: any = pcall(row.call)
		local at: string = `{debug.info(row.call, "s")}:{debug.info(row.call, "l") + 1}: {row.says}`

		if passed then
			return `The call meant to open "{row.says}" was taken`
		elseif string.find(tostring(message), at, 1, true) ~= 1 then
			return `A refusal read "{message}", where it names the line that called it, {at}`
		end
	end

	return nil
end

return function (): (boolean, string | nil)
	local stage: any = Environment.load(STAGE)
	local Npcs: any = stage.Npcs
	local at: vector = vector.create(-20, stage.resting, 0)

	local early: string? = misplaced({
		{
			call = function ()
				Npcs.create(at, 0)
			end,
			says = "Npcs.create ran before Npcs.start",
		},
		{
			call = function ()
				Npcs.step(1)
			end,
			says = "Npcs.step ran before Npcs.start",
		},
	})
	if early then
		return false, early
	end

	stage.start()

	local npc: any = Npcs.create(at, 0)
	local doomed: any = Npcs.create(vector.create(-20, stage.resting, DOOMED_Z), 0)
	doomed:destroy()

	local order: any = stage.order()
	order.aim = "yes"

	local late: string? = misplaced({
		{
			call = function ()
				npc:command(1)
			end,
			says = "npc:command takes a command table",
		},
		{
			call = function ()
				npc:command(order)
			end,
			says = "npc:command takes the sprint and aim levels",
		},
		{
			call = function ()
				doomed:command(stage.order())
			end,
			says = "npc:command ran on an NPC already destroyed",
		},
		{
			call = function ()
				doomed:setAwake(true)
			end,
			says = "npc:setAwake ran on an NPC already destroyed",
		},
		{
			call = function ()
				doomed:destroy()
			end,
			says = "npc:destroy ran on an NPC already destroyed",
		},
	})
	if late then
		return false, late
	end

	return true, nil
end
