--[[
    SetDown's opening sets each real player holding a character down beside
    the first bot, a step further along X by its place in the player list, a
    player with none skipped, and refuses a load that built no bot
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local Harness = require("../../Fixtures/DevServer/Harness")
local Kit = require("../../Fixtures/Exploits/Kit")

local SET_DOWN: string = "dev/Server/Functions/SetDown.luau"
local LOAD: string = "Case"
local CLOSE: number = 1e-4 -- Studs or unit-vector lengths a float's rounding may leave
local FEET: any = roblox.Vector3.new(100, 10, -50) -- The first bot's root
local ELSEWHERE: any = roblox.Vector3.new(-300, 40, 200) -- The second bot's root, which nobody is set down beside
local FACING: any = roblox.Vector3.new(0, 0, -1) -- An unturned CFrame's LookVector

-- Worked by hand from Config.ClientCost's beside of 4 and lift of 0.5: the nth player in the list goes 4n along X
-- and 0.5 up, so the first to (104, 10.5, -50) and the third, the second having no character, to (112, 10.5, -50)
local FIRST_AT: any = roblox.Vector3.new(104, 10.5, -50)
local THIRD_AT: any = roblox.Vector3.new(112, 10.5, -50)

--[[
    A stand-in character that keeps each CFrame it is teleported to
--]]

local function character(): { [string]: any }
	local made: { [string]: any } = { teleports = {} }

	function made.teleport(self: { [string]: any }, cframe: any)
		table.insert(self.teleports, cframe)
	end

	return made
end

--[[
    A stand-in bot entry, its character's state holding the root given
--]]

local function bot(root: any): { [string]: any }
	return {
		character = {
			getState = function (_: any): { [string]: any }
				return { root = root }
			end,
		},
	}
end

--[[
    Whether a character was teleported once, to the position given and
    unturned
--]]

local function setAt(standIn: { [string]: any }, at: any): boolean
	local cframe: any = standIn.teleports[1]

	return #standIn.teleports == 1
		and (cframe.Position - at).Magnitude < CLOSE
		and (cframe.LookVector - FACING).Magnitude < CLOSE
end

return function (): (boolean, string | nil)
	local loaded: Harness.Loaded = Harness.load()
	local dataModel: any = loaded.game
	local server: any = dataModel:GetService("ServerScriptService").Server
	local players: any = dataModel:GetService("Players")

	local list: { any } = {}
	for _, name: string in { "First", "Second", "Third" } do
		local player: any = roblox.Instance.new("Player")
		player.Name = name
		player.Parent = players
		table.insert(list, player)
	end

	-- Lune's Players has no GetPlayers, so the module's game answers Players with the three in their order
	local place: any = {
		GetService = function (_: any, name: string): any
			if name == "Players" then
				return {
					GetPlayers = function (_: any): { any }
						return list
					end,
				}
			end

			return dataModel:GetService(name)
		end,
	}

	local first: { [string]: any } = character()
	local third: { [string]: any } = character()
	local held: { [any]: { [string]: any } } = { [list[1]] = first, [list[3]] = third }
	local asked: number = 0

	local function characterOf(player: any): { [string]: any }?
		asked += 1

		return held[player]
	end

	local load: (target: any) -> any = Kit.loader(place, { [server.Functions.SetDown] = SET_DOWN }, {}, loaded.require)
	local SetDown: any = load(server.Functions.SetDown)
	local opening: (entries: { any }) -> () = SetDown(LOAD, characterOf)

	-- 1) A load that built no bot is refused, naming the load, before anyone is looked up or moved
	local opened: boolean, refusal: any = pcall(opening, {})
	local wanted: string = `{LOAD} built no bot to set the real players down beside`
	if opened or refusal ~= wanted then
		return false, `With no bot the opening gave {opened} and "{refusal}", not false and "{wanted}"`
	elseif asked ~= 0 or #first.teleports ~= 0 or #third.teleports ~= 0 then
		return false, `With no bot the opening looked up {asked} characters and moved some`
	end

	-- 2) Each player with a character goes beside the first bot by its place in the list, the second skipped
	opening({ bot(FEET), bot(ELSEWHERE) })
	if asked ~= #list then
		return false, `The opening looked up {asked} characters, not one for each of the {#list} players`
	elseif not setAt(first, FIRST_AT) then
		return false,
			`The first player was set {#first.teleports} times, at {first.teleports[1]}, not once at {FIRST_AT}`
	elseif not setAt(third, THIRD_AT) then
		return false,
			`The third player was set {#third.teleports} times, at {third.teleports[1]}, not once at {THIRD_AT}`
	end

	return true, nil
end
