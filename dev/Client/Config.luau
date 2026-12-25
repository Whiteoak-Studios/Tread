--[[
    Dev client values: Frontier Zero's remote smoothing, ragdoll, correction,
    draw distance and detail numbers, stand-ins where it sets none, and the dev
    place's input, rig, view, keys, prompt, shooter, replay, kit, panels,
    ghosts and runs
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)

local HANDHELD_DISTANCE: number = 500 -- Studs, standing in for the phone's and tablet's, which wait on the S22's run

-- Tilt and twist per joint, in degrees, each its ball socket's own three, standing in for the values Frontier Zero
-- tunes in its Studio test
local JOINT_LIMITS: JointLimits = {
	Waist = { tilt = 30, twistLower = -30, twistUpper = 30 },
	Neck = { tilt = 45, twistLower = -45, twistUpper = 45 },
	LeftShoulder = { tilt = 110, twistLower = -85, twistUpper = 85 },
	LeftElbow = { tilt = 5, twistLower = -120, twistUpper = -5 },
	LeftWrist = { tilt = 45, twistLower = -45, twistUpper = 45 },
	RightShoulder = { tilt = 110, twistLower = -85, twistUpper = 85 },
	RightElbow = { tilt = 5, twistLower = -120, twistUpper = -5 },
	RightWrist = { tilt = 45, twistLower = -45, twistUpper = 45 },
	LeftHip = { tilt = 60, twistLower = -30, twistUpper = 30 },
	LeftKnee = { tilt = 5, twistLower = -120, twistUpper = -5 },
	LeftAnkle = { tilt = 30, twistLower = -15, twistUpper = 15 },
	RightHip = { tilt = 60, twistLower = -30, twistUpper = 30 },
	RightKnee = { tilt = 5, twistLower = -120, twistUpper = -5 },
	RightAnkle = { tilt = 30, twistLower = -15, twistUpper = 15 },
}

type ClientSettings = Tread.ClientSettings
type JointLimits = index<index<ClientSettings, "bodies">, "jointLimits">

return {
	interpolation = {
		delay = 0.10, -- Seconds, where the adaptive delay starts
		delayMax = 0.25, -- Past this the client snaps
		scaleMin = 0.95,
		scaleMax = 1.05,
	},

	bodies = {
		radius = 250, -- Farther than this when the death arrives, the body lies
		late = 6, -- Reached later than this after the death, the body lies
		minSeconds = 1,
		maxSeconds = 6,
		check = 0.5,
		settleSpeed = 0.33, -- Every part slower than this freezes the body
		pushSpeed = 6,
		pushUpBias = 0.5,
		jointLimits = JOINT_LIMITS,
	},

	-- What a spectating moderator outlines every other player with through walls, standing in where Frontier Zero's
	-- Moderation sets none
	spectate = {
		outline = {
			fill = Color3.fromRGB(255, 60, 60),
			fillTransparency = 0.75, -- Mostly see-through, so the body still reads under it
			outline = Color3.fromRGB(255, 255, 255),
			outlineTransparency = 0,
		},
	},

	smoothing = {
		decay = 15, -- How fast the visual error offset shrinks, per second
		snap = 2, -- Studs: a correction larger than this snaps
		idleFeet = 0.10, -- Seconds to ease each idle leg onto or off uneven ground, leaving level feet to the clip
		turn = 83.2, -- How fast the local player's own drawn turn eases, per second: 0.75 of the gap a frame at 60 FPS
	},

	drawDistance = {
		desktop = 1000,
		console = 1000,
		phone = HANDHELD_DISTANCE,
		tablet = HANDHELD_DISTANCE,
	},

	lod = {
		full = 128, -- Studs inside which a rig animates in full
		footIk = 128,
		aim = 600, -- Remote aim pitch shows inside this, and lean wherever a character is drawn
	},

	-- Standing in where Frontier Zero tunes its own with its rig and field of view
	firstPerson = {
		back = 1, -- Studs the first-person copy is drawn behind the world rig, so its torso sits behind the camera
		swimPitch = 90, -- The dev swim clip leaves the hips upright. Tip the moving copy forward to horizontal
		headShadow = true, -- Cast a round shadow for the hidden head where the camera clears it
	} :: index<ClientSettings, "firstPerson">,

	-- The most of each costly kind of rig work a frame starts, so a burst of 40 clears in about 10 frames, standing in
	-- until ClientCost runs on them
	perFrame = {
		switches = 8, -- Track switches, so 40 clear in 5 frames
		draws = 4, -- Rigs put into the Workspace, nearest first, so 40 clear in 10
		ragdolls = 4, -- Ragdolls started, nearest first, so 40 clear in 10
		builds = 4, -- Spare rigs built, so the pool refills its 40 in 10
	},

	pool = {
		recycleHidden = true, -- Return a culled player to the pool as soon as its visible stretch ends
		spare = 40, -- Rigs kept built outside the Workspace, so a burst of 40 reveals clones none at its checkouts
	},

	-- The dev game's input: the look's turn, the touch controls, and the action each key and mouse button drives
	input = {
		mouseTurn = 0.004, -- Radians the look turns for each pixel the mouse moves
		touchTurn = 0.008, -- Radians it turns for each pixel a look drag moves
		pitchDegrees = 89, -- The look's pitch either way, short of straight up or down, where the camera has no up
		stickRadius = 60, -- Pixels the stick's thumb travels from where it was touched to a full input
		stickSide = 0.5, -- The share of the screen's width, from the left, where a touch drives the stick
		jumpSize = 96, -- Pixels across the jump button
		jumpMargin = 32, -- Pixels between the jump button and the screen's bottom right corner
		wait = 10, -- Seconds the touch controls wait at boot for the player's PlayerGui

		-- The action each key and mouse button drives, by its KeyCode's name or, for a mouse button, its UserInputType's
		bindings = {
			W = "forward",
			S = "back",
			A = "left",
			D = "right",
			Space = "jump",
			LeftShift = "sprint",
			C = "crouch",
			MouseButton2 = "aim",
		} :: { [string]: string },
	},

	-- The dev rig's item tints and the held item's block in its right hand
	rig = {
		previewTurns = true, -- Register the two temporary 45-degree turns in Studio at startup
		saturation = 0.65, -- Each item's tint
		brightness = 0.85,
		heldSize = Vector3.new(0.4, 0.5, 1.8), -- The held item's block, studs, its length along the hand's facing
		grip = CFrame.new(0, -0.15, -0.6), -- The held item's place in the hand's space, reaching ahead of it
	},

	-- The dev place's own shoulder view on V, standing in where Frontier Zero's camera sets none
	view = {
		key = Enum.KeyCode.V, -- The dev place's own bind, which no game shares
		side = 1.6, -- Studs right of the eye, just past the right shoulder of the 2.78-stud hull
		up = 0.4, -- Studs above the eye
		back = 6.5, -- Studs behind the eye along the look, about one and a third body heights
		blend = 0.25, -- Seconds a switch from one view to the other takes
		radius = 0.5, -- Studs of the sphere the view is cast with, so it stops that far short of a wall
	},

	-- The prompt shown while a jump press would start a mantle
	prompt = {
		text = "Jump to mantle",
		wait = 10, -- Seconds it waits at boot for the player's PlayerGui
	},

	-- The render distances this key cycles through, from the device's draw distance, and the label showing the one set
	render = {
		key = Enum.KeyCode.R, -- Bound to nothing else in the dev place
		distances = { 1000, 500, 250 }, -- Studs
		text = "Render distance: %g", -- The distance fills it
		wait = 10, -- Seconds the label waits at boot for the player's PlayerGui
	},

	-- The local player's Tread traffic, hidden until the key or touch button is pressed
	networkStats = {
		key = Enum.KeyCode.N,
		refresh = 1, -- Seconds between readings while shown
	},

	-- The test elevator's call button, pressed by a ray from the eye along the look on this key
	elevator = {
		key = Enum.KeyCode.E, -- Bound to nothing else in the dev place
	},

	-- G7's shooter, while the dev server's shoot names a hotbar slot
	shots = {
		every = 2, -- Ticks from one shot to the next, 10 a second at the 20 Hz tick
		spread = 1.5, -- Studs either way along each axis a shot's aim is thrown off the target's body by
		seed = 1, -- What the throw is drawn from, again at each shoot, so a run repeats its aims
		lead = true, -- Whether a shot leads its target by the drawn velocity times the flight time
	},

	-- The replay of the clips the dev server's Playback scenario sends, on keys nothing else in the dev place binds
	replay = {
		keys = {
			play = Enum.KeyCode.P, -- Plays the newest clip, then pauses it and plays it again
			slower = Enum.KeyCode.M, -- Moves the speed on through speeds
			back = Enum.KeyCode.Comma, -- One relay tick back, paused
			forward = Enum.KeyCode.Period, -- One relay tick on, paused
			rewind = Enum.KeyCode.Left, -- A seek back
			skip = Enum.KeyCode.Right, -- A seek on
			stop = Enum.KeyCode.X, -- Ends the playback, and the live view comes back
		},

		speeds = { 1, 0.5, 0.25 }, -- What the speed cycles through, the first the speed a clip starts at
		seek = 1, -- Seconds a seek moves
		labelWait = 10, -- Seconds the label waits at boot for the player's PlayerGui
		ready = "Clip ready: %s plays it", -- The play key's name fills it
		playing = "Clip %.2f / %.2f s at %gx%s", -- The time, the length, the speed and the paused text
		paused = ", paused",
	},

	-- The live-run panel on this key: a button for each run, which asks the dev server to start it, and its report
	live = {
		key = Enum.KeyCode.L, -- Bound to nothing else in the dev place
		wait = 10, -- Seconds the panel waits at boot for the player's PlayerGui
		size = Vector2.new(940, 454), -- Pixels across and down the panel
		list = 170, -- Pixels across the column of run buttons
		row = 24, -- Pixels down the status line, each of the queue's rows and each button
		queueRows = 2, -- Rows down the queue's line: one over the status line, one for a line wrapped past the width
		gap = 6, -- Pixels between the panel's parts
		bar = 8, -- Pixels across each scroll bar
		textSize = 14, -- The report's, at which its height is measured
	},

	-- The bot panel on this key: a spawn of bots by count, behavior and area, a clear, and the server's numbers
	botPanel = {
		key = Enum.KeyCode.B, -- Bound to nothing else in the dev place
		wait = 10, -- Seconds the panel waits at boot for the player's PlayerGui
		width = 320, -- Pixels across the panel, at the screen's left edge, beside the live panel in its middle
		margin = 16, -- Pixels between the panel and the screen's left edge
		count = 10, -- The count the panel starts at
		radii = { 25, 100, 500 }, -- Studs either way of the player the area cycles through, before the whole map
	},

	-- The ghosts on this key, or a touch screen's button: a box where the server holds each player drawn nearest the
	-- camera, and a readout of how far the tick drawn stands behind the server's clock
	ghost = {
		key = Enum.KeyCode.G, -- Bound to nothing else in the dev place
		button = UDim2.new(0.5, 56, 0, 8), -- The touch button's top left, 8 pixels right of the live panel's button
		wait = 10, -- Seconds the start waits at boot for the player's PlayerGui
		slots = 16, -- The most players an ask names, the ghosts event's bound
		askEvery = 0.25, -- Seconds at least between asks, inside the server's 4 a second
		linger = 0.5, -- Seconds a ghost stays after the newest message that named it, once messages stop
		refresh = 0.1, -- Seconds between the readout's readings
		ring = 32, -- The newest ticks received kept with their stamps, 1.6 s at the 20 Hz relay
		still = 0.5, -- Studs a second below which the gap over the speed isn't read
		color = Color3.fromRGB(70, 230, 120), -- Green, apart from the ESP's red and grey and the hitboxes' colors
		transparency = 0.5,
		anchorSize = Vector3.new(0.1, 0.1, 0.1), -- The invisible part each box is adorned to
		drawn = "DevGhost", -- The Workspace folder the boxes draw in, and the ScreenGui the readout shows in
	},

	-- G5's client cost: the window the dev server's ClientCost scenario opens, and what each client's line reads
	cost = {
		attribute = "ClientCost", -- The Workspace attribute the scenario sets to a window's label, and clears at its end
		longest = 180, -- Seconds a window measures at most, past the scenario's 120 s window, before it ends on its own
		limit = 3.0, -- Milliseconds of remote-character work a frame the lowest device's p95 is held to
		drawn = 0.5, -- The share the rigs drawn are read at
		blocks = 0.95, -- The share the frames with a relay block and those without are each read at
		switches = { 0.5, 0.99 }, -- The track switches a frame's shares, as the line prints them before their max

		-- Whether a window also wraps the pose, the draw, the first draws and the track switches, off to time what those
		-- wrappers cost
		split = true,

		-- The native and the interpreted loop, timed in turn as each window ends, like the server's calibration
		loop = {
			samples = 100, -- Of each, for their medians
			passes = 4, -- Passes over the buffer each sample times
			bytes = 1024, -- The buffer each pass goes over, the server calibration's
		},
	},

	-- The versus run's receive rates: the window the dev server's Versus scenario opens, and what each line reads
	receive = {
		attribute = "ClientReceive", -- The Workspace attribute the scenario sets to a window's label, and clears at its end
		interval = 1, -- Seconds between samples of the receive rates, as the A0 arm's client takes them
		longest = 90, -- Seconds a window samples at most, past the scenario's 40 s window, before it ends on its own
		percentiles = { 0.5, 0.95, 0.99 }, -- Each rate's, as the line prints them
	},

	-- The parallel probes: the windows the dev server's ClientParallel scenario opens, P6's worker counts, loop and
	-- landing arms, and P8's arms over stand-in rigs
	parallel = {
		attributes = {
			cores = "ClientCores", -- The Workspace attribute set to P6's window's label, and cleared at its end
			bend = "ClientBend", -- And P8's
		},

		readyWait = 10, -- Seconds a pool's workers have to bind their topics, or to connect a bend arm, before it stops
		resultWait = 2, -- Seconds the workers have to hand in an arm's samples once it ends

		-- P6's counts, as the dev server's ParallelProbe takes them, over the interpreted loop
		cores = {
			workers = { 1, 2, 4, 8, 16 }, -- Worker counts measured in turn, each with clones of its own
			repeats = 50, -- Batches at each count, and serial runs of the loop for the baseline
			workMs = 2, -- Milliseconds the loop is sized to take on this client
			bytes = 4096, -- The buffer each pass of the loop goes over
			trialPasses = 20, -- Passes each sizing run times
			trials = 5, -- Sizing runs, the fastest of which sizes the loop
			batchWait = 1, -- Seconds a batch may be in flight before its count stops short
			runWait = 20, -- Seconds a count's batches may take in all before the count stops short
		},

		-- P6's landing arms, one after another on the same workers
		landing = {
			events = { "PreRender", "PreSimulation", "PostSimulation" }, -- Each arm's frame event, in turn
			workers = 4,
			holdMs = 0.25, -- Milliseconds each callback holds its thread before it synchronizes
			frames = 600, -- Of its event an arm runs for at most
			seconds = 10, -- And seconds
		},

		-- P8's arms, off, then serial on the main thread, then on each worker count, each over stand-ins of its own
		bend = {
			workers = { 1, 2, 4, 8 },
			steps = 600, -- Simulation steps an arm counts at most
			seconds = 8, -- And seconds
			settle = 0.5, -- Seconds an arm's stand-ins stand before its steps count
			at = Vector3.new(-6000, 900, 6000), -- Where every stand-in stands, far from the loads and out of the camera's view
			rise = { base = 0, spacing = 0.1, count = 8 }, -- Studs each target rises above its rest, cycled by step
		},
	},

	-- The gap check's client: the relay ticks of frames, by render time, it keeps before a GapCrossing window opens,
	-- so the window's capture still holds them when its attribute arrives late
	gap = {
		preroll = 10, -- Half a second at the 20 Hz relay
	},

	-- The reveal timing's client: the window the dev server's G8 probe opens, how long a reveal waits to be drawn, the
	-- steady samples of rigs drawn a while, and the rate its reports keep inside
	timing = {
		attribute = "RevealTiming", -- The Workspace attribute the probe sets to a window's number, nil between windows
		wait = 2, -- Seconds a reveal heard in a window waits for its rig's first draw before it is reported undrawn
		steady = 1, -- Seconds a rig is drawn without a despawn before a steady sample may take it
		every = 0.5, -- Seconds at least from one steady sample to the next
		rate = { perSecond = 25, burst = 40 }, -- Reports, kept under the server's 30 a second and 60 saved up for them
	},

	-- The dev place's exploit kit: what its panel counts, what each tool does, and how the ESP draws
	exploits = {
		small = 0.1, -- Studs: a correction this far or less with no flag flipped counts small on the panel
		panelWait = 10, -- Seconds the panel waits at boot for the player's PlayerGui
		flySpeed = 30, -- Studs/s the fly moves the body along the look at
		speedFactor = 2, -- What the speed multiplies the walk, sprint and crouch speeds by
		teleport = 10, -- Studs the teleport moves the body ahead along the look
		ahead = 10, -- Ticks the ahead renumbers each Move's commands by, well past the shared table's ticks.ahead
		hold = 200, -- Moves the lag switch holds at most, 10 s at the relay's 20 Hz, the oldest dropped past it

		esp = {
			stale = 1, -- Seconds since a slot's last record past which its box greys out
			markerSeconds = 2, -- Seconds a footstep entry's marker shows
			markers = 32, -- The markers kept, each new footstep entry taking the oldest
			refresh = 0.1, -- Seconds between refreshes of each label's distance and age
			labelLift = 1.5, -- Studs above a box's top its label sits
			labelRange = math.huge, -- Studs a label shows out to
			markerRadius = 0.5, -- Studs
			anchorSize = Vector3.new(0.1, 0.1, 0.1), -- The invisible part each box and marker is adorned to
			boxTransparency = 0.6,
			markerTransparency = 0.2,
			countTransparency = 0.4, -- The count's background
			live = Color3.fromRGB(255, 70, 70),
			old = Color3.fromRGB(150, 150, 150), -- A box whose slot has sent nothing newer than stale
			footstep = Color3.fromRGB(255, 210, 60),
			background = Color3.fromRGB(0, 0, 0),
			labelSize = UDim2.fromOffset(220, 40),
			fill = UDim2.fromScale(1, 1),
			countAt = UDim2.fromOffset(16, 16),
			countSize = UDim2.fromOffset(320, 24),
			drawn = "Esp", -- The Workspace folder and the ScreenGui the ESP draws in
			steps = "Footsteps", -- The folder inside it the markers sit in
			ageFormat = "%.1f", -- A record's age to the tenth of a second

			-- What a label calls a life the slot table names no Player for, by its reveal's kind
			names = { Player = "Player", Npc = "NPC", Sleeper = "Sleeper", Body = "Body" } :: { [string]: string },
			bot = "Bot", -- A player's kind whose slot table entry names no Player
			unknown = "Unknown", -- A life with no Player and no reveal heard
		},

		-- What the hitboxes draw each character's hull, lying box and hit shapes with
		hitboxes = {
			hull = Color3.fromRGB(80, 170, 255), -- The collision hull's box
			lying = Color3.fromRGB(255, 170, 40), -- The lying box, for a downed, sleeping or dead body
			body = Color3.fromRGB(255, 255, 255), -- The body capsule
			zone = Color3.fromRGB(255, 70, 70), -- Each zone capsule
			boxTransparency = 0.75,
			capsuleTransparency = 0.45,
			anchorSize = Vector3.new(0.1, 0.1, 0.1), -- The invisible part each character's drawing is adorned to
			drawn = "Hitboxes", -- The Workspace folder the hitboxes draw in
		},
	},
}
