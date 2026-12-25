--[[
    A late edit invalidates the dispatch, even if undone before the
    workers answer. Exercise geometry, viewer policy, pose and life
    changes separately. Normal simulation and valid rounds still run.
--]]

--!strict
local Lockstep = require("../../Fixtures/Server/Lockstep")

local TEAM: number = 7
local TIMEOUT: number = 60

return function (): (boolean, string | nil)
	local side: Lockstep.Side = Lockstep.side({ workers = 2, timeout = TIMEOUT })
	local rig = side.rig
	local key: any = side.keys.Client
	local server: any = side.server
	local seen: any = side.characters.Seen
	local store: any = rig:require(rig.tread.Server.Relay.Store)
	local tick: number = 0

	local function finish()
		side.pool:deliver()
		Lockstep.beat(side, 0)
		tick += 1
	end

	local function reject(label: string, edit: () -> ())
		local blocks: number = #side.blocks
		local heard: number? = store.heard[key]
		Lockstep.beat(side, 1)
		assert(store.out, label)
		edit()
		finish()
		assert(#side.blocks == blocks and store.heard[key] == heard, label)
		assert(#side.Tap.read(buffer.fromstring(side.frames.Client[tick])).blocks == 0, label)
		assert(server:stats().relayDropped == 1 and #rig:reported("stage") == 0, label)
	end

	side.characters.Client:setTeam(TEAM)
	seen:setTeam(TEAM)
	reject("wall during dispatch", function ()
		rig:wall(vector.create(3, rig.floor + 10, 0), vector.create(1, 40, 40))
		server:occlusionChanged(nil, nil)
	end)
	reject("edit and reversal", function ()
		server:occlusionChanged(nil, nil)
		server:occlusionChanged(nil, nil)
	end)
	reject("invisible even to teammates", function ()
		seen:setInvisible(true)
		seen:setInvisible(false)
	end)
	reject("spectate end", function ()
		server:spectate(side.keys.Moderator, nil)
	end)
	reject("new spectator", function ()
		server:spectate(side.keys.Moderator, seen)
	end)
	reject("changed posture", function ()
		seen:setDowned(true)
	end)
	reject("grant and revoke in one hold", function ()
		side.characters.Hidden:setTeam(TEAM)
		side.characters.Hidden:setTeam(nil)
	end)
	reject("replace other character", function ()
		side.characters.Hidden:destroy()
		side.characters.Hidden = server:create(side.keys.Hidden, rig:at(-6, 0))
	end)

	-- The walking NPC and a spectating moderator must not invalidate ordinary simulation.
	local before: number = #side.blocks
	for _ = 1, 4 do
		Lockstep.beat(side, 1)
		finish()
	end
	if server:stats().relayDropped ~= 0 or #side.blocks <= before or #rig:reported("stage") ~= 0 then
		return false, "The first unaffected rounds failed to resume delivery"
	end

	return true, nil
end
