--[[
    The Elevator scenario's numbers: how high over the deck its bot is
    built, and how long it may take to board and the ride may run past its
    ticks before the scenario fails
--]]

--!strict
return {
	lift = 0.5, -- Studs over the deck's top the bot's character is built at
	board = 10, -- The longest the wait for the bot to board runs before it fails
	after = 1, -- Seconds of rest past the ride the bot is still checked through
	slack = 5, -- Seconds the ride's wait runs past its ticks before it fails, for a server running late
}
