--[[
    Test-only counterfactual. Never installed by Tread or its dev bootstrap.
    The fixture calls invalidate after each edit, team revocation or teleport.
    Stand-in worker cases also pass past=false in the worker settings.
--]]

--!strict
local StrictCover = {}

function StrictCover.install(rig: any): { invalidate: () -> () }
	local server: any = rig.tread.Server
	local store: any = rig:require(server.AntiEsp.Store)
	local turn: any = rig:require(server.Relay.Turn.Store)
	store.failOpen = math.huge
	turn.past.on = false

	local function invalidate()
		-- Suspend every tracked grant until settlement. Do not fake a new
		-- check age or move a held worker's mutation into its frozen view.
		local function suspend()
			-- Previously launched ACKs cannot seed a delta after the barrier.
			for _, view: any in turn.views do
				view.baseFloor = turn.run + 1
			end
			for pair: number = 1, store.pairTop do
				if store.pairSights[pair] ~= store.NONE then
					store.pairSeen[pair] = -math.huge
					store.pairVerdicts[pair] = store.HIDDEN
				end
			end
		end
		if store.holding then
			table.insert(store.held, suspend)
		else
			suspend()
		end
	end

	return { invalidate = invalidate }
end

return StrictCover
