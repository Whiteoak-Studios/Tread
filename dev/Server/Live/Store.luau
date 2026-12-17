--[[
    The experience's DataStore the live runs' reports are saved to: opening
    it, and writing one key in a few tries a wait apart
--]]

--!strict
local DataStoreService = game:GetService("DataStoreService")
local ServerScriptService = game:GetService("ServerScriptService")

local STORE: string = require(ServerScriptService.Server.Config.Live).queue.store
local TRIES: number = require(ServerScriptService.Server.Config.Live).queue.tries
local RETRY_WAIT: number = require(ServerScriptService.Server.Config.Live).queue.retryWait

local Store = {}

-- The experience's DataStore the reports are saved to, or nil and why it did not open
function Store.open(): (DataStore?, any)
	local opened: boolean, result: any = pcall(function (): DataStore
		return DataStoreService:GetDataStore(STORE)
	end)
	if not opened then
		return nil, result
	end

	return result, nil
end

--[[
    Writes one key of the queue's DataStore, each try under its own pcall,
    up to TRIES tries a wait apart, and gives the last try's failure, nil
    once one took
--]]

function Store.save(store: DataStore, key: string, value: any): string?
	local failure: any = nil

	for try: number = 1, TRIES do
		local saved: boolean, problem: any = pcall(function ()
			store:SetAsync(key, value)
		end)
		if saved then
			return nil
		end

		failure = problem
		if try < TRIES then
			task.wait(RETRY_WAIT)
		end
	end

	return tostring(failure)
end

return Store
