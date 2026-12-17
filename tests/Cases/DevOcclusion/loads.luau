--[[
    Occlusion and its BoxCheck load in the dev harness: the check's parts
    and its casts over a stand-in engine, each miss and gap reported, and the
    scenario seeding its check and clearing up when its checks throw
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local DevServer = require("../../Fixtures/DevServer/Harness")
local Kit = require("../../Fixtures/Exploits/Kit")

local OCCLUSION: string = "dev/Server/Scenarios/Occlusion.luau"
local BOX_CHECK: string = "dev/Server/BoxCheck.luau"
local SEED: number = 20261119 -- The scenario's, which its one Random is made with
local PARTS: number = 24 -- Eight in each of the box check's three rows
local ROW: number = 8
local PER_PART: number = 5 -- Draws BoxCheck.parts takes for each part: two sizes, then three angles
local SIZES: { number } = { 0.04, 0.05, 0.1, 0.25, 0.5, 1, 2, 4, 8, 16 }
local SPACING: number = 60 -- Studs between neighbors in a row
local SEGMENTS: number = 80 -- Segments cast at each part
local TRIES: number = 3200 -- Candidates a part may take before the check gives up on it
local LONG_KIND: number = 5 -- The kind draw's top, a long segment, which one stand-in Random never gives
local CLOSE: number = 1e-3 -- Studs or unit-vector lengths a float's rounding may leave
local THIN: any = roblox.Vector3.new(0.02, 1, 1) -- Too thin on X for a box shrunk by 1/64 to hold any point
local PARK_MILLER: number = 2147483647 -- The stand-in Random's modulus, and 16807 its multiplier
local NO_LONG: string = "the box check cast no long segment, so none from across the relevancy distance ran"
local THREW: string = "the checks threw: "

-- Where each row of parts starts and the way it runs: past the lanes, then two corners of the play bound
local ROWS: { { at: any, along: any } } = {
	{ at = roblox.Vector3.new(4000, 600, 4200), along = roblox.Vector3.new(1, 0, 0) },
	{ at = roblox.Vector3.new(8152, 984, -8152), along = roblox.Vector3.new(-1, 0, 0) },
	{ at = roblox.Vector3.new(-8152, 984, 8152), along = roblox.Vector3.new(1, 0, 0) },
}

-- One draw the stand-in Random gave
type Draw = { method: string, min: number, max: number, value: number }

-- What the stand-in engine's casts answer, which parts were cast at alone, and how many casts each kind took
type Casts = { answer: string, current: any, other: any, include: any, aimed: { any }, alone: number, shared: number }

--[[
    A seeded Random of the methods the box check calls, each draw logged.
    One given a skip never draws it as a range's top
--]]

local function newRandom(seed: number, skip: number?): any
	local state: number = seed
	local draws: { Draw } = {}

	local function unit(): number
		state = state * 16807 % PARK_MILLER

		return state / PARK_MILLER
	end

	local function drawn(method: string, min: number, max: number, value: number): number
		table.insert(draws, { method = method, min = min, max = max, value = value })

		return value
	end

	return {
		draws = draws,

		NextInteger = function (_: any, min: number, max: number): number
			local value: number = min + math.floor(unit() * (max - min + 1))
			if max == skip and value == skip then
				value -= 1
			end

			return drawn("NextInteger", min, max, value)
		end,

		NextNumber = function (_: any, min: number, max: number): number
			return drawn("NextNumber", min, max, min + unit() * (max - min))
		end,

		NextUnitVector = function (_: any): any
			local z: number = unit() * 2 - 1
			local turn: number = unit() * 2 * math.pi
			local across: number = math.sqrt(1 - z * z)
			drawn("NextUnitVector", 0, 0, z)

			return roblox.Vector3.new(across * math.cos(turn), across * math.sin(turn), z)
		end,
	}
end

--[[
    An engine whose shared cast answers the part cast at alone most lately,
    nothing or another instance, as the case sets, counting every cast
--]]

local function engineFor(casts: Casts): any
	return {
		toVector = function (value: any): vector
			return vector.create(value.X, value.Y, value.Z)
		end,

		occluder = function (include: { any }): any
			if include[1]:IsA("BasePart") then
				local part: any = include[1]
				casts.current = part
				table.insert(casts.aimed, part)

				return function (_: vector, _: vector): any
					casts.alone += 1

					return part
				end
			end

			casts.include = include

			return function (_: vector, _: vector): any
				casts.shared += 1
				if casts.answer == "part" then
					return casts.current
				elseif casts.answer == "other" then
					return casts.other
				end

				return nil
			end
		end,
	}
end

return function (): (boolean, string | nil)
	local loaded: DevServer.Loaded = DevServer.load()
	local dataModel: any = loaded.game
	local server: any = dataModel:GetService("ServerScriptService").Server
	local engine: any = dataModel:GetService("ReplicatedStorage").Packages.Tread.Step.Engine
	local printed: { string } = {}
	local globals: { [string]: any } = {
		print = function (line: string)
			table.insert(printed, line)
		end,
	}

	local other: any = roblox.Instance.new("Part")
	other.Name = "Other"
	local casts: Casts =
		{ answer = "part", current = nil, other = other, include = nil, aimed = {}, alone = 0, shared = 0 }
	local files: { [any]: string } = { [server.BoxCheck] = BOX_CHECK }
	local BoxCheck: any =
		Kit.loader(dataModel, files, { [engine] = engineFor(casts) }, loaded.require, globals)(server.BoxCheck)

	-- 1) The parts: each row's eight, the first axis's size cycling, the rest and the turn drawn in order
	local folder: any = roblox.Instance.new("Folder")
	local random: any = newRandom(SEED)
	local parts: { any } = BoxCheck.parts(random, folder)

	if #parts ~= PARTS or #folder:GetChildren() ~= PARTS or #random.draws ~= PARTS * PER_PART then
		return false, `BoxCheck.parts made {#parts} parts and {#random.draws} draws, not {PARTS} and {PARTS * PER_PART}`
	end

	for index: number, part: any in parts do
		local base: number = (index - 1) * PER_PART
		local draws: { Draw } = { table.unpack(random.draws, base + 1, base + PER_PART) }
		local place: { at: any, along: any } = ROWS[(index - 1) // ROW + 1]
		local at: any = place.at + place.along * (((index - 1) % ROW) * SPACING)
		local turn: any = roblox.CFrame.Angles(draws[3].value, draws[4].value, draws[5].value)
		local size: any =
			roblox.Vector3.new(SIZES[(index - 1) % #SIZES + 1], SIZES[draws[1].value], SIZES[draws[2].value])

		for slot: number, draw: Draw in draws do
			local sized: boolean = slot <= 2
			local kind: string = sized and "NextInteger" or "NextNumber"
			local min: number = sized and 1 or -math.pi
			local max: number = sized and #SIZES or math.pi
			if draw.method ~= kind or draw.min ~= min or draw.max ~= max then
				return false,
					`Part {index}'s draw {slot} was {draw.method}({draw.min}, {draw.max}), not {kind}({min}, {max})`
			end
		end

		if part.Name ~= `BoxCheck{index}` or part.ClassName ~= "Part" or part.Parent ~= folder then
			return false,
				`Part {index} was a {part.ClassName} named {part.Name}, not a Part named BoxCheck{index} in the folder`
		elseif not part.Anchored or part.CanCollide or not part.CanQuery or part.CanTouch then
			return false, `{part.Name} was not anchored, queryable and clear of every collision and touch`
		elseif (part.Size - size).Magnitude > CLOSE or (part.CFrame.Position - at).Magnitude > CLOSE then
			return false, `{part.Name} stood {part.Size} at {part.CFrame.Position}, not {size} at {at}`
		elseif
			(part.CFrame.LookVector - turn.LookVector).Magnitude > CLOSE
			or (part.CFrame.RightVector - turn.RightVector).Magnitude > CLOSE
		then
			return false, `{part.Name} was not turned by its three drawn angles`
		end

		-- Lune's Part holds no Position until one is set, and a long segment reads it
		part.Position = part.CFrame.Position
	end

	-- 2) The casts: every part's segments, the long ones at the part alone and the rest at the include list given
	local include: { any } = { folder }
	local problems: { string } = {}
	BoxCheck.cast(newRandom(SEED), parts, include, problems)

	local cast: number = PARTS * SEGMENTS
	local line: string =
		`Occlusion: {cast} box segments cast, {casts.alone} of them long, 0 missed their part and 0 met another instance`

	if #problems > 0 or #printed ~= 1 or printed[1] ~= line then
		return false, `A cast that met every part printed {printed[1]} and gave {table.concat(problems, "; ")}`
	elseif casts.alone == 0 or casts.alone + casts.shared ~= cast or casts.include ~= include then
		return false,
			`The check cast {casts.alone} long and {casts.shared} other segments, not {cast} in all at its list`
	end

	for index: number, part: any in parts do
		if casts.aimed[index] ~= part then
			return false, `The check's alone cast {index} was at {casts.aimed[index]}, not {part.Name}`
		end
	end

	-- 3) A miss and another instance met are each counted, printed and reported with the first one's place
	for _, answer: string in { "none", "other" } do
		table.clear(printed)
		table.clear(problems)
		casts.answer, casts.alone, casts.shared = answer, 0, 0
		BoxCheck.cast(newRandom(SEED), { parts[1] }, include, problems)

		local misses: number = answer == "none" and casts.shared or 0
		local others: number = casts.shared - misses
		local counts: string = `{SEGMENTS} box segments cast, {casts.alone} of them long, {misses} missed their part`
		local first: string =
			`{misses} box segments missed their part and {others} met another, first BoxCheck1 of size `

		if printed[1] ~= `Occlusion: {counts} and {others} met another instance` then
			return false, `A cast answered {answer} printed {printed[1]}`
		elseif #problems ~= 1 or string.find(problems[1], first, 1, true) ~= 1 then
			return false, `A cast answered {answer} gave {table.concat(problems, "; ")}`
		end
	end

	-- 4) A part too thin for any segment, and a seed that draws no long one, are each reported
	local thin: any = roblox.Instance.new("Part")
	thin.Name = "Thin"
	thin.Size = THIN
	thin.CFrame = roblox.CFrame.new(ROWS[1].at)
	thin.Position = ROWS[1].at

	table.clear(problems)
	casts.answer = "part"
	BoxCheck.cast(newRandom(SEED), { thin }, include, problems)

	-- The size as Lune's Part holds it, which rounds what it was set to
	local gave: string =
		`the box check's seed gave Thin of size {thin.Size} 0 of its {SEGMENTS} segments in {TRIES} tries`
	if #problems ~= 2 or problems[1] ~= gave or problems[2] ~= NO_LONG then
		return false, `A part too thin for any segment gave {table.concat(problems, "; ")}`
	end

	table.clear(problems)
	casts.alone = 0
	BoxCheck.cast(newRandom(SEED, LONG_KIND), { parts[1] }, include, problems)

	if #problems ~= 1 or problems[1] ~= NO_LONG or casts.alone ~= 0 then
		return false, `A seed that drew no long segment gave {table.concat(problems, "; ")}`
	end

	-- 5) The scenario seeds one Random, builds the check's parts with it, and clears up when its checks throw, as
	-- Lune's Terrain has no voxels to read
	local made: { any } = {}
	local built: { { random: any, name: string, placed: boolean } } = {}
	local checked: { any } = {}
	local beats: number = 0
	local workspace: any = dataModel:GetService("Workspace")
	local runService: any = {
		Heartbeat = {
			Once = function (_: any, callback: () -> ()): any
				beats += 1
				callback()

				return { Disconnect = function (_: any) end }
			end,
		},
	}

	local stands: { [any]: any } = {
		[engine] = engineFor(casts),
		[server.BoxCheck] = {
			parts = function (seeded: any, parent: any): { any }
				table.insert(built, { random = seeded, name = parent.Name, placed = parent.Parent ~= nil })
				local part: any = roblox.Instance.new("Part")
				part.Parent = parent

				return { part }
			end,

			cast = function (seeded: any)
				table.insert(checked, seeded)
			end,
		},
	}

	local scope: { [string]: any } = {
		print = globals.print,

		game = {
			GetService = function (_: any, name: string): any
				return name == "RunService" and runService or dataModel:GetService(name)
			end,
		},

		Random = {
			new = function (seed: number): any
				local seeded: { seed: number } = { seed = seed }
				table.insert(made, seeded)

				return seeded
			end,
		},
	}

	table.clear(printed)
	local scenarios: any = server.Scenarios
	local Occlusion: any =
		Kit.loader(dataModel, { [scenarios.Occlusion] = OCCLUSION }, stands, loaded.require, scope)(scenarios.Occlusion)
	local passed: boolean, report: string? = Occlusion()

	if passed or not report or string.find(report, THREW, 1, true) ~= 1 then
		return false, `With no terrain to read Occlusion gave {passed}, {report}`
	elseif #made ~= 1 or made[1].seed ~= SEED or #built ~= 1 or built[1].random ~= made[1] then
		return false, `Occlusion made {#made} Randoms and built the check {#built} times, not once each from {SEED}`
	elseif built[1].name ~= "OcclusionBoxes" or built[1].placed or #checked > 0 then
		return false, "The check's parts were not built in their own folder before it was placed, or were cast at"
	elseif beats ~= 1 or #printed > 0 then
		return false, `Occlusion waited {beats} times for a Heartbeat and printed {#printed} lines, not once and none`
	end

	for _, name: string in { "Occlusion", "OcclusionHolder", "OcclusionBoxes" } do
		if workspace:FindFirstChild(name) then
			return false, `Occlusion left {name} in the Workspace when its checks threw`
		end
	end

	return true, nil
end
