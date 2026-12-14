-- What a suggestion says when it is not written yet, so the ones that wait are told from the ones that are written.
-- One flight is enough to go by, as a flight is flown the same every time: a suggestion waits for what it can not tell, not for how many flights it has.

local held = {}

held.NO_ONWARD = "no flight from this taxi node went on past another" -- a speed of a taxi node that can be the speed of its paths
held.WORSE = "not sure about this one" -- it needs a look
held.SMALL = "too little on its own" -- it is written when a flight is further off without it
held.OWN = "its own path is further off with it on that flight" -- said with `WORSE`: the change is not what a flight that passes through flies
held.OTHER = "it is right about its own path there, path %d is what that flight is off for" -- said with `WORSE`: the change showed what it made up for

local MADE_UP_SHARE = 0.5 -- how much of what the paths of a flight are closer by the flight as a whole can be further off by

local WAITS = { held.WORSE, held.NO_ONWARD, held.SMALL }

-- If a suggestion is not written.
---@param text string The suggestion.
---@param after string The line after it, if that is not a suggestion of its own.
---@return boolean
function held.waits(text, after)
	for _, words in ipairs(WAITS) do
		if text:find(words, 1, true) or after:find(words, 1, true) then
			return true
		end
	end
	return false
end

-- The seconds a flight is further off by: neither its paths nor the flight as a whole are to end further off.
-- A flight whose paths are closer can be further off as a whole by half as much, as it was only close where its paths made up for each other.
-- Not by all of it: the paths of a flight can all be off the same way then, which is not closer.
---@param paths? number The seconds its paths are further off by in all, nothing where they were not seen.
---@param whole number The seconds the flight as a whole is further off by.
---@return number
function held.furtherOff(paths, whole)
	if not paths then
		return whole
	end
	return math.max(paths, whole + math.min(paths, 0) * MADE_UP_SHARE)
end

return held
