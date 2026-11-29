--[[
    The reveal timing's client reports a remote player's reveal on the frame
    its rig first stands drawn, Undrawn past its wait, a steady sample of the
    rigs drawn a while, nothing for its own slot or outside a window, paced
--]]

--!strict
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes
local task = require("@lune/task")

local DevServer = require("../../Fixtures/DevServer/Harness")

local TIMING: string = "dev/Client/RevealTiming.luau"
local CONFIG: string = "dev/Client/Config.luau"
local DATATYPE: string = "^%u" -- A name Lune's library holds a Roblox datatype, Enum or Instance under
local ATTRIBUTE: string = "RevealTiming" -- The Workspace attribute the server's probe sets, which both configs name
local STEP_NAME: string = "DevRevealTiming"
local SERVER_RATE: number = 30 -- The server's rate for the event a second, while its config names none
local SERVER_BURST: number = 60 -- And what it saves up
local START: number = 1000 -- os.clock as the module loads, seconds
local SERVER_START: number = 1.79e9 -- The server's clock as the client reads it then
local CLOSE: number = 1e-9 -- Seconds, past a float's rounding of a difference of two clock readings
local FRAME: number = 1 / 16 -- Seconds between the paced frames, which every sum below holds exactly
local OWN: number = 0 -- The local player's slot
local RENDER: number = 1999.4 -- Relay ticks, the render time every frame reads
local EXTRA: number = 5 -- Reveals drawn at once past what the rate saves up

-- The event's fields in the order its fire takes them
local FIELDS: { string } = { "window", "kind", "slot", "sent", "arrived", "drawn", "waited", "render", "x", "z" }

type Callback = (...any) -> ()
type Report = { [string]: any }
type Step = { name: string, priority: number, run: () -> () }

-- A rig as the handle hands one: its root, and whether it stands in the Workspace
type StandIn = {
	PrimaryPart: { Position: any },
	inside: boolean,
	IsDescendantOf: (self: StandIn, ancestor: any) -> boolean,
}

-- What a case drives the module through and reads back
type Rig = {
	config: { [string]: any }, -- The timing block of the dev client's config
	player: any, -- The local player
	steps: { Step }, -- Each render step bound
	listening: { [string]: number }, -- Listeners connected at the start, the window attribute's and any other's
	reads: { pose: number, server: number, render: number }, -- Calls into the stand-ins a frame may make
	reports: { Report }, -- Every report fired, oldest first
	poses: { [number]: boolean }, -- Whether Interpolate.pose shows each slot
	start: () -> (),
	at: (now: number) -> (), -- Sets os.clock, and the server's clock as far past SERVER_START as it is past START
	frame: (now: number) -> (), -- Sets them, then runs every render step bound
	set: (window: number?) -> (), -- The window attribute, its change told
	reveal: (slot: number, kind: string, player: any?) -> (),
	spawn: (slot: number, rig: StandIn, player: any?, kind: string?) -> (),
	despawn: (slot: number) -> (),
	model: (x: number, z: number, inside: boolean) -> StandIn, -- A rig with its root at x and z
}

-- The server's clock as the client reads it at an os.clock reading
local function server(now: number): number
	return SERVER_START + (now - START)
end

--[[
    Loads the module in a fresh fake game over the dev game's mount, with
    stand-ins for all it meets but its config and Tread's state: the
    Workspace and both clocks, the render steps, the local player, Tread's
    handle and interpolation, and the dev network's event
--]]

local function load(): Rig
	local loaded: DevServer.Loaded = DevServer.load()
	local dataModel: any = loaded.game
	local replicated: any = dataModel:GetService("ReplicatedStorage")
	local tread: any = replicated.Packages.Tread

	local clock: { now: number, server: number } = { now = START, server = SERVER_START }
	local attributes: { [string]: any } = {}
	local reveals: { Callback } = {}
	local spawned: { Callback } = {}
	local despawned: { Callback } = {}
	local changes: { [string]: { Callback } } = {}
	local slots: { [number]: { [string]: any } } = {}
	local rig: Rig

	local workspace: any = {
		GetServerTimeNow = function (_: any): number
			rig.reads.server += 1
			return clock.server
		end,

		GetAttribute = function (_: any, name: string): any
			return attributes[name]
		end,

		GetAttributeChangedSignal = function (_: any, name: string): any
			return {
				Connect = function (_: any, callback: Callback)
					local list: { Callback } = changes[name] or {}
					changes[name] = list
					table.insert(list, callback)
				end,
			}
		end,
	}

	local runService: any = {
		BindToRenderStep = function (_: any, name: string, priority: number, run: () -> ())
			table.insert(rig.steps, { name = name, priority = priority, run = run })
		end,
	}

	local player: any = roblox.Instance.new("Player")
	player.Name = "Viewer"

	local handle: any = {
		onSpawned = function (_: any, callback: Callback): () -> ()
			table.insert(spawned, callback)
			return function () end
		end,

		onDespawned = function (_: any, callback: Callback): () -> ()
			table.insert(despawned, callback)
			return function () end
		end,

		getRenderTime = function (_: any): number
			rig.reads.render += 1
			return RENDER
		end,
	}

	local interpolate: any = {
		onReveal = function (callback: Callback): () -> ()
			table.insert(reveals, callback)
			return function () end
		end,

		pose = function (slot: number, _: any): (boolean, number, number, number)
			rig.reads.pose += 1
			return rig.poses[slot] == true, 0, 0, 0
		end,
	}

	local network: any = {
		revealDrawn = {
			fire = function (...: any)
				local values: { n: number, [number]: any } = table.pack(...)
				local fired: Report = { count = values.n }
				for position: number, field: string in FIELDS do
					fired[field] = values[position]
				end

				table.insert(rig.reports, fired)
			end,
		},
	}

	local services: { [string]: any } = {
		RunService = runService,
		Workspace = workspace,
		Players = { LocalPlayer = player },
	}

	local moduleGame: any = {
		GetService = function (_: any, name: string): any
			return services[name] or dataModel:GetService(name)
		end,
	}

	local folder: any = roblox.Instance.new("Folder")
	folder.Name = "Client"
	folder.Parent = replicated

	local timingModule: any = roblox.Instance.new("ModuleScript")
	timingModule.Name = "RevealTiming"
	timingModule.Parent = folder

	local configModule: any = roblox.Instance.new("ModuleScript")
	configModule.Name = "Config"
	configModule.Parent = folder

	local files: { [any]: string } = { [timingModule] = TIMING, [configModule] = CONFIG }

	-- Tread is required for its types alone, so an empty table answers it
	local results: { [any]: any } = {
		[tread] = {},
		[tread.Client.Interpolate] = interpolate,
		[replicated.Shared.Network.Client] = network,
	}

	-- The module's os.clock is the case's clock, so no answer rests on the wall clock
	local caseOs: any = {
		clock = function (): number
			return clock.now
		end,
	}

	local function loadModule(target: any): any
		local result: any = results[target]
		if result ~= nil then
			return result
		end

		local path: string? = files[target]
		if not path then
			return loaded.require(target)
		end

		local scope: { [string]: any } =
			{ game = moduleGame, script = target, require = loadModule, task = task, os = caseOs }
		for name: string, value: any in roblox do
			if name:match(DATATYPE) then
				scope[name] = value
			end
		end

		local chunk: () -> any = luau.load(fs.readFile(path), { debugName = path, environment = scope })
		results[target] = chunk()

		return results[target]
	end

	local timing: any = loadModule(timingModule)

	local function at(now: number)
		clock.now = now
		clock.server = server(now)
	end

	rig = {
		config = loadModule(configModule).timing,
		player = player,
		steps = {},
		listening = {},
		reads = { pose = 0, server = 0, render = 0 },
		reports = {},
		poses = {},

		start = function ()
			timing.start(handle)

			-- The window attribute's listeners apart from any other attribute's
			local listening: { [string]: number } =
				{ reveal = #reveals, spawned = #spawned, despawned = #despawned, attribute = 0, others = 0 }
			for name: string, list: { Callback } in changes do
				local key: string = name == ATTRIBUTE and "attribute" or "others"
				listening[key] += #list
			end

			rig.listening = listening
		end,

		at = at,

		frame = function (now: number)
			at(now)
			for _, step: Step in rig.steps do
				step.run()
			end
		end,

		set = function (window: number?)
			attributes[ATTRIBUTE] = window
			for _, callback: Callback in changes[ATTRIBUTE] or {} do
				callback()
			end
		end,

		reveal = function (slot: number, kind: string, owner: any?)
			for _, callback: Callback in reveals do
				callback(slot, kind, owner, {}, nil)
			end
		end,

		spawn = function (slot: number, made: StandIn, owner: any?, kind: string?)
			local entry: { [string]: any } = { id = slot, kind = kind or "Player", player = owner, withheld = false }
			slots[slot] = entry
			for _, callback: Callback in spawned do
				callback(entry, made)
			end
		end,

		despawn = function (slot: number)
			local entry: { [string]: any }? = slots[slot]
			slots[slot] = nil
			for _, callback: Callback in despawned do
				callback(entry)
			end
		end,

		model = function (x: number, z: number, inside: boolean): StandIn
			return {
				PrimaryPart = { Position = roblox.Vector3.new(x, 0, z) },
				inside = inside,
				IsDescendantOf = function (self: StandIn, ancestor: any): boolean
					return self.inside and ancestor == workspace
				end,
			}
		end,
	}

	return rig
end

-- Whether a report holds the event's ten values and every field wanted, each number within CLOSE, and if not why
local function holds(got: Report?, wanted: Report): (boolean, string)
	if not got then
		return false, "none came"
	elseif got.count ~= #FIELDS then
		return false, `it fired {got.count} values, not {#FIELDS}`
	end

	for _, field: string in FIELDS do
		local want: any = wanted[field]
		local value: any = got[field]

		local off: boolean = false
		if type(want) == "number" then
			off = type(value) ~= "number" or math.abs(value - want) > CLOSE
		elseif want ~= nil then
			off = value ~= want
		end

		if off then
			return false, `its {field} was {value}, not {want}`
		end
	end

	return true, "it held every field wanted"
end

return function (): (boolean, string | nil)
	-- 1) Started, it binds one render step at Last and connects each listener once, and a second start errors
	local rig: Rig = load()
	rig.start()

	local step: Step? = rig.steps[1]
	local last: number = roblox.Enum.RenderPriority.Last.Value
	local listening: { [string]: number } = rig.listening
	if #rig.steps ~= 1 or not step or step.name ~= STEP_NAME or step.priority ~= last then
		return false, `It bound {#rig.steps} render steps, the first {step and step.name} at {step and step.priority}`
	elseif listening.reveal ~= 1 or listening.spawned ~= 1 or listening.despawned ~= 1 then
		return false, `It connected {listening.reveal} reveal and {listening.spawned} spawn listeners, not one each`
	elseif listening.attribute ~= 1 or listening.others ~= 0 then
		return false, `It connected {listening.attribute} listeners on {ATTRIBUTE} and {listening.others} on others`
	end

	local again: boolean = pcall(rig.start)
	if again then
		return false, "A second start ran"
	end

	-- 2) With no window open, a reveal and its drawn rig give nothing, and its frames read no clock, pose or render time
	rig.at(START + 0.1)
	rig.reveal(3, "Player", nil)
	rig.spawn(3, rig.model(1, 1, true), nil)
	rig.poses[3] = true

	for _, now: number in { START + 0.2, START + 1.2, START + 2.4 } do
		rig.frame(now)
	end

	local reads: { pose: number, server: number, render: number } = rig.reads
	if #rig.reports ~= 0 or reads.pose + reads.server + reads.render ~= 0 then
		return false,
			`With no window open it fired {#rig.reports} and read {reads.server} clocks and {reads.pose} poses`
	end

	rig.despawn(3)

	-- 3) Window 7: a fresh rig spawned out of the Workspace gives nothing on its first frame, then one Drawn on the frame
	-- it stands drawn, stamped with both clocks and waited on the client's own
	rig.at(START + 3)
	rig.set(7)

	local fresh: StandIn = rig.model(3, 4, false)
	rig.at(START + 3.010)
	rig.reveal(5, "Player", nil)
	rig.spawn(5, fresh, nil)
	rig.poses[5] = true

	rig.frame(START + 3.026)
	if #rig.reports ~= 0 then
		return false, "A fresh rig out of the Workspace was reported on its spawn's frame"
	end

	fresh.inside = true
	rig.frame(START + 3.043)
	rig.frame(START + 3.060)

	local drawnAt: number = server(START + 3.043)
	local first: boolean, firstWhy: string = holds(rig.reports[1], {
		window = 7,
		kind = "Drawn",
		slot = 5,
		sent = drawnAt,
		arrived = server(START + 3.010),
		drawn = drawnAt,
		waited = 0.033,
		render = RENDER,
		x = 3,
		z = 4,
	})
	if #rig.reports ~= 1 or not first then
		return false,
			`A fresh rig drawn on its second frame gave {#rig.reports} reports, not 1, and of the first {firstWhy}`
	end

	rig.despawn(5)

	-- 4) A frozen rig, left in the Workspace by its hide, gives nothing on its reveal until its thaw's spawn, then Drawn
	-- on that frame
	local frozen: StandIn = rig.model(5, 6, true)
	rig.at(START + 3.1)
	rig.spawn(6, frozen, nil)
	rig.poses[6] = true
	rig.at(START + 3.2)
	rig.despawn(6)
	rig.at(START + 3.3)
	rig.reveal(6, "Player", nil)
	rig.frame(START + 3.316)
	rig.frame(START + 3.333)
	if #rig.reports ~= 1 then
		return false, "A frozen rig was reported before its thaw's spawn"
	end

	rig.at(START + 3.35)
	rig.spawn(6, frozen, nil)
	rig.frame(START + 3.35)

	local thawed: boolean, thawedWhy: string = holds(rig.reports[2], {
		window = 7,
		kind = "Drawn",
		slot = 6,
		sent = server(START + 3.35),
		arrived = server(START + 3.3),
		drawn = server(START + 3.35),
		waited = 0.05,
		render = RENDER,
		x = 5,
		z = 6,
	})
	if #rig.reports ~= 2 or not thawed then
		return false, `A frozen rig's thaw gave {#rig.reports - 1} reports, not 1, and of the first {thawedWhy}`
	end

	rig.despawn(6)

	-- 5) A reveal whose rig never stands drawn gives one Undrawn 2 s after it came, with no render time or place
	rig.at(START + 4)
	rig.reveal(8, "Player", nil)
	rig.spawn(8, rig.model(7, 8, false), nil)
	rig.poses[8] = true

	rig.frame(START + 5.99)
	if #rig.reports ~= 2 then
		return false, "A reveal not drawn was reported 1.99 s after it came"
	end

	rig.frame(START + 6)
	rig.frame(START + 6.5)

	local undrawn: boolean, undrawnWhy: string = holds(rig.reports[3], {
		window = 7,
		kind = "Undrawn",
		slot = 8,
		sent = server(START + 6),
		arrived = server(START + 4),
		drawn = 0,
		waited = rig.config.wait,
		render = 0,
		x = 0,
		z = 0,
	})
	if #rig.reports ~= 3 or not undrawn then
		return false,
			`A reveal never drawn gave {#rig.reports - 2} reports by 2.5 s, not 1, and of the first {undrawnWhy}`
	end

	rig.despawn(8)

	-- 6) The local player's own reveal and an NPC's, each drawn, give nothing, nor do their rigs' steady samples
	rig.at(START + 7)
	rig.reveal(OWN, "Player", rig.player)
	rig.spawn(OWN, rig.model(9, 9, true), rig.player)
	rig.reveal(9, "Npc", nil)
	rig.spawn(9, rig.model(9, 10, true), nil, "Npc")
	rig.poses[OWN] = true
	rig.poses[9] = true

	rig.frame(START + 7.1)
	rig.frame(START + 9.5)
	if #rig.reports ~= 3 then
		local extra: Report = rig.reports[4]
		return false, `The own slot's or an NPC's reveal gave a {extra.kind} report of slot {extra.slot}`
	end

	rig.despawn(OWN)
	rig.despawn(9)

	-- 7) A reveal heard before its window closes is still reported, with that window's number, and one heard after the
	-- close gives nothing
	local late: StandIn = rig.model(11, 12, false)
	rig.at(START + 10)
	rig.reveal(11, "Player", nil)
	rig.spawn(11, late, nil)
	rig.poses[11] = true
	rig.at(START + 10.2)
	rig.set(nil)

	rig.frame(START + 10.25)
	late.inside = true
	rig.frame(START + 10.3)

	rig.at(START + 10.4)
	rig.reveal(12, "Player", nil)
	rig.spawn(12, rig.model(13, 14, true), nil)
	rig.poses[12] = true
	rig.frame(START + 10.5)
	rig.frame(START + 12.6)

	local closed: boolean, closedWhy: string =
		holds(rig.reports[4], { window = 7, kind = "Drawn", slot = 11, drawn = server(START + 10.3), x = 11, z = 12 })
	if #rig.reports ~= 4 or not closed then
		return false,
			`Across the window's close it gave {#rig.reports - 3} reports, not 1, and of the first {closedWhy}`
	end

	-- 8) The client watches the attribute the server's probe sets, and keeps under the server's rate for the event
	local config: { [string]: any } = rig.config
	local mounted: DevServer.Loaded = DevServer.load()
	local probe: any = mounted.require(mounted.game:GetService("ServerScriptService").Server.Config.Reveals).timing
	local serverRate: number = SERVER_RATE
	local serverBurst: number = SERVER_BURST
	local probeAttribute: string = ATTRIBUTE
	if probe then
		serverRate = probe.rate.perSecond
		serverBurst = probe.rate.burst
		probeAttribute = probe.attribute
	end

	local perSecond: number = config.rate.perSecond
	local saved: number = config.rate.burst
	if config.attribute ~= ATTRIBUTE or probeAttribute ~= ATTRIBUTE then
		return false, `The client watches {config.attribute} and the probe sets {probeAttribute}, not both {ATTRIBUTE}`
	elseif perSecond >= serverRate or saved >= serverBurst then
		return false,
			`The client sends {perSecond} a second, {saved} saved up, not under {serverRate} and {serverBurst}`
	end

	-- 9) Steady: from 1 s after a rig's spawn, one sample at least 0.5 s after the last, the oldest sample first and a
	-- rig never sampled before any, and a despawn starts its wait again; none once the window closes
	local steady: Rig = load()
	steady.start()

	local opened: number = START + 1
	steady.at(opened)
	steady.set(3)
	steady.spawn(20, steady.model(10, 20, true), nil)
	steady.poses[20] = true
	steady.at(opened + 0.25)
	steady.spawn(21, steady.model(30, 40, true), nil)
	steady.poses[21] = true

	-- Each frame, seconds after the window opened, and the slot it samples, with that rig's root
	local frames: { { at: number, slot: number?, x: number?, z: number? } } = {
		{ at = 0.5 },
		{ at = 0.9375 },
		{ at = 1, slot = 20, x = 10, z = 20 },
		{ at = 1.25 },
		{ at = 1.5, slot = 21, x = 30, z = 40 },
		{ at = 2, slot = 20, x = 10, z = 20 },
		{ at = 2.5, slot = 21, x = 30, z = 40 }, -- Slot 20 despawned at 2.1 and spawned again at 2.2, at (15, 25)
		{ at = 3, slot = 21, x = 30, z = 40 },
		{ at = 3.25 },
		{ at = 3.5, slot = 20, x = 15, z = 25 },
	}

	for _, frame: { at: number, slot: number?, x: number?, z: number? } in frames do
		if frame.at == 2.5 then
			steady.at(opened + 2.1)
			steady.despawn(20)
			steady.at(opened + 2.2)
			steady.spawn(20, steady.model(15, 25, true), nil)
		end

		local before: number = #steady.reports
		steady.frame(opened + frame.at)

		local fired: Report? = steady.reports[before + 1]
		if frame.slot == nil then
			if fired then
				return false, `{frame.at} s after the window opened a steady sample of slot {fired.slot} went`
			end

			continue
		end

		local sampled: boolean, sampledWhy: string = holds(fired, {
			window = 3,
			kind = "Steady",
			slot = frame.slot,
			sent = server(opened + frame.at),
			arrived = 0,
			drawn = server(opened + frame.at),
			waited = 0,
			render = RENDER,
			x = frame.x,
			z = frame.z,
		})
		if #steady.reports ~= before + 1 or not sampled then
			local count: number = #steady.reports - before
			return false,
				`{frame.at} s after the window opened {count} samples went, not 1 of slot {frame.slot}: {sampledWhy}`
		end
	end

	steady.at(opened + 3.6)
	steady.set(nil)
	local closing: number = #steady.reports
	steady.frame(opened + 4.5)
	if #steady.reports ~= closing then
		return false, "A steady sample went after the window closed"
	end

	-- 10) Paced: more reveals drawn in one frame than the rate saves up fire what it saves, then the rest as it refills,
	-- each stamped with the server's clock as it goes and keeping its draw's
	local paced: Rig = load()
	paced.start()

	local opening: number = START + 1
	paced.at(opening)
	paced.set(4)
	for slot: number = 30, 29 + saved + EXTRA do
		paced.reveal(slot, "Player", nil)
		paced.spawn(slot, paced.model(slot, slot, true), nil)
		paced.poses[slot] = true
	end

	local ran: number = 0
	local drawnFirst: number = server(opening + FRAME)
	while #paced.reports < saved + EXTRA and ran < saved + EXTRA do
		ran += 1
		local before: number = #paced.reports
		local now: number = opening + ran * FRAME
		paced.frame(now)

		local due: number = saved + math.min(EXTRA, math.floor((ran - 1) * perSecond * FRAME))
		if #paced.reports ~= due then
			return false, `By paced frame {ran}, {#paced.reports} reports had fired, not {due}`
		end

		local newest: boolean, newestWhy: string =
			holds(paced.reports[#paced.reports], { window = 4, kind = "Drawn", sent = server(now), drawn = drawnFirst })
		if ran > 1 and #paced.reports > before and not newest then
			return false, `Paced frame {ran}'s newest report was wrong: {newestWhy}`
		end
	end

	if #paced.reports ~= saved + EXTRA then
		return false, `{saved + EXTRA} reveals drawn at once fired {#paced.reports} reports in {ran} frames`
	end

	return true, nil
end
