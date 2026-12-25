--[[
    A body and a sleeper each revealed with a look are drawn in a rig taken
    out in that look and left in it, whether the slot table announced the
    slot before the reveal came or, as a death's body may meet it, only after
--]]

--!strict
local Handle = require("../../Fixtures/Client/Handle")

local GENERATION: number = 1
local TICK: number = 50 -- The first reveal's relay tick, each next one a tick on
local AT: vector = vector.create(3, 0, -4)

type Row = {
	slot: number,
	kind: string,
	late: boolean, -- Whether its slot table entry comes after its reveal
	outfit: { [string]: number },
}

local ROWS: { Row } = {
	{ slot = 11, kind = "Body", late = false, outfit = { head = 12, shirt = 4 } },
	{ slot = 12, kind = "Sleeper", late = false, outfit = { head = 7, pants = 9 } },
	{ slot = 13, kind = "Body", late = true, outfit = { torso = 21, face = 3 } },
	{ slot = 14, kind = "Sleeper", late = true, outfit = { leg = 5, shirt = 30 } },
}

-- A look's items written out in order of their fields' names, so two compare by their text
local function worn(outfit: { [string]: number }): string
	local items: { string } = {}
	for field: string, item: number in outfit do
		table.insert(items, `{field} {item}`)
	end

	table.sort(items)

	return table.concat(items, ", ")
end

return function (): (boolean, string | nil)
	local rig: any = Handle.new()
	local pool: any = rig.pool
	local spawned: { any } = {}
	rig.handle:onSpawned(function (slot: any, _: any)
		table.insert(spawned, slot)
	end)

	rig.handshake()

	for index: number, row: Row in ROWS do
		local entry: { [string]: any } = { slot = row.slot, generation = GENERATION, rig = "A" }
		if not row.late then
			rig.slots({ entry })
		end

		rig.relay({
			tick = TICK + index,
			reveals = { { slot = row.slot, generation = GENERATION, kind = row.kind } },
			looks = { { slot = row.slot, generation = GENERATION, outfit = row.outfit } },
			records = { { slot = row.slot, generation = GENERATION, position = AT } },
		})

		if row.late then
			if #pool.of("checkout") ~= index - 1 then
				return false, `The {row.kind} in slot {row.slot} was drawn before the slot table announced it`
			end

			rig.slots({ entry })
		end

		local checkouts: { any } = pool.of("checkout")
		local taken: any = checkouts[index]
		local told: any = spawned[index]
		if #checkouts ~= index then
			return false, `The {row.kind} revealed in slot {row.slot} left {#checkouts} rigs out, not {index}`
		elseif #spawned ~= index then
			return false, `The {row.kind} revealed in slot {row.slot} left {#spawned} spawns told, not {index}`
		elseif taken.slot ~= row.slot or told.kind ~= row.kind then
			return false, `The {row.kind} revealed in slot {row.slot} was drawn in slot {taken.slot} as a {told.kind}`
		elseif worn(taken.outfit) ~= worn(row.outfit) then
			local look: string = `[{worn(taken.outfit)}], not its reveal's [{worn(row.outfit)}]`
			return false, `The {row.kind} in slot {row.slot} was drawn wearing {look}`
		end

		-- Each look came before its rig was out, so nothing is left to put on one
		local again: any = pool.of("dress")[1]
		if again then
			return false, `The rig drawn in slot {again.slot} in its look was dressed again, in [{worn(again.outfit)}]`
		end
	end

	return true, nil
end
