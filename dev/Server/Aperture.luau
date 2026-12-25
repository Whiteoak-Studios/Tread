--[[
    The dev game's fixed aperture proxy. Each placement gets a fresh handle.
    The sequence belongs to that handle and orders requests at the authority.
    Only changing cover notifies Tread. The visual leaf never enters the query.
--]]

--!strict
local Packages = game:GetService("ReplicatedStorage").Packages
local Tread = require(Packages.Tread)

-- Exercise the same wrap as a character life without using a wire id to authorize a completion
local GENERATIONS: number = require(Packages.Tread.Constants).GENERATIONS

type Bounds = Tread.OcclusionBounds
export type Token = { generation: number, sequence: number }

export type Site = {
	server: Tread.Server,
	bounds: Bounds,
	block: (boolean) -> (),
	occupied: boolean,
	generation: number,
	revision: number,
}

export type Door = {
	site: Site,
	generation: number,
	state: "Closed" | "Opened" | "Removed",
	latest: number,
	closing: Token?,
}

local Aperture = {}

-- A site owns only the fixed proxy. Its callback changes the query set synchronously
function Aperture.new(server: Tread.Server, bounds: Bounds, block: (boolean) -> ()): Site
	return {
		server = server,
		bounds = bounds,
		block = block,
		occupied = false,
		generation = 0,
		revision = 0,
	}
end

local function overlaps(site: Site): boolean
	return site.server:overlaps(site.bounds.cframe, site.bounds.size)
end

local function edit(site: Site, blocked: boolean)
	site.block(blocked)
	site.revision += 1
	if blocked then
		site.server:occlusionChanged(nil, site.bounds)
	else
		site.server:occlusionChanged(site.bounds, nil)
	end
end

function Aperture.place(site: Site): Door?
	if site.occupied or overlaps(site) then
		return nil
	end

	site.occupied = true
	site.generation = (site.generation + 1) % GENERATIONS
	edit(site, true)

	return { site = site, generation = site.generation, state = "Closed", latest = 0, closing = nil }
end

-- Remember even a refusal so a replay cannot become authorized after conditions change
local function accept(door: Door, sequence: number, allowed: boolean): boolean
	if door.state == "Removed" or sequence <= door.latest then
		return false
	end

	door.latest = sequence
	return allowed
end

-- A reversal cancels the pending close even though it leaves the geometry unchanged
function Aperture.open(door: Door, sequence: number, allowed: boolean): boolean
	if not accept(door, sequence, allowed) then
		return false
	end

	if door.state == "Opened" then
		if not door.closing then
			return false
		end

		door.closing = nil
	else
		door.state = "Opened"
		edit(door.site, false)
	end

	return true
end

-- The server keeps the returned token for this animation's completion
function Aperture.close(door: Door, sequence: number, allowed: boolean): Token?
	if not accept(door, sequence, allowed) or door.state ~= "Opened" or door.closing or overlaps(door.site) then
		return nil
	end

	local token: Token = { generation = door.generation, sequence = sequence }
	door.closing = token
	return token
end

-- A hull can enter after the close starts. A rejected completion consumes the token
function Aperture.fullyClosed(door: Door, token: Token): boolean
	if door.state ~= "Opened" or not door.closing or door.closing ~= token then
		return false
	end

	door.closing = nil
	if overlaps(door.site) then
		return false
	end

	door.state = "Closed"
	edit(door.site, true)
	return true
end

-- Removal retires the handle even if the site is rebuilt before a late completion arrives
function Aperture.remove(door: Door): boolean
	if door.state == "Removed" then
		return false
	end

	door.state = "Removed"
	door.closing = nil
	door.site.occupied = false
	edit(door.site, false)
	return true
end

return Aperture
