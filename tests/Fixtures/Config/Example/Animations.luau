--[[
    The approved example's animations, built fresh on every call: one
    Animation for each state Tread plays, named for that state
--]]

--!strict
-- The states Tread plays an animation for, each the name of an Animation in the client settings
local ANIMATIONS: { string } = {
	"idle",
	"walk",
	"sprint",
	"crouchIdle",
	"crouchWalk",
	"jump",
	"fall",
	"land",
	"swimIdle",
	"swim",
	"climb",
	"mantle",
	"downed",
	"crawl",
}

return function (): { [string]: Animation }
	local animations: { [string]: Animation } = {}
	for _, name: string in ANIMATIONS do
		local animation: Animation = Instance.new("Animation")
		animation.Name = name
		animations[name] = animation
	end

	return animations
end
