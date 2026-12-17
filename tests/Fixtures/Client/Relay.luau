--[[
    The relay half of the client handle's rig: the relay blocks a case has
    the server send the local player, and the state words their records carry
--]]

--!strict
local Past = require("../Codec/Past")

local WIRE: number = 2 ^ 16 -- The values a block's u16 sequence and tick hold

local Relay = {}

--[[
    Gives a rig its word and relay, which write with the codec modules its
    environment loaded, its declared fields' layout and the step's limits
--]]

function Relay.attach(
	rig: { [string]: any },
	Block: any,
	Constants: any,
	Fields: any,
	Record: any,
	StateWord: any,
	layout: any,
	limits: any
)
	--[[
	    A state word for a record, every field at rest but those given
	--]]

	function rig.word(fields: { [string]: any }): number
		local word: { [string]: any } = {
			mode = "Ground",
			posture = "Stand",
			sprint = false,
			aim = false,
			waterLevel = "Dry",
			jumps = 0,
			lands = 0,
			heavy = false,
			epoch = 0,
		}

		for name: string, value: any in fields do
			word[name] = value
		end

		return StateWord.pack(word)
	end

	--[[
	    Sends one relay block. Its tick is required and its sequence counts
	    up from 1. Reveals and hides are { slot, generation, kind }, a reveal
	    with a past as the Past fixture lays it out; looks are { slot,
	    generation, outfit?, held? }; records are Record fields by name, every
	    one but slot, generation and position optional; footsteps are Block's
	--]]

	function rig.relay(spec: { [string]: any })
		local block: any = Block.new()
		rig.sequence += 1
		block.sequence = rig.sequence % WIRE
		block.tick = spec.tick % WIRE

		local hides: { any } = spec.hides or {}
		Past(block, spec.reveals or {}, Record, Constants, limits)
		block.hides, block.hideCount = hides, #hides

		local looks: { any } = spec.looks or {}
		local partBytes: number = Constants.MAX_LOOK + Constants.MAX_HELD
		local parts: buffer = buffer.create(math.max(#looks, 1) * partBytes)

		for index: number, look: { [string]: any } in looks do
			local at: number = (index - 1) * partBytes
			local entry: { [string]: any } = {
				slot = look.slot,
				generation = look.generation,
				look = false,
				lookData = parts,
				lookAt = at,
				lookLength = 0,
				held = false,
				heldData = parts,
				heldAt = at + Constants.MAX_LOOK,
				heldLength = 0,
			}

			if look.outfit then
				entry.look = true
				entry.lookLength = Fields.write(layout.slot, look.outfit, parts, at)
			end

			if look.held then
				entry.held = true
				entry.heldLength = Fields.write(layout.held, look.held, parts, at + Constants.MAX_LOOK)
			end

			block.looks[index] = entry
		end

		block.lookCount = #looks

		local records: { any } = spec.records or {}
		local recordData: buffer = buffer.create(math.max(#records, 1) * Constants.RECORD_BYTES)

		for index: number, fields: { [string]: any } in records do
			local record: { [string]: any } = Record.new()
			for name: string, value: any in fields do
				record[name] = value
			end

			Record.write(record, recordData, (index - 1) * Constants.RECORD_BYTES, limits)
			block.records[index] = (index - 1) * Constants.RECORD_BYTES
		end

		block.recordData, block.recordCount = recordData, #records

		local steps: { any } = spec.footsteps or {}
		local stepData: buffer = buffer.create(math.max(#steps, 1) * Constants.FOOTSTEP_BYTES)

		for index: number, step: any in steps do
			Block.writeFootstep(step, stepData, (index - 1) * Constants.FOOTSTEP_BYTES)
			block.footsteps[index] = (index - 1) * Constants.FOOTSTEP_BYTES
		end

		block.footstepData, block.footstepCount = stepData, #steps

		local data: buffer = buffer.create(Constants.MAX_RELAY_BYTES)
		local bytes: number = Block.write(block, data)
		local exact: buffer = buffer.create(bytes)
		buffer.copy(exact, 0, data, 0, bytes)

		rig.send("Relay", exact)
	end
end

return Relay
