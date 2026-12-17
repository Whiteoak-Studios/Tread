--[[
    A live body's footsteps for the run's walk: where its steps, jumps and
    landings fell since the run before, each encoded once into the run's
    steps where every turn hears them
--]]

--!strict
--!native
local Block = require(script.Parent.Parent.Parent.Codec.Block)
local Constants = require(script.Parent.Parent.Parent.Constants)
local Math = require(script.Parent.Parent.Parent.Step.Math)
local State = require(script.Parent.Parent.Parent.Step.State)
local Store = require(script.Parent.Store)
local Turn = require(script.Parent.Turn)
local Types = require(script.Parent.Parent.Config.Types.Relay)

local SLOTS: number = Constants.SLOTS
local FOOTSTEP_BYTES: number = Constants.FOOTSTEP_BYTES
local COUNTERS: number = 2 ^ Constants.COUNTER_BITS -- The values a state word's jump or land counter wraps through

local SILENT: number = -1 -- A squared range no step falls inside, for a kind the game gives no range

-- A footstep's kinds by code from 1, each heard to the range keyed by its name in lower case
local STEPS: { Block.Step } = { "Walk", "Sprint", "Jump", "Land" }
local WALK: number = 1
local SPRINT: number = 2
local JUMP: number = 3
local LAND: number = 4

type Samples = Types.Samples
type State = State.State
type Steps = Turn.Steps

local Steps: Steps = Turn.world.steps
local Earshot: { number } = Store.earshot

-- Each slot's last sample for its footsteps: where it stood, and what its steps since its last step have covered, in
-- one table since Luau caps a chunk's locals
local Samples: Samples = {
	positions = table.create(SLOTS, vector.zero),
	materials = table.create(SLOTS, Enum.Material.Air),
	runs = buffer.create(SLOTS * 4),
	lives = buffer.create(SLOTS),
	epochs = buffer.create(SLOTS),
	jumps = buffer.create(SLOTS),
	lands = buffer.create(SLOTS),
	stepping = buffer.create(SLOTS),
	walked = buffer.create(SLOTS * 8),
}

local Footstep: Block.Footstep = { at = vector.zero, kind = "Walk", material = Enum.Material.Air }

local Footsteps = {}

-- Encodes one footstep of a slot's, unless the game gives its kind no range, the run's buffers doubled when full
local function emit(slot: number, kind: number, at: vector, material: Enum.Material)
	if Earshot[kind] == SILENT then
		return
	end

	if Steps.count == Steps.capacity then
		Turn.room(Steps.count + 1)
	end

	local index: number = Steps.count
	Steps.count = index + 1

	buffer.writeu16(Steps.slots, index * 2, slot)
	buffer.writeu8(Steps.kinds, index, kind)
	Steps.places[index + 1] = at

	Footstep.at = at
	Footstep.kind = STEPS[kind]
	Footstep.material = material
	Block.writeFootstep(Footstep, Steps.data, index * FOOTSTEP_BYTES)
end

-- Whether a state stands in a gait that steps: on the ground standing or in a crouch slide, and walking, so a crouch,
-- a crawl, a swim, a climb, a mantle and the staff modes are silent
local function stepping(state: State): boolean
	if not state.grounded or state.moveMode ~= "Walk" then
		return false
	end

	return state.mode == "Slide" or (state.mode == "Ground" and state.posture == "Stand")
end

--[[
    Times a slot's footsteps from the distance it covered since the last
    run: one each time it covers its gait's stride, where the stride ended
    along the way, and one for each jump where it left the ground and each
    landing where it came down. A new life or epoch, as a teleport makes,
    covers no ground

    @ run | the run being walked, and the strides its gaits step at
--]]

function Footsteps.walk(
	slot: number,
	state: State,
	generation: number,
	run: number,
	strideWalk: number,
	strideSprint: number
)
	local positions: { vector } = Samples.positions
	local materials: { Enum.Material } = Samples.materials
	local runs: buffer = Samples.runs
	local lives: buffer = Samples.lives
	local epochs: buffer = Samples.epochs
	local jumped: buffer = Samples.jumps
	local landed: buffer = Samples.lands
	local gaits: buffer = Samples.stepping
	local walked: buffer = Samples.walked
	local index: number = slot + 1
	local position: vector = state.position
	local previous: vector = positions[index]
	local sampled: number = buffer.readu32(runs, slot * 4)

	-- Only a sample from the run before, of the same life and epoch, makes a stretch of ground covered
	local followed: boolean = sampled ~= 0 and sampled == run - 1 and buffer.readu8(lives, slot) == generation
	if followed and buffer.readu8(epochs, slot) == state.epoch then
		local jumps: number = (state.jumps - buffer.readu8(jumped, slot)) % COUNTERS
		for _ = 1, jumps do
			emit(slot, JUMP, previous, materials[index])
		end

		local lands: number = (state.lands - buffer.readu8(landed, slot)) % COUNTERS
		for _ = 1, lands do
			emit(slot, LAND, position, state.groundMaterial)
		end

		if stepping(state) and buffer.readu8(gaits, slot) == 1 then
			local stride: number = strideWalk
			local kind: number = WALK
			if state.sprint or state.mode == "Slide" then
				stride = strideSprint
				kind = SPRINT
			end

			local x: number = position.x - previous.x
			local z: number = position.z - previous.z
			local length: number = math.sqrt(x * x + z * z)

			if length > 0 then
				-- Each step falls where the distance since the last one reaches a stride
				local along: number = math.max(stride - buffer.readf64(walked, slot * 8), 0)

				while along <= length do
					local share: number = along / length
					local at: vector = vector.create(
						Math.lerp(previous.x, position.x, share),
						Math.lerp(previous.y, position.y, share),
						Math.lerp(previous.z, position.z, share)
					)

					emit(slot, kind, at, state.groundMaterial)
					along += stride
				end

				buffer.writef64(walked, slot * 8, length - (along - stride))
			end
		end
	end

	positions[index] = position
	buffer.writeu32(runs, slot * 4, run)
	buffer.writeu8(lives, slot, generation)
	buffer.writeu8(epochs, slot, state.epoch)
	buffer.writeu8(jumped, slot, state.jumps)
	buffer.writeu8(landed, slot, state.lands)

	if stepping(state) then
		buffer.writeu8(gaits, slot, 1)
	else
		buffer.writeu8(gaits, slot, 0)
	end

	if state.grounded then
		materials[index] = state.groundMaterial
	end
end

return Footsteps
