--[[
    The recording taps' types: a record's send reason and a rig mode, a
    frame as read with its blocks and its owner's part, and a snapshot's slots
--]]

--!strict
--!native
local Block = require(script.Parent.Parent.Parent.Block)
local Feed = require(script.Parent.Parent.Parent.Feed)

type Kind = Block.Kind
type Look = Feed.Look

-- Why the relay sent a record, or for a withheld record why anti-ESP held it back from the target
export type Reason = "Clear" | "Hold" | "FailOpen" | "Teammate" | "Npc" | "Hidden" | "Untested"

export type Rig = "A" | "B"

-- One block a frame carries: its bytes as the relay sent them, and each of its records' send reasons in order
export type Part = {
	data: buffer,
	reasons: { Reason },
}

-- A frame's OwnerState as read, with the character it is for, the viewer's view lag and the looks it stepped
export type Owner = {
	id: number,
	data: buffer,
	lag: number, -- Milliseconds
	looks: { Look }, -- Newest first, as the feed reads them
}

-- A frame as read: the relay tick its blocks sample, its blocks, and the owner's part
export type Frame = {
	tick: number,
	blocks: { Part },
	owner: Owner?,
}

-- One taken slot as a snapshot holds it, its look empty while none is set and its held item while nothing is held
export type Entry = {
	slot: number,
	generation: number,
	kind: Kind,
	rig: Rig,
	look: buffer,
	held: buffer,
}

export type Snapshot = {
	hash: number, -- The declarations' hash, which names how the looks and held items are packed
	slots: { Entry },
}

return {}
