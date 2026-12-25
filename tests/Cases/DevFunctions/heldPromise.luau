--[[
    Held gives whether a promise held: a resolved one held, whatever value
    it resolved with, and adds nothing, and a rejected one did not, its
    reason added as text after the problems already there
--]]

--!strict
local Harness = require("../../Fixtures/DevServer/Harness")

local EARLIER: string = "an earlier problem" -- Already in the list, which must keep it first
local REASON: number = 42 -- Not text, so only tostring makes it the line added

return function (): (boolean, string | nil)
	local loaded: Harness.Loaded = Harness.load()
	local server: any = loaded.game:GetService("ServerScriptService").Server
	local Promise: any = loaded.require(loaded.game:GetService("ReplicatedStorage").Packages.Promise)
	local Held: any = loaded.require(server.Functions.Held)
	local problems: { string } = { EARLIER }

	-- 1) Resolved, even with false, it held and added nothing
	local resolved: boolean = Held(Promise.resolve(false), problems)
	if resolved ~= true or #problems ~= 1 then
		return false, `A resolved promise gave {resolved} and left {#problems} problems, not true and 1`
	end

	-- 2) Rejected, it did not hold, and its reason went in as text after the earlier problem
	local rejected: boolean = Held(Promise.reject(REASON), problems)
	if rejected ~= false then
		return false, `A rejected promise gave {rejected}, not false`
	elseif #problems ~= 2 or problems[1] ~= EARLIER or problems[2] ~= tostring(REASON) then
		return false, `A rejected promise left the problems {table.concat(problems, ", ")}`
	end

	return true, nil
end
