--[[
    The cost's types: the members it wraps on Tread's module tables, what
    one window measured, and the milliseconds each part of its remote work
    took a frame
--]]

--!strict
-- The members Cost wraps, each a function its module's table holds and Tread's client looks up there at each call
export type Frame = (self: any, dt: number) -> ()
export type Advance = (dt: number) -> ()
export type Layer = (self: any, dt: number?) -> ()
export type Receive = (data: buffer) -> ()
export type Sample = (slot: number, into: any) -> (boolean, number, number, number)
export type Draw = (
	self: any,
	entry: any,
	state: any,
	distance: number,
	pitch: number,
	back: number,
	facing: number
) -> ()
export type Finish = (self: any) -> ()
export type Load = (self: any, entry: any) -> any
export type Build = (self: any) -> any
export type Play = (animated: any, state: any, full: boolean, speed: number?, step: any, sleeping: boolean?) -> ()

-- Milliseconds each part of the remote work took a frame
export type Parts = {
	pose: { number }, -- Interpolate.pose inside the frame
	draw: { number }, -- Rigs._draw and Rigs.frame inside it
	receive: { number }, -- The receives since the frame before ended
	layer: { number }, -- The layers since then
}

-- What one window measured, a sample a frame. A frame's counts hold what ran in its delta, from the frame before
-- beginning to its own start, and its times what its remote work holds
export type Window = {
	label: string,
	split: boolean, -- Whether it wrapped the pose, the draw, the first draws and the track switches too
	remote: { number }, -- Milliseconds of remote-character work each frame
	frames: { number }, -- Milliseconds of each frame, its delta
	rates: { number }, -- Frames a second at each frame, from its delta
	drawn: { number }, -- The remote rigs drawn as each frame ended
	steps: { number }, -- Simulation steps, the layers, in each frame's delta
	blocks: { number }, -- Relay blocks received in each frame's delta
	heap: { number }, -- Kilobytes of Luau heap as each frame began
	parts: Parts, -- With the split only, as are the three after it
	loads: { number }, -- Rigs._animate calls in each frame's delta, each a rig's first draw
	clones: { number }, -- Rigs._build calls in it, each a new rig
	switches: { number }, -- Locomotion switches in it, excluding overlay clips
	native: number, -- Microseconds a pass of the native loop at its median sample, 0 until timed
	interpreted: number, -- And of the interpreted loop
	pending: number, -- Seconds the layers and receives took since the last frame ended
	receiving: number, -- Seconds of that the receives took
	predicted: number, -- Seconds the owner's prediction took inside the frame running
	posing: number, -- Seconds Interpolate.pose took inside the frame running
	drawing: number, -- Seconds Rigs._draw and Rigs.frame took inside the frame running
	stepping: number, -- Layers since the last frame began
	blocking: number, -- Receives since the last frame began
	loading: number, -- Rigs._animate calls since the last frame began
	cloning: number, -- Rigs._build calls since then
	switching: number, -- Track switches since then
	restore: () -> (), -- Puts every wrapped member back as the window found it
}

return {}
