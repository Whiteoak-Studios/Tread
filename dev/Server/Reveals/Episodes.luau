--[[
    Each viewer and target's pair tracked tick by tick into the episodes
    found, each maximal stretch once under each reading, and the sighting
    each set refills for every pair
--]]

--!strict
--!native
local ServerScriptService = game:GetService("ServerScriptService")

local Common = require(script.Parent.Common)
local RevealShapes = require(ServerScriptService.Server.Config.Types.RevealShapes)

local SENT: string = Common.SENT
local UNSEEN: string = Common.UNSEEN

type Episode = RevealShapes.Episode
type Pair = RevealShapes.Pair
type Sighting = RevealShapes.Sighting

local Episodes = {}

-- A pair before its first tick
function Episodes.pair(): Pair
	return {
		unsentSince = nil,
		opening = nil,
		lenient = nil,
		strict = nil,
	}
end

-- A set's sighting before its first tick, which the harness refills for every pair
function Episodes.sighting(set: string): Sighting
	return {
		set = set,
		tick = 0,
		sent = false,
		visible = false,
		distance = 0,
		point = 0,
		height = 0,
		speed = 0,
		reason = "",
		hullOnly = false,
	}
end

-- An episode found under a reading, starting at the sighting given
local function begin(
	found: { Episode },
	reading: string,
	viewer: string,
	target: string,
	real: boolean,
	from: Sighting
): Episode
	local episode: Episode = {
		set = from.set,
		reading = reading,
		viewer = viewer,
		target = target,
		real = real,
		distance = from.distance,
		point = from.point,
		height = from.height,
		speed = from.speed,
		start = from.tick,
		length = 1,
		reason = from.reason,
		hullOnly = from.hullOnly,
		ended = nil,
		endReason = nil,
	}

	table.insert(found, episode)

	return episode
end

-- Marks the pair's open lenient episode, if any, with how it ended and the reason on the tick that ended it
local function close(pair: Pair, ended: string, seen: Sighting)
	local lenient: Episode? = pair.lenient
	if lenient then
		lenient.ended = ended
		lenient.endReason = seen.reason
	end
end

--[[
    Counts one tick of a pair into the episodes found, each maximal stretch
    once under each reading. Lenient: visible and unsent for more than the
    grace in a row. Strict: visible at a tick its unsent stretch began more
    than the grace before. A sent tick ends both, and an unseen one each run,
    the lenient episode it ends keeping how and the reason on that tick

    @ grace | relay intervals
--]]

function Episodes.track(
	pair: Pair,
	seen: Sighting,
	grace: number,
	found: { Episode },
	viewer: string,
	target: string,
	real: boolean
)
	local tick: number = seen.tick
	if seen.sent then
		close(pair, SENT, seen)
		pair.unsentSince = nil
		pair.opening = nil
		pair.lenient = nil
		pair.strict = nil

		return
	end

	local unsentSince: number = pair.unsentSince or tick
	pair.unsentSince = unsentSince

	if not seen.visible then
		close(pair, UNSEEN, seen)
		pair.opening = nil
		pair.lenient = nil
		pair.strict = nil

		return
	end

	-- A copy, since the harness refills one sighting for every pair
	local opening: Sighting = pair.opening or table.clone(seen)
	pair.opening = opening

	local run: number = tick - opening.tick + 1
	local lenient: Episode? = pair.lenient
	if lenient then
		lenient.length = run
	elseif run > grace then
		local opened: Episode = begin(found, "lenient", viewer, target, real, opening)
		opened.length = run
		pair.lenient = opened
	end

	local strict: Episode? = pair.strict
	if tick - unsentSince <= grace then
		pair.strict = nil
	elseif strict then
		strict.length += 1
	else
		pair.strict = begin(found, "strict", viewer, target, real, seen)
	end
end

--[[
    Whether a tick of one viewer and target's life needs anti-ESP's reason
    read into both sets' sightings: either is visible, so an episode may
    start on it, or either set's pair holds an open lenient one it may end
--]]

function Episodes.wantsReason(body: Pair, hull: Pair, bodySeen: Sighting, hullSeen: Sighting): boolean
	return bodySeen.visible or hullSeen.visible or body.lenient ~= nil or hull.lenient ~= nil
end

return Episodes
