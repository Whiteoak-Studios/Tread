--[[
    What each draw sets on a drawn rig beside its track: the Animator's
    detail, the aim and head turn its layer takes, and its feet planted on
    the ground under them, over the legs each rig gets at load
--]]

--!strict
--!native
local Constants = require(script.Parent.Parent.Parent.Parent.Constants)
local State = require(script.Parent.Parent.Parent.Parent.Step.State)
local Types = require(script.Parent.Parent.Parent.Config.Types.Animate)

-- A resting hull can stand two skins above its ground. A remote height rounds by half a wire step too
local LEVEL: number = Constants.SKINS + Constants.RECORD_HEIGHT_QUANTUM / 2
local PARALLEL: number = Constants.MIN_CREASE * Constants.MIN_CREASE -- Squared cross with the up axis

type Animated = Types.Animated
type Collision = State.Collision
type Hit = State.Hit
type Leg = Types.Leg
type Place = Types.Place

local Stance = {}

--[[
    Each leg of one rig, its own joints over the places every rig shares,
    unplanted

    @ joints | the rig's own joint instances, by logical name
--]]

function Stance.legs(joints: { [string]: AnimationConstraint }, places: { Place }): { Leg }
	local legs: { Leg } = {}
	for _, place: Place in places do
		table.insert(legs, {
			place = place,
			hip = joints[place.hip],
			knee = joints[place.knee],
			ankle = joints[place.ankle],
			target = place.rest,
			planted = false,
			weight = 0,
			from = place.rest.y,
			goal = place.rest.y,
			travel = 1,
		})
	end

	return legs
end

--[[
    Asks the Animator for full fidelity inside the full-detail distance,
    and leaves it to the engine's throttling beyond
--]]

function Stance.detail(animated: Animated, full: boolean)
	if full ~= animated.detailed then
		animated.detailed = full
		animated.animator.PreferLodEnabled = not full
	end
end

--[[
    Sets the layers the waist and the neck take each step: the aim's yaw
    and pitch turning the upper body as a look turns, and the lean tilting
    it sideways, a positive lean to the right, then the head offset turning
    the head the same way on top of them, each made only on a change

    @ yaw | radians off the facing, turning the way a facing does
    @ headYaw | the head offset, radians, as the published eye adds it
--]]

function Stance.aim(animated: Animated, pitch: number, lean: number, yaw: number, headYaw: number, headPitch: number)
	if pitch ~= animated.pitch or lean ~= animated.lean or yaw ~= animated.yaw then
		animated.pitch = pitch
		animated.yaw = yaw
		animated.lean = lean
		animated.tilt = CFrame.fromEulerAnglesYXZ(pitch, yaw, -math.rad(lean))
		animated.tilted = pitch ~= 0 or lean ~= 0 or yaw ~= 0
	end

	if headYaw ~= animated.headYaw or headPitch ~= animated.headPitch then
		animated.headYaw = headYaw
		animated.headPitch = headPitch
		animated.turn = CFrame.fromEulerAnglesYXZ(headPitch, headYaw, 0)
		animated.turned = headYaw ~= 0 or headPitch ~= 0
	end
end

-- Keep each flat foot in the clip. The normal catches an incline even with both feet on the same contour
local function contact(leg: Leg, hit: Hit, feet: number)
	local normal: vector = hit.normal
	local rise: number = hit.position.y - feet
	leg.planted = math.abs(rise) > LEVEL or normal.x * normal.x + normal.z * normal.z > PARALLEL
	if not leg.planted then
		return
	end

	-- A new contact fades in at its height. A planted foot eases between ledges from its current height
	local rest: vector = leg.place.rest
	local goal: number = rest.y + rise
	if leg.weight == 0 then
		leg.target = vector.create(rest.x, goal, rest.z)
		leg.travel = 1
	elseif leg.goal ~= goal then
		leg.from = leg.target.y
		leg.travel = 0
	end
	leg.goal = goal
end

--[[
    Plants each foot on the ground under where it stands on the template,
    found with the step's own ray, for the layer to bend its leg to, or
    lets the animation move the feet again. A foot over nothing is left to
    the animation, and a planted rig that has not moved keeps its targets

    @ frame | where the rig's root stands once its pool moves it this frame
    @ feet | the height of the state's position, where the hull's bottom is
    @ reach | the rig's root height above its feet; the cast runs from that
    high above the feet to as far below them
--]]

function Stance.plant(
	animated: Animated,
	frame: CFrame,
	feet: number,
	reach: number,
	collision: Collision,
	planting: boolean,
	moved: boolean
)
	if not planting then
		animated.planted = false
		return
	elseif animated.planted and not moved then
		return
	end

	local first: boolean = not animated.planted
	animated.planted = true
	animated.level = true

	local top: number = feet + reach
	local down: vector = vector.create(0, -2 * reach, 0)

	for _, leg: Leg in animated.legs do
		local place: Place = leg.place
		local at: Vector3 = frame:PointToWorldSpace(place.foot)
		local hit: State.Hit? = collision.ray(vector.create(at.X, top, at.Z), down)

		-- A turn, a missed ray or a previous life of the rig leaves no correction to blend from
		if first or not hit then
			leg.weight = 0
		end
		leg.planted = hit ~= nil
		if hit then
			if animated.idleFeet ~= nil then
				contact(leg, hit, feet)
			else
				leg.target = place.rest + vector.create(0, hit.position.y - feet, 0)
			end
		end
		if leg.planted or leg.weight > 0 then
			animated.level = false
		end
	end
end

return Stance
