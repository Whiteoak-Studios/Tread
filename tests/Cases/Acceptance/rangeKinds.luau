--[[
    A viewer who sprints into range of a walking NPC, then of a sleeper, is
    revealed each once at its place, the sleeper in its look, sent nothing of
    either before, and sent the NPC's place on every tick after
--]]

--!strict
local Rig = require("../../Fixtures/Server/Rig")

local EAST: number = -math.pi / 2 -- A yaw that looks along +X, down the floor's one lane clear of its parts
local NPC_RANGE: number = 50 -- In place of the example's, whose 800 and 500 studs the fixture floor can't hold
local SLEEPER_RADIUS: number = 40
local TICKS: number = 45 -- Long enough for the viewer to come into range of both, and short of the Move rate's burst
local OUTFIT: { [string]: number } = { head = 12, shirt = 4, pants = 9 }

type Target = {
	kind: string,
	slot: number,
	range: number,
	wait: number, -- Relay ticks from the first in range to its reveal
	followed: boolean, -- Whether a record goes on every tick after it
	place: () -> any,
	look: string?, -- Its look's packed bytes
	entered: number?, -- The first tick in range
}

-- The entries of a list that name a slot
local function naming(entries: { any }, slot: number): { any }
	local found: { any } = {}
	for _, entry: any in entries do
		if entry.slot == slot then
			table.insert(found, entry)
		end
	end

	return found
end

--[[
    Why what a tick's blocks said of a target isn't what the tick owes it:
    nothing before its reveal, its reveal with its place and look on the
    tick due, and after that no second reveal and each place it moved to
--]]

local function wrong(target: Target, tick: number, seen: { [string]: { any } }, close: number): string?
	local reveals: { any } = naming(seen.reveals, target.slot)
	local records: { any } = naming(seen.records, target.slot)
	local due: number = target.entered and target.entered + target.wait or math.huge

	if tick < due then
		if #reveals + #records ~= 0 then
			return `sent {#reveals} reveals and {#records} records, before its reveal was due`
		end

		return nil
	elseif tick > due and #reveals ~= 0 then
		return "revealed a second time"
	elseif tick > due and not target.followed then
		return nil
	elseif #records ~= 1 or (records[1].position - target.place()).Magnitude > close then
		return `sent {#records} records, not one at its place {target.place()}`
	elseif tick > due then
		return nil
	elseif #reveals ~= 1 or reveals[1].kind ~= target.kind then
		return `revealed {#reveals} times on the tick its reveal was due, not once as its kind`
	end

	local worn: any = naming(seen.looks, target.slot)[1]
	if target.look and not (worn and worn.look and buffer.tostring(worn.look) == target.look) then
		return "revealed without the look it wears"
	end

	return nil
end

return function (): (boolean, string | nil)
	-- With no game fields the client's one wire is a whole command, and with no changes every record goes whole
	local rig: Rig.Rig = Rig.new(function (shared: any, settings: any)
		shared.fields.command = {}
		settings.relay = { changes = false }
		settings.npcs.range = NPC_RANGE
		settings.npcs.near = NPC_RANGE
		settings.sleepers.radius = SLEEPER_RADIUS
	end)

	local server: any = rig:start()
	local Tread: any = rig:require(rig.tread)
	local Command: any = rig:require(rig.tread.Codec.Command)
	local Constants: any = rig:require(rig.tread.Constants)
	local Fields: any = rig:require(rig.tread.Codec.Fields)
	local client: any = rig:require(rig.tread.Network.Client)
	local layout: any = Fields.compile(rig.shared.fields)

	local newest: number = 0
	local seen: { [string]: { any } } = { reveals = {}, records = {}, looks = {} }
	client.Owner.on(function (_: buffer) end)
	client.Relay.on(function (data: buffer)
		local block: any = Tread.decode(Tread.CODEC_VERSION, "relay", data)
		newest = block.sequence

		for name: string, list: { any } in seen do
			table.move(block[name], 1, #block[name], #list + 1, list)
		end
	end)

	client.flush()
	rig:deliver()

	local viewer: any = server:create(rig.mock.players[1], rig:at(-36, 0))
	local npc: any = server:createNpc(rig:at(34, -20))
	local lying: any = rig:at(30, 10)
	local sleeper: any = server:createSleeper(lying, OUTFIT)

	local walk: any = Command.new()
	walk.forward = -1
	npc:command(walk)

	local packed: buffer = buffer.create(Constants.MAX_LOOK)
	local look: string = buffer.readstring(packed, 0, Fields.write(layout.slot, OUTFIT, packed, 0))
	local targets: { Target } = {
		{
			kind = "Npc",
			slot = npc._slot,
			range = NPC_RANGE,
			wait = 0,
			followed = true,
			place = function (): any
				return npc:getState().root
			end,
		},
		{
			-- Anti-ESP holds a pair it has never tested, so the slice after the first tick in range has to clear it
			kind = "Sleeper",
			slot = sleeper._slot,
			range = SLEEPER_RADIUS,
			wait = 1,
			followed = false,
			look = look,
			place = function (): any
				return lying.Position
			end,
		},
	}

	local run: any = Command.new()
	run.forward = 1
	run.sprint = true
	run.yaw = EAST
	local wire: any = Command.wire()
	Command.write(run, wire, layout, { lean = rig.shared.step.lean, headCone = rig.shared.step.headCone })

	for tick: number = 1, TICKS do
		client.Move.fire(tick, newest, 0, 0, { wire })
		client.flush()
		rig:deliver()

		for _, list: { any } in seen do
			table.clear(list)
		end

		rig:tick(1)
		rig:deliver()

		for _, target: Target in targets do
			local away: number = (target.place() - viewer:getState().root).Magnitude
			if tick == 1 and away <= target.range then
				return false, `The {target.kind} started {away} studs off, inside its {target.range}`
			elseif target.entered == nil and away <= target.range then
				target.entered = tick
			end

			local why: string? = wrong(target, tick, seen, Constants.RECORD_HEIGHT_QUANTUM)
			if why then
				return false,
					`On tick {tick} the {target.kind}, {away} studs off and in range from {target.entered}, was {why}`
			end
		end
	end

	for _, target: Target in targets do
		if target.entered == nil or target.entered + target.wait >= TICKS then
			return false, `The viewer never came into the {target.kind}'s {target.range} studs in {TICKS} ticks`
		end
	end

	return true, nil
end
