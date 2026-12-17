--[[
    The live runs' types: a listed run, what the server says of one, the
    panel and a run's report, and the members each of its files defines,
    one part per file, with the table the module returns, their join
--]]

--!strict
-- A scenario the panel starts, by its module under dev/Server/Scenarios, and about how long it runs
export type Run = {
	name: string,
	minutes: number,
}

-- What the dev scope's runReport says of a run, a queue's state, its kept reports' list, or one of them
export type State = "Refused" | "Running" | "Piece" | "Passed" | "Failed" | "Queue" | "Kept" | "Report"

-- What the panel shows: its status line, the queue's own while one has run, and the report so far
export type Panel = {
	status: string,
	queue: string, -- Empty before any queue
	text: string,
}

-- A run's Output as it arrives: the head kept up to the limit, then the lines past it counted and the newest kept
export type Report = {
	name: string, -- The run's
	limit: number, -- Bytes the head holds at most, each line's newline counted
	dropped: { string }, -- Patterns of the lines left out as they arrive
	head: { string },
	bytes: number, -- What the head holds
	full: boolean, -- Whether a line has passed the limit, after which the head takes no more
	cut: number, -- Lines past the limit, the newest not among them
	cutBytes: number,
	newest: string?, -- The newest line past the limit, the Runner's verdict once the run ends
	verdicts: { string }, -- How the Runner's verdict line for the run begins, passed or failed
	heard: boolean, -- Whether that line has arrived
}

export type Own = {
	runs: { Run },
	queue: { string },
	gates: { string },
	ALL: string,
	GATES: string,
	queued: (ask: string) -> { string }?,
	refusal: (running: string?, name: string) -> string?,
	kept: (index: number) -> string,
	keptIndex: (name: string) -> number?,
	queueStatus: (
		title: string,
		names: { string },
		going: string?,
		left: number,
		kept: number,
		failed: number
	) -> string,
	idle: () -> Panel,
	apply: (panel: Panel, state: State, text: string) -> Panel,
}

export type Reports = {
	report: (name: string, limit: number, dropped: { string }) -> Report,
	collect: (report: Report, line: string) -> (),
	close: (report: Report, seconds: number) -> (),
	text: (report: Report) -> string,
	split: (text: string, size: number) -> { string },
}

export type LiveRuns = {
	runs: index<Own, "runs">,
	queue: index<Own, "queue">,
	gates: index<Own, "gates">,
	ALL: index<Own, "ALL">,
	GATES: index<Own, "GATES">,
	queued: index<Own, "queued">,
	refusal: index<Own, "refusal">,
	kept: index<Own, "kept">,
	keptIndex: index<Own, "keptIndex">,
	queueStatus: index<Own, "queueStatus">,
	idle: index<Own, "idle">,
	apply: index<Own, "apply">,
	report: index<Reports, "report">,
	collect: index<Reports, "collect">,
	close: index<Reports, "close">,
	text: index<Reports, "text">,
	split: index<Reports, "split">,
}

return {}
