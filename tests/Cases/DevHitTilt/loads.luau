--[[
    The HitTilt scenario and its DevRig check load through the dev harness:
    each refusal of the check, the clone it readies, and the scenario with no
    test content, then with its NPC's wait failing and the check run after
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local DevServer = require("../../Fixtures/DevServer/Harness")
local Kit = require("../../Fixtures/Exploits/Kit")

local HIT_TILT: string = "dev/Server/Scenarios/HitTilt.luau"
local WAIST_TURN: string = "dev/Server/Scenarios/Staff/WaistTurn.luau"
local TESTBED: string = "dev/Server/Scenarios/Staff/Testbed/init.luau"
local LEAN: number = 10 -- Degrees the check is handed, which no refusal reads
local STEP_LEAN: number = 30 -- Degrees the stand-in step leans at most
local TOLERANCE: number = 1e-4 -- How near the NPC's build point and look must come to the floor's
local RATES: { simulation: number, relay: number } = { simulation = 60, relay = 20 }
local NO_STATE: string = "the stand-in NPC has no state"
local NO_RIG: string = "ReplicatedStorage.DevRig is missing or no Model"
local NO_ROOT: string = "ReplicatedStorage.DevRig has no PrimaryPart to anchor"
local NO_JOINT: string = "the DevRig has no Head part or no Waist AnimationConstraint"
local NO_ATTACHMENT: string = "the DevRig's Waist has no Attachment0"
local NO_CONTENT: string =
	"its floor could not be laid: Workspace.TestContent is missing, so the dev game's casts include nothing this could build in"

-- What the readying takes out of the clone, wherever it sits
local REMOVED: { string } = { "Humanoid", "BaseScript", "BallSocketConstraint", "NoCollisionConstraint", "Animator" }

-- An instance of a class, named and parented
local function make(className: string, name: string, parent: any): any
	local instance: any = roblox.Instance.new(className)
	instance.Name = name
	instance.Parent = parent

	return instance
end

return function (): (boolean, string | nil)
	local loaded: DevServer.Loaded = DevServer.load()
	local dataModel: any = loaded.game
	local server: any = dataModel:GetService("ServerScriptService").Server
	local replicated: any = dataModel:GetService("ReplicatedStorage")
	local scenarios: any = server.Scenarios
	local printed: { string } = {}
	local made: { any } = {}
	local placed: { any } = {}
	local destroyed: number = 0

	-- The NPC the scenario builds, whose state the landing wait reads and can't get
	local npc: { [string]: any } = {
		destroy = function ()
			destroyed += 1
		end,

		getState = function ()
			error(NO_STATE, 0)
		end,
	}

	-- The dev game and the fleet stand in: no target, no bot, and one tick called back at once
	local handle: { [string]: any } = {
		getAll = function (): { any }
			return {}
		end,

		createNpc = function (_: any, at: any): any
			table.insert(placed, at)

			return npc
		end,
	}

	local stands: { [any]: any } = {
		[server.Game] = {
			get = function (): (any, any, any)
				return handle, { rates = RATES, step = { lean = STEP_LEAN } }, {}
			end,
		},

		[server.Bots.Fleet] = {
			start = function () end,

			entries = function (): { any }
				return {}
			end,

			clear = function (): { string }
				return {}
			end,

			onTick = function (callback: (tick: number) -> ()): () -> ()
				callback(1)

				return function () end
			end,
		},
	}

	local files: { [any]: string } = {
		[scenarios.HitTilt] = HIT_TILT,
		[scenarios.Staff.WaistTurn] = WAIST_TURN,
		[scenarios.Staff.Testbed] = TESTBED,
	}

	-- Every instance the loaded files make goes through here, so the check's folder can be read
	local globals: { [string]: any } = {
		print = function (line: string)
			table.insert(printed, line)
		end,

		Instance = {
			new = function (className: string): any
				local instance: any = roblox.Instance.new(className)
				table.insert(made, instance)

				return instance
			end,
		},
	}

	local load: (target: any) -> any = Kit.loader(dataModel, files, stands, loaded.require, globals)

	-- 1) The check refuses no rig, then a rig that is no Model, has no root, no Waist constraint or no Attachment0
	local WaistTurn: any = load(scenarios.Staff.WaistTurn)
	if type(WaistTurn) ~= "function" then
		return false, `WaistTurn gave a {type(WaistTurn)}, not a function`
	end

	local owned: { () -> () } = {}
	local testbed: { [string]: any } = {
		own = function (_: any, teardown: () -> ())
			table.insert(owned, teardown)
		end,
	}

	-- One run of the check, which must stop on the problem expected having owned that many teardowns more
	local function refused(expected: string, owns: number): string?
		local before: number = #owned
		local problems: { string } = {}
		local figures: { string } = {}
		WaistTurn(testbed, {}, LEAN, problems, figures)

		if #problems ~= 1 or problems[1] ~= expected or #figures > 0 or #owned - before ~= owns then
			local found: string = table.concat(problems, "; ")

			return `The check gave {found} with {#figures} figures and {#owned - before} teardowns, not {expected}`
		end

		return nil
	end

	local reason: string? = refused(NO_RIG, 0)
	if reason then
		return false, reason
	end

	local notModel: any = make("Folder", "DevRig", replicated)
	reason = refused(NO_RIG, 0)
	if reason then
		return false, reason
	end

	notModel.Parent = nil
	local template: any = make("Model", "DevRig", replicated)
	reason = refused(NO_ROOT, 1)
	if reason then
		return false, reason
	end

	local root: any = make("Part", "HumanoidRootPart", template)
	local torso: any = make("MeshPart", "UpperTorso", template)
	local head: any = make("Part", "Head", template)
	local motor: any = make("Motor6D", "Waist", torso)
	template.PrimaryPart = root
	torso.Anchored = true
	make("Humanoid", "Humanoid", template)
	make("LocalScript", "Animate", template)
	make("Animator", "Animator", head)
	make("BallSocketConstraint", "Neck", head)
	make("NoCollisionConstraint", "Apart", torso)

	reason = refused(NO_JOINT, 1)
	if reason then
		return false, reason
	end

	motor.Parent = nil
	make("AnimationConstraint", "Waist", torso)
	reason = refused(NO_ATTACHMENT, 1)
	if reason then
		return false, reason
	end

	-- 2) The clone stands in the check's own folder, readied, and the template is left as it was
	local folder: any = made[#made]
	local clones: { any } = folder:GetChildren()
	if folder.ClassName ~= "Folder" or folder.Name ~= "HitTiltRig" or folder.Parent ~= nil or #clones ~= 1 then
		return false, `The check's last instance was {folder.ClassName} {folder.Name} with {#clones} children`
	end

	local clone: any = clones[1]
	local cloneRoot: any = clone.PrimaryPart
	for _, item: any in clone:GetDescendants() do
		for _, className: string in REMOVED do
			if item:IsA(className) then
				return false, `The readied clone still holds {item:GetFullName()}, a {className}`
			end
		end

		if item:IsA("BasePart") then
			if item.Anchored ~= (item == cloneRoot) then
				return false, `The readied clone's {item.Name} is anchored {item.Anchored}`
			elseif item.CanCollide or item.CanQuery or item.CanTouch then
				return false, `The readied clone's {item.Name} still collides, is queried or is touched`
			end
		end
	end

	if
		not cloneRoot
		or cloneRoot.Name ~= root.Name
		or not template:FindFirstChild("Humanoid")
		or not torso.Anchored
	then
		return false, "The clone has no root of the template's, or the template itself was readied"
	end

	-- The teardown owned last takes the folder away
	owned[#owned]()
	if pcall(folder.GetChildren, folder) then
		return false, "The check's teardown left its folder standing"
	end

	template.Parent = nil

	-- 3) The scenario loads, and with no test content its floor is refused and nothing prints
	local HitTilt: any = load(scenarios.HitTilt)
	if type(HitTilt) ~= "function" then
		return false, `HitTilt gave a {type(HitTilt)}, not a function`
	end

	local passed: boolean, report: string? = HitTilt()
	if passed or report ~= NO_CONTENT or #printed > 0 or #placed > 0 then
		return false, `With no test content HitTilt gave {passed}, {report}, printed {#printed} lines`
	end

	-- 4) On a floor its NPC is built at the center facing -Z, its landing wait fails, and the DevRig check runs on
	make("Folder", "TestContent", dataModel:GetService("Workspace"))

	local config: any = loaded.require(server.Config.HitTilt)
	local lift: number = loaded.require(server.Config.Staff).floor.lift
	local expected: string = `{NO_STATE}; {NO_RIG}`

	passed, report = HitTilt()
	if passed or report ~= expected then
		return false, `With its NPC's wait failing HitTilt gave {passed}, {report}`
	elseif #printed ~= 1 or printed[1] ~= "HitTilt: " then
		return false, `With its NPC's wait failing HitTilt printed {table.concat(printed, " | ")}`
	elseif #placed ~= 1 or destroyed ~= 1 then
		return false, `HitTilt built {#placed} NPCs and destroyed {destroyed}`
	end

	local at: any = placed[1]
	local floor: any = config.center + roblox.Vector3.new(0, lift, 0)
	local ahead: any = roblox.Vector3.new(0, 0, -1)
	if (at.Position - floor).Magnitude > TOLERANCE or (at.LookVector - ahead).Magnitude > TOLERANCE then
		return false, `HitTilt built its NPC at {at.Position} looking along {at.LookVector}`
	end

	return true, nil
end
