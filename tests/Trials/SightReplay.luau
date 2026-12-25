--[[
    Capture one scheduled directed aim from the real harness, then give
    the current casts and each trial the very same origins and endpoints.
    The harness independently intersects the unshrunk wall boxes.
--]]

--!strict
local roblox: any = require("@lune/roblox")
local Environment = require("../Environment")
local Adaptive = require("./Adaptive")

local GLOBALS: string = "tests/Fixtures/Environment/Globals.luau"
local BUDGET: number = 60
local RATE: number = 20
local SPAN: number = 20

type Sink = (row: any) -> ()

local SightReplay = {}

function SightReplay.new(sink: Sink?): any
	local globals: any = Environment.load(GLOBALS)
	local server: any = globals.game:GetService("ReplicatedStorage").Packages.Tread.Server
	local fixtures: any = globals.game:GetService("ServerScriptService").Fixtures
	local Harness: any = globals.require(fixtures.AntiEsp.Harness)
	local Casts: any = globals.require(server.AntiEsp.Casts)
	local Store: any = globals.require(server.AntiEsp.Store)
	local boxes: any = globals.require(server.Boxes)
	local trial = Adaptive.new(boxes)
	local harness: any = Harness.new()
	local folder: any = harness.server.antiEsp.include[1]
	local first: number, viewer: any = harness:player("Left", vector.zero)
	local second: number, reverse: any = harness:player("Right", vector.create(SPAN, 0, 0))
	local tick: number, revision: number = 0, 0
	local scene: any = {
		harness = harness,
		folder = folder,
		first = first,
		second = second,
		viewer = viewer,
		reverse = reverse,
		origins = Store.origins,
		ends = Store.ends,
	}

	function scene.reset()
		folder:ClearAllChildren()
	end

	function scene.wall(center: vector, size: vector, yaw: number?): any
		local part: any = roblox.Instance.new("Part")
		part.Size = roblox.Vector3.new(size.x, size.y, size.z)
		part.CFrame = roblox.CFrame.new(center.x, center.y, center.z) * roblox.CFrame.Angles(0, yaw or 0, 0)
		part.Anchored = true
		part.CanQuery = true
		part.Transparency = 0
		part.Parent = folder
		return part
	end

	-- A solid provider makes the scheduler aim all points, including a shifted leading ray.
	function scene.capture(from: any, to: number, aim: string, expected: number)
		harness.wall = Harness.solid
		harness.world.clock = tick
		Harness.AntiEsp.isHidden(from, to)
		harness:slice(tick / RATE, BUDGET, tick)
		Harness.AntiEsp.leave(from.key)
		tick += 1
		assert(#harness.rays == expected, `Captured {#harness.rays} rays for {aim} instead of {expected}`)
		for index: number, ray: any in harness.rays do
			assert(ray.origin == Store.origins[index] and ray.direction == Store.ends[index] - ray.origin)
		end

		scene.count = expected
		scene.context = {
			viewer = from.slot,
			target = to,
			viewerLife = Store.lifetime[from.slot + 1],
			targetLife = Store.lifetime[to + 1],
			revision = revision,
			aim = aim,
			custom = false,
		}
	end

	-- The fresh control uses the package implementation, including its first-clear exit.
	function scene.compare(label: string, expected: boolean?): any
		revision += 1
		local context: any = scene.context
		context.revision = revision
		local count: number = scene.count
		local origins: { vector }, ends: { vector } = scene.origins, scene.ends
		local wall: any = Harness.parts(folder)
		harness.wall = wall
		table.clear(harness.rays)
		local open: boolean = Casts.anyOpen(count)
		local reference: number = #harness.rays
		assert(expected == nil or open == expected, `{label} got {open}`)

		local row: any = { label = label, context = table.clone(context), open = open, reference = reference }
		local segments: { any } = {}
		for index: number = 1, count do
			local eye: vector, finish: vector = origins[index], ends[index]
			local hit: any = wall(eye, finish - eye)
			segments[index] = { origin = eye, finish = finish, blocked = hit ~= nil }
		end
		row.segments = segments

		for _, name: string in { "proof", "hint", "repeated" } do
			local mode: string = name == "repeated" and "hint" or name
			local called: { [number]: boolean } = {}
			local casts: number = 0
			local function query(origin: vector, direction: vector, inspect: boolean): any
				assert(inspect == (casts == 0 and mode == "proof"))
				casts += 1
				local index: number = 0
				for sample: number = 1, count do
					if not called[sample] and origin == origins[sample] and direction == ends[sample] - origin then
						index = sample
						break
					end
				end
				assert(index > 0, "Cast a different or repeated segment")
				called[index] = true

				local hit: any = wall(origin, direction)
				return inspect and hit or hit ~= nil
			end

			local result: boolean?, metrics = trial:test(mode, context, origins, ends, count, query)
			assert(result == open and casts == metrics.casts, `{name} differed on {label}`)
			assert(not metrics.stale and not metrics.unavailable)
			if name == "proof" then
				assert(metrics.first == 1 and casts + metrics.proofs == reference)
				assert(metrics.fallbacks == casts - 1)
				for index: number = 1, reference do
					assert(called[index] or segments[index].blocked, "Skipped a clear segment")
				end
			elseif name == "hint" then
				assert(metrics.first == 1 and casts == reference and metrics.proofs == 0)
			else
				assert(metrics.first == (open and reference or 1) and casts == (open and 1 or count))
			end
			row[name] = metrics
		end

		if sink then
			sink(row)
		end
		return row
	end

	return scene
end

return SightReplay
