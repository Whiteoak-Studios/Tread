--[[
    The network display opens without stale numbers, refreshes while shown,
    and leaves no timer on close, including a tap after an input change
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local Handle = require("../../Fixtures/Client/Handle")
local Kit = require("../../Fixtures/Exploits/Kit")

local MODULE: string = "dev/Client/NetworkStats.luau"
local PHONE: number = 360
local DESKTOP: number = 1280

-- One listener for a frame, device change or tap, with the connection visible to the case
local function signal(): any
	local event: any = {}
	event.Connect = function (_: any, callback: any): any
		assert(not event.callback, "The display connected twice")
		event.callback = callback

		return {
			Disconnect = function ()
				event.callback = nil
			end,
		}
	end

	return event
end

return function (): (boolean, string | nil)
	local rig: any = Handle.new({ start = false })
	local mount: Kit.Mounted = Kit.mount(rig)
	local dataModel: any = rig.globals.game
	local module: any = roblox.Instance.new("ModuleScript")
	module.Parent = mount.config.Parent

	local beat: any = signal()
	local changed: any = signal()
	local input: any = {
		PreferredInput = roblox.Enum.PreferredInput.KeyboardAndMouse,
		GetPropertyChangedSignal = function (_: any, key: string): any
			assert(key == "PreferredInput", `Unexpected input property {key}`)

			return changed
		end,
	}

	local services: any = { RunService = { Heartbeat = beat }, UserInputService = input }
	local game: any = {
		GetService = function (_: any, name: string): any
			return services[name] or dataModel:GetService(name)
		end,
	}

	-- Lune has no UI events or layout, so the case keeps the properties and drives its own resize and tap
	local made: { any } = {}
	local function create(class: string): any
		local instance: any =
			{ ClassName = class, AbsoluteSize = { X = DESKTOP }, Activated = signal(), size = signal() }
		instance.GetPropertyChangedSignal = function (_: any, key: string): any
			assert(key == "AbsoluteSize", `Unexpected display property {key}`)

			return instance.size
		end
		instance.Destroy = function ()
			instance.Parent = nil
		end

		table.insert(made, instance)

		return instance
	end

	local function find(name: string): any
		for index: number = #made, 1, -1 do
			if made[index].Name == name then
				return made[index]
			end
		end

		return nil
	end

	local load: (target: any) -> any = Kit.loader(
		game,
		{ [module] = MODULE },
		{},
		mount.require,
		{ Instance = { new = create } }
	)
	local panel: any = load(module)
	local config: any = mount.require(mount.config)
	local samples: number = 0

	local function reader(): any
		local fresh: boolean = true

		return function (): (any, string?)
			samples += 1
			if fresh then
				fresh = false

				return nil, "sampling"
			elseif samples == 3 then
				return nil, "unavailable"
			end

			return { packetsIn = 42, packetsOut = 20, kilobitsIn = 19.5, kilobitsOut = 8 }, nil
		end
	end

	panel.start({ networkStats = reader })
	if samples ~= 0 or beat.callback or #made ~= 0 then
		return false, "The hidden display sampled, listened for frames or drew something on desktop"
	end

	panel.toggle()
	local screen: any = find("DevNetworkStats")
	local frame: any = find("Panel")
	if not screen or frame.Parent ~= screen or not find("Status").Visible or find("PacketsIn").Text ~= "" then
		return false, "The display did not start with an empty interval"
	end

	beat.callback(config.networkStats.refresh / 2)
	if samples ~= 1 then
		return false, "The display read early"
	end

	beat.callback(config.networkStats.refresh / 2)
	if find("Packets").Text ~= "packets/s" or find("Throughput").Text ~= "kbit/s" then
		return false, "The display lost its units"
	elseif find("PacketsIn").Text ~= "42.0" or find("PacketsOut").Text ~= "20.0" then
		return false, "The display lost its packet rates"
	elseif find("KilobitsIn").Text ~= "19.5" or find("KilobitsOut").Text ~= "8.0" or find("Status").Visible then
		return false, "The display lost its throughput rates"
	end

	beat.callback(config.networkStats.refresh)
	if not find("Status").Visible or find("PacketsOut").Text ~= "" or find("KilobitsIn").Text ~= "" then
		return false, "The display left stale figures after a missed reading"
	end

	input.PreferredInput = roblox.Enum.PreferredInput.Touch
	changed.callback()
	local tap: any = find("Toggle")
	screen.AbsoluteSize.X = PHONE
	screen.size.callback()
	if frame.Position.Y.Offset + config.input.jumpMargin + config.input.jumpSize >= 0 then
		return false, "The narrow display overlapped the touch jump button"
	end

	tap.Activated.callback()
	if beat.callback or screen.Parent then
		return false, "Closing by touch left the display connected or on screen"
	end

	tap.Activated.callback()
	if samples ~= 4 or not find("Status").Visible or find("PacketsIn").Text ~= "" then
		return false, "Reopening reused a reading from before close"
	end

	input.PreferredInput = roblox.Enum.PreferredInput.KeyboardAndMouse
	changed.callback()
	panel.toggle()
	if beat.callback or tap.Parent.Parent or find("DevNetworkStats").Parent then
		return false, "Closing on desktop left a button, display or listener"
	end

	return true, nil
end
