--[[
    The relay layouts' members: what one layout's runs gave, the members
    each of its files defines, one part per file, and the table the module
    returns, their join
--]]

--!strict
-- What one layout's runs gave: its digest and the totals that show it reached what it is for
export type Result = {
	digest: string,
	reveals: number,
	hides: number,
	changes: number,
	footsteps: number,
	withheld: number,
	frames: number,
	jumped: number, -- The pairs drawn as the jump put them out of range
	stale: number, -- And those still drawn out of range once its run was read
	worked: number, -- The workers that ran a round, 0 in process
	split: number, -- The most workers one round handed a watcher to, 2 once a watcher's home isn't its target's
	rest: number, -- The candidates the turns held outside their viewer's crowd cap, the relay's fourth count
	reads: number, -- The relay's reads of its harness's stand-in clock
}

export type Own = {
	EXPECTED: { [string]: string },
	idle: (workers: number?) -> Result,
	field: (workers: number?) -> Result,
}

export type Fights = {
	fight: (workers: number?) -> Result,
	taps: (workers: number?) -> Result,
	bands: (workers: number?) -> Result,
	crowd: (workers: number?, lifted: boolean?) -> Result,
}

export type Workers = {
	harness: (pool: any?) -> (any, { [string]: any }),
}

export type Layouts = {
	EXPECTED: index<Own, "EXPECTED">,
	idle: index<Own, "idle">,
	field: index<Own, "field">,
	fight: index<Fights, "fight">,
	taps: index<Fights, "taps">,
	bands: index<Fights, "bands">,
	crowd: index<Fights, "crowd">,
	harness: index<Workers, "harness">,
}

return {}
