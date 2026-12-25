--[[
    Opening a stationary pair's path must reach the client through the
    scheduler, Volt and interpolation, including reveal and hide retries.
    Keep the reference's history and hold distinct from the strict trial.
--]]

--!strict
local Delivery = require("../../Fixtures/AntiEsp/CoverDelivery")

local FIRST: { [string]: number } = { normal = 16, delay = 27, loss = 19, reorder = 19 }

local function check(result: Delivery.Result)
	local profile: string = result.profile
	local strict: boolean = result.strict
	local label: string = `{profile}, strict={strict}`
	assert(result.eligible == result.opened and result.clear == 22, `{label}: edit did not clear both clocks`)
	assert(result.drawn == FIRST[profile], `{label}: first draw at {result.drawn}`)
	assert(result.blocked == 45 and result.gone and result.gone >= result.closed, `{label}: hide missing or early`)
	assert(result.revoked == (if strict then result.closed else 111), `{label}: grant lifetime changed`)
	if strict then
		assert(result.sample == result.drawn and result.ordinary == FIRST[profile] + 6, `{label}: one-sample draw`)
	end

	local firstReveal: number? = nil
	local firstHide: number? = nil
	local lost: number = 0
	local reordered: number = 0
	local latest: number = 0
	local covered: number = 0
	local held: number = 0
	for _, row: Delivery.Row in result.rows do
		assert(row.launched == row.queued and row.tick * 3 == row.queued, `{label}: unmatched launch`)
		if row.current > 0 then
			assert(row.reason == "Clear" or (not strict and row.reason == "Hold"), `{label}: unauthorized send`)
			if row.queued >= result.closed then
				held += row.current
			end
		end
		if strict then
			assert(row.past == 0, `{label}: unexpected backfill`)
		end
		local received: number? = row.received
		if row.lost then
			lost += 1
			assert(not received, `{label}: lost packet arrived`)
			continue
		end
		assert(received and received > row.queued, `{label}: missing delivery`)
		if received < latest then
			reordered += 1
		end
		latest = math.max(latest, received)
		if row.reveals > 0 then
			firstReveal = math.min(firstReveal or math.huge, received)
			covered += row.coveredPast
			assert(row.current == 1, `{label}: incomplete reveal`)
		elseif row.hides > 0 then
			firstHide = math.min(firstHide or math.huge, received)
		end
	end

	assert(firstReveal == result.drawn and firstHide and firstHide <= result.gone, `{label}: delivery mismatch`)
	assert(lost == (if profile == "loss" then 2 else 0), `{label}: lost {lost}`)
	assert((reordered > 0) == (profile == "reorder"), `{label}: out of order {reordered}`)
	assert(held == (if strict then 0 else 1), `{label}: {held} current records after closure`)
	assert((covered > 0) == not strict, `{label}: {covered} received records from behind the door`)
end

return function (): (boolean, string?)
	for _, profile: string in { "normal", "delay", "loss", "reorder" } do
		check(Delivery.run(profile, false))
		check(Delivery.run(profile, true))
	end

	return true, nil
end
