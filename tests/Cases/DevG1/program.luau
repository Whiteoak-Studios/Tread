--[[
    A walk step's program draws in its fixed order and presses only rising
    edges: a turn's heading and sprint, a crouch toggle, a jump for one step
    and an idle step that keeps the heading, fourteen draws over three steps
--]]

--!strict
local Harness = require("../../Fixtures/DevG1/Harness")

local QUARTER: number = math.pi / 2 -- The heading a draw of 0.25 gives, a quarter of a full turn
local AFTER: number = 0.5 -- What the draws give past the script, which no step should reach
local DRAWS: number = 14 -- A turning step's six, and four each for two steps that keep their heading

-- What one step leaves in the command and its presses
type Want = {
	yaw: number,
	forward: number,
	sprint: boolean,
	crouch: boolean,
	jump: boolean,
	pressed: { jump: boolean, crouch: boolean, sprint: boolean },
}

-- Why a step's command is not what it should be, or nil
local function differs(step: number, command: any, want: Want): string?
	local pressed: any = command.pressed
	local heading: string = `yaw {command.yaw}, forward {command.forward}, sprint {command.sprint}`
	local stance: string = `crouch {command.crouch}, jump {command.jump}`
	local presses: string = `pressed jump {pressed.jump}, crouch {pressed.crouch}`
	local got: string = `{heading}, {stance}; {presses}, sprint {pressed.sprint}, aim {pressed.aim}`

	if
		command.yaw ~= want.yaw
		or command.forward ~= want.forward
		or command.sprint ~= want.sprint
		or command.crouch ~= want.crouch
		or command.jump ~= want.jump
		or pressed.jump ~= want.pressed.jump
		or pressed.crouch ~= want.pressed.crouch
		or pressed.sprint ~= want.pressed.sprint
		or pressed.aim
	then
		return `Step {step} left {got}`
	end

	return nil
end

return function (): (boolean, string | nil)
	local loaded: Harness.Loaded = Harness.load()
	local G1: any = loaded.G1

	-- Step 1 turns to a quarter turn with sprint and toggles crouch on; step 2 holds them, jumps and idles; step 3
	-- toggles crouch off and walks
	local draws: () -> number, drawn: () -> number = Harness.scripted({
		0.1, -- A turn
		0.25, -- Its heading
		0.4, -- Sprint
		0.05, -- A crouch toggle
		0.9, -- No jump
		0.5, -- Not idle
		0.9, -- No turn
		0.5, -- No toggle
		0.01, -- A jump
		0.05, -- Idle
		0.9,
		0.05, -- A toggle
		0.9,
		0.9,
	}, AFTER)

	local wants: { Want } = {
		{
			yaw = QUARTER,
			forward = 1,
			sprint = true,
			crouch = true,
			jump = false,
			pressed = { jump = false, crouch = true, sprint = true },
		},
		{
			yaw = QUARTER,
			forward = 0,
			sprint = true,
			crouch = true,
			jump = true,
			pressed = { jump = true, crouch = false, sprint = false },
		},
		{
			yaw = QUARTER,
			forward = 1,
			sprint = true,
			crouch = false,
			jump = false,
			pressed = { jump = false, crouch = false, sprint = false },
		},
	}

	local command: any = G1.command()
	local last: any = { jump = false, crouch = false, sprint = false, aim = false }

	for step: number, want: Want in wants do
		G1.program(command, draws, loaded.config.chances, last)

		local failure: string? = differs(step, command, want)
		if failure then
			return false, failure
		end
	end

	if drawn() ~= DRAWS then
		return false, `Three steps took {drawn()} draws, not the {DRAWS} their turn, toggles, jumps and idles take`
	end

	return true, nil
end
