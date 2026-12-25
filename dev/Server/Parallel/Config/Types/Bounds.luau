--[[
    Probe P10's types: a load's recording, a source, the figures, a message
    and a piece, and the functions each of its files defines, one part per
    file, with the table the module returns, their join
--]]

--!strict
-- One bot load's recorded boxes and its reads' counts, as the sampler gives them
export type Recording = {
	name: string, -- The load's name
	boxes: buffer, -- Layout.BOX_WIDTH f64s a box, the center then the size, recorded boxes only
	recorded: number, -- Boxes in the buffer
	dropped: number, -- Walking boxes past the cap, not kept
	reads: number, -- Bot reads that found a new tick
	walkers: number, -- Of those, walking with a changed position, so recorded plus dropped
	skipped: number, -- Ticks lost where a bot's tick moved on by more than one between reads
	failed: number, -- Bot reads that threw
}

-- One source's boxes as the main thread answered each, through the exact check and the bounds query
export type Source = {
	name: string,
	boxes: number,
	settled: number, -- Boxes the bounds query found nothing in
	inside: number, -- Boxes the exact check found something in
	unsound: number, -- Settled boxes the exact check found something in
	terrain: number, -- Boxes whose bounds query found Workspace.Terrain alone
	first: string?, -- The first unsound box's center and size
	recording: Recording?, -- The load's own counts, for a source it recorded
}

-- The probe's figures, a source kept once all its boxes are answered and the clones' left empty if never asked
export type Figures = {
	workers: number,
	wait: number, -- Seconds the clones' answers had
	sources: { Source },
	expected: buffer?, -- The main thread's bounds answers to every box each clone was sent, in the order sent
	answers: { [number]: buffer }, -- Each clone's answers to those boxes put back together, by its index
	failures: { [number]: string }, -- The error that stopped a clone, by its index
	stopped: string?, -- Why the run stopped short
}

-- One message's boxes: a count of P7's to rebuild, those sent, and the first one's place among every box
export type Message = {
	at: number,
	count: number,
	boxes: buffer,
}

-- A clone's answers to one message, and the first one's place
export type Piece = {
	at: number,
	answers: buffer,
}

export type Own = {
	count: (
		source: Source,
		center: vector,
		size: vector,
		inside: boolean,
		found: { BasePart },
		terrain: BasePart
	) -> boolean,
	judge: (figures: Figures) -> ({ string }, { string }),
	run: (recordings: { Recording }, parallelBoxes: number) -> ({ string }, { string }),
}

export type Pieces = {
	messages: (sent: buffer) -> { Message },
	assemble: (pieces: { Piece }, boxes: number) -> buffer | string,
}

export type Bounds = {
	count: index<Own, "count">,
	judge: index<Own, "judge">,
	run: index<Own, "run">,
	messages: index<Pieces, "messages">,
	assemble: index<Pieces, "assemble">,
}

return {}
