--[[
    The declared fields' types: what one declaration list allows, one
    declaration and one list compiled, and the layout of all five, which the
    fields module and its compile step share
--]]

--!strict
--!native
-- What one declaration list allows, and the most its packing may fill
export type Rules = {
	key: string,
	bound: number,
	kinds: boolean, -- Each of its own fields needs a kind
	starts: boolean, -- Its fields may give a start
	optionals: boolean, -- Its fields may be optional
}

-- One declaration compiled: how its value packs, and what it declared
export type Entry = {
	name: string,
	index: number, -- Its place among its list's declarations, depth first from 1, which a refusal names
	type: "uint" | "int" | "bool" | "group",
	width: number, -- The bits one value packs into, the fewest that hold its range
	min: number, -- A number packs as its distance above this
	max: number,
	count: number, -- The most a list holds, 0 for a single value
	countWidth: number, -- The bits a list's length packs into
	optional: boolean, -- Packed behind a presence bit
	kind: ("held" | "carried" | "dropped")?, -- A command field's
	start: (number | boolean)?,
	fields: { Entry }, -- A group's own, empty for any other
}

-- One declaration list compiled
export type List = {
	name: string, -- Which list it is, as a refusal names it
	entries: { Entry },
	bytes: number, -- The most bytes its packing fills
	last: number, -- The highest index among its declarations
}

-- The game's five declaration lists compiled, which every block of game fields packs against
export type Layout = {
	command: List,
	rules: List,
	server: List,
	slot: List,
	held: List,
}

return {}
