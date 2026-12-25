--[[
    The ordinary pool with stand-in Animators. Every actual track request
    runs through Animate.load, and an Ended can be delivered even after a
    stop, as a deferred signal from the prior life
--]]

--!strict
local roblox: any = require("@lune/roblox")

local Environment = require("../Environment")
local rigServices = require("./RigServices")

local GLOBALS: string = "tests/Fixtures/Environment/Globals.luau"
local LEFT: string = "rbxassetid://101"
local RIGHT: string = "rbxassetid://102"
local STILL: string = "rbxassetid://103"
local NEAR: number = 1
local TOLERANCE: number = 1e-5 -- Radians, for the CFrame's 32-bit axes

local TurnRig = { left = LEFT, right = RIGHT }

-- A root or upper body's world yaw, compared on the short arc
local function check(frame: any, expected: number, part: string)
	local look: any = frame.LookVector
	local actual: number = math.atan2(-look.X, -look.Z)
	local delta: number = (actual - math.rad(expected) + math.pi) % (2 * math.pi) - math.pi
	assert(math.abs(delta) < TOLERANCE, `{part} faced {math.deg(actual)} degrees, expected {expected}`)
end

-- Assert what BulkMoveTo actually wrote, including the aim relative to that root
function TurnRig.check(entry: any, degrees: number, aim: number?)
	local frame: any = entry.root.CFrame
	check(frame, degrees, "Root")
	if aim then
		check(frame * entry.animated.tilt, aim, "Waist")
	end
end

rigServices()

-- A fresh pair each time, with the angle left out unless the caller gives one
function TurnRig.pair(angle: number?): any
	local left: any = roblox.Instance.new("Animation")
	local right: any = roblox.Instance.new("Animation")
	left.AnimationId = LEFT
	right.AnimationId = RIGHT
	return { left = left, right = right, angle = angle }
end

-- An animation track, its fire kept separate so a test can save an older delivery
local function track(id: string): any
	local made: any = {
		id = id,
		Looped = id ~= STILL,
		Length = 1,
		TimePosition = 0,
		IsPlaying = false,
		speed = 1,
		plays = 0,
		ended = 0,
	}

	made.Ended = {
		Connect = function (_: any, callback: () -> ()): any
			assert(not made.callback, "A second Ended connection survived on one track")
			made.callback = callback
			return {
				Disconnect = function (_: any)
					made.ended += 1
					made.callback = nil
				end,
			}
		end,
	}

	function made.Play(self: any)
		self.IsPlaying = true
		self.TimePosition = 0
		self.speed = 1
		self.plays += 1
	end

	function made.Stop(self: any, _: number?)
		self.IsPlaying = false
	end

	function made.AdjustSpeed(self: any, speed: number)
		self.speed = speed
	end

	function made.Destroy(self: any)
		self.destroyed = true
	end

	function made.finish()
		made.IsPlaying = false
		made.callback()
	end

	return made
end

-- Tread's real draw and switch paths, with no animation or marker access needed
function TurnRig.new(pair: any, cap: number?, recycle: boolean?): any
	local globals: any = Environment.load(GLOBALS)
	local game: any = globals.game
	local need: any = globals.require
	local tread: any = game:GetService("ReplicatedStorage").Packages.Tread
	local Rig: any = need(game:GetService("ServerScriptService").Fixtures.Rigs.Rig)
	local Rigs: any = need(tread.Client.Rigs)
	local Animate: any = need(tread.Client.Rigs.Animate)
	local Steps: any = need(tread.Client.Rigs.Steps)
	local State: any = need(tread.Step.State)
	local test: any = {
		Steps = Steps,
		Animate = Animate,
		Turns = need(tread.Client.Rigs.Turns),
		Record = need(tread.Codec.Record),
		StateWord = need(tread.Codec.StateWord),
		State = State,
		Constants = need(tread.Constants),
		tracks = {},
	}
	local load: any = Animate.load

	Animate.markers = function (_: any): { string }
		return {}
	end

	Animate.load = function (_: any, joints: any, animations: any, places: any, fire: any): any
		local animator: any = { PreferLodEnabled = false, EvaluationThrottled = false }
		function animator.LoadAnimation(_: any, clip: any): any
			local id: string = clip.AnimationId
			assert(id ~= test.fail, "Refused clip")
			local result: any = track(id)
			table.insert(test.tracks, result)
			return result
		end

		local controller: any = {
			FindFirstChildOfClass = function (): any
				return animator
			end,
		}
		local model: any = {
			FindFirstChildOfClass = function (): any
				return controller
			end,
		}
		return load(model, joints, animations, places, fire)
	end

	local settings: any = Rig.settings({})
	if recycle then
		settings.pool = { spare = 1, recycleHidden = true }
	end
	settings.turnSteps = pair
	settings.perFrame = { switches = cap }
	for _, animation: any in settings.animations do
		animation.AnimationId = STILL
	end

	local snapshot: any = need(tread.Config.TurnSteps).read(settings.turnSteps)
	local rigs: any = Rigs.new(settings, Rig.drawDistance, Rig.collision(), nil, snapshot)
	test.settings = settings
	test.rigs = rigs

	function test.checkout(slot: number, own: boolean?): any
		rigs:checkout(slot, {}, own)
		local state: any = State.new()
		state.mode = "Ground"
		state.grounded = true
		return state
	end

	function test.pose(slot: number, state: any, degrees: number, distance: number?, sleeping: boolean?)
		rigs:pose(slot, state, distance or NEAR, 0, sleeping)
		if rigs._steps then
			Steps.owner(rigs, slot, state, math.rad(degrees))
		end
	end

	function test.frame(slot: number, state: any, degrees: number, distance: number?, sleeping: boolean?)
		test.pose(slot, state, degrees, distance, sleeping)
		rigs:frame()
	end

	return test
end

return TurnRig
