--[[
    A characterization of the current six standing rays across thin walls
    between two still players. The counts describe this fixture alone,
    leaving any future choice of visibility policy open
--]]

--!strict
local Environment = require("../../Environment")

local HARNESS: string = "tests/Fixtures/AntiEsp/Harness.luau"
local EYE: number = 4.15625 -- Studs above the feet
local SPAN: number = 20 -- Studs between the players on X
local HALF: number = 0.05 -- Half the wall's thickness in studs
local RAYS: number = 6
local HEIGHT_STEPS: number = 20 -- Wall heights in twentieths of a stud
local LOW: number = 70 -- From 3.5 to 5 studs high, inclusive
local HIGH: number = 100
local TOLERANCE: number = 0.00001 -- Studs in the reference heights, rounded to five places

-- A ray clears the wall if it clears both faces. The wall spans the whole reach of the rays across Z
local function best(eye: vector, ends: { vector }, x: number): number
	local height: number = -math.huge
	for _, point: vector in ends do
		local slope: number = (point.y - eye.y) / (point.x - eye.x)
		local left: number = eye.y + slope * (x - HALF - eye.x)
		local right: number = eye.y + slope * (x + HALF - eye.x)
		height = math.max(height, math.min(left, right))
	end

	return height
end

return function (): (boolean, string | nil)
	local Harness: any = Environment.load(HARNESS)
	local harness: any = Harness.new()
	local a: number = harness:body("Player", vector.zero)
	local b: number = harness:body("Player", vector.create(SPAN, 0, 0))
	local eyeA: vector = vector.create(0, EYE, 0)
	local eyeB: vector = vector.create(SPAN, EYE, 0)
	local towardB: { vector } = {}
	local towardA: { vector } = {}

	-- Both players are still, so the look-ahead moves neither the eye nor the target points
	local aim: any = Harness.AntiEsp.aimPoints
	if aim(eyeA, harness.states[b], towardB) ~= RAYS or aim(eyeB, harness.states[a], towardA) ~= RAYS then
		return false, "The standing fixture no longer has six rays in each direction"
	end

	local both: number, neither: number, onlyA: number, onlyB: number = 0, 0, 0, 0
	for x: number = 2, SPAN - 2 do
		local fromA: number = best(eyeA, towardB, x)
		local fromB: number = best(eyeB, towardA, x)

		for step: number = LOW, HIGH do
			local top: number = step / HEIGHT_STEPS
			local seesB: boolean = fromA > top
			local seesA: boolean = fromB > top

			if x == 4 and top == 4.5 then
				if seesB or not seesA then
					return false, "At X 4 with a 4.5-stud wall only B should see across"
				elseif math.abs(fromA - 4.32289) > TOLERANCE or math.abs(fromB - 4.82914) > TOLERANCE then
					return false, `The highest rays crossed at {fromA} and {fromB} studs`
				end
			end

			if seesB and seesA then
				both += 1
			elseif seesB then
				onlyA += 1
			elseif seesA then
				onlyB += 1
			else
				neither += 1
			end
		end
	end

	if both ~= 312 or neither ~= 91 or onlyA ~= 62 or onlyB ~= 62 then
		return false, `Of 527 walls, {both} cleared both ways, {neither} neither, {onlyA} from A and {onlyB} from B`
	end

	return true, nil
end
