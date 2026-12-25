--[[
    A death goes to the viewer sent the dying character, on the flush that
    ends its records there, and never to a viewer out of its range or to one
    anti-ESP holds it from, who both have a character of their own
--]]

--!strict
local Environment = require("../../Environment")
local Rig = require("../../Fixtures/Server/Rig")

local Volt = require("@volt")

local CLIENT: string = "src/Network/Client.luau"
local VOLT: string = "ReplicatedStorage.Packages.Volt"
local TICKS: number = 4 -- Ticks for every body to land and every pair to be tested
local FAIL_OPEN: number = 1000 -- Seconds a hidden pair may go untested, so none fails open while the case runs
local WALL_X: number = 12 -- Between the dying character and the viewer it is held from
local WALL_SIZE: vector = vector.create(1, 40, 40) -- Tall and wide enough to block every ray across it

-- A viewer's key and its client side of Tread's scope, with the deaths and the relay blocks it heard
type Viewer = {
	key: any,
	deaths: { number }, -- Each one's dying character, its slot and generation
	blocks: { any }, -- Each block decoded
}

return function (): (boolean, string | nil)
	-- With no changes every record goes whole
	local rig: Rig.Rig = Rig.new(function (_: any, settings: any)
		settings.antiEsp.failOpen = FAIL_OPEN
		settings.relay = { changes = false }
	end)

	local server: any = rig:start()
	local Record: any = rig:require(rig.tread.Codec.Record)
	local Relay: any = rig:require(rig.tread.Server.Relay)
	local Tread: any = rig:require(rig.tread)

	-- A viewer over its own client side, which hears what the server sends its key
	local function viewer(key: any, network: any): Viewer
		local made: Viewer = { key = key, deaths = {}, blocks = {} }
		network.Owner.on(function (_: buffer) end)
		network.Death.on(function (character: number, _: number, _: number, _: number, _: number)
			table.insert(made.deaths, character)
		end)
		network.Relay.on(function (data: buffer)
			local block: any = Tread.decode(Tread.CODEC_VERSION, "relay", data)
			table.insert(made.blocks, block)
		end)
		network.flush()

		return made
	end

	-- A bot's client side is the generated module on the bot's own transport
	local function bot(name: string): Viewer
		local key: any = rig.mock:addBot(name)
		local transport: any = rig.mock:connectBot(key)

		return viewer(
			key,
			Environment.load(CLIENT, {
				[VOLT] = {
					start = function (schema: any): any
						return Volt.start(schema, transport)
					end,
				},
			})
		)
	end

	local playerNetwork: any = rig:require(rig.tread.Network.Client)
	local seeing: Viewer = viewer(rig.mock.players[1], playerNetwork)
	local away: Viewer = bot("Away")
	local walled: Viewer = bot("Walled")
	rig:deliver()

	rig:wall(vector.create(WALL_X, rig.floor, 0), WALL_SIZE)
	server:create(seeing.key, rig:at(0, 0))
	server:create(walled.key, rig:at(WALL_X + 6, 0))
	server:create(away.key, rig:at(2 * rig.settings.relevancy.leave, 0))
	local dying: any = server:create(rig.mock:addBot("Dying"), rig:at(WALL_X - 6, 0))
	local slot: number = dying._slot
	local id: number = Record.id(slot, dying._generation)

	rig:tick(TICKS)
	rig:deliver()

	if not Relay.isSent(seeing.key, slot) then
		return false, "The viewer beside the character was never sent it, so its death proves nothing"
	elseif Relay.isSent(away.key, slot) or Relay.isSent(walled.key, slot) then
		return false, "A viewer out of range or behind the wall was sent the character"
	end

	dying:die(nil)
	table.clear(seeing.blocks)
	rig:deliver()

	if #seeing.deaths ~= 0 then
		return false, "The death reached its viewer before the tick whose flush ends its records"
	end

	rig:tick(1)
	rig:deliver()

	local hides: number, records: number = 0, 0
	for _, block: any in seeing.blocks do
		for _, hide: any in block.hides do
			hides += hide.slot == slot and 1 or 0
		end

		for _, record: any in block.records do
			records += record.slot == slot and 1 or 0
		end
	end

	if #seeing.deaths ~= 1 or seeing.deaths[1] ~= id then
		return false, `The viewer sent the character heard {#seeing.deaths} deaths, not its one`
	elseif hides ~= 1 or records ~= 0 then
		return false, `The death's flush carried {hides} hides and {records} records of it, not one hide alone`
	end

	-- Ticks on, for a death sent late
	rig:tick(TICKS)
	rig:deliver()

	if #away.deaths ~= 0 then
		return false, `The viewer out of range heard {#away.deaths} deaths of a character it was never sent`
	elseif #walled.deaths ~= 0 then
		return false, `The viewer behind the wall heard {#walled.deaths} deaths of a character it was never sent`
	elseif #seeing.deaths ~= 1 then
		return false, `The viewer sent the character heard its death {#seeing.deaths} times`
	end

	return true, nil
end
