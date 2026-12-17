--[[
    The hold's judge passes windows that hold checks 1, 2, 4 and 6, naming
    each with its figures, judges spins against the plain windows' mean,
    and names a check that missed alone, with the figures that missed
--]]

--!strict
local fs = require("@lune/fs")
local luau = require("@lune/luau")

local HOLD: string = "dev/Server/Hold.luau"
local CONFIG: string = "dev/Server/Config/Hold.luau"

-- Each check's line as the settings give it, check 2's with the mean of the plain windows' busy p50s 1, 1.5 and 1.1
local LINE_1: string = "plain windows at 60 ± 0.1 Heartbeats a second with at most 3 unheld and 3 refused"
local LINE_2: string = "spin windows' busy p50 within 0.1 ms of the plain windows' mean 1.200 ms plus the spin"
local LINE_4: string = "plain windows at 20 ± 0.05 ticks a second with none doubled or dropped"
local LINE_6: string = "every window's limiter p95 under 20 µs"

local HELD_1: string =
	`check 1 held, {LINE_1}: window 1 at 60.050 with 3 unheld and 0 refused, window 4 at 59.950 with 0 unheld and 3 refused, window 8 at 60.000 with 1 unheld and 2 refused`
local HELD_2: string =
	`check 2 held, {LINE_2}: window 2 at 3.250 ms against 3.200, window 3 at 6.150 ms against 6.200, window 5 at 11.270 ms against 11.200, window 6 at 15.130 ms against 15.200`
local HELD_4: string =
	`check 4 held, {LINE_4}: window 1 at 20.040 with 0 doubled and 0 dropped, window 4 at 19.960 with 0 doubled and 0 dropped, window 8 at 20.000 with 0 doubled and 0 dropped`
local HELD_6: string =
	`check 6 held, {LINE_6}: window 1 at 3.100, window 2 at 4.200, window 3 at 5.000, window 4 at 3.300, window 5 at 5.500, window 6 at 6.000, window 7 at 6.660, window 8 at 2.900`

local MISSED_1: string =
	`check 1 missed, {LINE_1}: window 1 at 60.050 with 3 unheld and 4 refused, window 4 at 59.850 with 0 unheld and 3 refused, window 8 at 60.000 with 4 unheld and 2 refused`
local MISSED_2: string =
	`check 2 missed, {LINE_2}: window 3 at 6.050 ms against 6.200, window 5 at 11.350 ms against 11.200`
local MISSED_4: string =
	`check 4 missed, {LINE_4}: window 1 at 20.070 with 0 doubled and 0 dropped, window 4 at 19.960 with 1 doubled and 0 dropped, window 8 at 20.000 with 0 doubled and 2 dropped`
local MISSED_6: string = `check 6 missed, {LINE_6}: window 3 at 20.000, window 7 at 20.100`
local NO_PLAIN: string = "no plain window to judge the hold by"

-- One set's change to the passing windows, and the verdict and line the judge then gives
type Variant = { name: string, change: (windows: { any }) -> (), passed: boolean, line: string }

-- A window as the judge takes it: its summary's rate, unheld, busy p50, limiter p95 and refused, and its ticks' rate
-- and counts
local function window(kind: string, spinMs: number, summary: { number }, ticks: { number }): { [string]: any }
	return {
		kind = kind,
		spinMs = spinMs,
		summary = {
			rate = summary[1],
			unheld = summary[2],
			busyMs = { p50 = summary[3] },
			limiterUs = { p95 = summary[4] },
			refused = summary[5],
		},
		ticks = { rate = ticks[1], doubled = ticks[2], dropped = ticks[3] },
	}
end

--[[
    Eight windows in the settings' order that hold every check, the plain
    windows' busy p50s apart so a spin judged against any one of them
    alone misses, and the spin and mixed windows' rates, ticks and busy
    times outside the lines that judge only the plain or spin windows
--]]

local function passing(): { any }
	return {
		window("plain", 0, { 60.05, 3, 1, 3.1, 0 }, { 20.04, 0, 0 }),
		window("spin", 2, { 58, 9, 3.25, 4.2, 7 }, { 19.5, 3, 1 }),
		window("spin", 5, { 57.5, 12, 6.15, 5, 5 }, { 19.9, 1, 0 }),
		window("plain", 0, { 59.95, 0, 1.5, 3.3, 3 }, { 19.96, 0, 0 }),
		window("spin", 10, { 55, 30, 11.27, 5.5, 12 }, { 19, 4, 2 }),
		window("spin", 14, { 52, 40, 15.13, 6, 20 }, { 18.5, 6, 3 }),
		window("mixed", 0.5, { 59, 5, 2, 6.66, 4 }, { 19.8, 2, 0 }),
		window("plain", 0, { 60, 1, 1.1, 2.9, 2 }, { 20, 0, 0 }),
	}
end

local VARIANTS: { Variant } = {
	{
		name = "The passing windows",
		change = function () end,
		passed = true,
		line = `{HELD_1}; {HELD_2}; {HELD_4}; {HELD_6}`,
	},
	{
		name = "A plain window off its rate, another past its unheld and a third past its refused",
		change = function (windows: { any })
			windows[4].summary.rate = 59.85
			windows[8].summary.unheld = 4
			windows[1].summary.refused = 4
		end,
		passed = false,
		line = MISSED_1,
	},
	{
		name = "Two spin windows off the plain mean plus their spin",
		change = function (windows: { any })
			windows[3].summary.busyMs.p50 = 6.05
			windows[5].summary.busyMs.p50 = 11.35
		end,
		passed = false,
		line = MISSED_2,
	},
	{
		name = "Plain windows off their tick rate, with a frame of two ticks and with ticks dropped",
		change = function (windows: { any })
			windows[1].ticks.rate = 20.07
			windows[4].ticks.doubled = 1
			windows[8].ticks.dropped = 2
		end,
		passed = false,
		line = MISSED_4,
	},
	{
		name = "A window's limiter p95 just under its line, another at it and a third past it",
		change = function (windows: { any })
			windows[2].summary.limiterUs.p95 = 19.9
			windows[3].summary.limiterUs.p95 = 20
			windows[7].summary.limiterUs.p95 = 20.1
		end,
		passed = false,
		line = MISSED_6,
	},
	{
		name = "Checks 2 and 6 missing together",
		change = function (windows: { any })
			windows[3].summary.busyMs.p50 = 6.05
			windows[5].summary.busyMs.p50 = 11.35
			windows[3].summary.limiterUs.p95 = 20
			windows[7].summary.limiterUs.p95 = 20.1
		end,
		passed = false,
		line = `{MISSED_2}; {MISSED_6}`,
	},
	{
		name = "Windows with no plain one",
		change = function (windows: { any })
			for _, each: { [string]: any } in windows do
				each.kind = "spin"
			end
		end,
		passed = false,
		line = NO_PLAIN,
	},
}

return function (): (boolean, string | nil)
	local Hold: any = luau.load(fs.readFile(HOLD), { debugName = HOLD, environment = {} })()
	local config: any = luau.load(fs.readFile(CONFIG), { debugName = CONFIG, environment = {} })()

	for _, variant: Variant in VARIANTS do
		local windows: { any } = passing()
		variant.change(windows)

		local passed: boolean, line: string = Hold.judge(windows, config.checks)
		if passed ~= variant.passed then
			return false, `{variant.name} were judged {passed}, not {variant.passed}: {line}`
		elseif line ~= variant.line then
			return false, `{variant.name} were judged with "{line}", not "{variant.line}"`
		end
	end

	return true, nil
end
