--[[
    The dev place's ghosts, on a key or a touch screen's button: a box where
    the server holds each player drawn nearest the camera, carried on to now,
    and a readout of how far the tick drawn stands behind the server's clock
--]]

--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local Packages = ReplicatedStorage.Packages
local Player = Players.LocalPlayer

local Tread = require(Packages.Tread)

local Network = require(ReplicatedStorage.Shared.Network.Client)

local Math = require(Packages.Tread.Step.Math)

local GhostConfig = require(script.Parent.Config).ghost
local Shared = require(ReplicatedStorage.Shared.Dev.Config)

local Asks = require(script.Asks)
local Boxes = require(script.Boxes)
local Readout = require(script.Readout)
local Store = require(script.Store)

local KEY: Enum.KeyCode = GhostConfig.key
local WAIT: number = GhostConfig.wait
local REFRESH: number = GhostConfig.refresh
local RING: number = GhostConfig.ring
local DRAWN: string = GhostConfig.drawn
local INTERVAL: number = 1 / Shared.rates.relay -- Seconds a relay tick, which steps on from a stamp beside a missing one
local WRAP: number = 2 ^ 16 -- A relay tick is a u16

type Answer = Store.Answer
type Slot = Tread.Slot
type Visual = Store.Visual

-- The readout's types, which its file holds, repeated for the module's callers
export type Figure = Readout.Figure
export type Readings = Readout.Readings

local Running: Tread.Client? = nil -- From the start
local Gui: PlayerGui? = nil -- From the start

-- What the switch made and connected, while it is on
local Readings: Readings? = nil
local Drawn: Folder? = nil
local Screen: ScreenGui? = nil
local Label: TextLabel? = nil
local Frame: RBXScriptConnection? = nil
local Disconnects: { () -> () } = {} -- The spawn, despawn and ghosts listeners'
local OnAt: number = 0 -- The server's clock as the switch went on
local RefreshAt: number = 0 -- When the readout reads next
local Rigged: { [number]: Slot } = Store.rigged
local Answers: { [number]: Answer } = Store.answers
local Visuals: { [number]: Visual } = Store.visuals

-- The newest ticks received, each with its stamp, in a ring of RING with the newest at Head
local Ticks: { number } = {}
local Stamps: { number } = {}
local Head: number = 0

local Ghost = {}

--[[
    The server's clock at a render time, from the ticks received and the
    stamps they came with: between the stamps of the two ticks around it,
    or a tick's interval on from the one of them that came, and nil while
    neither did. Each tick is a u16, so a render time matches it modulo
    65,536

    @ at | the render time, relay ticks with their fraction, unwrapped as the client's is
    @ interval | seconds a relay tick
--]]

function Ghost.serverTime(ticks: { number }, stamps: { number }, at: number, interval: number): number?
	local below: number = math.floor(at)
	local fraction: number = at - below
	local low: number = below % WRAP
	local high: number = (below + 1) % WRAP

	local from: number? = nil
	local to: number? = nil
	for index: number, tick: number in ticks do
		if tick == low then
			from = stamps[index]
		elseif tick == high then
			to = stamps[index]
		end
	end

	if from and to then
		return Math.lerp(from, to, fraction)
	elseif from then
		return from + fraction * interval
	elseif to then
		return to - (1 - fraction) * interval
	end

	return nil
end

--[[
    The server's ghosts of one tick: the tick and its stamp into the ring,
    and each ghost as its slot's newest answer, a new label starting every
    mean again. A message stamped before the switch went on answered an
    ask from before, queued while nothing listened, so it is dropped
--]]

local function heard(tick: number, time: number, label: string, ghosts: { Network.Ghost })
	local readings: Readings? = Readings
	if not readings or time < OnAt then
		return
	end

	if label ~= readings.label then
		Readings = Readout.fresh(label)
	end

	Head = Head % RING + 1
	Ticks[Head] = tick
	Stamps[Head] = time
	Store.messages += 1

	local now: number = Workspace:GetServerTimeNow()
	for _, ghost: Network.Ghost in ghosts do
		Answers[ghost.slot] = {
			feet = vector.create(ghost.x, ghost.y, ghost.z),
			velocity = vector.create(ghost.vx, ghost.vy, ghost.vz),
			stamp = time,
			heard = now,
			message = Store.messages,
		}
	end
end

--[[
    One drawn frame, after Tread's own, so it reads that frame's render time
    and poses: the ask, the ghosts, and every REFRESH seconds a reading and
    the readout
--]]

local function frame()
	local client: Tread.Client? = Running
	local readings: Readings? = Readings
	local drawn: Folder? = Drawn
	if not client or not readings or not drawn then
		error("The ghosts drew a frame while they were switched off")
	end

	local camera: Camera? = Workspace.CurrentCamera
	if not camera then
		return
	end

	local now: number = Workspace:GetServerTimeNow()
	local at: Vector3 = camera.CFrame.Position
	local ahead: Vector3 = camera.CFrame.LookVector
	local eye: vector = vector.create(at.X, at.Y, at.Z)
	local look: vector = vector.create(ahead.X, ahead.Y, ahead.Z)

	Asks.check(now, eye)

	local nearest: number?, speed: number, gap: number = Boxes.draw(drawn, now, eye, look)
	if now < RefreshAt then
		return
	end

	RefreshAt = now + REFRESH
	local stamp: number? = Ghost.serverTime(Ticks, Stamps, client:getRenderTime(), INTERVAL)
	Readout.read(readings, stamp, now, nearest, speed, gap)

	local label: TextLabel? = Label
	if label then
		label.Text = Readout.text(readings)
	end
end

--[[
    Turns the ghosts on: the ring, the answers and every mean start empty,
    the rigs drawn already are taken from the handle, since their spawns
    were told before anything listened, then the folder, the readout and
    the listeners, each disconnected again at the switch's off
--]]

local function switchOn(client: Tread.Client, playerGui: PlayerGui)
	local now: number = Workspace:GetServerTimeNow()
	OnAt = now
	Store.checkedAt = -math.huge
	RefreshAt = now
	Store.messages = 0
	Head = 0
	table.clear(Ticks)
	table.clear(Stamps)
	table.clear(Answers)
	table.clear(Rigged)
	Readings = Readout.fresh("")

	-- Tread's handle gives no list of the rigs it draws, so its own table is read once here
	local rigged: { [number]: Slot } = (client :: any)._rigged
	for id: number, slot: Slot in rigged do
		Rigged[id] = slot
	end

	local drawn: Folder = Instance.new("Folder")
	drawn.Name = DRAWN
	drawn.Parent = Workspace
	Drawn = drawn

	local screen: ScreenGui, label: TextLabel = Readout.screen(playerGui)
	Screen = screen
	Label = label

	table.insert(
		Disconnects,
		client:onSpawned(function (slot: Slot, _: Model)
			Rigged[slot.id] = slot
		end)
	)

	table.insert(
		Disconnects,
		client:onDespawned(function (slot: Slot)
			Rigged[slot.id] = nil
		end)
	)

	-- After OnAt is set, since the listener takes what queued while nothing listened as it connects
	table.insert(Disconnects, Network.ghosts.on(heard))
	Frame = RunService.PreRender:Connect(frame)
end

--[[
    Turns the ghosts off: every listener disconnected, all they drew
    destroyed, and one empty ask when the server holds one, so it sends
    nothing more
--]]

local function switchOff()
	for _, disconnect: () -> () in Disconnects do
		disconnect()
	end

	table.clear(Disconnects)

	local connection: RBXScriptConnection? = Frame
	if connection then
		connection:Disconnect()
	end

	local drawn: Folder? = Drawn
	if drawn then
		drawn:Destroy()
	end

	local screen: ScreenGui? = Screen
	if screen then
		screen:Destroy()
	end

	Readings = nil
	Frame = nil
	Drawn = nil
	Screen = nil
	Label = nil
	table.clear(Visuals)
	table.clear(Answers)
	table.clear(Rigged)
	table.clear(Ticks)
	table.clear(Stamps)

	if #Store.asked > 0 then
		Asks.ask({}, Workspace:GetServerTimeNow())
	end
end

-- Turns the ghosts on or off, on the key and the touch button alike
local function switch()
	local client: Tread.Client? = Running
	local playerGui: PlayerGui? = Gui
	if not client or not playerGui then
		error("The ghosts' switch ran before Ghost.start")
	end

	if Readings then
		switchOff()
	else
		switchOn(client, playerGui)
	end
end

--[[
    Starts the ghosts once a client, switched off: the key, and on a touch
    screen with no keyboard the button, each for the client session, are
    all it holds until it is switched on. It waits at boot for the
    PlayerGui when it has not come yet
--]]

function Ghost.start(client: Tread.Client)
	if Running then
		error("Ghost.start runs once a client, and it has already run", 2)
	end

	local playerGui: PlayerGui? = Player:FindFirstChildOfClass("PlayerGui")
	if not playerGui then
		-- Boot-time wait: the PlayerGui may not have arrived when the client's scripts start
		playerGui = Player:WaitForChild("PlayerGui", WAIT) :: PlayerGui?
	end

	if not playerGui then
		error(`The ghosts found no PlayerGui within {WAIT} s`)
	end

	Running = client
	Gui = playerGui

	-- A key typed into a focused box is processed, so G there switches nothing
	UserInputService.InputBegan:Connect(function (input: InputObject, processed: boolean)
		if not processed and input.KeyCode == KEY then
			switch()
		end
	end)

	if UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then
		Readout.touchButton(playerGui).Activated:Connect(switch)
	end
end

-- What the readout shows, nil while the ghosts are switched off
function Ghost.readings(): Readings?
	return Readings
end

return Ghost
