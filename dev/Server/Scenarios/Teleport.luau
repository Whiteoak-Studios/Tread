--[[
    character:teleport on bots on a floor of the scenario's own and on the
    real player along the plaza: when each lands, what the landing sets, a
    replaced, a cancelled and a refused teleport, and the timeout path
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)

local Constants = require(Packages.Tread.Constants)

local Across = require(ServerScriptService.Server.Functions.Across)
local Game = require(ServerScriptService.Server.Game)
local JudgeLanding = require(ServerScriptService.Server.Scenarios.Staff.JudgeLanding)
local PlazaTeleport = require(ServerScriptService.Server.Scenarios.Staff.PlazaTeleport)
local Testbed = require(ServerScriptService.Server.Scenarios.Staff.Testbed)
local Types = require(ServerScriptService.Server.Scenarios.Staff.Config.Types.Testbed)

local PLAY_BOUND: number = Constants.PLAY_BOUND
local CENTER: Vector3 = require(ServerScriptService.Server.Config.Staff).teleport.center
local PLATFORM: number = require(ServerScriptService.Server.Config.Staff).teleport.platform
local DECK: Vector3 = require(ServerScriptService.Server.Config.Staff).teleport.deck
local HEIGHT: number = require(ServerScriptService.Server.Config.Staff).teleport.height
local WALKING: number = require(ServerScriptService.Server.Config.Staff).teleport.walking
local CANCEL: number = require(ServerScriptService.Server.Config.Staff).teleport.cancel
local SPOTS = require(ServerScriptService.Server.Config.Staff).teleport.spots
local SETTLE: number = require(ServerScriptService.Server.Config.Staff).waits.settle
local LANDING: number = require(ServerScriptService.Server.Config.Staff).waits.landing
local NAME: string = "Teleport"
local TOWARD_X: number = -math.pi / 2 -- The step's yaw that looks along +X
local OUTSIDE: number = PLAY_BOUND + 1 -- A stud past the play bound along X, where a destination is refused
local NAN: number = 0 / 0 -- The one number that differs from itself, for a look that is not finite
local SEPARATOR: string = "; " -- Between the parts of a report

type Inputs = Types.Inputs
type Landing = Types.Landing
type Snapshot = Types.Snapshot
type Testbed = Types.Testbed

--[[
    The bots: a mover teleported off a platform while walking, a second
    call replacing a first, a death cancelling one, and the destinations
    refused
--]]

local function bots(testbed: Testbed, problems: { string }, figures: { string }, seconds: number)
	local server: Tread.Server, shared: Tread.Shared = Game.get()
	local deckCenter: Vector3 = CENTER + Vector3.new(0, HEIGHT, 0)

	local platform: Tread.Platform = {
		id = PLATFORM,
		boxes = { { center = Vector3.zero, size = DECK } },

		path = function (_: number, _: number?): Vector3
			return deckCenter
		end,
	}

	testbed:own(server:addPlatform(platform))

	local heard: { [Tread.Character]: number } = {}
	testbed:own(server:onTeleported(function (moved: Tread.Character)
		heard[moved] = (heard[moved] or 0) + 1
	end))

	local moverInputs: Inputs = { forward = 0, right = 0, yaw = 0, sprint = false, crouch = false }
	local onDeck: CFrame = testbed:place(Vector3.new(0, HEIGHT + DECK.Y / 2, 0), 0)
	local mover: Tread.Character = testbed:bot("Mover", onDeck, moverInputs)
	local replacer: Tread.Character = testbed:plain("Replacer", testbed:place(SPOTS.replacer, 0))
	local cancelled: Tread.Character = testbed:plain("Cancelled", testbed:place(SPOTS.cancelled, 0))

	local boarded: boolean, boardFailure: any = testbed
		:waitFor("the bots to land and the mover to board the deck", function (_: number): boolean
			local state: Tread.State = mover:getState()

			return state.grounded
				and state.platform == PLATFORM
				and replacer:getState().grounded
				and cancelled:getState().grounded
		end, SETTLE)
		:await()

	if not boarded then
		table.insert(problems, tostring(boardFailure))

		return
	end

	-- 1) The mover walks on the deck, and is teleported off it in mid-stride
	moverInputs.forward = 1

	local walking: boolean, walkFailure: any = testbed
		:waitFor("the mover to walk on the deck", function (_: number): boolean
			local state: Tread.State = mover:getState()
			local speed: number = Vector3.new(state.velocity.X, 0, state.velocity.Z).Magnitude

			return state.platform == PLATFORM and speed >= WALKING * shared.step.walk
		end, SETTLE)
		:await()

	if not walking then
		table.insert(problems, tostring(walkFailure))

		return
	end

	local moved: boolean, moverLanding: any = testbed
		:teleport(mover, function (_: Snapshot): { CFrame }
			return { testbed:place(SPOTS.mover, TOWARD_X) }
		end, seconds)
		:await()

	moverInputs.forward = 0

	if not moved then
		table.insert(problems, `the mover: {moverLanding}`)

		return
	end

	local landing: Landing = moverLanding
	local before: Snapshot = landing.before
	local after: Snapshot? = landing.after
	JudgeLanding("the mover", landing, problems)

	if before.platform ~= PLATFORM or before.queued == 0 or Across(Vector3.zero, before.velocity) == 0 then
		local held: string = `platform {before.platform}, {before.queued} queued, velocity {before.velocity}`
		table.insert(problems, `the mover was not riding, walking and queued before its teleport: {held}`)
	end

	if after and after.platform ~= 0 then
		table.insert(problems, `the mover landed still riding platform {after.platform}`)
	end

	local moverTicks: number = (landing.landed or 0) - landing.scheduled
	if landing.landed and moverTicks ~= 1 then
		table.insert(problems, `the mover, a bot, landed {moverTicks} ticks after its call, not on the next tick`)
	end

	if after then
		local line: string = `epoch {before.epoch} to {after.epoch}, {before.queued} queued to {after.queued}`
		table.insert(
			figures,
			`the mover landed {moverTicks} tick after its call, {line}, off platform {before.platform}`
		)
	end

	-- 2) A second call before the first lands replaces it
	local first: CFrame = testbed:place(SPOTS.first, 0)
	local second: CFrame = testbed:place(SPOTS.second, TOWARD_X)
	local replaced: boolean, replaceLanding: any = testbed
		:teleport(replacer, function (_: Snapshot): { CFrame }
			return { first, second }
		end, seconds)
		:await()

	if not replaced then
		table.insert(problems, `the replacer: {replaceLanding}`)
	else
		local replacement: Landing = replaceLanding
		local landed: Snapshot? = replacement.after
		JudgeLanding("the replaced teleport", replacement, problems)

		if landed then
			local fromFirst: number = (landed.root - first.Position).Magnitude
			local fromSecond: number = (landed.root - second.Position).Magnitude
			local heardIt: number = replacement.heard
			local where: string =
				string.format("%.3f studs from the second destination, %.1f from the first", fromSecond, fromFirst)
			table.insert(figures, `the replaced teleport landed {where}, heard {heardIt} times`)
		end
	end

	-- 3) A death before the landing cancels it
	cancelled:teleport(testbed:place(SPOTS.away, 0))
	local body: Tread.Body = cancelled:die(nil)
	testbed:own(function ()
		body:destroy()
	end)

	-- 4) A destination out of bounds and a look that is not finite are refused, and schedule nothing
	local unlooked: CFrame = CFrame.new(CENTER) * CFrame.Angles(0, NAN, 0)
	local look: Vector3 = unlooked.LookVector
	if look.X == look.X and look.Z == look.Z then
		table.insert(problems, `the engine gave the look meant to be NaN as {look}, so that refusal went untested`)
	end

	local heardBefore: number = heard[replacer] or 0
	local destinations: { CFrame } = { CFrame.new(OUTSIDE, CENTER.Y, CENTER.Z), unlooked }
	local refusals: number = 0
	for _, refused: CFrame in destinations do
		if pcall(replacer.teleport, replacer, refused) then
			table.insert(problems, `teleport took {refused.Position} looking along {refused.LookVector}`)
		else
			refusals += 1
		end
	end

	local waited: boolean, waitFailure: any = testbed:ticks(CANCEL):await()
	if not waited then
		table.insert(problems, tostring(waitFailure))
	end

	if (heard[cancelled] or 0) > 0 then
		table.insert(problems, "the teleport of the character that died landed anyway")
	end

	if (heard[replacer] or 0) ~= heardBefore then
		table.insert(problems, "a refused teleport landed")
	end

	table.insert(figures, `a death cancelled its teleport, and {refusals} of {#destinations} destinations were refused`)
end

return function (): (boolean, string | nil)
	local built: boolean, made: any = pcall(Testbed.new, NAME, CENTER)
	if not built then
		return false, `its floor could not be laid: {made}`
	end

	local testbed: Testbed = made
	local problems: { string } = {}
	local figures: { string } = {}
	local _: Tread.Server, _: Tread.Shared, settings: Tread.ServerSettings = Game.get()
	local seconds: number = settings.teleport.timeout + LANDING

	local ran: boolean, failure: any = pcall(function ()
		local beat: boolean, beatFailure: any = testbed:heartbeat():await()
		if not beat then
			table.insert(problems, tostring(beatFailure))

			return
		end

		bots(testbed, problems, figures, seconds)
		PlazaTeleport(testbed, problems, figures, seconds)
	end)

	if not ran then
		table.insert(problems, `the checks threw: {failure}`)
	end

	-- Everything it made goes, whatever the checks found
	for _, problem: string in testbed:clean() do
		table.insert(problems, problem)
	end

	local line: string = table.concat(figures, SEPARATOR)
	print(`{NAME}: {line}`)

	if #problems > 0 then
		return false, table.concat(problems, SEPARATOR)
	end

	return true, line
end
