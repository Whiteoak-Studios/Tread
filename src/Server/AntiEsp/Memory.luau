--[[
    Verdict memory's switch, a dev bench's: it on or off, the occluders'
    changes it hears and is told of, and its counts since start
--]]

--!strict
--!native
local Store = require(script.Parent.Store)

-- Owned by verdict memory's switch: useMemory(true) connects each include instance's DescendantAdded,
-- DescendantRemoving and AncestryChanged to move the epoch on, and useMemory(false) disconnects every one, so
-- none is connected while memory is off
local Watching: { RBXScriptConnection } = {}

local Memory = {}

-- Moves the geometry epoch on, so verdict memory uses no answer or box found before it
local function shift()
	Store.epoch += 1
end

--[[
    Sets whether verdict memory runs, for a dev bench's before and after:
    a player pair's last answer kept while nothing its rays are aimed from
    has moved, no occluder joined or left the include list and no listed
    instance moved, and the box of the Block part that last blocked it
    tested first. An occluder changed in place, or terrain written, goes
    unseen but through occludersChanged, so it is no game's setting. On, it
    drops what it kept and listens to the list; off, it stops listening. It
    is refused before start
--]]

function Memory.useMemory(on: boolean)
	if not Store.started then
		error("AntiEsp.useMemory ran before AntiEsp.start", 2)
	elseif type(on) ~= "boolean" then
		error(`AntiEsp.useMemory takes true or false, not {on}`, 2)
	end

	-- The switch owns these: each goes in Watching, which useMemory(false) disconnects and empties
	if on and not Store.remembering then
		for _, instance: Instance in Store.include do
			table.insert(Watching, instance.DescendantAdded:Connect(shift))
			table.insert(Watching, instance.DescendantRemoving:Connect(shift))
			table.insert(Watching, instance.AncestryChanged:Connect(shift))
		end
	elseif not on then
		for _, connection: RBXScriptConnection in Watching do
			connection:Disconnect()
		end

		table.clear(Watching)
	end

	if on then
		shift()
	end

	Store.remembering = on
end

--[[
    Whether verdict memory runs, as AntiEsp.useMemory last set it
--]]

function Memory.memoryOn(): boolean
	return Store.remembering
end

--[[
    Tells verdict memory the occluders changed in place, one moved, resized
    or made unqueryable, or terrain written, which the include list's own
    events don't show, so it uses no answer or box it kept before
--]]

function Memory.occludersChanged()
	shift()
end

--[[
    The tests a kept answer settled and the rays a kept box blocked with no
    engine ray cast, each since start, changing nothing, so each dev bench
    reading them takes the difference between two of its own reads
--]]

function Memory.memory(): (number, number)
	return Store.keptTests, Store.boxRays
end

return Memory
