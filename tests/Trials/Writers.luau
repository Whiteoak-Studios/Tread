--[[
    Compiles the package writer in memory with only its whole section
    replaced. Dependencies come from the caller's test environment.
--]]

--!strict
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox: any = require("@lune/roblox")

local PATH: string = "src/Codec/Block/init.luau"
local SOURCE: string = string.gsub(fs.readFile(PATH), "\r", "")
local LOOPS: string = string.gsub(fs.readFile("tests/Trials/Whole.luau"), "\r", "")
local ORIGINAL: string = "for index: number = 1, recordCount do%s+"
	.. "buffer%.copy%(data, offset, block%.recordData, block%.records%[index%], Constants%.RECORD_BYTES%)%s+"
	.. "offset %+= Constants%.RECORD_BYTES%s+end"

type Writer = (block: any, data: buffer, bound: number?) -> number

--[[
    The writer's count is already bound. Inline the trial body with the
    package stride, refusing to run if either source has moved.
--]]

local function replace(mode: string): string
	if mode == "current" then
		return SOURCE
	end

	assert(mode == "locals" or mode == "merged", `Unknown writer {mode}`)
	local pattern: string =
		`function Whole%.{mode}%([^\n]+\n%s+local recordCount: number = block%.recordCount\n(.-)\n%s+return offset\nend`
	local body: string? = string.match(LOOPS, pattern)
	assert(body, `Review the {mode} loop before substituting it`)

	local start: number?, finish: number? = string.find(SOURCE, ORIGINAL)
	assert(start and finish and not string.find(SOURCE, ORIGINAL, finish + 1), "Review the block writer")
	return string.sub(SOURCE, 1, start - 1)
		.. "local stride: number = Constants.RECORD_BYTES\n"
		.. body
		.. string.sub(SOURCE, finish + 1)
end

return function (globals: any, mode: string, buffers: any?): Writer
	local scope: { [string]: any } = {
		script = globals.game:GetService("ReplicatedStorage").Packages.Tread.Codec.Block,
		require = globals.require,
		Enum = roblox.Enum,
		buffer = buffers or buffer,
	}
	local chunk: () -> any = luau.load(replace(mode), { debugName = PATH, environment = scope })

	return chunk().write
end
