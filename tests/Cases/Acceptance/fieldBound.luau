--[[
    Tread.startServer and Tread.startClient with a command field list one bit
    past its bound, each refused naming the list, then with one that fills
    the bound exactly, each started
--]]

--!strict
local Game = require("../../Fixtures/Codec/Game")
local Handle = require("../../Fixtures/Client/Handle")
local Refuses = require("../../Fixtures/Codec/Refuses")
local Rig = require("../../Fixtures/Server/Rig")

local AT: { any } = Game.largest.command -- Fills the bound a command's fields may take

type Start = (shared: any, settings: any) -> any

--[[
    Why a realm's start did not refuse the list a bit past the bound, or did
    not take the one at it, or nil when it did both
--]]

local function fault(realm: string, start: Start, shared: any, settings: any, bound: number): string | nil
	local past: { any } = table.clone(AT)
	table.insert(past, { name = "extra", type = "bool", kind = "held" })
	shared.fields.command = past

	local named: string = `fields.command can fill {bound + 1} B at its largest, past the {bound} B it may`
	local refused: boolean, why: string = Refuses(named, start, shared, settings)
	if not refused then
		return `{realm} with a command list one bit past {bound} B wasn't refused as it should be: {why}`
	end

	shared.fields.command = AT

	local started: boolean, problem: any = pcall(start, shared, settings)
	if not started then
		return `{realm} with a command list of exactly {bound} B didn't start: {problem}`
	end

	return nil
end

return function (): (boolean, string | nil)
	local server: Rig.Rig = Rig.new()
	local client: any = Handle.new({ start = false })
	local bound: number = client.Constants.MAX_COMMAND_FIELDS

	local startServer: Start = server:require(server.tread).startServer
	local wrong: string | nil = fault("Tread.startServer", startServer, server.shared, server.settings, bound)
	if wrong then
		return false, wrong
	end

	local startClient: Start = client.globals.require(client.tread).startClient
	wrong = fault("Tread.startClient", startClient, client.shared, client.client, bound)
	if wrong then
		return false, wrong
	end

	return true, nil
end
