--[[
    The live panel: a touch screen with no keyboard shows one button that
    toggles it as its key does, a keyboard device none, the run column opens
    with each queue's ask, and the queue's line fits on rows of its own
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes and implementMethod

local Handle = require("../../Fixtures/Client/Handle")
local Kit = require("../../Fixtures/Exploits/Kit")

local LIVE: string = "dev/Client/Live.luau"
local LIVE_RUNS: string = "dev/Shared/LiveRuns.luau"
local PHONE: Handle.Device = { tenFoot = false, touch = true, keyboard = false, display = "Small" }
local DESKTOP: Handle.Device = { tenFoot = false, touch = false, keyboard = true, display = "Large" }
local TOUCH_LAPTOP: Handle.Device = { tenFoot = false, touch = true, keyboard = true, display = "Large" }
local CHARACTER: number = 8.5 -- Pixels a character of the queue's line is taken to need, since only Studio measures text

type Callback = (...any) -> ()

-- The live panel started on a device, and what the case drives it by
type Panel = {
	Live: any,
	LiveRuns: any,
	playerGui: any,
	press: (key: any, processed: boolean?) -> (),
	key: EnumItem, -- The panel's
	live: any, -- The panel's config
	asked: { string }, -- Every ask the panel sent the server, in order
	report: (state: string, text: string) -> (), -- One report from the server, as the panel hears it
}

-- Each instance's connected callbacks by its signal's name, for the signals Lune's GUI objects lack
local Signals: { [any]: { [string]: { Callback } } } = {}

-- A signal of an instance's by its name, whose connections the case fires itself
local function signal(instance: any, name: string): any
	return {
		Connect = function (_: any, callback: Callback): any
			local named: { [string]: { Callback } } = Signals[instance] or {}
			Signals[instance] = named

			local callbacks: { Callback } = named[name] or {}
			named[name] = callbacks
			table.insert(callbacks, callback)

			return {
				Disconnect = function (_: any)
					local index: number? = table.find(callbacks, callback)
					if index then
						table.remove(callbacks, index)
					end
				end,
			}
		end,
	}
end

-- Lune's GUI objects have no signals, its Player no WaitForChild and its TextService no GetTextSize, so this case
-- answers each. Registered once for the whole run, since Lune refuses a method registered twice
roblox.implementProperty("TextButton", "Activated", function (button: any): any
	return signal(button, "Activated")
end)

roblox.implementProperty("TextBox", "Focused", function (box: any): any
	return signal(box, "Focused")
end)

roblox.implementMethod("TextBox", "GetPropertyChangedSignal", function (box: any, property: string): any
	return signal(box, property)
end)

roblox.implementMethod("Player", "WaitForChild", function (player: any, name: string, _: number?): any
	return player:FindFirstChild(name)
end)

roblox.implementMethod("TextService", "GetTextSize", function (_: any, _: string, size: number, _: any, frame: any): any
	return roblox.Vector2.new(frame.X, size)
end)

--[[
    The live panel started on a device, in a dev client the exploit kit's
    mount sets up, with the run list beside it and the dev scope's report
    and ask standing in
--]]

local function start(device: Handle.Device): Panel
	local rig: Handle.Rig = Handle.new({ device = device, start = false })
	local mounted: Kit.Mounted = Kit.mount(rig)
	local shared: any = rig.globals.game:GetService("ReplicatedStorage").Shared
	local files: { [any]: string } = {}

	local live: any = roblox.Instance.new("ModuleScript")
	live.Name = "Live"
	live.Parent = mounted.config.Parent
	files[live] = LIVE

	local runs: any = roblox.Instance.new("ModuleScript")
	runs.Name = "LiveRuns"
	runs.Parent = shared.Dev
	files[runs] = LIVE_RUNS

	-- The dev scope's client module, with the report the panel hears and the ask its run buttons send
	local asked: { string } = {}
	local heard: Callback? = nil
	local results: { [any]: any } = {
		[shared.Network.Client] = {
			runReport = {
				on = function (callback: Callback)
					heard = callback
				end,
			},

			run = {
				fire = function (name: string)
					table.insert(asked, name)
				end,
			},
		},
	}

	local load: (target: any) -> any = Kit.loader(rig.globals.game, files, results, mounted.require)
	local Live: any = load(live)
	Live.start()

	local config: any = mounted.require(mounted.config).live

	return {
		Live = Live,
		LiveRuns = load(runs),
		playerGui = rig.player:FindFirstChildOfClass("PlayerGui"),
		press = mounted.press,
		key = config.key,
		live = config,
		asked = asked,

		report = function (state: string, text: string)
			local callback: Callback? = heard
			if not callback then
				error("The live panel never listened for the server's reports")
			end

			callback(state, text)
		end,
	}
end

-- The buttons a player sees: each in a ScreenGui that is showing
local function onScreen(playerGui: any): { any }
	local buttons: { any } = {}
	for _, descendant: any in playerGui:GetDescendants() do
		if descendant:IsA("TextButton") and descendant:FindFirstAncestorOfClass("ScreenGui").Enabled then
			table.insert(buttons, descendant)
		end
	end

	return buttons
end

-- A tap on a button, firing what its Activated connects; false when nothing does
local function tap(button: any): boolean
	local named: { [string]: { Callback } }? = Signals[button]
	if not named or not named.Activated then
		return false
	end

	for _, callback: Callback in table.clone(named.Activated) do
		callback()
	end

	return true
end

return function (): (boolean, string | nil)
	-- 1) A touch screen with no keyboard shows one button while the panel is hidden
	local phone: Panel = start(PHONE)
	local buttons: { any } = onScreen(phone.playerGui)
	if #buttons ~= 1 then
		return false, `A touch screen with no keyboard showed {#buttons} buttons with the panel hidden, not 1`
	end

	-- 2) A tap opens the panel with the button still on screen over it, and a second tap closes it
	local button: any = buttons[1]
	if not tap(button) or not phone.Live.open() then
		return false, "A tap on the touch button left the panel hidden"
	elseif not table.find(onScreen(phone.playerGui), button) then
		return false, "The touch button left the screen as the panel opened"
	end

	tap(button)
	if phone.Live.open() then
		return false, "A second tap on the touch button left the panel showing"
	end

	-- 3) The tap and the key toggle the one panel, so the key closes what a tap opened
	tap(button)
	phone.press(phone.key)
	if phone.Live.open() then
		return false, "The panel's key left showing the panel a tap opened"
	end

	-- 4) With a keyboard, touch screen or not, there's no button, and the key opens the panel and closes it
	for _, device: Handle.Device in { DESKTOP, TOUCH_LAPTOP } do
		local keyed: Panel = start(device)
		local shown: number = #onScreen(keyed.playerGui)
		if shown ~= 0 then
			return false, `A keyboard device, touch {device.touch}, showed {shown} buttons with the panel hidden`
		end

		keyed.press(keyed.key)
		if not keyed.Live.open() then
			return false, `The panel's key left it hidden on a keyboard device, touch {device.touch}`
		end

		keyed.press(keyed.key)
		if keyed.Live.open() then
			return false, `A second press of the panel's key left it showing on a keyboard device, touch {device.touch}`
		end
	end

	-- 5) The run column by its buttons' places: Run all's, Run All + Gates' directly under it, then each run's in the
	-- list's order, no two in one place, and a tap on each queue's button sends its ask
	local desk: Panel = start(DESKTOP)
	local LiveRuns: any = desk.LiveRuns
	local column: any = desk.playerGui:FindFirstChild("DevLive"):FindFirstChild("Panel"):FindFirstChild("Runs")
	local placed: { any } = {}
	for _, child: any in column:GetChildren() do
		if child:IsA("TextButton") then
			table.insert(placed, child)
		end
	end

	table.sort(placed, function (a: any, b: any): boolean
		return a.LayoutOrder < b.LayoutOrder
	end)

	local queues: { string } = { LiveRuns.ALL, LiveRuns.GATES }
	local wanted: { string } = table.clone(queues)
	for _, run: any in LiveRuns.runs do
		table.insert(wanted, run.name)
	end

	local shown: { string } = {}
	for index: number, child: any in placed do
		table.insert(shown, child.Text)
		if index > 1 and child.LayoutOrder == placed[index - 1].LayoutOrder then
			return false, `{child.Text} and {placed[index - 1].Text} share the column's place {child.LayoutOrder}`
		end
	end

	if table.concat(shown, ",") ~= table.concat(wanted, ",") then
		return false, `The run column shows {table.concat(shown, ",")}`
	end

	for index: number, ask: string in queues do
		local before: number = #desk.asked
		tap(placed[index])
		if #desk.asked ~= before + 1 or desk.asked[#desk.asked] ~= ask then
			return false, `A tap on {ask}'s button sent {desk.asked[#desk.asked]}`
		end
	end

	-- 6) The status alone before any queue, then the queue's line on rows of its own over it, wrapped rather than cut,
	-- with a row to wrap into, and as wide as the longest line either queue can give at a character's assumed width
	local frame: any = column.Parent
	local queue: any = frame:FindFirstChild("Queue")
	local status: any = frame:FindFirstChild("Status")
	local report: any = frame:FindFirstChild("Report")
	local run: any = LiveRuns.runs[1]
	local running: string = `Running {run.name}, about {run.minutes} min`

	desk.report("Running", run.name)
	if queue.Text ~= "" or status.Text ~= running then
		return false, `With no queue the panel showed "{queue.Text}" over "{status.Text}"`
	end

	local line: string = LiveRuns.queueStatus(LiveRuns.GATES, LiveRuns.gates, run.name, #LiveRuns.gates - 1, 1, 0)
	desk.report("Queue", line)
	if queue.Text ~= line or status.Text ~= running then
		return false, `With a queue the panel showed "{queue.Text}" over "{status.Text}"`
	end

	local row: number = desk.live.row
	local statusTop: number = status.Position.Y.Offset
	local statusBottom: number = statusTop + status.Size.Y.Offset
	if not queue.TextWrapped then
		return false, "The queue's line doesn't wrap, so a line past its width is cut"
	elseif queue.Size.Y.Offset < 2 * row then
		return false, `The queue's line has {queue.Size.Y.Offset} px down it, no second row of {row} px to wrap into`
	elseif queue.Position.Y.Offset + queue.Size.Y.Offset > statusTop then
		return false, "The queue's line runs into the status line under it"
	elseif statusBottom > column.Position.Y.Offset or statusBottom > report.Position.Y.Offset then
		return false, "The status line runs into the run column or the report under it"
	end

	for _, label: any in { queue, status } do
		if label.TextScaled or label.TextSize ~= desk.live.textSize then
			return false, `The {label.Name} line's text is scaled {label.TextScaled} at size {label.TextSize}`
		end
	end

	-- The longest line each queue can give: each name it runs as the one going, with every count and the minutes left
	-- at their most digits, and its end. A line's bytes are at least its characters
	local widest: string = ""
	for _, ask: string in queues do
		local names: { string } = LiveRuns.queued(ask)
		local most: number = #names + 1 -- The reports a queue keeps, its calibration's among them
		local lines: { string } = { LiveRuns.queueStatus(ask, names, nil, 0, most, most) }
		for _, going: string in names do
			table.insert(lines, LiveRuns.queueStatus(ask, names, going, #names, most, most))
		end

		for _, each: string in lines do
			if #each > #widest then
				widest = each
			end
		end
	end

	local needed: number = #widest * CHARACTER
	if queue.Size.X.Offset < needed then
		return false,
			`The queue's line is {queue.Size.X.Offset} px across, short of {needed} px for its longest, {widest}`
	end

	return true, nil
end
