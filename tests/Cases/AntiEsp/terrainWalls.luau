--[[
    The synthetic thin walls the standing reference rays cross, now tested
    through the heightfield callback on fresh pairs. Reversing the viewer
    must reverse the rays even when both bodies have the same posture
--]]

--!strict
local Environment = require("../../Environment")

local HARNESS: string = "tests/Fixtures/AntiEsp/Harness.luau"
local EYE: number = 4.15625 -- Standing eye on the step's grid
local HEAD: number = 5 -- The highest standing point
local SPAN: number = 20 -- Studs along +X from A to B
local HALF: number = 0.05 -- Studs either side of a wall's center
local HEIGHT_STEPS: number = 20 -- Heights in twentieths of a stud
local LOW: number = 70 -- From 3.5 to 5 studs high, inclusive
local HIGH: number = 100

return function (): (boolean, string | nil)
	local Harness: any = Environment.load(HARNESS)
	local AntiEsp: any = Harness.AntiEsp
	local clock: any = Harness.clock()
	local x: number = 0
	local height: number = 0

	local harness: any = Harness.new(function (_: any, server: any)
		server.antiEsp.include = {}
		server.antiEsp.terrainBlocked = function (origin: any, direction: any): boolean
			-- Every ray crosses both faces. Its lower crossing is on the face farther down its slope
			local slope: number = direction.Y / direction.X
			local center: number = origin.Y + slope * (x - origin.X)

			return center - math.abs(slope) * HALF <= height
		end
	end, clock.read)

	local a: number, first: any = harness:player("A", vector.zero)
	local b: number, second: any = harness:player("B", vector.create(SPAN, 0, 0))
	harness.states[a].eyeHeight = EYE
	harness.states[b].eyeHeight = EYE

	local both: number, neither: number, onlyA: number, onlyB: number = 0, 0, 0, 0
	for offset: number = 2, SPAN - 2 do
		x = offset

		for step: number = LOW, HIGH do
			height = step / HEIGHT_STEPS
			AntiEsp.isHidden(first, b)
			AntiEsp.isHidden(second, a)
			harness:slice(0)
			local fromA: string = AntiEsp.reason(first.key, b)
			local fromB: string = AntiEsp.reason(second.key, a)

			-- Each scene starts with fresh verdicts, so none carries the prior scene's visible hold
			AntiEsp.leave(first.key)
			AntiEsp.leave(second.key)

			-- The head is the highest ray everywhere inside the span and rises toward the target. Only its
			-- height at the viewer's nearer face decides whether any point can clear
			local rise: number = (HEAD - EYE) / SPAN
			local clearA: boolean = EYE + rise * (x - HALF) > height
			local clearB: boolean = EYE + rise * (SPAN - x - HALF) > height
			if fromA ~= (clearA and "Clear" or "Hidden") or fromB ~= (clearB and "Clear" or "Hidden") then
				return false, `At X {x}, height {height}, A gave {fromA} and B gave {fromB}, clear {clearA}, {clearB}`
			elseif #harness.rays ~= (clearA and 1 or 0) + (clearB and 1 or 0) then
				return false, `At X {x}, height {height}, {#harness.rays} rays reached the empty native list`
			end

			if fromA == "Clear" and fromB == "Clear" then
				both += 1
			elseif fromA == "Clear" then
				onlyA += 1
			elseif fromB == "Clear" then
				onlyB += 1
			else
				neither += 1
			end
		end
	end

	if both ~= 312 or neither ~= 91 or onlyA ~= 62 or onlyB ~= 62 then
		return false, `Of 527 heights and offsets, {both} clear both ways, {neither} neither, {onlyA} A and {onlyB} B`
	end

	return true, nil
end
