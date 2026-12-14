-- What a suggestion says when it is not written yet.
-- One flight is enough: a suggestion waits for what it can not tell, not for more flights.

local held = {}

held.NO_ONWARD = "no flight from this taxi node went on past another" -- a speed of a taxi node that can be the speed of its paths
held.WORSE = "not sure about this one" -- it needs a look
held.SMALL = "too little on its own" -- it is written when a flight is further off without it
held.OWN = "its own path is further off with it on that flight" -- said with `WORSE`: the change is not what a flight that passes through flies
held.OTHER = "it is right about its own path there, path %d is what that flight is off for" -- said with `WORSE`: the change showed what it made up for

local MADE_UP_SHARE = 0.5 -- share of what the paths of a flight are closer by that the flight as a whole can be further off by

local WAITS = { held.WORSE, held.NO_ONWARD, held.SMALL }

---@param text string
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

-- Seconds a flight is further off by: neither its paths nor the whole flight are to end further off.
-- With closer paths the whole may be further off by half as much, not all: the paths could all be off the same way.
---@param paths? number Seconds its paths are further off by in all, nil where they were not seen.
---@param whole number Seconds the flight as a whole is further off by.
---@return number
function held.furtherOff(paths, whole)
	if not paths then
		return whole
	end
	return math.max(paths, whole + math.min(paths, 0) * MADE_UP_SHARE)
end

return held
