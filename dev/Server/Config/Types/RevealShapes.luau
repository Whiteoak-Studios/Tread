--[[
    G8's late reveals' shapes: an episode, a tick's sighting and a pair's
    state, and where the openings check stands each marker's pair
--]]

--!strict
--!native
-- How far a cast from origin along direction, its whole length, gets before it meets the world
export type Free = (origin: Vector3, direction: Vector3) -> number

-- One episode of a target visible to a viewer that isn't sent it, under one set of points
export type Episode = {
	set: string, -- body or hull
	reading: string, -- lenient or strict
	viewer: string,
	target: string,
	real: boolean, -- Whether the viewer is a real player
	distance: number, -- Studs from the viewer's eye to the target's hull center at its start
	point: number, -- The index in its set of the point whose ray opened at its start
	height: number, -- That point's height over the target's feet, in studs
	speed: number, -- The target's speed across the ground at its start, in studs a second
	start: number, -- The relay tick it began on
	length: number, -- Relay ticks it lasted
	reason: string, -- Anti-ESP's reason for the pair at its start
	hullOnly: boolean, -- A hull episode that began with no body point open

	-- How a lenient episode ended, sent or unseen, and anti-ESP's reason for the pair on that tick. Both stay nil on a
	-- strict one, and on a lenient one still open, whose target left relevancy, died or left, or the window stopped
	ended: string?,
	endReason: string?,
}

-- One tick's look at a pair under one set, which the harness refills for each
export type Sighting = {
	set: string, -- body or hull, which a refill never changes
	tick: number,
	sent: boolean,
	visible: boolean, -- Read only while unsent
	distance: number, -- Read only while visible and unsent, as is each field after it but the reason
	point: number, -- The index in its set of the first point whose ray was open
	height: number, -- That point's height over the target's feet, in studs
	speed: number, -- The target's speed across the ground, in studs a second
	reason: string, -- Read at least on each tick Reveals.wantsReason gives true for, sent or not
	hullOnly: boolean, -- A hull sighting with no body point open on its tick
}

-- What one viewer and one target's life keep from tick to tick
export type Pair = {
	unsentSince: number?, -- The tick its unsent stretch began, nil while sent
	opening: Sighting?, -- A copy of its run of visible and unsent ticks' first sighting, nil outside one
	lenient: Episode?, -- The lenient episode its run counted, nil before the run passes the grace
	strict: Episode?, -- The strict episode under way
}

-- The sizes a placement stands its two bodies by
export type Sizes = {
	probe: number,
	view: number,
	margin: number,
	inside: number,
	radius: number,
	standing: number, -- The standing hull's height
	eye: number, -- The standing eye's height over the feet
}

-- Where one opening's pair stands: the axis through it toward the viewer, and each body's feet
export type Placement = {
	normal: Vector3,
	target: Vector3,
	viewer: Vector3,
}

return {}
