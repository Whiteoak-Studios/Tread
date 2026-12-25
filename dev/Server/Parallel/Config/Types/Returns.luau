--[[
    ParallelReturn's probes' members: the functions each of its files
    defines, one part per file, with the table the module returns, their join
--]]

--!strict
export type Own = {
	timing: () -> ({ string }, { string }),
	crossing: () -> ({ string }, { string }),
}

export type Sizes = {
	sizes: () -> ({ string }, { string }),
}

export type Returns = {
	timing: index<Own, "timing">,
	crossing: index<Own, "crossing">,
	sizes: index<Sizes, "sizes">,
}

return {}
