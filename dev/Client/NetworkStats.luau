--[[
    The dev game's local network display, switched by its key or a touch
    button. Each opening measures Tread's packets and kilobits afresh
--]]

--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Tread = require(ReplicatedStorage.Packages.Tread)

local Config = require(script.Parent.Config)

local REFRESH: number = Config.networkStats.refresh
local JUMP: number = Config.input.jumpMargin + Config.input.jumpSize + 8 -- Pixels to clear the touch jump button
local WIDTH: number = 256
local HEIGHT: number = 92
local MARGIN: number = 16
local RENDER_RIGHT: number = 216 -- The dev game's render distance label ends here, 44 pixels above the bottom edge
local ABOVE_RENDER: number = 52
local HEADER: number = 6
local RECEIVE: number = 36
local SEND: number = 61
local BACKGROUND: Color3 = Color3.fromRGB(14, 22, 32)
local HEADINGS: Color3 = Color3.fromRGB(186, 202, 220)
local FIGURES: Color3 = Color3.fromRGB(247, 250, 255)
local INCOMING: Color3 = Color3.fromRGB(105, 232, 218)
local OUTGOING: Color3 = Color3.fromRGB(255, 205, 123)
local FIGURE: string = "%.1f"

type Panel = {
	frame: Frame,
	screen: ScreenGui,
	status: TextLabel,
	received: TextLabel,
	sent: TextLabel,
	packetsIn: TextLabel,
	packetsOut: TextLabel,
	kilobitsIn: TextLabel,
	kilobitsOut: TextLabel,
}

local Running: Tread.Client? = nil
local Gui: PlayerGui? = nil
local Button: TextButton? = nil
local Showing: Panel? = nil
local Heartbeat: RBXScriptConnection? = nil

local NetworkStats = {}

-- A fixed column keeps each figure's right edge in place when its digits change
local function label(
	frame: Frame,
	name: string,
	text: string,
	x: number,
	y: number,
	width: number,
	color: Color3,
	right: boolean
): TextLabel
	local made: TextLabel = Instance.new("TextLabel")
	made.Name = name
	made.Text = text
	made.BackgroundTransparency = 1
	made.Position = UDim2.fromOffset(x, y)
	made.Size = UDim2.fromOffset(width, 22)
	made.TextColor3 = color
	made.Font = Enum.Font.BuilderSansMedium
	made.TextSize = y == HEADER and 14 or 16
	made.TextXAlignment = right and Enum.TextXAlignment.Right or Enum.TextXAlignment.Left
	made.ZIndex = 2
	made.Parent = frame

	return made
end

-- The bottom right, leaving room for the jump button or the render distance on a narrow screen
local function place(panel: Panel)
	local touch: boolean = UserInputService.PreferredInput == Enum.PreferredInput.Touch
	local right: number = touch and JUMP or MARGIN
	local bottom: number = MARGIN
	if panel.screen.AbsoluteSize.X < RENDER_RIGHT + MARGIN + WIDTH + right then
		right = MARGIN
		bottom = touch and JUMP or ABOVE_RENDER
	end

	panel.frame.Position = UDim2.new(1, -right, 1, -bottom)
end

-- The column headings, two rows, and one status across the rows until there are rates to show
local function build(playerGui: PlayerGui): Panel
	local screen: ScreenGui = Instance.new("ScreenGui")
	screen.Name = "DevNetworkStats"
	screen.ResetOnSpawn = false
	screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	local frame: Frame = Instance.new("Frame")
	frame.Name = "Panel"
	frame.AnchorPoint = Vector2.new(1, 1)
	frame.Size = UDim2.fromOffset(WIDTH, HEIGHT)
	frame.BackgroundColor3 = BACKGROUND
	frame.BackgroundTransparency = 0.1
	frame.BorderSizePixel = 0
	frame.ZIndex = 1
	frame.Parent = screen

	local corner: UICorner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = frame

	local rule: Frame = Instance.new("Frame")
	rule.Name = "Divider"
	rule.Position = UDim2.fromOffset(12, 31)
	rule.Size = UDim2.new(1, -24, 0, 1)
	rule.BackgroundColor3 = HEADINGS
	rule.BackgroundTransparency = 0.7
	rule.BorderSizePixel = 0
	rule.ZIndex = 2
	rule.Parent = frame

	label(frame, "Scope", "TREAD", 12, HEADER, 68, FIGURES, false)
	label(frame, "Packets", "packets/s", 80, HEADER, 80, HEADINGS, true)
	label(frame, "Throughput", "kbit/s", 164, HEADER, 80, HEADINGS, true)

	local panel: Panel = {
		frame = frame,
		screen = screen,
		status = label(frame, "Status", "", 12, 49, 232, HEADINGS, false),
		received = label(frame, "Received", "Receive", 12, RECEIVE, 68, INCOMING, false),
		sent = label(frame, "Sent", "Send", 12, SEND, 68, OUTGOING, false),
		packetsIn = label(frame, "PacketsIn", "", 80, RECEIVE, 80, FIGURES, true),
		packetsOut = label(frame, "PacketsOut", "", 80, SEND, 80, FIGURES, true),
		kilobitsIn = label(frame, "KilobitsIn", "", 164, RECEIVE, 80, FIGURES, true),
		kilobitsOut = label(frame, "KilobitsOut", "", 164, SEND, 80, FIGURES, true),
	}

	screen.Parent = playerGui
	place(panel)

	-- Destroying this screen also disconnects its layout listener
	screen:GetPropertyChangedSignal("AbsoluteSize"):Connect(function ()
		place(panel)
	end)

	return panel
end

-- One refresh. A missing interval clears all four figures together, including any left from the last good one
local function refresh(panel: Panel, read: Tread.NetworkReader)
	local rates: Tread.NetworkRates?, reason: string? = read()
	panel.status.Visible = rates == nil
	panel.received.Visible = rates ~= nil
	panel.sent.Visible = rates ~= nil
	panel.status.Text = reason == "unavailable" and "Traffic unavailable" or "Measuring traffic…"
	panel.packetsIn.Text = rates and string.format(FIGURE, rates.packetsIn) or ""
	panel.packetsOut.Text = rates and string.format(FIGURE, rates.packetsOut) or ""
	panel.kilobitsIn.Text = rates and string.format(FIGURE, rates.kilobitsIn) or ""
	panel.kilobitsOut.Text = rates and string.format(FIGURE, rates.kilobitsOut) or ""
end

-- The key and button share this switch. Closing releases the reader, its refresh and the whole display
function NetworkStats.toggle()
	local client: Tread.Client? = Running
	local gui: PlayerGui? = Gui
	local shown: Panel? = Showing
	local heartbeat: RBXScriptConnection? = Heartbeat
	if not client or not gui then
		return
	elseif shown and heartbeat then
		heartbeat:Disconnect()
		shown.screen:Destroy()
		Heartbeat = nil
		Showing = nil
	elseif not shown then
		local panel: Panel = build(gui)
		local read: Tread.NetworkReader = client:networkStats()
		local elapsed: number = 0
		refresh(panel, read)
		Showing = panel

		Heartbeat = RunService.Heartbeat:Connect(function (dt: number)
			elapsed += dt
			if elapsed >= REFRESH then
				elapsed = 0
				refresh(panel, read)
			end
		end)
	end

	local button: TextButton? = Button
	if button then
		button.Text = Showing and "Hide network" or "Network"
	end
end

-- A touch button below the live panel's button, clear of the three buttons across the top
local function inputChanged()
	local gui: PlayerGui? = Gui
	local button: TextButton? = Button
	if not gui then
		return
	elseif UserInputService.PreferredInput == Enum.PreferredInput.Touch and not button then
		local screen: ScreenGui = Instance.new("ScreenGui")
		screen.Name = "DevNetworkStatsButton"
		screen.ResetOnSpawn = false
		screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
		screen.DisplayOrder = 1
		screen.Parent = gui

		local toggle: TextButton = Instance.new("TextButton")
		toggle.Name = "Toggle"
		toggle.Text = Showing and "Hide network" or "Network"
		toggle.AnchorPoint = Vector2.new(0.5, 0)
		toggle.Position = UDim2.new(0.5, 0, 0, 56)
		toggle.Size = UDim2.fromOffset(96, 40)
		toggle.BackgroundColor3 = BACKGROUND
		toggle.TextColor3 = FIGURES
		toggle.Font = Enum.Font.BuilderSansMedium
		toggle.TextSize = 14
		toggle.ZIndex = 1
		toggle.Parent = screen
		Button = toggle

		-- Destroying the touch screen on a device switch also disconnects this tap
		toggle.Activated:Connect(NetworkStats.toggle)
	elseif UserInputService.PreferredInput ~= Enum.PreferredInput.Touch and button and button.Parent then
		button.Parent:Destroy()
		Button = nil
	end

	local panel: Panel? = Showing
	if panel then
		place(panel)
	end
end

-- The dev client starts this after its panels have waited for PlayerGui. The input listener lasts the session
function NetworkStats.start(client: Tread.Client)
	if Running then
		error("NetworkStats.start runs once a client", 2)
	end

	Running = client
	Gui = Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(inputChanged)
	inputChanged()
end

return NetworkStats
