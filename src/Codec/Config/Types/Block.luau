--[[
    The relay block's types: the kinds a reveal marks and a footstep holds,
    each entry a block carries, a culled enemy's step, and the block a
    writer fills and a reader reads into
--]]

--!strict
--!native
-- The kind of character a reveal marks
export type Kind = "Player" | "Npc" | "Body" | "Sleeper"

-- The kind of step a footstep entry holds
export type Step = "Walk" | "Sprint" | "Jump" | "Land"

-- A reveal-and-kind entry, which starts a stretch of a viewer being sent a character or marks its change of kind. A
-- player's may carry its past behind it, records oldest first, each an age u8 in relay ticks before the block's tick
-- and then the whole record
export type Reveal = {
	slot: number,
	generation: number,
	kind: Kind,
	pastCount: number?, -- The past records, 0 to 7, none when nil
	pastAt: number?, -- Where the oldest one's age sits in the block's pastData, the rest following it
}

-- A hide entry, which ends the stretch
export type Hide = {
	slot: number,
	generation: number,
	culled: boolean, -- Whether anti-ESP made the hide, which a write handed none takes as false
}

-- A look entry. Each part present is a stretch of packed game fields at an offset of its data, and a held part of
-- length 0 holds nothing
export type Look = {
	slot: number,
	generation: number,
	look: boolean, -- Whether the look, the game's slot-table fields, is present
	lookData: buffer,
	lookAt: number,
	lookLength: number,
	held: boolean, -- Whether the held item, the game's held-item fields, is present
	heldData: buffer,
	heldAt: number,
	heldLength: number,
}

-- A culled enemy's step: where it fell, its kind and the ground's material, and no player
export type Footstep = {
	at: vector,
	kind: Step,
	material: Enum.Material,
}

-- One relay block's contents, each list holding at least its count. Footstep entries, records and change records
-- are already encoded, each at an offset of its data, so a target's record is encoded once a tick and copied to
-- every viewer
export type Block = {
	sequence: number, -- The viewer's own message sequence, which its Move acknowledges
	tick: number, -- The relay tick its records sample
	revealCount: number,
	reveals: { Reveal },
	pastData: buffer?, -- The reveals' past records, each reveal's at its pastAt
	hideCount: number,
	hides: { Hide },
	lookCount: number,
	looks: { Look },
	footstepCount: number,
	footsteps: { number },
	footstepData: buffer,
	recordCount: number, -- Whole records
	records: { number },
	recordData: buffer,
	changeCount: number, -- Change records, each sized by its own mask
	changeData: buffer,
	changeOffsets: { number },
	changeLengths: { number },
}

return {}
