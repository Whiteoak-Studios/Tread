--[[
    The taps' refusals of a call before the server starts, a viewer that is
    no Player or bot and a callback that is no function name the line that
    called the member
--]]

--!strict
local Environment = require("../../Environment")
local Rig = require("../../Fixtures/Server/Rig")

local TAPS: string = "src/Server/Taps.luau"

-- A member's call, its one statement on the line after its function opens, and the words its refusal opens with
type Row = { call: () -> (), says: string }

--[[
    A sink that keeps nothing, for the calls refused on another ground
--]]

local function sink(_: number, _: buffer) end

return function (): (boolean, string | nil)
	local unstarted: any = Environment.load(TAPS)

	local rig: Rig.Rig = Rig.new()
	rig:start()
	local Taps: any = rig:require(rig.tread.Server.Taps)
	local viewer: any = rig.mock:addBot("Viewer")

	local rows: { Row } = {
		{
			call = function ()
				unstarted.observe(viewer, sink)
			end,
			says = "server:observe ran before the server started",
		},
		{
			call = function ()
				unstarted.observeWithheld(viewer, sink)
			end,
			says = "server:observeWithheld ran before the server started",
		},
		{
			call = function ()
				Taps.observe(42, sink)
			end,
			says = "server:observe takes a Player or one of Volt's bots",
		},
		{
			call = function ()
				Taps.observe(viewer, "sink")
			end,
			says = "server:observe takes a function",
		},
		{
			call = function ()
				Taps.observeWithheld(42, sink)
			end,
			says = "server:observeWithheld takes a Player or one of Volt's bots",
		},
		{
			call = function ()
				Taps.observeWithheld(viewer, "sink")
			end,
			says = "server:observeWithheld takes a function",
		},
		{
			call = function ()
				Taps.onCommand("callback")
			end,
			says = "server:onCommand takes a function",
		},
		{
			call = function ()
				Taps.onReliable("callback")
			end,
			says = "server:onReliable takes a function",
		},
	}

	for _, row: Row in rows do
		local passed: boolean, message: any = pcall(row.call)
		local at: string = `{debug.info(row.call, "s")}:{debug.info(row.call, "l") + 1}: {row.says}`

		if passed then
			return false, `The call meant to open "{row.says}" was taken`
		elseif string.find(tostring(message), at, 1, true) ~= 1 then
			return false, `A refusal read "{message}", where it names the line that called it, {at}`
		end
	end

	return true, nil
end
