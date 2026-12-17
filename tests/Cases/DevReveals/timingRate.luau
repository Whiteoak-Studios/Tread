--[[
    The reveal timing's client watches the Workspace attribute the server's
    probe sets, and keeps its reports under the rate and the burst the
    server takes on the event
--]]

--!strict
local DevServer = require("../../Fixtures/DevServer/Harness")
local TimingRig = require("../../Fixtures/DevReveals/TimingRig")

local ATTRIBUTE: string = TimingRig.ATTRIBUTE
local SERVER_RATE: number = 30 -- The server's rate for the event a second, while its config names none
local SERVER_BURST: number = 60 -- And what it saves up

local load: () -> TimingRig.Rig = TimingRig.load

type Rig = TimingRig.Rig

return function (): (boolean, string | nil)
	local rig: Rig = load()

	-- The client watches the attribute the server's probe sets, and keeps under the server's rate for the event
	local config: { [string]: any } = rig.config
	local mounted: DevServer.Loaded = DevServer.load()
	local probe: any = mounted.require(mounted.game:GetService("ServerScriptService").Server.Config.Reveals).timing
	local serverRate: number = SERVER_RATE
	local serverBurst: number = SERVER_BURST
	local probeAttribute: string = ATTRIBUTE
	if probe then
		serverRate = probe.rate.perSecond
		serverBurst = probe.rate.burst
		probeAttribute = probe.attribute
	end

	local perSecond: number = config.rate.perSecond
	local saved: number = config.rate.burst
	if config.attribute ~= ATTRIBUTE or probeAttribute ~= ATTRIBUTE then
		return false, `The client watches {config.attribute} and the probe sets {probeAttribute}, not both {ATTRIBUTE}`
	elseif perSecond >= serverRate or saved >= serverBurst then
		return false,
			`The client sends {perSecond} a second, {saved} saved up, not under {serverRate} and {serverBurst}`
	end

	return true, nil
end
