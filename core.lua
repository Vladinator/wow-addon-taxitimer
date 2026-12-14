local addonName = ... ---@type string

local TTL = LibStub("TaxiTimerLib-1.0") ---@type TaxiTimerLib-1.0

local _issecretvalue = issecretvalue

---@secret-guard value is-secret
---@param value any
---@return boolean
local function issecretvalue(value)
	return _issecretvalue and _issecretvalue(value) and true or false
end

---@param frame Frame
---@param event WowEvent
local function RegisterFrameEvent(frame, event)
	if C_EventUtils.IsEventValid(event) then
		frame:RegisterEvent(event)
	end
end

---@param text string
local function print(text, ...)
	DEFAULT_CHAT_FRAME:AddMessage(format(text, ...), 1, 1, 0)
end

---@param value? number
---@param decimals number
---@return number
local function Round(value, decimals)
	if not value then
		return 0
	end
	local mult = 10 ^ decimals
	return floor(value * mult + 0.5) / mult
end

---@param node TaxiTimerLib-1.0_FlightCheckpoint|TaxiTimerLib-1.0_TaxiRouteNode|TaxiNodeInfo
---@return string
local function NodeName(node)
	return node.name or format("#%d", node.nodeID)
end

---@class SV
local SV do

	---@class TaxiTimerDBOptions
	---@field public debug boolean
	---@field public record boolean Keep every flight record for analysis.
	---@field public collect boolean Keep flights that differ from or are unknown to the estimate.
	---@field public mode VisualizationMode
	---@field public bar VisualizationBarPoint
	---@field public timer boolean
	---@field public timerPosition FramePoint
	---@field public timerOutline boolean
	---@field public destination boolean
	---@field public destinationPosition FramePoint
	---@field public destinationOutline boolean
	---@field public checkpoints boolean Taxi nodes shown along the bar.

	---@alias TaxiTimerDBFlights FlightRecord[]

	---@alias TaxiTimerDBGossipFlights GossipFlightRecord[]

	---@class TaxiTimerDB
	---@field public options TaxiTimerDBOptions
	---@field public flights TaxiTimerDBFlights
	---@field public gossipFlights TaxiTimerDBGossipFlights

	SV = {}

	---@type TaxiTimerDB
	local TaxiTimerDBDefaults = {
		options = {
			debug = false,
			record = false,
			collect = true,
			mode = "bar",
			bar = { "TOP", "TOP", 0, -110 },
			timer = true,
			timerPosition = "BOTTOMRIGHT",
			timerOutline = true,
			destination = true,
			destinationPosition = "BOTTOMLEFT",
			destinationOutline = true,
			checkpoints = true,
		},
		flights = {},
		gossipFlights = {},
	}

	---@generic T extends table
	---@param tbl T
	---@return T
	local function CopyTable(tbl)
		local copy = {} ---@type T[]
		for k, v in pairs(tbl) do
			if type(v) == "table" then
				copy[k] = CopyTable(v)
			else
				copy[k] = v
			end
		end
		return copy
	end

	-- called on addon load, before anything can use the SV
	function SV:Init()
		if type(TaxiTimerDB) ~= "table" then
			TaxiTimerDB = CopyTable(TaxiTimerDBDefaults)
		end
		for k, v in pairs(TaxiTimerDBDefaults) do
			if type(TaxiTimerDB[k]) ~= "table" then
				TaxiTimerDB[k] = CopyTable(v)
			end
		end
		local options = TaxiTimerDB.options
		setmetatable(options, { __index = TaxiTimerDBDefaults.options })
		-- upgrade the old "details" mode to "bar" with checkpoints
		if rawget(options, "mode") == "details" then
			options.mode = "bar"
			options.checkpoints = true
		end
	end

	---@generic T extends keyof TaxiTimerDB
	---@param key T
	---@return TaxiTimerDB[T]
	function SV:Get(key)
		return TaxiTimerDB[key]
	end

	---@return TaxiTimerDBOptions
	function SV:GetOptions()
		return self:Get("options")
	end

	---@generic T extends keyof TaxiTimerDBOptions
	---@param key T
	---@return TaxiTimerDBOptions[T]
	function SV:GetDefaultOption(key)
		return TaxiTimerDBDefaults.options[key]
	end

	---@param flight FlightRecord
	function SV:AddFlight(flight)
		local flights = self:Get("flights")
		flights[#flights + 1] = flight
	end

	---@param entry GossipFlightRecord
	---@param maxEntries number
	function SV:AddGossipFlight(entry, maxEntries)
		local entries = self:Get("gossipFlights")
		entries[#entries + 1] = entry
		while #entries > maxEntries do
			table.remove(entries, 1)
		end
	end

	---@return number flights
	---@return number gossipFlights
	function SV:CountRecords()
		return #self:Get("flights"), #self:Get("gossipFlights")
	end

	---@return number flightsRemoved
	---@return number gossipFlightsRemoved
	function SV:WipeRecords()
		local flightsRemoved, gossipFlightsRemoved = self:CountRecords()
		table.wipe(TaxiTimerDB.flights)
		table.wipe(TaxiTimerDB.gossipFlights)
		return flightsRemoved, gossipFlightsRemoved
	end

	---@param maxFlights number
	function SV:TrimFlights(maxFlights)
		local flights = self:Get("flights")
		while #flights > maxFlights do
			table.remove(flights, 1)
		end
	end

	---@generic T extends keyof TaxiTimerDBOptions
	---@param key T
	---@return TaxiTimerDBOptions[T]
	function SV:GetOption(key)
		return self:Get("options")[key]
	end

	---@generic T extends keyof TaxiTimerDBOptions
	---@param key T
	---@param value TaxiTimerDBOptions[T]
	function SV:SetOption(key, value)
		local options = self:Get("options")
		options[key] = value
	end

end

---@param info TaxiTimerLib-1.0_FlightInfo
---@param addDestinationName? boolean
local function AddFlightTooltipLines(info, addDestinationName)
	if addDestinationName then
		GameTooltip:AddLine(NodeName(info.nodes[#info.nodes]), 1, 1, 1, false)
	end
	if SV:GetOption("debug") then
		GameTooltip:AddLine(" ")
		local count = 0
		for i = 1, #info.nodes do
			local node = info.nodes[i]
			if not TTL.IsTransitNode(node.nodeID) then
				count = count + 1
				GameTooltip:AddLine(format("%d. %s", count, NodeName(node)), 0.8, 0.8, 0.8, false)
			end
		end
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine(format("Number of nodes: %d", count), 0.8, 0.8, 0.8, false)
		GameTooltip:AddLine(format("Number of points: %d", #info.points), 0.8, 0.8, 0.8, false)
		GameTooltip:AddLine(format("Speed: ~ %.1f", info.speed), 0.8, 0.8, 0.8, false)
		GameTooltip:AddLine(format("Distance: ~ %.1f yards", info.distance), 0.8, 0.8, 0.8, false)
		if info.delay > 0 then
			GameTooltip:AddLine(format("Stops: %d seconds %s", info.delay, info.delayIncluded and "" or "(not included)"), 0.8, 0.8, 0.8, false)
		end
		GameTooltip:AddLine(format("Recording: %s", SV:GetOption("record") and "Yes" or "No"), 0.8, 0.8, 0.8, false)
		GameTooltip:AddLine(" ")
	end
	GameTooltip:AddLine(format("~ %s flight time", TTL.GameAPI.FormatDuration(info.duration, true)), 1, 1, 1, false)
end

---@class Visualization
local Visualization do

	---@alias VisualizationMode "off"|"stopwatch"|"bar"

	---@alias VisualizationBarPoint { [1]: FramePoint, [2]: FramePoint, [3]: number, [4]: number }

	local BAR_FULL_SOUND = 12889 -- when you fill the flight bar

	local BAR_WIDTH = 280
	local BAR_HEIGHT = 13
	local BAR_TEXTURE = "Interface\\TargetingFrame\\UI-StatusBar"
	local WHITE_TEXTURE = "Interface\\Buttons\\WHITE8X8"

	-- the colors of the bar, as red, green, blue and alpha
	local FILL_COLOR = { 1, 0.78, 0.1, 1 } -- flown part, plain skin
	local DONE_COLOR = { 0.35, 0.85, 0.4, 1 } -- flown up to the last passed taxi node, plain skin and text
	local DONE_TINT = { 0.55, 1, 0.65 } -- the same as a texture tint

	-- Atlases of the game's casting bar; clients lacking any use the plain skin.
	local ATLAS = {
		background = "ui-castingbar-background",
		border = "ui-castingbar-frame",
		fill = "ui-castingbar-filling-standard",
		done = "ui-castingbar-full-standard", -- finished cast: the flown stretches
		spark = "ui-castingbar-pip", -- the edge of the fill
		sparkGlow = "cast_standard_pipglow", -- trails behind the spark
		barMask = "cast_standard_barmask", -- clips the spark glow
		pip = "UI-HUD-ExperienceBar-Frame-Pip", -- rested-xp notch: taxi nodes and the clock
		pipHighlight = "UI-HUD-ExperienceBar-Frame-Pip-Mouseover", -- the same when hovered
		pipFlare = "cast-empowered-pipflare", -- stage reached: a taxi node is passed
		flash = "ui-castingbar-full-glow-standard", -- cast finished: we land
	}

	local FLASH_SECONDS = 0.4 -- seconds the bar stays after landing, for the flash

	---@return boolean
	local function HasAtlases()
		local info = C_Texture and C_Texture.GetAtlasInfo
		if not info then
			return false
		end
		local missing = {} ---@type string[]
		for _, name in pairs(ATLAS) do
			if not info(name) then
				missing[#missing + 1] = name
			end
		end
		if #missing > 0 then
			if SV:GetOption("debug") then
				print("%s is using legacy bar because of missing atlas: |cffFFFFFF%s|r.", addonName, table.concat(missing, "|r, |cffFFFFFF"))
			end
			return false
		end
		return true
	end

	-- What differs between the atlas look and the plain one.
	---@class VisualizationSkin
	---@field Background fun(frame: Frame)
	---@field Fill fun(fill: StatusBar)
	---@field Overlay fun(frame: Frame, fill: StatusBar, overlay: Frame): Texture?, Texture?, Texture?, AnimationGroup? Spark, glow, flash and its animation (nil where the skin has none).
	---@field Done fun(fill: StatusBar): Texture Flown up to the last passed taxi node.
	---@field Pip fun(texture: Texture) The mark of a taxi node, the clock or the stop.
	---@field NotchExtras fun(notch: VisualizationNotch) The highlight when hovered and the flare when passed.

	---@type VisualizationSkin
	local AtlasSkin = {
		Background = function(frame)
			local background = frame:CreateTexture(nil, "BACKGROUND")
			background:SetAtlas(ATLAS.background)
			background:SetPoint("TOPLEFT", -1, 1)
			background:SetPoint("BOTTOMRIGHT", 1, -1)
		end,
		Fill = function(fill)
			fill:SetStatusBarTexture(ATLAS.fill)
		end,
		Overlay = function(frame, fill, overlay)
			local border = overlay:CreateTexture(nil, "ARTWORK")
			border:SetAtlas(ATLAS.border)
			border:SetPoint("TOPLEFT", -2, 2)
			border:SetPoint("BOTTOMRIGHT", 2, -2)

			-- clips the spark glow at the ends of the bar
			local clip = CreateFrame("Frame", nil, frame)
			clip:SetAllPoints()
			clip:SetClipsChildren(true)
			clip:SetFrameLevel(fill:GetFrameLevel() + 1)
			local sparkFrame = CreateFrame("Frame", nil, clip)
			sparkFrame:SetAllPoints()

			local sparkGlow = sparkFrame:CreateTexture(nil, "OVERLAY", nil, 1)
			sparkGlow:SetAtlas(ATLAS.sparkGlow)
			sparkGlow:SetBlendMode("ADD")
			sparkGlow:SetSize(37, 12)

			-- mask the glow to the bar shape, like the casting bar's `BorderMask`
			local maskInfo = C_Texture.GetAtlasInfo(ATLAS.barMask)
			if maskInfo and maskInfo.file then
				local mask = sparkFrame:CreateMaskTexture()
				mask:SetTexture(maskInfo.file, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
				mask:SetTexCoord(maskInfo.leftTexCoord, maskInfo.rightTexCoord, maskInfo.topTexCoord, maskInfo.bottomTexCoord)
				mask:SetPoint("TOPLEFT", fill, "TOPLEFT")
				mask:SetPoint("BOTTOMRIGHT", fill, "BOTTOMRIGHT")
				sparkGlow:AddMaskTexture(mask)
			end

			local spark = sparkFrame:CreateTexture(nil, "OVERLAY", nil, 2)
			spark:SetAtlas(ATLAS.spark)
			spark:SetSize(8, 20)

			sparkGlow:SetPoint("RIGHT", spark, "LEFT", 2, 0)

			local flash = overlay:CreateTexture(nil, "OVERLAY")
			flash:SetAtlas(ATLAS.flash)
			flash:SetBlendMode("ADD")
			flash:SetPoint("TOPLEFT", -1, 1)
			flash:SetPoint("BOTTOMRIGHT", 1, -1)
			flash:SetAlpha(0)
			local flashAnim = flash:CreateAnimationGroup()
			flashAnim:SetToFinalAlpha(true)
			local fadeIn = flashAnim:CreateAnimation("Alpha")
			fadeIn:SetFromAlpha(0)
			fadeIn:SetToAlpha(1)
			fadeIn:SetDuration(0.15)
			fadeIn:SetOrder(1)
			local fadeOut = flashAnim:CreateAnimation("Alpha")
			fadeOut:SetFromAlpha(1)
			fadeOut:SetToAlpha(0)
			fadeOut:SetDuration(FLASH_SECONDS - 0.15)
			fadeOut:SetOrder(2)

			return spark, sparkGlow, flash, flashAnim
		end,
		Done = function(fill)
			local done = fill:CreateTexture(nil, "ARTWORK", nil, 1)
			done:SetAtlas(ATLAS.done)
			done:SetDesaturated(true)
			done:SetVertexColor(DONE_TINT[1], DONE_TINT[2], DONE_TINT[3])
			return done
		end,
		Pip = function(texture)
			texture:SetAtlas(ATLAS.pip, true)
		end,
		NotchExtras = function(notch)
			notch.highlight = notch:CreateTexture(nil, "OVERLAY", nil, 1)
			notch.highlight:SetAtlas(ATLAS.pipHighlight, true)
			notch.highlight:SetBlendMode("ADD")
			notch.highlight:SetPoint("CENTER")
			notch.highlight:Hide()
			notch.flare = notch:CreateTexture(nil, "OVERLAY", nil, 2)
			notch.flare:SetAtlas(ATLAS.pipFlare, true)
			notch.flare:SetScale(0.5)
			notch.flare:SetBlendMode("ADD")
			notch.flare:SetPoint("CENTER")
			notch.flare:SetAlpha(0)
			notch.flareAnim = notch.flare:CreateAnimationGroup()
			notch.flareAnim:SetToFinalAlpha(true)
			local up = notch.flareAnim:CreateAnimation("Alpha")
			up:SetFromAlpha(0.1)
			up:SetToAlpha(1)
			up:SetDuration(0.1)
			up:SetOrder(1)
			local down = notch.flareAnim:CreateAnimation("Alpha")
			down:SetFromAlpha(1)
			down:SetToAlpha(0)
			down:SetDuration(0.25)
			down:SetOrder(2)
		end,
	}

	---@type VisualizationSkin
	local PlainSkin = {
		Background = function(frame)
			local background = frame:CreateTexture(nil, "BACKGROUND")
			background:SetAllPoints()
			background:SetTexture(WHITE_TEXTURE)
			background:SetVertexColor(0, 0, 0, 0.6)
		end,
		Fill = function(fill)
			fill:SetStatusBarTexture(BAR_TEXTURE)
			fill:SetStatusBarColor(FILL_COLOR[1], FILL_COLOR[2], FILL_COLOR[3], FILL_COLOR[4])
		end,
		Overlay = function()
			return nil, nil, nil, nil -- no border, spark or flash
		end,
		Done = function(fill)
			local done = fill:CreateTexture(nil, "ARTWORK", nil, 1)
			done:SetTexture(BAR_TEXTURE)
			done:SetVertexColor(DONE_COLOR[1], DONE_COLOR[2], DONE_COLOR[3], DONE_COLOR[4])
			return done
		end,
		Pip = function(texture)
			texture:SetTexture(WHITE_TEXTURE)
			texture:SetSize(2, BAR_HEIGHT)
		end,
		NotchExtras = function(notch)
			notch.line:SetVertexColor(1, 1, 1, 0.9)
		end,
	}

	local skin = PlainSkin ---@type VisualizationSkin

	---@type table<VisualizationMode, boolean>
	local MODES = {
		off = true,
		stopwatch = true, -- default UI stopwatch
		bar = true,
	}

	--
	-- MARK: Flight progress
	--

	local TAKEOFF_LAG = 0.25 -- seconds; takeoff is seen on a GPS tick, half a tick (0.5 s) late on average
	local RUN_ON = 0.75 -- seconds the bar runs on between position updates
	local RUN_ON_FIRST = 1.5 -- the same before the first position (two GPS ticks)
	local STOP_GRACE = 3 -- seconds past the stop before it counts as missed (simulation error)

	-- Where we are in the current flight. No widgets or game calls: runs offline.
	---@class VisualizationProgress
	---@field public flight? TaxiTimerLib-1.0_FlightInfo
	---@field public checkpoints? TaxiTimerLib-1.0_FlightCheckpoint[]
	---@field public startTime? number When the flight began.
	---@field public positioned boolean After the first two GPS ticks.
	---@field public elapsed number Seconds flown per the simulation.
	---@field public elapsedAt number When `elapsed` was set.
	---@field public shown number Seconds the bar is filled to.
	---@field public endTime? number When the time left runs out.
	---@field public stopAt? number Flight seconds at which a requested stop lands.
	---@field public stopIndex? number The checkpoint it lands at.
	local Progress = {}
	Progress.__index = Progress

	---@type VisualizationProgress
	local progress = setmetatable({ positioned = false, elapsed = 0, elapsedAt = 0, shown = 0 }, Progress)

	---@param info TaxiTimerLib-1.0_FlightInfo
	function Progress:Start(info)
		self.flight, self.checkpoints = info, nil
		self.stopAt, self.stopIndex = nil, nil
		self.endTime, self.startTime = nil, nil
		self.elapsed, self.elapsedAt, self.shown, self.positioned = 0, 0, 0, false
	end

	-- A loading screen held the flight: shift what was set before it.
	---@param since number
	---@param seconds number
	function Progress:Shift(since, seconds)
		if self.startTime and self.startTime <= since then
			self.startTime = self.startTime + seconds
		end
		if self.elapsedAt <= since then
			self.elapsedAt = self.elapsedAt + seconds
			if self.endTime then
				self.endTime = self.endTime + seconds
			end
		end
	end

	function Progress:End()
		self.flight, self.checkpoints, self.endTime, self.startTime = nil, nil, nil, nil
	end

	---@param now number
	function Progress:Takeoff(now)
		if not self.flight or self.startTime then
			return
		end
		now = now - TAKEOFF_LAG
		self.startTime, self.elapsedAt = now, now
	end

	-- `seconds` left per the simulation.
	---@param seconds number
	---@param now number
	---@param trackEnd boolean False when the stopwatch has the time.
	function Progress:SetPosition(seconds, now, trackEnd)
		local info = self.flight
		if not info then
			return
		end
		self.positioned = true
		self.elapsed = min(max(info.duration - seconds, 0), info.duration)
		self.elapsedAt = now
		if trackEnd then
			self.endTime = now + seconds
		end
	end

	-- Only the first is used: `SetPosition` keeps it up to date.
	---@param seconds number
	---@param now number
	function Progress:SetEndTime(seconds, now)
		if not self.endTime then
			self.endTime = now + seconds
		end
	end

	---@param now number
	---@return number seconds
	function Progress:TimeLeftOfEnd(now)
		return self.endTime and max(self.endTime - now, 0) or 0
	end

	-- The route's taxi nodes, without the ones only passed.
	---@return TaxiTimerLib-1.0_FlightCheckpoint[]
	function Progress:GetCheckpoints()
		if not self.checkpoints and self.flight then
			local checkpoints = {} ---@type TaxiTimerLib-1.0_FlightCheckpoint[]
			local all = TTL.GetFlightCheckpoints(self.flight)
			for i = 1, #all do
				if not all[i].transit then
					checkpoints[#checkpoints + 1] = all[i]
				end
			end
			self.checkpoints = checkpoints
		end
		return self.checkpoints or {}
	end

	-- Seconds flown now: runs on from the last known position.
	---@param now number
	---@return number
	function Progress:Elapsed(now)
		if not self.flight or not self.startTime then
			return self.elapsed
		end
		return min(self.elapsed + min(now - self.elapsedAt, self.positioned and RUN_ON or RUN_ON_FIRST), self.flight.duration)
	end

	-- Seconds by the clock, nil before takeoff.
	---@param now number
	---@return number?
	function Progress:Clock(now)
		if self.startTime then
			return now - self.startTime
		end
	end

	-- Moves what is shown up to where we are, never back unless well ahead.
	-- `missed`: flying well past the stop; the game lands at the next taxi node instead.
	---@param now number
	---@return number shown
	---@return boolean missed
	function Progress:Advance(now)
		local target = self.startTime and self:Elapsed(now) or 0
		local missed = false
		if self.stopAt then
			if self.positioned and self.elapsed + (now - self.elapsedAt) > self.stopAt + STOP_GRACE then
				local nextIndex = self.stopIndex and self.stopIndex + 1
				self.stopAt, self.stopIndex = nil, nil
				if nextIndex and self.checkpoints and nextIndex < #self.checkpoints then
					self:SetStop(nextIndex)
				end
				missed = true
			else
				target = min(target, self.stopAt) -- the flight ends there
			end
		end
		if target >= self.shown or self.shown - target > 1 then
			self.shown = target -- when a little ahead, wait
		end
		return self.shown, missed
	end

	-- Before the first position, counted from where the bar has run to.
	---@param now number
	---@return number seconds
	function Progress:SecondsLeft(now)
		if self.stopAt then
			return max(self.stopAt - self.shown, 0)
		end
		if self.endTime then
			return max(self.endTime - now, 0)
		end
		return max((self.flight and self.flight.duration or 0) - self.shown, 0)
	end

	-- The next taxi node, unless it is the last.
	---@return number? index
	function Progress:NextStop()
		local checkpoints = self.checkpoints
		if not self.flight or not checkpoints or self.stopAt then
			return
		end
		for i = 2, #checkpoints - 1 do
			if checkpoints[i].time > self.shown then
				return i
			end
		end
	end

	---@param index number
	function Progress:SetStop(index)
		local checkpoint = self.checkpoints and self.checkpoints[index]
		if checkpoint then
			-- landTime is later than the notch where the flight cuts the corner
			self.stopAt, self.stopIndex = checkpoint.landTime, index
		end
	end

	function Progress:ClearStop()
		self.stopAt, self.stopIndex = nil, nil
	end

	-- Fraction of the bar flown at landing.
	---@return number
	function Progress:Landed()
		return self.stopAt and self.flight and self.stopAt / self.flight.duration or 1
	end

	---@param checkpoint TaxiTimerLib-1.0_FlightCheckpoint
	---@return boolean
	function Progress:HasPassed(checkpoint)
		return self.elapsed >= checkpoint.time
	end

	-- Time of the last taxi node passed, not counting the start.
	---@return number seconds
	function Progress:Passed()
		local passed = 0
		local checkpoints = self.checkpoints or {}
		for i = 2, #checkpoints do
			if self.elapsed >= checkpoints[i].time then
				passed = checkpoints[i].time
			end
		end
		return passed
	end

	--
	-- MARK: Widgets
	--

	local STOP_COLOR = { 1, 0.82, 0 } -- yellow of the stop text in tooltips
	local INTERPOLATION = Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.ExponentialEaseOut -- nil on clients without it

	local activeMode ---@type VisualizationMode? Of the current or last flight.
	local example ---@type number? When the example was shown.
	local exampleLeft = 0 -- to tell when the example restarts
	local editing = false -- Edit Mode is open

	Visualization = {}

	function Visualization:GetSavedMode()
		local mode = SV:GetOption("mode")
		return mode and MODES[mode] and mode or "stopwatch"
	end

	-- `bar:Create` makes all of it at once: with `bar.frame` the rest exists, only spark and flash are optional.
	---@class VisualizationBar
	---@field public frame? VisualizationFrame
	---@field public fill StatusBar
	---@field public label FontString
	---@field public delta FontString Debug: seconds off the simulation, beside the bar.
	---@field public destination FontString
	---@field public isOff boolean If the delta is shown, with hysteresis.
	---@field public clockNotch VisualizationNotch Debug only.
	---@field public spark? Texture Atlas skin only.
	---@field public sparkGlow? Texture
	---@field public flash? Texture Atlas skin only.
	---@field public flashAnim? AnimationGroup
	---@field public flashToken number Invalidates a pending hide after the flash.
	---@field public done Texture Flown up to the last passed taxi node.
	---@field public cut Texture The unflown rest after a requested stop.
	---@field public stopMarker VisualizationNotch Where a requested stop lands.
	---@field public notches VisualizationNotch[]
	---@field public hovered? VisualizationNotch The notch the tooltip is shown for.
	---@field public hoveredAt number `GetTime()` when the tooltip was made.
	local bar = { isOff = false, flashToken = 0, notches = {}, hoveredAt = 0 }

	-- Rounded up: no 00:00 during the last second.
	---@param seconds number
	---@return string
	local function TimeLeftText(seconds)
		return TTL.GameAPI.FormatDuration(ceil(seconds), true)
	end

	-- Seconds by the clock, only when debugging.
	---@return number?
	local function ClockSeconds()
		if SV:GetOption("debug") then
			return progress:Clock(GetTime())
		end
	end

	--
	-- MARK: Moving the bar
	--

	local SNAP_CENTER = 15 -- pixels from the screen middle (per axis) where the bar snaps to it
	local SNAP_STEP = 10 -- pixels per step elsewhere

	-- Shift-drag moves the bar from its frame or any notch. Without shift they only take hover, clicks pass through.
	---@class VisualizationMover
	---@field public target? Frame What moves.
	---@field public regions Frame[] What it can be dragged from.
	---@field public clickable boolean Only while shift is held.
	---@field public drag? { cursorX: number, cursorY: number, x: number, y: number } Cursor and bar offset from the screen middle at drag start.
	local mover = { regions = {}, clickable = false }

	---@param value number Offset from the screen middle on one axis.
	---@return number
	local function Snap(value)
		if abs(value) < SNAP_CENTER then
			return 0
		end
		return floor(value / SNAP_STEP + 0.5) * SNAP_STEP
	end

	-- Cursor position in UI units.
	local function GetCursor()
		local x, y = GetCursorPosition()
		local scale = UIParent:GetEffectiveScale()
		return x / scale, y / scale
	end

	-- Hover always, clicks only with shift.
	---@param region Frame
	function mover:Apply(region)
		region:SetMouseMotionEnabled(true)
		region:SetMouseClickEnabled(self.clickable)
	end

	---@param region Frame
	function mover:Enable(region)
		region:EnableMouse(true)
		self:Apply(region)
	end

	---@param region Frame
	function mover:Attach(region)
		self.regions[#self.regions + 1] = region
		region:RegisterForDrag("LeftButton")
		region:SetScript("OnDragStart", function() self:Start() end)
		region:SetScript("OnDragStop", function() self:Stop() end)
		self:Enable(region) -- last: setting up the drag can turn clicks back on
	end

	function mover:Start()
		local target = self.target
		if not target or not IsShiftKeyDown() then
			return
		end
		local centerX, centerY = target:GetCenter()
		local parentX, parentY = UIParent:GetCenter()
		local cursorX, cursorY = GetCursor()
		self.drag = { cursorX = cursorX, cursorY = cursorY, x = centerX - parentX, y = centerY - parentY }
	end

	function mover:Follow()
		local drag, target = self.drag, self.target
		if not drag or not target then
			return
		end
		local cursorX, cursorY = GetCursor()
		local x = Snap(drag.x + cursorX - drag.cursorX)
		local y = Snap(drag.y + cursorY - drag.cursorY)
		target:ClearAllPoints()
		target:SetPoint("CENTER", UIParent, "CENTER", x, y)
	end

	function mover:Stop()
		local target = self.target
		if not self.drag or not target then
			return
		end
		self:Follow()
		self.drag = nil
		local point, _, relativePoint, x, y = target:GetPoint()
		SV:SetOption("bar", { point, relativePoint, x, y })
	end

	function mover:Update()
		local shift = IsShiftKeyDown() or self.drag ~= nil
		if shift ~= self.clickable then
			self.clickable = shift
			for _, region in ipairs(self.regions) do
				self:Apply(region)
			end
		end
		self:Follow()
	end

	--
	-- MARK: Notches
	--

	-- A mark on the bar for a taxi node or the clock.
	---@class VisualizationNotch : Frame
	---@field public track StatusBar
	---@field public tooltip fun(self: VisualizationNotch)
	---@field public checkpoint TaxiTimerLib-1.0_FlightCheckpoint
	---@field public number number Place of the taxi node in the route.
	---@field public passed boolean So the flare plays once.
	---@field public line Texture
	---@field public highlight? Texture
	---@field public flare? Texture
	---@field public flareAnim? AnimationGroup
	local Notch = {}

	-- `x` pixels from the start of the bar.
	---@param x number
	function Notch:Place(x)
		self:ClearAllPoints()
		self:SetPoint("CENTER", self.track, "LEFT", x, 0)
	end

	-- Dimmed: a taxi node we will not reach.
	---@param dimmed boolean
	function Notch:Dim(dimmed)
		self.line:SetAlpha(dimmed and 0.3 or 1)
	end

	function Notch:Flare()
		if self.flareAnim then
			self.flareAnim:Stop()
			self.flareAnim:Play()
		end
	end

	---@param checkpoint TaxiTimerLib-1.0_FlightCheckpoint
	---@param number number
	---@param numCheckpoints number
	---@param passed boolean Only later passes flare.
	function Notch:SetCheckpoint(checkpoint, number, numCheckpoints, passed)
		self.checkpoint, self.number, self.passed = checkpoint, number, passed
		self.line:SetShown(number > 1 and number < numCheckpoints) -- the ends only have the tooltip
	end

	---@param elapsed number Flight seconds flown.
	function Notch:Pass(elapsed)
		if self.checkpoint and not self.passed and self:IsShown() and elapsed >= self.checkpoint.time then
			self.passed = true
			self:Flare()
		end
	end

	function Notch:Enter()
		bar.hovered, bar.hoveredAt = self, GetTime()
		if self.highlight and self.line:IsShown() then
			self.highlight:Show()
		end
		self.tooltip(self)
	end

	function Notch:Leave()
		if self.highlight then
			self.highlight:Hide()
		end
		bar.hovered = nil
		GameTooltip:Hide()
	end

	---@param self VisualizationNotch
	local function NotchTooltip(self)
		local checkpoints = progress.checkpoints
		if not progress.flight or not checkpoints then
			return
		end
		local checkpoint = self.checkpoint
		local flown = progress:Elapsed(GetTime())
		local stopIndex = progress.stopIndex
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine(NodeName(checkpoint), 1, 1, 1)
		if self.number ~= 1 then
			if stopIndex and self.number > stopIndex then
				GameTooltip:AddLine("Landing before reaching this location.", 0.8, 0.8, 0.8)
			elseif flown < checkpoint.time then
				GameTooltip:AddLine(format("Reached in %s", TimeLeftText(checkpoint.time - flown)), 0.8, 0.8, 0.8)
				-- only offered until a stop is asked for
				if not stopIndex and TaxiRequestEarlyLanding and self.number < #checkpoints and (self.number == 2 or checkpoints[self.number - 1].time <= flown) then
					GameTooltip:AddLine("Request Stop: land at this Flight Master.", STOP_COLOR[1], STOP_COLOR[2], STOP_COLOR[3])
				end
			end
		end
		GameTooltip:Show()
	end

	-- Tooltip of where a requested stop lands.
	---@param self VisualizationNotch
	local function StopTooltip(self)
		local checkpoint = self.checkpoint
		if not progress.flight or not checkpoint then
			return
		end
		local flown = progress:Elapsed(GetTime())
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine(NodeName(checkpoint), 1, 1, 1)
		local landsAt = progress.stopAt or checkpoint.landTime
		if flown < landsAt then
			GameTooltip:AddLine(format("Reached in %s", TimeLeftText(landsAt - flown)), 0.8, 0.8, 0.8)
		end
		GameTooltip:AddLine("Stop requested: landing at this Flight Master.", STOP_COLOR[1], STOP_COLOR[2], STOP_COLOR[3])
		GameTooltip:Show()
	end

	---@param self VisualizationNotch
	local function ClockTooltip(self)
		local flown = progress:Clock(GetTime())
		if not flown then
			return
		end
		local behind = flown - progress.elapsed
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine("Clock", 1, 0.25, 0.25)
		GameTooltip:AddLine(format("%s flown, the simulation says %s", TTL.GameAPI.FormatDuration(floor(flown), true), TTL.GameAPI.FormatDuration(floor(progress.elapsed), true)), 0.8, 0.8, 0.8)
		GameTooltip:AddLine(format("%.1f sec %s the simulation", abs(behind), behind >= 0 and "behind" or "ahead of"), 1, 1, 1)
		GameTooltip:Show()
	end

	--
	-- MARK: The bar
	--

	local TEXT_FONT = "SystemFont_Shadow_Med2"
	local TEXT_FONT_OUTLINE = "SystemFont_Outline_Med2"

	-- `parent` is passed: `bar.frame` is not set yet while the bar is created.
	---@param parent Frame
	---@param tooltip fun(self: VisualizationNotch)
	---@param level number
	---@return VisualizationNotch
	function bar:CreateNotch(parent, tooltip, level)
		local notch = CreateFrame("Frame", nil, parent)
		---@cast notch VisualizationNotch
		for name, method in pairs(Notch) do
			notch[name] = method
		end
		notch.track, notch.tooltip = self.fill, tooltip
		notch:SetSize(10, BAR_HEIGHT + 1)
		notch:SetFrameLevel(level)

		local line = notch:CreateTexture(nil, "OVERLAY")
		notch.line = line
		skin.Pip(line)
		line:SetPoint("CENTER")
		skin.NotchExtras(notch)

		notch:SetScript("OnEnter", notch.Enter)
		notch:SetScript("OnLeave", notch.Leave)
		mover:Attach(notch)
		notch:Hide()
		return notch
	end

	---@return VisualizationFrame
	function bar:Create()
		if self.frame then
			return self.frame
		end
		local f = CreateFrame("Frame", format("%sFrame", addonName), UIParent) ---@class VisualizationFrame : Frame
		f:SetSize(BAR_WIDTH, BAR_HEIGHT)
		f:SetFrameStrata("MEDIUM")
		f:SetClampedToScreen(true)
		mover.target = f
		mover:Attach(f)

		skin = HasAtlases() and AtlasSkin or PlainSkin

		skin.Background(f)

		self.fill = CreateFrame("StatusBar", nil, f)
		self.fill:SetAllPoints()
		self.fill:SetMinMaxValues(0, 1)
		self.fill:SetValue(0)
		skin.Fill(self.fill)

		local overlay = CreateFrame("Frame", nil, f)
		overlay:SetAllPoints()
		overlay:SetFrameLevel(self.fill:GetFrameLevel() + 2)

		self.spark, self.sparkGlow, self.flash, self.flashAnim = skin.Overlay(f, self.fill, overlay)

		-- above everything else: a passing notch must not cover the time
		local text = CreateFrame("Frame", nil, f)
		text:SetAllPoints()
		text:SetFrameLevel(f:GetFrameLevel() + 20)
		self.label = text:CreateFontString(nil, "OVERLAY", TEXT_FONT)
		self.label:SetTextColor(1, 1, 1)

		self.delta = f:CreateFontString(nil, "OVERLAY", TEXT_FONT)
		self.delta:SetPoint("LEFT", f, "RIGHT", 6, 0)
		self.delta:SetTextColor(1, 0.25, 0.25)

		self.destination = text:CreateFontString(nil, "OVERLAY", TEXT_FONT)
		self.destination:SetTextColor(1, 1, 1)
		self.destination:SetWordWrap(false) -- a name that does not fit is cut short

		-- debug: where the clock alone says we are
		self.clockNotch = self:CreateNotch(f, ClockTooltip, overlay:GetFrameLevel() + 6)

		-- a requested stop dims the rest of the bar and marks where we land
		self.cut = overlay:CreateTexture(nil, "ARTWORK", nil, -1)
		self.cut:SetTexture(WHITE_TEXTURE)
		self.cut:SetVertexColor(0, 0, 0, 0.6)
		self.cut:Hide()
		self.stopMarker = self:CreateNotch(f, StopTooltip, overlay:GetFrameLevel() + 6)
		self.stopMarker.line:SetVertexColor(STOP_COLOR[1], STOP_COLOR[2], STOP_COLOR[3], 1)

		-- flown up to the last passed taxi node, cut off like the experience bar's prediction
		self.done = skin.Done(self.fill)
		self.done:SetPoint("TOPLEFT", self.fill, "TOPLEFT")
		self.done:SetPoint("BOTTOMLEFT", self.fill, "BOTTOMLEFT")
		self.done:Hide()

		f:SetScript("OnUpdate", function()
			mover:Update()
			Visualization:Refresh()
		end)

		local saved = SV:GetOption("bar")
		f:ClearAllPoints()
		f:SetPoint(saved[1], UIParent, saved[2], saved[3], saved[4])
		self:PlaceTexts(f)
		f:Hide()

		self.frame = f
		return f
	end

	-- Pixels along the bar for flight seconds.
	---@param seconds number
	---@return number
	function bar:X(seconds)
		local info = progress.flight
		if not info then
			return 0
		end
		return min(max(seconds / info.duration, 0), 1) * self.fill:GetWidth()
	end

	-- At once: easing would slide down from where the last flight ended.
	function bar:Empty()
		self.fill:SetValue(0)
		if self.fill.SetToTargetValue then
			self.fill:SetToTargetValue()
		end
	end

	function bar:Hide()
		if not self.frame then
			return
		end
		self.frame:Hide()
		self:Empty()
	end

	-- Clears what the last flight left; with `notches`, puts one at each taxi node.
	---@param frame VisualizationFrame
	---@param checkpoints TaxiTimerLib-1.0_FlightCheckpoint[]
	---@param notches boolean
	function bar:Layout(frame, checkpoints, notches)
		self.flashToken = self.flashToken + 1
		if self.flash and self.flashAnim then
			self.flashAnim:Stop()
			self.flash:SetAlpha(0)
		end
		if self.spark and self.sparkGlow then
			self.spark:Show()
			self.sparkGlow:Show()
		end

		self.done:Hide()
		self:ClearStopMarks()

		for _, notch in ipairs(self.notches) do
			notch:Hide()
		end

		if notches then
			local numCheckpoints = #checkpoints
			for i = 1, numCheckpoints do
				local notch = self.notches[i]
				if not notch then
					notch = self:CreateNotch(frame, NotchTooltip, frame:GetFrameLevel() + 5)
					self.notches[i] = notch
				end
				notch:SetCheckpoint(checkpoints[i], i, numCheckpoints, progress:HasPassed(checkpoints[i]))
				mover:Enable(notch)
				notch:Place(self:X(checkpoints[i].time))
				notch:SetFrameLevel(frame:GetFrameLevel() + 5)
				notch:Show()
			end
		end
	end

	-- Dims the bar and the notches after the stop, and marks where we land.
	---@param seconds number Flight seconds at landing.
	---@param index number The checkpoint we land at.
	function bar:MarkStop(seconds, index)
		local x = self:X(seconds)
		self.cut:ClearAllPoints()
		self.cut:SetPoint("TOPLEFT", self.fill, "TOPLEFT", x, 0)
		self.cut:SetPoint("BOTTOMRIGHT", self.fill, "BOTTOMRIGHT")
		self.cut:Show()
		local marker = self.stopMarker
		local checkpoint = progress.checkpoints and progress.checkpoints[index]
		if checkpoint then
			marker.checkpoint, marker.number = checkpoint, index
		end
		marker:Place(x)
		marker:Show()
		for i = index + 1, #self.notches do
			self.notches[i]:Dim(true)
		end
	end

	-- Undoes `MarkStop`.
	function bar:ClearStopMarks()
		if self.cut then
			self.cut:Hide()
			self.stopMarker:Hide()
		end
		for _, notch in ipairs(self.notches) do
			notch:Dim(false)
		end
	end

	-- Before takeoff it stays empty and does not ease.
	---@param fraction number
	---@param started boolean
	function bar:SetFill(fraction, started)
		if started then
			-- the status bar eases by itself: a jump in position is a quick slide
			self.fill:SetValue(fraction, INTERPOLATION)
		else
			self:Empty()
		end
	end

	-- The spark follows the drawn edge of the fill, which eases to its value.
	---@param fraction number
	---@param started boolean
	function bar:SetSpark(fraction, started)
		local spark, fill = self.spark, self.fill
		if not spark then
			return
		end
		-- the spark stays inside the bar
		local width = fill:GetWidth()
		local drawn = started and fill.GetInterpolatedValue and fill:GetInterpolatedValue() or fraction -- where the fill is, not where it is going
		local x = min(max(drawn * width, 4), width - 4)
		spark:ClearAllPoints()
		spark:SetPoint("CENTER", fill, "LEFT", x, 0)
	end

	-- Debug: `behind` is seconds behind (+) or ahead (-) of the simulation; the notch is red while the delta shows.
	---@param clock? number Seconds by the clock, nil to hide.
	---@param behind? number
	function bar:SetClock(clock, behind)
		local notch = self.clockNotch
		if clock and behind then
			self.isOff = abs(behind) >= (self.isOff and 0.5 or 1)
			self.delta:SetText(self.isOff and format("%+d", floor(behind + 0.5)) or "")
			if self.isOff then
				notch.line:SetVertexColor(1, 0, 0, 1)
			else
				notch.line:SetVertexColor(1, 1, 1, 1)
			end
			notch:Place(self:X(clock))
			notch:Show()
		else
			self.isOff = false
			self.delta:SetText("")
			notch:Hide()
		end
	end

	---@param text string
	function bar:SetDestination(text)
		self.destination:SetText(text)
	end

	local TEXT_GAP = 4 -- pixels between the bar and a text outside it, and between texts
	local TEXT_INSET = 6 -- pixels from the end of the bar to a text on it
	local TEXT_BELOW_TRIM = 3 -- pixels less below the bar, to look as far as above

	-- Nine places: above the bar (`TOP*`), on it, or below it (`BOTTOM*`).
	---@param point FramePoint
	---@return "above"|"inside"|"below" row
	---@return "LEFT"|"RIGHT"|"" side
	local function SplitPoint(point)
		local row = point:find("^TOP") and "above" or point:find("^BOTTOM") and "below" or "inside"
		local side = point:find("LEFT$") and "LEFT" or point:find("RIGHT$") and "RIGHT" or ""
		return row, side
	end

	-- `offset`: pixels further out when above or below the bar.
	---@param frame Frame The bar.
	---@param text FontString
	---@param point FramePoint
	---@param offset number
	local function PlaceText(frame, text, point, offset)
		local row, side = SplitPoint(point)
		text:ClearAllPoints()
		text:SetJustifyH(side == "" and "CENTER" or side)
		if row == "above" then
			text:SetPoint("BOTTOM" .. side --[[@as FramePoint]], frame, "TOP" .. side --[[@as FramePoint]], 0, TEXT_GAP + offset)
		elseif row == "below" then
			text:SetPoint("TOP" .. side --[[@as FramePoint]], frame, "BOTTOM" .. side --[[@as FramePoint]], 0, TEXT_BELOW_TRIM - TEXT_GAP - offset)
		else
			local anchor = (side == "" and "CENTER" or side) --[[@as FramePoint]]
			text:SetPoint(anchor, frame, anchor, side == "LEFT" and TEXT_INSET or side == "RIGHT" and -TEXT_INSET or 0, 0)
		end
	end

	-- In the same place the texts share it: stacked off the bar (time nearest), side by side on it (destination first).
	---@param frame Frame The bar.
	function bar:PlaceTexts(frame)
		local timer, destination = self.label, self.destination
		timer:SetFontObject(SV:GetOption("timerOutline") and TEXT_FONT_OUTLINE or TEXT_FONT)
		destination:SetFontObject(SV:GetOption("destinationOutline") and TEXT_FONT_OUTLINE or TEXT_FONT)
		timer:SetTextColor(1, 1, 1) -- a font brings its own color
		destination:SetTextColor(1, 1, 1)
		local timerPoint, destinationPoint = SV:GetOption("timerPosition"), SV:GetOption("destinationPosition")
		PlaceText(frame, timer, timerPoint, 0)
		local row, side = SplitPoint(timerPoint)
		if not (SV:GetOption("timer") and SV:GetOption("destination") and timerPoint == destinationPoint) then
			PlaceText(frame, destination, destinationPoint, 0)
			-- same row, other side: a long name ends at the time
			local destinationRow, destinationSide = SplitPoint(destinationPoint)
			if SV:GetOption("timer") and SV:GetOption("destination") and destinationRow == row and destinationSide ~= "" and destinationSide ~= side then
				local edge = row == "above" and "BOTTOM" or row == "below" and "TOP" or ""
				local toTimer = destinationSide == "LEFT" and "RIGHT" or "LEFT"
				destination:SetPoint(edge .. toTimer --[[@as FramePoint]], timer, edge .. destinationSide --[[@as FramePoint]], destinationSide == "LEFT" and -TEXT_GAP * 2 or TEXT_GAP * 2, 0)
			end
			return
		end
		if row ~= "inside" then
			PlaceText(frame, destination, destinationPoint, select(2, timer:GetFont()) + 2)
			return
		end
		destination:ClearAllPoints()
		if side == "LEFT" then
			destination:SetPoint("LEFT", frame, "LEFT", TEXT_INSET, 0)
			timer:ClearAllPoints()
			timer:SetPoint("LEFT", destination, "RIGHT", TEXT_GAP * 2, 0)
		elseif side == "RIGHT" then
			destination:SetPoint("RIGHT", timer, "LEFT", -TEXT_GAP * 2, 0)
		else
			destination:SetPoint("RIGHT", frame, "CENTER", -TEXT_GAP, 0)
			destination:SetJustifyH("RIGHT")
			timer:ClearAllPoints()
			timer:SetPoint("LEFT", frame, "CENTER", TEXT_GAP, 0)
			timer:SetJustifyH("LEFT")
		end
	end

	-- What is flown of the route up to the last taxi node we passed.
	---@param seconds number
	function bar:SetDone(seconds)
		local x = self:X(seconds)
		if x > 0 then
			self.done:SetWidth(x)
			self.done:SetTexCoord(0, x / self.fill:GetWidth(), 0, 1)
			self.done:Show()
		else
			self.done:Hide()
		end
	end

	-- Remade now and then: what it says changes in flight.
	---@param now number
	function bar:RefreshTooltip(now)
		local notch = self.hovered
		if notch and now - self.hoveredAt > 0.2 then
			notch:Enter()
		end
	end

	-- If we landed the bar fills as far as we flew and flashes before it hides.
	---@param landedAt number Fraction of the bar flown.
	---@param landed boolean
	function bar:Finish(landedAt, landed)
		self.flashToken = self.flashToken + 1
		if landed and self.frame and self.frame:IsShown() then
			self.fill:SetValue(landedAt)
			if self.spark and self.sparkGlow then
				self.spark:Hide() -- as the casting bar does when the cast is done
				self.sparkGlow:Hide()
			end
			if self.flashAnim then
				self.flashAnim:Stop()
				self.flashAnim:Play()
			end
			local token = self.flashToken
			C_Timer.After(FLASH_SECONDS, function()
				if token == self.flashToken then
					self:Hide()
				end
			end)
		else
			self:Hide()
		end
	end

	--
	-- MARK: Exported
	--

	---@param newMode VisualizationMode?
	---@return boolean ok
	function Visualization:SetMode(newMode)
		if type(newMode) ~= "string" or not MODES[newMode] then
			return false
		end
		SV:SetOption("mode", newMode) -- a flight in progress keeps the mode it began with
		return true
	end

	-- Fixed when a flight starts: changing the option does not change it.
	---@return VisualizationMode
	function Visualization:GetMode()
		activeMode = activeMode or self:GetSavedMode()
		return activeMode
	end

	function Visualization:IsStopwatchEnabled()
		local mode = self:GetMode()
		return mode == "stopwatch"
	end

	---@return boolean
	function Visualization:IsBarEnabled()
		return self:GetMode() == "bar"
	end

	local function ClearStop()
		progress:ClearStop()
		bar:ClearStopMarks()
	end

	---@param frame VisualizationFrame
	local function LayOut(frame)
		local flight = progress.flight
		ClearStop()
		bar:Layout(frame, progress:GetCheckpoints(), SV:GetOption("checkpoints"))
		bar:SetDestination(flight and flight.nodes[#flight.nodes] and NodeName(flight.nodes[#flight.nodes]) or "")
		bar:PlaceTexts(frame)
		bar:Empty()
		frame:Show()
	end

	function Visualization:Build()
		if not progress.flight or not self:IsBarEnabled() then
			bar:Hide()
			return
		end
		LayOut(bar:Create())
		self:Refresh()
	end

	-- The display options changed.
	function Visualization:Apply()
		if not bar.frame or not progress.flight then
			return
		end
		if example then
			LayOut(bar.frame)
			self:Refresh()
			return
		end
		local stopAt, stopIndex = progress.stopAt, progress.stopIndex
		self:Build()
		-- the layout cleared a stop that is still asked for
		if stopAt and stopIndex and bar.frame:IsShown() then
			progress:SetStop(stopIndex)
			bar:MarkStop(stopAt, stopIndex)
		end
	end

	function Visualization:GetFrame()
		return bar:Create()
	end

	---@param info TaxiTimerLib-1.0_FlightInfo
	function Visualization:Start(info)
		self:HideExample()
		activeMode = self:GetSavedMode()
		progress:Start(info)
		bar:ClearStopMarks()
		if bar.frame then
			bar:Empty()
		end
		self:Build()
	end

	---@param since number
	---@param seconds number
	function Visualization:Shift(since, seconds)
		progress:Shift(since, seconds)
	end

	function Visualization:Takeoff()
		progress:Takeoff(GetTime())
	end

	-- `finished`: the flight landed, the bar flashes before it hides.
	---@param finished? boolean
	function Visualization:Stop(finished)
		local wasFlying = progress.flight ~= nil
		-- the stopwatch rings at zero; the bar plays the same sound on landing
		if finished and wasFlying and self:IsBarEnabled() then
			PlaySound(BAR_FULL_SOUND, "Master", true)
		end
		local landedAt = progress:Landed()
		progress:End()
		if bar.hovered then
			bar.hovered = nil
			GameTooltip:Hide()
		end
		if bar.frame then
			bar:Finish(landedAt, finished and wasFlying or false)
		end
		if editing then
			-- the example comes back when the bar has gone
			C_Timer.After(FLASH_SECONDS, function()
				if editing and not progress.flight then
					self:ShowExample()
				end
			end)
		end
	end

	-- The flight ends at the next taxi node.
	function Visualization:RequestStop()
		if not bar.frame or not bar.frame:IsShown() then
			return
		end
		local at = progress:NextStop()
		if not at then
			return -- the next taxi node is where we land anyway
		end
		progress:SetStop(at)
		bar:MarkStop(progress.stopAt or 0, at)
	end

	---@param seconds number
	function Visualization:SetTimeLeft(seconds)
		-- only a start: `SetProgress` keeps the time left up to date
		progress:SetEndTime(seconds, GetTime())
	end

	---@return number seconds
	function Visualization:GetTimeLeft()
		return progress:TimeLeftOfEnd(GetTime())
	end

	-- `seconds` left per the simulation.
	---@param seconds number
	function Visualization:SetProgress(seconds)
		progress:SetPosition(seconds, GetTime(), not self:IsStopwatchEnabled())
	end

	--
	-- MARK: Example for Edit Mode
	--

	---@type TaxiTimerLib-1.0_FlightCheckpoint[]
	local EXAMPLE_CHECKPOINTS = {
		{ nodeID = 1, name = "Departure", lands = true, transit = false, pointIndex = 1, distance = 0, time = 0, offset = 0, landDistance = 0, landTime = 0 },
		{ nodeID = 2, name = "First stop", lands = false, transit = false, pointIndex = 1, distance = 0, time = 34, offset = 0, landDistance = 0, landTime = 34 },
		{ nodeID = 3, name = "Second stop", lands = false, transit = false, pointIndex = 1, distance = 0, time = 61, offset = 0, landDistance = 0, landTime = 61 },
		{ nodeID = 4, name = "Destination", lands = true, transit = false, pointIndex = 1, distance = 0, time = 90, offset = 0, landDistance = 0, landTime = 90 },
	}

	---@type Partial<TaxiTimerLib-1.0_FlightInfo>
	local EXAMPLE_FLIGHT = {
		duration = 90,
		nodes = EXAMPLE_CHECKPOINTS,
	}

	local EXAMPLE_DIMMED = 0.35

	function Visualization:ShowExample()
		if progress.flight and not example then
			return
		end
		local frame = bar:Create()
		example, exampleLeft = GetTime(), EXAMPLE_FLIGHT.duration
		progress:Start(EXAMPLE_FLIGHT)
		progress.checkpoints = EXAMPLE_CHECKPOINTS
		progress:Takeoff(example)
		LayOut(frame)
		self:Refresh()
	end

	function Visualization:HideExample()
		if not example then
			return
		end
		example = nil
		progress:End()
		local frame = bar.frame
		if frame then
			frame:SetAlpha(1)
		end
		bar:Hide()
	end

	-- The example shows while Edit Mode is open and no real flight is going.
	---@param on boolean
	function Visualization:SetEditing(on)
		editing = on
		if on then
			self:ShowExample()
		else
			self:HideExample()
		end
	end

	function Visualization:Refresh()
		local info = progress.flight
		if not bar.frame or not info then
			return
		end
		local now = GetTime()
		if example then
			-- the example flies by the clock, over and over
			local left = info.duration - (now - example) % info.duration
			if left > exampleLeft then
				LayOut(bar.frame)
			end
			exampleLeft = left
			progress:SetPosition(left, now, true)
			bar.frame:SetAlpha(self:GetSavedMode() == "bar" and 1 or EXAMPLE_DIMMED)
		end
		local shown, missed = progress:Advance(now)
		if missed then
			-- the stop came too late: mark the next node, if any
			bar:ClearStopMarks()
			if progress.stopAt and progress.stopIndex then
				bar:MarkStop(progress.stopAt, progress.stopIndex)
			end
		end
		local started = progress.startTime ~= nil
		bar:SetFill(shown / info.duration, started)
		bar:SetSpark(shown / info.duration, started)
		bar.label:SetText(TimeLeftText(progress:SecondsLeft(now)))
		bar.label:SetShown(SV:GetOption("timer"))
		bar.destination:SetShown(SV:GetOption("destination"))
		local clock = ClockSeconds()
		bar:SetClock(clock, clock and clock - progress.elapsed)
		bar:RefreshTooltip(now)
		if progress.checkpoints and SV:GetOption("checkpoints") then
			bar:SetDone(progress:Passed())
			for _, notch in ipairs(bar.notches) do
				notch:Pass(progress.elapsed)
			end
		end
	end

end

---@class Timer
local Timer do

	Timer = {}

	---@param seconds number
	---@param override? boolean
	function Timer:Start(seconds, override)
		if not Visualization:IsStopwatchEnabled() then
			Visualization:SetTimeLeft(seconds)
			return
		end
		if not StopwatchFrame:IsShown() then
			Stopwatch_Toggle()
		end
		if override then
			Stopwatch_Clear()
		end
		if not Stopwatch_IsPlaying() then
			Stopwatch_StartCountdown(0, 0, seconds)
			Stopwatch_Play()
		end
	end

	---@param finished? boolean If the flight ended by us landing.
	function Timer:Stop(finished)
		Visualization:Stop(finished)
		if not Visualization:IsStopwatchEnabled() then
			return
		end
		Stopwatch_Clear()
		StopwatchFrame:Hide()
	end

	function Timer:Get()
		if not Visualization:IsStopwatchEnabled() then
			return Visualization:GetTimeLeft()
		end
		local timer = StopwatchTicker.timer ---@type number?
		if not timer or timer < 1 then
			return 0
		end
		return timer
	end

end

-- Kept when not recording everything: flights off the estimate or unknown to it, and requested stops.
---@class RecordKeeping
local RecordKeeping = {}

RecordKeeping.MAX_FLIGHTS = 50 -- the oldest are dropped beyond this
RecordKeeping.MAX_GOSSIP_FLIGHTS = 30
RecordKeeping.MIN_SECONDS = 5 -- seconds the flight must differ from the estimate by
RecordKeeping.MIN_SHARE = 0.02 -- or this share of it, if that is more
RecordKeeping.MAX_PER_ROUTE = 3 -- kept per route: the same flight again adds nothing
RecordKeeping.MAX_PER_ROUTE_STOPS = 6 -- the same for requested stops: they show where a stop is too late

-- Seconds flown by the recorded times, without loading screens (the flight waits for them).
---@param record FlightRecord
---@return number? seconds
function RecordKeeping.Duration(record)
	local first, last = record.firstTaxi, record.lastTaxi
	if not first or not last then
		return nil
	end
	local started = ((record.lastGround or first) + first) / 2
	local ended = (last + (record.landed or last)) / 2
	return ended - started - (record.loading or 0)
end

---@param route number[]
---@return string
local function RouteKey(route)
	return table.concat(route, ">")
end

---@param record FlightRecord
---@param kept FlightRecord[]
---@return boolean
function RecordKeeping.Worth(record, kept)
	local key = RouteKey(record.route)
	local same = 0
	for _, other in ipairs(kept) do
		if type(other.route) == "table" and RouteKey(other.route) == key then
			same = same + 1
		end
	end
	if record.early then
		return same < RecordKeeping.MAX_PER_ROUTE_STOPS
	end
	if same >= RecordKeeping.MAX_PER_ROUTE then
		return false
	end
	if (record.estimate or 0) <= 0 or #record.points == 0 then
		return true -- the flight is not known
	end
	local seconds = RecordKeeping.Duration(record)
	if not seconds then
		return false
	end
	local least = max(RecordKeeping.MIN_SECONDS, record.estimate * RecordKeeping.MIN_SHARE)
	return abs(seconds - record.estimate) >= least
end

---@class Recorder
local Recorder do

	---@class FlightRecordSegment
	---@field public first number Index in `points`.
	---@field public last number Index in `points`.
	---@field public distance number Estimated yards.
	---@field public distance2D number The same seen from above.
	---@field public speed number Estimated average speed.
	---@field public override? boolean Old recordings only: made up distance and speed, left out of the analyzer's checks.

	---@class FlightRecord
	---@field public version number Format of the record.
	---@field public addon string Version of the addon.
	---@field public project number Game client (`WOW_PROJECT_ID`).
	---@field public flavor? TaxiTimerLib-1.0_GameFlavor Named like its db file.
	---@field public build number
	---@field public time number Server time.
	---@field public area? number The taxi map.
	---@field public route number[] The taxi nodes (`TaxiNodes.ID`) of the route.
	---@field public trips? table<number, number[]> `trips[i]`: taxi nodes flown from `route[i]` to `route[i + 1]`, both included, where the game hides some.
	---@field public points number[] Path points (`TaxiPathNode.ID`) of the estimate, in flight order.
	---@field public segments FlightRecordSegment[] How the points were split up and estimated.
	---@field public estimate number Estimated seconds.
	---@field public distance number Estimated yards.
	---@field public distance2D number The same seen from above.
	---@field public speed number Average speed of the estimate.
	---@field public areaSpeed number Speed used for the taxi map.
	---@field public speedModifier? number Multiplier on every speed, from spells that change the taxi mount's speed.
	---@field public delay number Seconds of stops along the paths.
	---@field public delayIncluded boolean If the stops were part of the estimate.
	---@field public swapAxis? boolean If x and y of our position were swapped to match the points.
	---@field public clicked number `GetTime()` when the flight was picked. The times below are seconds since then.
	---@field public lastGround? number Last seen waiting to take off.
	---@field public firstTaxi? number First seen on the flight.
	---@field public lastTaxi? number Last seen on the flight.
	---@field public landed? number First seen off the flight.
	---@field public loading? number Seconds of loading screens, which the flight waits out.
	---@field public early? number When we asked to land early; such a flight does not compare to the estimate.
	---@field public samples number[][] `{ seconds since clicked, x, y, z, map, speed, stopwatch left, yards left, nearest index in points }`; x, y, z, map from `UnitPosition`, speed from `GetUnitSpeed`.

	local RECORD_VERSION = 1
	local RECORD_MAX_FLIGHTS = 200 -- the oldest are dropped beyond this
	local RECORD_SEARCH_AHEAD = 8 -- points ahead searched for the nearest
	local RECORD_LOST_DISTANCE = 500 -- yards off the near points before all points ahead are searched

	---@class RecorderFlight
	---@field public info TaxiTimerLib-1.0_FlightInfo
	---@field public record FlightRecord
	---@field public pointIndex? number

	local current ---@type RecorderFlight?

	Recorder = {}

	---@param points TaxiTimerLib-1.0_TaxiPathNode[]
	---@param first number
	---@param last number
	---@param x number
	---@param y number
	---@param mapID? number
	---@param shared? table<number, boolean> Maps sharing positions with `mapID`.
	---@return number? index, number distanceSq
	local function GetNearestPoint(points, first, last, x, y, mapID, shared)
		local nearest ---@type number?
		local nearestDistance = math.huge
		for i = first, last do
			local point = points[i]
			if not mapID or point.map == mapID or (shared and shared[point.map]) then
				local dx = point.x - x
				local dy = point.y - y
				local distance = dx * dx + dy * dy
				if distance < nearestDistance then
					nearest = i
					nearestDistance = distance
				end
			end
		end
		return nearest, nearestDistance
	end

	-- The nearest point ahead of where we were last.
	---@param flight RecorderFlight
	---@param x number
	---@param y number
	---@param mapID? number
	---@return number? index
	local function GetCurrentPoint(flight, x, y, mapID)
		local points = flight.info.points
		local numPoints = #points
		local record = flight.record
		-- a map the points are not on shares its positions with the map they are on
		if mapID and not flight.info.maps[mapID] then
			mapID = nil
		end
		local shared = mapID and flight.info.shared[mapID] or nil
		if record.swapAxis == nil then
			-- once: do our position and the points agree on x and y
			local _, distance = GetNearestPoint(points, 1, numPoints, x, y, mapID, shared)
			local _, swapDistance = GetNearestPoint(points, 1, numPoints, y, x, mapID, shared)
			record.swapAxis = swapDistance < distance
		end
		if record.swapAxis then
			x, y = y, x
		end
		local first = flight.pointIndex or 1
		local index, distance = GetNearestPoint(points, first, min(numPoints, first + RECORD_SEARCH_AHEAD), x, y, mapID, shared)
		if not index or distance > RECORD_LOST_DISTANCE * RECORD_LOST_DISTANCE then
			index = GetNearestPoint(points, first, numPoints, x, y, mapID, shared) or index
		end
		if index then
			flight.pointIndex = index
		end
		return index
	end

	---@param areaID? number The taxi map.
	---@param info TaxiTimerLib-1.0_FlightInfo
	function Recorder:Start(areaID, info)
		current = nil
		if not SV:GetOption("record") and not SV:GetOption("collect") then
			return
		end
		local route = {} ---@type number[]
		for i = 1, #info.nodes do
			route[i] = info.nodes[i].nodeID
		end
		-- route taxi nodes the game does not show, to work the flight out again
		local trips ---@type table<number, number[]>?
		for index, trip in pairs(info.trips) do
			trips = trips or {}
			trips[index] = { unpack(trip) }
		end
		local points = {} ---@type number[]
		for i = 1, #info.points do
			points[i] = info.points[i].id
		end
		local segments = {} ---@type FlightRecordSegment[]
		local numPoints = 0
		for i = 1, #info.segments do
			local segment = info.segments[i]
			segments[i] = {
				first = numPoints + 1,
				last = numPoints + #segment.points,
				distance = Round(segment.distance, 1),
				distance2D = Round(segment.distance2D, 1),
				speed = Round(segment.speed, 2),
			}
			numPoints = numPoints + #segment.points
		end
		---@type RecorderFlight
		current = {
			info = info,
			record = {
				version = RECORD_VERSION,
				addon = C_AddOns.GetAddOnMetadata(addonName, "Version") or "",
				project = WOW_PROJECT_ID,
				flavor = TTL.Sim.FLAVOR,
				build = tonumber((select(2, GetBuildInfo()))) or 0,
				time = GetServerTime(),
				area = areaID,
				route = route,
				trips = trips,
				points = points,
				segments = segments,
				estimate = Round(info.duration, 1),
				distance = Round(info.distance, 1),
				distance2D = Round(info.distance2D, 1),
				speed = Round(info.speed, 2),
				areaSpeed = Round(info.areaSpeed, 2),
				speedModifier = Round(info.speedModifier, 3),
				delay = info.delay,
				delayIncluded = info.delayIncluded,
				clicked = Round(GetTime(), 2),
				samples = {},
			},
		}
	end

	-- called while we wait for the flight to start
	function Recorder:Idle()
		local flight = current
		if flight and not flight.record.firstTaxi then
			flight.record.lastGround = Round(GetTime() - flight.record.clicked, 2)
		end
	end

	-- called while we are on the flight
	---@param x? number
	---@param y? number
	---@param z? number
	---@param mapID? number
	---@param remaining? number
	function Recorder:Tick(x, y, z, mapID, remaining)
		local flight = current
		if not flight then
			return
		end
		local record = flight.record
		local elapsed = Round(GetTime() - record.clicked, 2)
		if not record.firstTaxi then
			record.firstTaxi = elapsed
		end
		record.lastTaxi = elapsed
		local samples = record.samples
		samples[#samples + 1] = {
			elapsed,
			Round(x, 1),
			Round(y, 1),
			Round(z, 1),
			mapID or -1,
			Round(GetUnitSpeed("player"), 2),
			Round(Timer:Get(), 1),
			Round(remaining, 1),
			x and y and GetCurrentPoint(flight, x, y, mapID) or 0,
		}
	end

	-- Marks an early landing, unless on the last leg (it ends at the destination anyway).
	-- The last leg begins at `landTime` of the node before it, later than its notch.
	-- A stop asked between the two is the one that shows where it is too late.
	function Recorder:RequestStop()
		local flight = current
		if not flight or not flight.record.firstTaxi or flight.record.early then
			return
		end
		local checkpoints = TTL.GetFlightCheckpoints(flight.info)
		local flown = GetTime() - flight.record.clicked - flight.record.firstTaxi - (flight.record.loading or 0)
		-- the last node before the destination that can be landed at (not transit)
		for i = #checkpoints - 1, 2, -1 do
			if not checkpoints[i].transit then
				if flown < checkpoints[i].landTime then
					flight.record.early = Round(GetTime() - flight.record.clicked, 2)
				end
				return
			end
		end
	end

	---@param seconds number
	function Recorder:Loading(seconds)
		local record = current and current.record
		if record and record.firstTaxi then
			record.loading = Round((record.loading or 0) + seconds, 2)
		end
	end

	-- called when the flight ended, or never started
	function Recorder:Stop()
		local flight = current
		current = nil
		if not flight or not flight.record.firstTaxi then
			return
		end
		local record = flight.record
		record.landed = Round(GetTime() - record.clicked, 2)
		if SV:GetOption("record") then
			SV:AddFlight(record)
			SV:TrimFlights(RECORD_MAX_FLIGHTS)
		elseif RecordKeeping.Worth(record, SV:Get("flights")) then
			SV:AddFlight(record)
			SV:TrimFlights(RecordKeeping.MAX_FLIGHTS)
		end
	end

end

-- An option we know no flight for can still put the player on a taxi: then the window's options
-- and the recent choices are written down for review, as we can not tell which one did it.
---@class GossipDiscovery
local GossipDiscovery do

	---@class GossipPlace
	---@field public x? number
	---@field public y? number
	---@field public z? number
	---@field public map? number
	---@field public uiMap? number

	---@class GossipOptionRecord
	---@field public id? number
	---@field public index? number
	---@field public name? string
	---@field public flags? number
	---@field public spellID? number

	---@class GossipChoiceRecord
	---@field public id? number
	---@field public index? number
	---@field public name? string
	---@field public ago number

	---@class GossipFlightRecord
	---@field public addon string Version of the addon.
	---@field public project number Game client (`WOW_PROJECT_ID`).
	---@field public build number Game build number.
	---@field public time number Server time when seen on the flight.
	---@field public faction? string
	---@field public npcType? "creature"|"object"
	---@field public npcID? number
	---@field public npcName? string
	---@field public options GossipOptionRecord[] Of the window the choice was made in.
	---@field public choices GossipChoiceRecord[] Of the last minute; the last is the likeliest cause.
	---@field public takeoffDelay number Seconds from the last choice to being seen on the flight.
	---@field public start GossipPlace Where the player was first seen on the flight.
	---@field public duration? number Seconds on the flight; missing in the first versions.
	---@field public landing? GossipPlace Where the flight was seen to end.

	---@class GossipNPC
	---@field public type? "creature"|"object"
	---@field public id? number
	---@field public name? string

	---@class GossipDiscoveryChoice : GossipOptionRecord
	---@field public at number `GetTime()` when it was chosen.

	---What is known when an option is chosen.
	---@class GossipFlightDraft
	---@field public npc GossipNPC
	---@field public options GossipOptionRecord[] Of the window.
	---@field public choices GossipDiscoveryChoice[] Of the last minute, ending with this one.

	local DISCOVERY_MAX_ENTRIES = 100 -- the oldest are dropped beyond this
	local DISCOVERY_TRAIL_SIZE = 5 -- choices kept
	local DISCOVERY_TRAIL_SECONDS = 60 -- seconds a choice is kept

	local trail = {} ---@type GossipDiscoveryChoice[]

	GossipDiscovery = {}

	local function GetPlayerPlace()
		local x, y, z, map = UnitPosition("player")
		---@type GossipPlace
		return { x = x, y = y, z = z, map = map, uiMap = C_Map.GetBestMapForUnit("player") }
	end

	---@param option GossipOptionUIInfo
	local function DescribeOption(option)
		local id, index, name = option.gossipOptionID, option.orderIndex, option.name
		---@type GossipOptionRecord
		return {
			id = not issecretvalue(id) and id or nil,
			index = not issecretvalue(index) and index or nil,
			name = not issecretvalue(name) and name or nil,
			flags = not issecretvalue(option.flags) and option.flags or nil,
			spellID = not issecretvalue(option.spellID) and option.spellID or nil,
		}
	end

	---@param option GossipOptionUIInfo
	---@param npc GossipNPC
	---@param options GossipOptionUIInfo[] Of the window.
	function GossipDiscovery:Choose(option, npc, options)
		local now = GetTime()
		local choice = DescribeOption(option) --[[@as GossipDiscoveryChoice]]
		choice.at = now
		for i = #trail, 1, -1 do
			if now - trail[i].at > DISCOVERY_TRAIL_SECONDS then
				table.remove(trail, i)
			end
		end
		trail[#trail + 1] = choice
		while #trail > DISCOVERY_TRAIL_SIZE do
			table.remove(trail, 1)
		end
		local described = {} ---@type GossipOptionRecord[]
		for i, windowOption in ipairs(options) do
			described[i] = DescribeOption(windowOption)
		end
		---@type GossipFlightDraft
		return { npc = npc, options = described, choices = { unpack(trail) } }
	end

	-- The player is on the taxi: starts the record.
	---@param draft GossipFlightDraft
	---@param now number
	function GossipDiscovery:Board(draft, now)
		local choices = {} ---@type GossipChoiceRecord[]
		for i, choice in ipairs(draft.choices) do
			choices[i] = { id = choice.id, index = choice.index, name = choice.name, ago = Round(now - choice.at, 2) }
		end
		local last = draft.choices[#draft.choices]
		local npc = draft.npc
		---@type GossipFlightRecord
		local record = {
			addon = C_AddOns.GetAddOnMetadata(addonName, "Version") or "",
			project = WOW_PROJECT_ID,
			build = tonumber((select(2, GetBuildInfo()))) or 0,
			time = GetServerTime(),
			faction = UnitFactionGroup("player"),
			npcType = npc.type,
			npcID = npc.id,
			npcName = npc.name,
			options = draft.options,
			choices = choices,
			takeoffDelay = last and Round(now - last.at, 2) or 0,
			start = GetPlayerPlace(),
		}
		if SV:GetOption("debug") then
			print("%s: a gossip option put you on a flight (%s #%s).", addonName, tostring(record.npcName or "?"), tostring(record.npcID or 0))
		end
		return record
	end

	-- The flight ended: keeps the record.
	---@param record GossipFlightRecord
	---@param seconds number On the flight.
	function GossipDiscovery:Land(record, seconds)
		record.duration = Round(seconds, 2)
		record.landing = GetPlayerPlace()
		SV:AddGossipFlight(record, SV:GetOption("record") and DISCOVERY_MAX_ENTRIES or RecordKeeping.MAX_GOSSIP_FLIGHTS)
		if SV:GetOption("debug") then
			print("%s: the gossip flight was recorded: %.1f seconds (%s #%s).", addonName, record.duration, tostring(record.npcName or "?"), tostring(record.npcID or 0))
		end
	end

end

---@class GPS
local GPS do

	local LANDING_SOUND = 34089 -- when you dismount the taxi

	local TAXI_MAX_MAP_CHANGE = 30 -- seconds off the taxi a flight can be while the next map loads
	local TAXI_MAX_MAP_CHANGE_DISTANCE = 100 -- yards from the destination beyond which leaving the taxi is a map change
	local TAXI_WARMUP = 30 -- seconds to wait for the taxi; the game refuses silently (combat, range, already flying, lag)
	local DISCOVERY_WARMUP = 10 -- the same for an unknown gossip option, most are not flights
	local DISCOVERY_LANDING = 5 -- seconds off the taxi before an unknown flight is over (a map change can not be told)

	local TAXI_TIME_CORRECT = true -- correct the stopwatch from movement and speed; false keeps the first estimate
	local TAXI_TIME_CORRECT_INTERVAL = 2 -- corrections per flight (paths that start slow or speed up shift the arrival)
	local TAXI_TIME_CORRECT_IGNORE = 5 -- seconds the timer must be off before it is adjusted

	local TAXI_TIME_CORRECT_MUTE_UPDATES = false
	local TAXI_TIME_CORRECT_MUTE_SUMMARY = false

	---@class GPSTimeCorrection
	---@field public progress number Distance left at the next correction.
	---@field public chunk number Distance between corrections.
	---@field public adjustments number Total seconds the timer was changed by.

	---@alias GPSKind GPSFlight|GPSDiscovery

	-- A flight followed on every GPS tick: warming up until on the taxi, going until off it.
	---@class GPSTracker
	---@field public ticker FunctionContainer
	---@field public wasOnTaxi boolean
	---@field public waitingOnTaxi number `GetTime()` when the flight was asked for.
	---@field public warmup number Seconds to wait for the taxi.
	---@field public lastOnTaxi? number `GetTime()` last seen on the flight.
	---@field public Fly fun(self: GPSTracker) We are on the taxi.
	---@field public Land fun(self: GPSTracker) The flight has ended.
	---@field public Discard fun(self: GPSTracker) The flight did not begin.
	---@field public Shift fun(self: GPSTracker, since: number, seconds: number, timeLeft?: number) A loading screen held the flight.
	---@field public IsChangingMap fun(self: GPSTracker): boolean Off the taxi on the way to another map, not landed.
	---@field public YieldsTo fun(self: GPSTracker, kind: GPSKind): boolean If a waiting flight gives way to one of the kind.
	local Tracker = {}
	Tracker.__index = Tracker

	function Tracker:Start()
		self.ticker = C_Timer.NewTicker(0.5, function()
			self:Tick()
		end)
	end

	-- We wait for the taxi.
	function Tracker:Wait() end

	-- We are off the taxi on the way to another map.
	function Tracker:Pause() end

	-- We asked to land early.
	function Tracker:RequestEarlyLanding() end

	-- A loading screen held the flight: shift the times set before it.
	---@param since number
	---@param seconds number
	function Tracker:Shift(since, seconds)
		self.waitingOnTaxi = self.waitingOnTaxi + seconds
		if self.lastOnTaxi and self.lastOnTaxi <= since then
			self.lastOnTaxi = self.lastOnTaxi + seconds
		end
	end

	-- By default a waiting flight gives way to any other.
	function Tracker:YieldsTo()
		return true
	end

	function Tracker:Tick()
		if UnitOnTaxi("player") then
			self:Fly()
		elseif not self.wasOnTaxi then
			self:Wait()
			if GetTime() - self.waitingOnTaxi > self.warmup then
				self:Discard()
			end
		elseif self:IsChangingMap() then
			self:Pause() -- it carries on once the next map has loaded
		else
			self:Land()
		end
	end

	-- A flight with a known route: shown and recorded.
	---@class GPSFlight : GPSTracker
	---@field public areaID? number The taxi map.
	---@field public info TaxiTimerLib-1.0_FlightInfo
	---@field public travelScale number Average flight yards per yard seen from above.
	---@field public flown2D number Yards flown seen from above, as our position tells.
	---@field public distance number Yards left.
	---@field public timeCorrection? GPSTimeCorrection
	---@field public stopwatchSet boolean If the timer was started at least once.
	---@field public lastTick? number `GetTime()` of the last tick on the flight.
	---@field public lastX? number Position at the last tick, nil when it does not compare (map change).
	---@field public lastY? number
	---@field public lastMapID? number
	---@field public earlyLanding? boolean
	local Flight = setmetatable({}, { __index = Tracker })
	Flight.__index = Flight

	local flight ---@type GPSTracker?

	GPS = {}

	-- Never less than the flight's own speed: we are slower while taking off and landing.
	---@param areaID? number
	---@param info TaxiTimerLib-1.0_FlightInfo
	---@return number
	local function GetLiveSpeed(areaID, info)
		if not areaID then
			return info.areaSpeed
		end

		return max(GetUnitSpeed("player"), info.areaSpeed)
	end

	---@param areaID? number
	---@param info TaxiTimerLib-1.0_FlightInfo
	---@return GPSFlight
	function Flight.New(areaID, info)
		local self = setmetatable({
			areaID = areaID,
			info = info,
			travelScale = info.distance2D > 0 and info.distance / info.distance2D or 1,
			wasOnTaxi = false,
			waitingOnTaxi = GetTime(),
			warmup = TAXI_WARMUP,
			flown2D = 0,
			distance = info.distance,
			stopwatchSet = false,
		}, Flight)
		---@cast self GPSFlight
		if TAXI_TIME_CORRECT and not info.donotadjustarrivaltime then
			self.timeCorrection = {
				progress = info.distance,
				chunk = info.distance * (1 / (TAXI_TIME_CORRECT_INTERVAL + 1)),
				adjustments = 0,
			}
		end
		self:Start()
		return self
	end

	---@return boolean
	function Flight:IsChangingMap()
		if self.earlyLanding or not self.lastOnTaxi or not self.lastMapID then
			return false
		end
		local destination = self.info.points[#self.info.points]
		if not destination or destination.map == self.lastMapID or GetTime() - self.lastOnTaxi >= TAXI_MAX_MAP_CHANGE then
			return false
		end
		-- the game can be on its own map sharing positions with the points' map, so the map does not tell;
		-- where we were last seen does, and does not drift like the distance left
		local x, y = self.lastX, self.lastY
		if not x or not y then
			return self.distance > TAXI_MAX_MAP_CHANGE_DISTANCE
		end
		local dx, dy = destination.x - x, destination.y - y
		local sx, sy = destination.x - y, destination.y - x -- our x and y can be swapped
		return min(dx * dx + dy * dy, sx * sx + sy * sy) > TAXI_MAX_MAP_CHANGE_DISTANCE * TAXI_MAX_MAP_CHANGE_DISTANCE
	end

	-- Yards since the last tick: by position (`flat`, seen from above), or by speed in instances (no position).
	---@param x? number
	---@param y? number
	---@param mapID? number
	---@return number? step
	---@return boolean? flat
	function Flight:Step(x, y, mapID)
		local lastMapID = self.lastMapID
		-- positions do not compare across maps of the points unless they share them
		local info = self.info
		if mapID and lastMapID and mapID ~= lastMapID and info.maps[mapID] and info.maps[lastMapID] and not (info.shared[mapID] and info.shared[mapID][lastMapID]) then
			self.lastX = nil
		end
		local lastX, lastY = self.lastX, self.lastY
		if lastX and lastY and x and y then
			return sqrt((lastX - x)^2 + (lastY - y)^2), true
		elseif not x and self.lastTick then
			return GetUnitSpeed("player") * (GetTime() - self.lastTick), false
		end
	end

	-- True at each correction distance when the timer is off by enough.
	---@param timeLeft number Per the simulation.
	---@return boolean
	function Flight:CorrectTime(timeLeft)
		local correction = self.timeCorrection
		if not correction or correction.progress <= self.distance then
			return false
		end
		correction.progress = correction.progress - correction.chunk
		local difference = floor(Timer:Get() - timeLeft)
		if abs(difference) < TAXI_TIME_CORRECT_IGNORE then
			return false
		end
		if self.stopwatchSet then
			correction.adjustments = correction.adjustments + difference
			-- with one interval the summary at the end says it
			if not TAXI_TIME_CORRECT_MUTE_UPDATES and TAXI_TIME_CORRECT_INTERVAL > 1 then
				print("Expected arrival time adjusted by |cffFFFFFF%d seconds|r.", abs(difference))
			end
		end
		return true
	end

	-- Takes the yards flown off what is left and updates the bar and the timer.
	---@param step number
	---@param flat boolean Yards seen from above.
	---@param speed number The speed we fly at.
	function Flight:Advance(step, flat, speed)
		local info = self.info
		if flat then
			-- the path gives the flight yards for that: more where it climbs or dives
			self.flown2D = self.flown2D + step
			self.distance = TTL.GetFlightDistanceLeft(info, self.flown2D)
		else
			self.flown2D = self.flown2D + step / self.travelScale
			self.distance = self.distance - step
		end
		if self.distance <= 0 or speed <= 0 then
			return
		end
		-- by the speed of each stretch left; a one-speed flight also by how much faster we fly
		local timeLeft = TTL.GetFlightTimeLeft(info, self.distance)
		Visualization:SetProgress(timeLeft)
		if not info.dynamicSpeed then
			timeLeft = timeLeft * info.areaSpeed / speed
		end
		local correct = self:CorrectTime(timeLeft)
		-- a stopwatch that ran out only restarts with a good while left, or it would ring again and again
		if not info.donotadjustarrivaltime and (correct or not self.stopwatchSet or timeLeft > TAXI_TIME_CORRECT_IGNORE) then
			Timer:Start(timeLeft, correct)
		end
		self.stopwatchSet = true
	end

	-- On the taxi, so the flight is real.
	function Flight:Board()
		self.wasOnTaxi = true
		Visualization:Start(self.info)
		if self.info.donotadjustarrivaltime then
			Timer:Start(self.info.duration, true)
		end
	end

	function Flight:Fly()
		if not self.wasOnTaxi then
			self:Board()
		end
		Visualization:Takeoff()
		local now = GetTime()
		self.lastOnTaxi = now
		local speed = GetLiveSpeed(self.areaID, self.info)
		local x, y, z, mapID = UnitPosition("player")
		if self.lastTick then
			local step, flat = self:Step(x, y, mapID)
			if step then
				self:Advance(step, flat == true, speed)
			end
		end
		Recorder:Tick(x, y, z, mapID, self.distance)
		self.lastTick = now
		self.lastX, self.lastY, self.lastMapID = x, y, mapID
	end

	function Flight:Land()
		Recorder:Stop()
		local correction = self.timeCorrection
		if not TAXI_TIME_CORRECT_MUTE_SUMMARY and correction then
			local adjusted = abs(correction.adjustments)
			if adjusted > TAXI_TIME_CORRECT_IGNORE then
				print("Your trip was |cffFFFFFF%d seconds|r %s than indicated.", adjusted, correction.adjustments < 0 and "longer" or "shorter")
			end
		end
		Timer:Stop(true)
		self.ticker:Cancel()
		flight = nil
		PlaySound(LANDING_SOUND, "Master", true)
		FlashClientIcon(true)
	end

	function Flight:Discard()
		Recorder:Stop()
		self.ticker:Cancel()
		flight = nil
	end

	function Flight:Wait()
		Recorder:Idle()
	end

	function Flight:Pause()
		self.lastX = nil
	end

	---@param since number
	---@param seconds number
	---@param timeLeft? number The timer when the loading screen began.
	function Flight:Shift(since, seconds, timeLeft)
		Tracker.Shift(self, since, seconds)
		if self.lastTick and self.lastTick <= since then
			self.lastTick = self.lastTick + seconds
		end
		if self.wasOnTaxi then
			Visualization:Shift(since, seconds)
			Recorder:Loading(seconds)
		end
		-- the timer ran on through the loading screen
		if self.stopwatchSet and timeLeft and timeLeft > 0 then
			Timer:Start(timeLeft, true)
		end
	end

	-- a known flight only gives way to another one, not to a gossip option that may be no flight
	function Flight:YieldsTo(kind)
		return kind == Flight
	end

	-- the next taxi node can be on a map before the destination's
	function Flight:RequestEarlyLanding()
		self.earlyLanding = true
		Recorder:RequestStop()
		Visualization:RequestStop()
	end

	if TaxiRequestEarlyLanding then
		hooksecurefunc("TaxiRequestEarlyLanding", function()
			if flight and flight.wasOnTaxi then
				flight:RequestEarlyLanding()
			end
		end)
	end

	-- A flight a gossip option started, route unknown: not shown, written down when it ends.
	---@class GPSDiscovery : GPSTracker
	---@field public draft GossipFlightDraft
	---@field public record? GossipFlightRecord Made once we are on the taxi.
	---@field public boardedAt? number `GetTime()` first seen on the flight.
	local Discovery = setmetatable({}, { __index = Tracker })
	Discovery.__index = Discovery

	---@param draft GossipFlightDraft
	---@return GPSDiscovery
	function Discovery.New(draft)
		local self = setmetatable({
			draft = draft,
			wasOnTaxi = false,
			waitingOnTaxi = GetTime(),
			warmup = DISCOVERY_WARMUP,
		}, Discovery)
		---@cast self GPSDiscovery
		self:Start()
		return self
	end

	function Discovery:Fly()
		local now = GetTime()
		if not self.wasOnTaxi then
			self.wasOnTaxi = true
			self.boardedAt = now
			self.record = GossipDiscovery:Board(self.draft, now)
		end
		self.lastOnTaxi = now
	end

	-- destination unknown: wait a while to see if we are back on the taxi
	function Discovery:IsChangingMap()
		return GetTime() - (self.lastOnTaxi or 0) < DISCOVERY_LANDING
	end

	function Discovery:Land()
		self.ticker:Cancel()
		flight = nil
		local record, boardedAt, lastOnTaxi = self.record, self.boardedAt, self.lastOnTaxi
		if record and boardedAt and lastOnTaxi then
			GossipDiscovery:Land(record, lastOnTaxi - boardedAt)
		end
	end

	function Discovery:Discard()
		self.ticker:Cancel()
		flight = nil
	end

	-- Makes room for a new flight: a waiting one gives way, an ended one lands, one in the air stays.
	---@param kind GPSKind
	---@return boolean replaced If the new flight can begin.
	local function Replace(kind)
		if flight then
			if flight.wasOnTaxi then
				if UnitOnTaxi("player") then
					return false
				end
				flight:Land()
			elseif flight:YieldsTo(kind) then
				flight:Discard()
			else
				return false
			end
		end
		return true
	end

	local loadingSince ---@type number? When the loading screen began.
	local loadingTimeLeft ---@type number? What the timer showed then.

	-- The flight waits while the game loads: loading time is left out.
	---@param shown boolean
	function GPS:OnLoadingScreen(shown)
		if shown then
			loadingSince = GetTime()
			loadingTimeLeft = flight and flight.wasOnTaxi and Timer:Get() or nil
		elseif loadingSince then
			local since = loadingSince
			loadingSince = nil
			if flight then
				flight:Shift(since, GetTime() - since, loadingTimeLeft)
			end
		end
	end

	local frame = CreateFrame("Frame")
	RegisterFrameEvent(frame, "LOADING_SCREEN_ENABLED")
	RegisterFrameEvent(frame, "LOADING_SCREEN_DISABLED")
	frame:SetScript("OnEvent", function(_, event)
		GPS:OnLoadingScreen(event == "LOADING_SCREEN_ENABLED")
	end)

	-- A flight was requested and we're waiting to get on the taxi.
	---@param areaID? number The taxi map.
	---@param info TaxiTimerLib-1.0_FlightInfo
	function GPS:Request(areaID, info)
		if not Replace(Flight) then
			return
		end
		Recorder:Start(areaID, info)
		flight = Flight.New(areaID, info)
	end

	-- An unknown option was chosen: written down if it puts us on a flight.
	---@param option GossipOptionUIInfo
	---@param npc GossipNPC
	---@param options GossipOptionUIInfo[]
	function GPS:Discover(option, npc, options)
		if not SV:GetOption("record") and not SV:GetOption("collect") then
			return
		end
		local draft = GossipDiscovery:Choose(option, npc, options)
		if Replace(Discovery) then
			flight = Discovery.New(draft)
		end
	end

end

---@class State : TaxiTimerLib-1.0_TaxiMap
local State do

	---@class State
	---@field public to? TaxiNodeInfo The taxi node the player points at or clicks on.

	---@class TaxiButton : Button
	---@field public taxiNodeData TaxiNodeInfo

	-- the library keeps the taxi map state
	State = setmetatable({}, { __index = function(_, key) return TTL.GameAPI.TaxiMap[key] end }) ---@type State

	-- Nothing if the flight path is not reachable.
	---@param node? TaxiNodeInfo
	function State:Select(node)
		self.to = node
		if node and node.state == Enum.FlightPathState.Unreachable then
			self.to = nil
		end
	end

	---@param button TaxiButton
	function State:UpdateButton(button)
		self:Update()
		if button.taxiNodeData then
			self:Select(TTL.GameAPI.GetNodeFromSlotIndex(button.taxiNodeData.slotIndex) or button.taxiNodeData)
		else
			self:Select(TTL.GameAPI.GetNodeFromSlotIndex(button:GetID()))
		end
	end

	-- For route nodes with no path between them: the trips the data has and which nodes the game shows.
	---@param route TaxiTimerLib-1.0_TaxiRouteNode[]
	---@param shown table<number, boolean>
	---@return string[] lines
	local function GapLines(route, shown)
		local lines = {} ---@type string[]
		for i = 2, #route do
			local from, to = route[i - 1].nodeID, route[i].nodeID
			local trips = TTL.GetBridgeCandidates(from, to)
			if not trips[1] then
				lines[#lines + 1] = format("No path %d > %d, and no trip between them", from, to)
			elseif #trips[1] > 2 then
				for _, trip in ipairs(trips) do
					local parts = {}
					for j = 2, #trip - 1 do
						parts[#parts + 1] = format("#%d%s", trip[j], shown[trip[j]] and " (shown)" or " (not shown)")
					end
					lines[#lines + 1] = format("No path %d > %d, trip via %s", from, to, table.concat(parts, ", "))
				end
			end
		end
		return lines
	end

	function State:ButtonTooltip()
		local info = self:GetFlightInfo()
		if not info then
			if self.to and self.from ~= self.to and SV:GetOption("debug") then
				GameTooltip:AddLine(" ")
				GameTooltip:AddLine(format("No taxi data for map: %s (%d nodes)", tostring(self.areaID), #self.nodes), 0.8, 0.8, 0.8, true)
				GameTooltip:AddLine(format("From: %s", self.from and self.from.name or "N/A"), 0.8, 0.8, 0.8, true)
				GameTooltip:AddLine(format("To: %s", self.to.name), 0.8, 0.8, 0.8, true)
				GameTooltip:Show()
			end
			return
		end
		AddFlightTooltipLines(info)
		GameTooltip:Show()
	end

	---@return TaxiTimerLib-1.0_FlightInfo?
	function State:GetFlightInfo()
		return TTL.GameAPI.GetFlightInfoToNode(self.to)
	end

	-- Debug: reports the destinations without full flight information.
	function State:TestMap()
		local from = self.from
		if not from then
			return
		end
		local total = 0
		local problems = {} ---@type { name: string, lines: string[] }[]
		for _, node in pairs(self.nodes) do
			if node.state == Enum.FlightPathState.Reachable then
				total = total + 1
				local route, _, shown = TTL.GameAPI.GetRouteNodes(node, from)
				local info = TTL.GameAPI.GetFlightInfoToNode(node, from)
				local lines ---@type string[]?
				if route and shown then
					if not info then
						lines = GapLines(route, shown)
						table.insert(lines, 1, "no flight information")
					else
						local missing = {} ---@type string[]
						for i = 1, #info.arrivals do
							if not info.arrivals[i] then
								missing[#missing + 1] = format("%s > %s", NodeName(info.nodes[i]), NodeName(info.nodes[i + 1]))
							end
						end
						if #missing > 0 then
							lines = { format("leg left out of the estimate: %s", table.concat(missing, "; ")) }
						end
					end
				end
				if lines then
					problems[#problems + 1] = { name = NodeName(node), lines = lines }
				end
			end
		end
		local numProblems = #problems
		if numProblems == 0 then
			return
		end
		table.sort(problems, function(a, b) return a.name < b.name end)
		print("%s: tried the %d flights from %s: %d without all of their flight information.", addonName, total, from.name or "here", numProblems)
		for i = 1, math.min(numProblems, 12) do
			print("  to %s: %s", problems[i].name, table.concat(problems[i].lines, "; "))
		end
		if numProblems > 12 then
			print("  and %d more.", numProblems - 12)
		end
	end

	---@param forceUpdate? boolean
	function State:Update(forceUpdate)
		if TTL.GameAPI.UpdateTaxiMap(forceUpdate) then
			self.to = nil
		end
		if forceUpdate and SV:GetOption("debug") then
			self:TestMap()
		end
	end

	---@param button TaxiButton
	function State:OnEnter(button)
		self:UpdateButton(button)
		self:ButtonTooltip()
	end

	---@param slotIndex number
	function State:OnTakeTaxiNode(slotIndex)
		self:Update()
		self:Select(TTL.GameAPI.GetNodeFromSlotIndex(slotIndex))
		local info = self:GetFlightInfo()
		if info then
			GPS:Request(self.areaID, info)
		end
	end

	hooksecurefunc("TakeTaxiNode", function(slotIndex)
		State:OnTakeTaxiNode(slotIndex)
	end)

	local frame = CreateFrame("Frame")
	RegisterFrameEvent(frame, "TAXIMAP_OPENED")
	frame:SetScript("OnEvent", function()
		State:Update(true)
	end)

end

---@type table<string, AddOnManifest>?
local Frames do

	---@class AddOnManifest
	---@field public loaded? boolean
	---@field public OnLoad fun(manifest: AddOnManifest, frame: Frame)
	---@field public OnShow? fun(manifest: AddOnManifest)

	Frames = {}

	Frames.FlightMapFrame = {
		OnLoad = function()
			hooksecurefunc(FlightMap_FlightPointPinMixin, "OnMouseEnter", function(...) State:OnEnter(...) end)
		end,
	}

	Frames.TaxiFrame = {
		OnLoad = function(manifest, frame)
			frame:HookScript("OnShow", function() if manifest.OnShow then manifest:OnShow() end end)
		end,
		OnShow = function(manifest)
			for i = 1, NumTaxiNodes(), 1 do
				local button = _G["TaxiButton" .. i] ---@type TaxiButton
				if button and not manifest[button] then
					manifest[button] = true
					button:HookScript("OnEnter", function(...) State:OnEnter(...) end)
				end
			end
		end,
	}

end

---@class SettingsUI
local SettingsUI do

	---@class SettingsUIOption
	---@field key keyof TaxiTimerDBOptions
	---@field kind "dropdown"|"checkbox"
	---@field name string
	---@field tooltip string
	---@field options? { value: string, text: string }[] For a dropdown.
	---@field barOnly? boolean Only shown in bar mode.
	---@field under? string The option that must be on for this one to show.

	---@type { value: FramePoint, text: string }[]
	local Positions = {
		{ value = "TOPLEFT", text = "Above, left" },
		{ value = "TOP", text = "Above, center" },
		{ value = "TOPRIGHT", text = "Above, right" },
		{ value = "LEFT", text = "On the bar, left" },
		{ value = "CENTER", text = "On the bar, center" },
		{ value = "RIGHT", text = "On the bar, right" },
		{ value = "BOTTOMLEFT", text = "Below, left" },
		{ value = "BOTTOM", text = "Below, center" },
		{ value = "BOTTOMRIGHT", text = "Below, right" },
	}

	---@type SettingsUIOption[]
	local SettingsOptions = {
		{
			key = "mode",
			kind = "dropdown",
			name = "Show flights as",
			tooltip = "How the time of a flight is shown: the bar, the stopwatch of the game, or not at all.",
			options = {
				{ value = "off", text = "Off" },
				{ value = "bar", text = "Bar" },
				{ value = "stopwatch", text = "Stopwatch" },
			},
		},
		{
			key = "timer",
			kind = "checkbox",
			name = "Show timer",
			tooltip = "The time left of the flight on the bar.",
			barOnly = true,
		},
		{
			key = "timerPosition",
			kind = "dropdown",
			name = "Timer position",
			tooltip = "Where the time left is: above the bar, on it or below it. If the destination is in the same place they share it.",
			options = Positions,
			barOnly = true,
			under = "timer",
		},
		{
			key = "timerOutline",
			kind = "checkbox",
			name = "Timer outline",
			tooltip = "Draws an outline around the time left, to read it better against what is behind it.",
			barOnly = true,
			under = "timer",
		},
		{
			key = "destination",
			kind = "checkbox",
			name = "Show destination",
			tooltip = "Where the flight goes.",
			barOnly = true,
		},
		{
			key = "destinationPosition",
			kind = "dropdown",
			name = "Destination position",
			tooltip = "Where the destination is: above the bar, on it or below it. If the timer is in the same place they share it.",
			options = Positions,
			barOnly = true,
			under = "destination",
		},
		{
			key = "destinationOutline",
			kind = "checkbox",
			name = "Destination outline",
			tooltip = "Draws an outline around the destination, to read it better against what is behind it.",
			barOnly = true,
			under = "destination",
		},
		{
			key = "checkpoints",
			kind = "checkbox",
			name = "Show checkpoints",
			tooltip = "The taxi nodes of the route along the bar, that light up as they are passed.",
			barOnly = true,
		},
	}

	local function IsBar()
		return SV:GetOption("mode") == "bar"
	end

	---@param option SettingsUIOption
	---@return boolean
	local function IsShown(option)
		return (not option.barOnly or IsBar()) and (not option.under or SV:GetOption(option.under) == true)
	end

	-- The dialog is redrawn when such an option changes.
	---@param key string
	---@return boolean
	local function HasOptionsUnder(key)
		if key == "mode" then
			return true
		end
		for _, option in ipairs(SettingsOptions) do
			if option.under == key then
				return true
			end
		end
		return false
	end

	local function OnChange()
		Visualization:Apply()
	end

	--
	-- MARK: Edit Mode
	--

	local function InitEditMode()
		local LEM = LibStub("LibEditMode", true) ---@type LibEditModePolyfill?
		if not LEM then
			return
		end

		local frame = Visualization:GetFrame()
		local default = SV:GetDefaultOption("bar")

		LEM:AddFrame(
			frame,
			function(_, _, point, x, y)
				SV:SetOption("bar", { point, point, x, y })
			end,
			{
				point = default[1],
				x = default[3],
				y = default[4],
			},
			addonName
		)

		local settings = {} ---@type LibEditModeSettingObject[]

		for _, item in ipairs(SettingsOptions) do
			---@type LibEditModeSettingObject
			local setting = {
				kind = item.kind == "dropdown" and LEM.SettingType.Dropdown or LEM.SettingType.Checkbox,
				name = item.name,
				desc = item.tooltip,
				default = SV:GetDefaultOption(item.key),
				get = function()
					return SV:GetOption(item.key)
				end,
				set = function(_, value)
					SV:SetOption(item.key, value)
					OnChange()
					if HasOptionsUnder(item.key) then
						LEM:RefreshFrameSettings(frame)
					end
				end,
				hidden = (item.barOnly or item.under) and function() return not IsShown(item) end or nil,
			}
			if item.kind == "dropdown" then
				setting.values = item.options
			end
			settings[#settings + 1] = setting
		end

		LEM:AddFrameSettings(frame, settings)

		LEM:RegisterCallback("enter", function()
			Visualization:SetEditing(true)
		end)

		LEM:RegisterCallback("exit", function()
			Visualization:SetEditing(false)
		end)

		if LEM:IsInEditMode() then
			Visualization:SetEditing(true)
		end
	end

	--
	-- MARK: Settings Panel
	--

	local function InitSettingsPanel()
		if not Settings or not Settings.RegisterVerticalLayoutCategory then
			return
		end

		local category = Settings.RegisterVerticalLayoutCategory(addonName)
		local initializers = {} ---@type table<string, table>

		for _, item in ipairs(SettingsOptions) do
			local setting = Settings.RegisterAddOnSetting(
				category,
				"TAXITIMER_" .. item.key:upper(),
				item.key,
				SV:GetOptions(),
				item.kind == "dropdown" and Settings.VarType.String or Settings.VarType.Boolean,
				item.name,
				SV:GetDefaultOption(item.key)
			)
			setting:SetValueChangedCallback(OnChange)
			local initializer
			if item.kind == "dropdown" then
				initializer = Settings.CreateDropdown(category, setting, function()
					local container = Settings.CreateControlTextContainer()
					for _, option in ipairs(item.options or {}) do
						container:Add(option.value, option.text)
					end
					return container:GetData()
				end, item.tooltip)
			else
				initializer = Settings.CreateCheckbox(category, setting, item.tooltip)
			end
			initializers[item.key] = initializer
			local parent = initializers[item.under or "mode"]
			if parent and (item.barOnly or item.under) then
				initializer:SetParentInitializer(parent, function() return IsShown(item) end)
			end
		end

		local collect = Settings.RegisterAddOnSetting(
			category,
			"TAXITIMER_COLLECT",
			"collect",
			SV:GetOptions(),
			Settings.VarType.Boolean,
			"Keep flights for analysis",
			SV:GetDefaultOption("collect")
		)
		Settings.CreateCheckbox(category, collect, "Keeps the flights that took another time than the estimate says, and the ones the addon does not know, in the saved variables of the addon (a few at most). The file can be shared to help improve the estimates.")

		if CreateSettingsButtonInitializer and StaticPopupDialogs and StaticPopup_Show then
			StaticPopupDialogs["TAXITIMER_WIPE"] = {
				text = "Remove the %d flights and %d gossip flights that are kept for analysis?",
				button1 = YES,
				button2 = NO,
				OnAccept = function()
					SV:WipeRecords()
				end,
				timeout = 0,
				whileDead = true,
				hideOnEscape = true,
			}
			local initializer = CreateSettingsButtonInitializer(
				"Saved flights",
				function()
					return format("Remove %d flights", (SV:CountRecords()))
				end,
				function()
					local flights, gossipFlights = SV:CountRecords()
					if flights + gossipFlights == 0 then
						return
					end
					StaticPopup_Show("TAXITIMER_WIPE", flights, gossipFlights)
				end,
				"Removes the flights that are kept for analysis. The estimates do not use them.",
				true
			)
			Settings.RegisterInitializer(category, initializer)
		end

		Settings.RegisterAddOnCategory(category)
	end

	SettingsUI = {}

	function SettingsUI:Init()
		InitEditMode()
		InitSettingsPanel()
	end

end

---@class AddOnFrame : Frame
local AddOn do

	AddOn = CreateFrame("Frame") ---@class AddOnFrame
	RegisterFrameEvent(AddOn, "ADDON_LOADED")

	local function CheckFrames()
		local numLoaded, numTotal = 0, 0
		for name, manifest in pairs(Frames) do
			local frame = _G[name] ---@type Frame?
			if frame then
				if not manifest.loaded then
					manifest.loaded = true
					manifest:OnLoad(frame)
				end
				numLoaded = numLoaded + 1
			end
			numTotal = numTotal + 1
		end
		return numLoaded == numTotal
	end

	---@param self AddOnFrame
	---@param event WowEvent
	---@param ... any
	AddOn:HookScript("OnEvent", function(self, event, ...)
		if event ~= "ADDON_LOADED" then
			return
		end
		local name = ... ---@type string
		if name == addonName then
			SV:Init()
			SettingsUI:Init()
		end
		if CheckFrames() then
			self:UnregisterEvent(event)
		end
	end)

	_G[format("SLASH_%s1", addonName)] = "/taxitimer"

	---@param message string?
	SlashCmdList[addonName] = function(message)
		---@type "debug"|"record"|"collect"|"wipe"?, string
		local command = strmatch(strlower(message or ""), "^%s*(%S+)")
		if command then
			if command == "debug" or command == "record" or command == "collect" then
				local newValue = not SV:GetOption(command)
				SV:SetOption(command, newValue)
				print("%s %s %s.", addonName, command, newValue and "enabled" or "disabled")
				return
			elseif command == "wipe" then
				local flights, gossipFlights = SV:WipeRecords()
				print("%s removed %d saved flights and %d gossip flights.", addonName, flights, gossipFlights)
				return
			end
		end
		print("%s commands:", addonName)
		print("    |cffFFFFFFdebug|r   (|cffFFFFFF%s|r) Enable destination tooltip information.", tostring(SV:GetOption("debug")))
		print("    |cffFFFFFFrecord|r  (|cffFFFFFF%s|r) Records every flight for later analysis.", tostring(SV:GetOption("record")))
		print("    |cffFFFFFFcollect|r (|cffFFFFFF%s|r) Records flights that differ from estimates for later analysis.", tostring(SV:GetOption("collect")))
		print("    |cffFFFFFFwipe|r    Removes the flights that are kept (%d flights, %d gossip flights).", SV:CountRecords())
	end

end

---@class GossipFlight
local GossipFlight do

	-- Gossip options that are flights: `gossipOptionID` to `{ fromAreaId, fromId, toAreaId, toId }`.
	---@type table<TaxiTimerLib-1.0_GameFlavor, table<number, { [1]: number, [2]: number, [3]: number, [4]: number }?>?>
	local GossipToFlightDB = {
		[TTL.FLAVOR.mainline] = {
			[33157] = { 1209, 62, 1209, 27 }, -- Nighthaven, Moonglade > Rut'theran Village, Teldrassil
			[33160] = { 1209, 63, 1209, 22 }, -- Nighthaven, Moonglade > Thunder Bluff, Mulgore
			[142212] = { 2276, 2928, 2276, 2962 }, -- Dornogal, Isle of Dorn > Gundargaz, The Ringing Deeps
		},
	}

	local GossipToFlight = GossipToFlightDB[TTL.Sim.FLAVOR] or {}

	local function SanitizeGossipMap()
		local invalid = {} ---@type number[]
		for id, flight in pairs(GossipToFlight) do
			local fromId, toId = flight[2], flight[4]
			if not TTL.IsFlightPathValid(fromId, toId) then
				invalid[#invalid + 1] = id
			end
		end
		if #invalid == 0 then
			return
		end
		for _, id in pairs(invalid) do
			local flight = GossipToFlight[id]
			GossipToFlight[id] = nil
			if flight and SV:GetOption("debug") then
				local fromId, toId = flight[2], flight[4]
				print("%s has no path from taxi node %d to %d for gossip option %d.", addonName, fromId, toId, id)
			end
		end
	end

	-- The flight of a gossip option, if it is one, and the taxi map it starts from.
	---@param gossipOptionID? nosecret<number>
	---@return number? fromAreaId
	---@return TaxiTimerLib-1.0_FlightInfo? info
	local function GetGossipFlightInfo(gossipOptionID)
		local flight = gossipOptionID and GossipToFlight[gossipOptionID]
		if not flight then
			return
		end
		local fromAreaId, fromId, toAreaId, toId = flight[1], flight[2], flight[3], flight[4]
		return fromAreaId, TTL.GameAPI.GetFlightInfoFromNodeIDs({ fromId, toId }, fromAreaId, toAreaId)
	end

	---@param guid? secret<string>
	---@return "creature"|"object"?, number?
	local function GetNPCInfoFromGUID(guid)
		if issecretvalue(guid) or not guid then
			return
		end
		local unitType, _, _, _, _, unitID = strsplit("-", guid)
		if unitType == "Creature" or unitType == "Vehicle" or unitType == "Pet" then
			return "creature", tonumber(unitID)
		elseif unitType == "GameObject" then
			return "object", tonumber(unitID)
		end
	end

	local gossipNPCGUID ---@type secret<string>?
	local gossipNPCName ---@type secret<string>?
	local gossipOptions ---@type secret<GossipOptionUIInfo[]>?

	local function RefreshGossipState()
		gossipNPCGUID = UnitGUID("npc")
		gossipNPCName = UnitName("npc")
		gossipOptions = C_GossipInfo.GetOptions()
	end

	---@param isIndex boolean
	---@param optionIndexOrID secret<number>
	---@return GossipOptionUIInfo?
	local function FindGossipOption(isIndex, optionIndexOrID)
		if not gossipOptions or issecretvalue(gossipOptions) or issecretvalue(optionIndexOrID) then
			return
		end
		local key = isIndex and "orderIndex" or "gossipOptionID" ---@type keyof GossipOptionUIInfo
		for _, option in pairs(gossipOptions) do
			local value = option[key] ---@type secret<any>
			if not issecretvalue(value) and value == optionIndexOrID then
				if not issecretvalue(option.gossipOptionID) then
					return option
				end
				return
			end
		end
	end

	---@param npcType? "creature"|"object"
	---@param npcID? number
	---@param option GossipOptionUIInfo
	---@param text? string
	---@param confirmed? boolean
	local function CheckSelectedOption(npcType, npcID, option, text, confirmed)
		if confirmed == false then
			return
		end
		local fromAreaId, info = GetGossipFlightInfo(option.gossipOptionID)
		if info then
			GPS:Request(fromAreaId, info)
		else
			local npc = { type = npcType, id = npcID, name = not issecretvalue(gossipNPCName) and gossipNPCName or nil } ---@type GossipNPC
			GPS:Discover(option, npc, gossipOptions and not issecretvalue(gossipOptions) and gossipOptions or {})
		end
	end

	---@param isIndex boolean
	---@param optionIndexOrID secret<number>
	---@param text? string
	---@param confirmed? boolean
	local function ResolveSelectedOption(isIndex, optionIndexOrID, text, confirmed)
		local option = FindGossipOption(isIndex, optionIndexOrID)
		if option then
			local npcType, npcID = GetNPCInfoFromGUID(gossipNPCGUID)
			CheckSelectedOption(npcType, npcID, option, text, confirmed)
		end
	end

	---@param optionID number
	---@param text? string
	---@param confirmed? boolean
	hooksecurefunc(C_GossipInfo, "SelectOption", function(optionID, text, confirmed)
		ResolveSelectedOption(false, optionID, text, confirmed)
	end)

	---@param orderIndex number
	---@param text? string
	---@param confirmed? boolean
	hooksecurefunc(C_GossipInfo, "SelectOptionByIndex", function(orderIndex, text, confirmed)
		ResolveSelectedOption(true, orderIndex, text, confirmed)
	end)

	RegisterFrameEvent(AddOn, "GOSSIP_SHOW")
	RegisterFrameEvent(AddOn, "GOSSIP_OPTIONS_REFRESHED")

	---@param self AddOnFrame
	---@param event WowEvent
	---@param ... any
	AddOn:HookScript("OnEvent", function(self, event, ...)
		if event == "GOSSIP_SHOW" then
			SanitizeGossipMap()
			RefreshGossipState()
		elseif event == "GOSSIP_OPTIONS_REFRESHED" then
			RefreshGossipState()
		end
	end)

	--
	-- MARK: GossipFrame
	--

	if GossipTitleButtonMixin then

		---@param button GossipTitleButton
		hooksecurefunc(GossipTitleButtonMixin, "OnEnter", function(button)
			local data = button.GetElementData and button:GetElementData()
			if not data or data.buttonType ~= GOSSIP_BUTTON_TYPE_OPTION then
				return
			end
			local optionID = data.info.gossipOptionID
			if issecretvalue(optionID) then
				return
			end
			local _, info = GetGossipFlightInfo(optionID)
			if not info then
				return
			end
			if GameTooltip:GetOwner() ~= button or not GameTooltip:IsShown() then
				GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
			else
				GameTooltip:AddLine(" ")
			end
			AddFlightTooltipLines(info, true)
			GameTooltip:Show()
		end)

		---@param button GossipTitleButton
		hooksecurefunc(GossipTitleButtonMixin, "OnLeave", function(button)
			if GameTooltip:GetOwner() == button then
				GameTooltip:Hide()
			end
		end)

	end

end

-- TaxiTimerAPI
-- Legacy global, still supported. `LibStub("TaxiTimerLib-1.0")` offers the same.
---@class TaxiTimerAPI
_G.TaxiTimerAPI = {
	GetNodeFromSlotIndex = function(...) return TTL.GameAPI.GetNodeFromSlotIndex(...) end,
	GetFlightInfo = function(...) return TTL.GameAPI.GetFlightInfo(...) end,
	GetFlightTime = function(...) return TTL.GameAPI.GetFlightTime(...) end,
}
