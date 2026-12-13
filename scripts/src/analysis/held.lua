-- What a suggestion says when it is not written yet, so the ones that wait are told from the ones that are written.

local held = {}

held.ONE_FLIGHT = "based on one flight" -- one flight is all there is to go by
held.NO_ONWARD = "no flight from this taxi node went on past another" -- a speed of a taxi node that can be the speed of its paths
held.WORSE = "not sure about this one" -- it needs a look

-- the ones that need more flights or a look, by what the suggestion or the line after it says
local UNSURE = { "not sure about point", held.WORSE }

-- the ones that are as good as one flight, which are written when asked for
local THIN = { held.ONE_FLIGHT, held.NO_ONWARD }

-- If a suggestion is not written.
---@param text string The suggestion.
---@param after string The line after it, if that is not a suggestion of its own.
---@param includeThin boolean If the ones that go by one flight are written.
---@return boolean
function held.waits(text, after, includeThin)
	for _, words in ipairs(UNSURE) do
		if text:find(words, 1, true) or after:find(words, 1, true) then
			return true
		end
	end
	for _, words in ipairs(THIN) do
		if not includeThin and (text:find(words, 1, true) or after:find(words, 1, true)) then
			return true
		end
	end
	return false
end

return held
