--[[
    Test-only strict reopen trial. A full current reveal supersedes the
    previous ring even if no intervening hide arrived. Mask any change
    naming an older baseline and draw only the new sample until the render
    clock catches up. This deliberately conservative trial treats even a
    newer repeat as a fresh barrier.
--]]

--!strict
local Changes = require("../../Fixtures/Interpolate/Changes")
local Delivery = require("../../Fixtures/AntiEsp/CoverDelivery")
local Environment = require("../../Environment")
local Viewer = require("../../Fixtures/Interpolate/Viewer")

local SLOT: number = 16
local GENERATION: number = 2
local BASE: string = "ReplicatedStorage.Packages.Tread."

return function (): (boolean, string?)
	local ring: any = Environment.load("src/Client/Interpolate/Store.luau")
	local codec: any = Environment.load("src/Codec/Change.luau")
	local trial: any = table.clone(codec)
	local floor: number = -math.huge
	trial.find = function (store: any, id: number, tick: number): (buffer?, number)
		if tick < floor then
			return nil, 0
		end
		return codec.find(store, id, tick)
	end

	local viewer = Viewer.new({
		[BASE .. "Client.Interpolate.Store"] = ring,
		[BASE .. "Codec.Change"] = trial,
	})
	local interpolate: any = viewer.Interpolate
	viewer.announce(SLOT, GENERATION, "A")

	local function record(x: number): buffer
		return Changes.record({ slot = SLOT, generation = GENERATION, position = vector.create(x, 0, 0) })
	end

	-- One known life and a single-slot block. Inspect the same reveal the
	-- client receives before writing its record into the real ring.
	local function reveal(sequence: number, tick: number, sample: buffer)
		local packet: buffer = Changes.block({
			sequence = sequence,
			tick = tick,
			reveals = { { slot = SLOT, generation = GENERATION, kind = "Player" } },
			records = { sample },
		})
		if tick > (ring.changed[SLOT] or -math.huge) then
			floor = tick
			buffer.writeu8(ring.ringCounts, SLOT, 0)
		end
		interpolate.receive(packet)
	end

	local old: buffer = record(10)
	local fresh: buffer = record(50)
	reveal(1, 10, old)
	interpolate.frame(0.15)
	if not viewer.pose(SLOT) then
		return false, "The previous grant never drew"
	end

	-- Hide at 11 delayed. The new whole at 12 must draw immediately and
	-- stay put even when the old hide and a repeat of the old reveal land.
	reveal(3, 12, fresh)
	interpolate.receive(Changes.block({
		sequence = 2,
		tick = 11,
		hides = { { slot = SLOT, generation = GENERATION, culled = true } },
	}))
	reveal(1, 10, old)
	local state: any = viewer.State.new()
	if viewer.pose(SLOT) or not Delivery.firstSample(interpolate, ring, SLOT, state) or state.position.x ~= 50 then
		return false, "A pending hide or the old ring determined the first draw"
	end

	-- With this life unchanged, a change could decode against the pre-hide
	-- record. Refuse it without acknowledgment and accept a fresh base.
	interpolate.receive(Changes.block({
		sequence = 4,
		tick = 13,
		changes = { Changes.change(record(11), old, 3) },
	}))
	if interpolate.received() ~= 3 or buffer.readu8(ring.ringCounts, SLOT) ~= 1 then
		return false, "A change against the previous grant was accepted"
	end
	interpolate.receive(Changes.block({
		sequence = 5,
		tick = 14,
		changes = { Changes.change(record(52), fresh, 2) },
	}))
	local newest: number, mask: number = interpolate.received()
	if newest ~= 5 or bit32.btest(mask, 1) or buffer.readu8(ring.ringCounts, SLOT) ~= 2 then
		return false, "The new grant's baseline or acknowledgment was lost"
	end

	return true, nil
end
