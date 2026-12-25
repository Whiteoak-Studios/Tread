--[[
    A split tick in three reads gives an opportunity, a dispatch and a
    completion in turn. The last alone has the work of the whole run
--]]

--!strict
local SplitSide = require("../../Fixtures/Server/SplitSide")

local THIRD: number = SplitSide.THIRD

return function (): (boolean, string | nil)
	local driven: SplitSide.Driven = SplitSide.new({ split = true, workers = true })
	local side: any = driven.side
	local Stages: any = side.rig:require(side.rig.tread.Server.Stages)
	SplitSide.ticks(driven, SplitSide.CALM)

	-- Acknowledge the latest reveal so the next block carries band records
	local Block: any = side.rig:require(side.rig.tread.Codec.Block)
	local block: any = Block.new()
	Block.read(buffer.fromstring(side.blocks[#side.blocks]), block)
	local Commands: any = side.rig:require(side.rig.tread.Server.Commands)
	Commands.acknowledged = function (): (number, number)
		return block.sequence, 0
	end

	side.server:stats()
	local stop: () -> () = Stages.watchRates()
	local before: any = Stages.counts()
	SplitSide.beat(driven, THIRD)
	local early: any = Stages.counts()
	local owners: any = side.server:stats()
	if early.steps ~= before.steps + 1 or early.opportunities ~= before.opportunities + 1 then
		return false, "The early part counted no relay opportunity"
	elseif early.starts ~= before.starts or early.measured ~= 0 or owners.bytesOut <= 0 then
		return false, "An early owner send counted as a relay run, or sent no bytes"
	end

	SplitSide.beat(driven, THIRD)
	local started: any = Stages.counts()
	local sent: any = side.server:stats()
	if started.starts ~= early.starts + 1 or started.steps ~= early.steps or started.completed ~= early.completed then
		return false, "The dispatch did not count one start on its own"
	elseif started.measured ~= 0 or started.bytesOut ~= 0 or started.recordsSent ~= 0 then
		return false, "Partial work went into rates while the workers still had the round"
	end

	SplitSide.beat(driven, THIRD)
	local finished: any = Stages.counts()
	local landed: any = side.server:stats()
	if finished.starts ~= started.starts or finished.completed ~= started.completed + 1 or finished.measured ~= 1 then
		return false, "A finish without a dispatch lost its run"
	elseif finished.bytesOut ~= owners.bytesOut + sent.bytesOut + landed.bytesOut then
		return false, "The finish missed part of its queued bytes"
	elseif finished.recordsSent ~= sent.recordsSent + landed.recordsSent or finished.recordsSent <= 0 then
		return false, "The finish missed part of its records"
	end

	-- The next window opens on a round out. Its finish is real, but no rate may use only the tail of a run
	stop()
	SplitSide.beat(driven, THIRD)
	SplitSide.beat(driven, THIRD)
	local close: () -> () = Stages.watchRates()
	local opened: any = Stages.counts()
	SplitSide.beat(driven, THIRD)
	local tail: any = Stages.counts()
	if tail.completed ~= opened.completed + 1 or tail.measured ~= 0 or tail.bytesOut ~= 0 then
		return false, "The window charged an incomplete round as a whole one"
	end

	-- The next early tick is skipped for one owed before its dispatch
	SplitSide.beat(driven, THIRD)
	local pending: any = Stages.counts()
	SplitSide.beat(driven, 1)
	local owed: any = Stages.counts()
	if
		pending.starts ~= tail.starts
		or owed.starts ~= tail.starts + 1
		or owed.opportunities ~= tail.opportunities + 2
	then
		return false, "A skipped early tick counted as a start, or lost an opportunity"
	end

	SplitSide.beat(driven, THIRD)
	local settled: any = Stages.counts()
	close()
	if settled.measured ~= 1 or settled.completed ~= tail.completed + 1 or settled.dropped ~= 0 then
		return false, "The new window missed the first whole run after a skip"
	end

	return true, nil
end
