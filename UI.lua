local _, ns = ...

local UI = {}
ns.UI = UI

local GOLD = { 1.00, 0.82, 0.20 }
local WHITE = { 1.00, 1.00, 1.00 }
local MUTED = { 0.66, 0.62, 0.54 }
local GREEN = { 0.35, 1.00, 0.45 }
local RED = { 1.00, 0.45, 0.40 }
local BLUE = { 0.45, 0.75, 1.00 }
local PURPLE = { 0.80, 0.55, 1.00 }
local ORANGE = { 1.00, 0.60, 0.25 }

local FONT = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
local HUD_W, HUD_H = 300, 146
local SUMMARY_W = 380
local SUMMARY_H = 190
local SUMMARY_LINE_TOP = 125 -- y of the first breakdown line
local SUMMARY_ROW_STEP = 20
local SUMMARY_LINE_POOL = 14
local DEFAULT_X, DEFAULT_Y = 0, 180
local SUMMARY_SECONDS = 60
local REPORT_FADE_OUT = 0.3 -- quick fade once a report is dismissed or its time is up

local hud, titleText, rankText
local manaHolder, manaValue, manaLabel
local lastText, lastIcon, gainText, savedText, castsText
local floatLabel, floatGroup, manaGroup
local hudFadeIn, hudFadeOut

local IDLE_H = 58 -- between-fights panel height (same width as the HUD)
local idle, idleTitle, idleRank, idleIcon, idleLast

local summary, summaryTitle, sumNote
local sumStreakLabel, sumStreakValue, sumStreakBadge
local sumManaLabel, sumManaValue, sumManaBadge
local sumDeltaLabel, sumDeltaValue
local sumDivider
local sumLines = {}
local sumFooter, sumFooter2
local summaryFadeIn, summaryFadeOut
local summaryToken = 0
local summaryOnHidden -- called once the report has gone away (demo chaining)
local summaryHasTalent = true -- the frame layout currently applied
local SUMMARY_NOTE_TOP = 74 -- first line when the streak / mana columns are hidden
local SUMMARY_NOTE_H = 78

local RUN_LINE_POOL = 18
local RUN_LINE_TOP = 66
local runReport, runTitle, runSubtitle, runDivider
local runLines = {}
local runFooter, runFooter2
local runFadeIn, runFadeOut
local runToken = 0
local runOnHidden -- called once the report has gone away (demo chaining)

local function setColor(fs, c)
	fs:SetTextColor(c[1], c[2], c[3])
end

local function newText(parent, size, color, flags)
	local fs = parent:CreateFontString(nil, "OVERLAY")
	fs:SetFont(FONT, size, flags or "OUTLINE")
	fs:SetJustifyH("LEFT")
	if color then
		setColor(fs, color)
	end
	return fs
end

local function streakColor(streak)
	if streak >= 15 then
		return ORANGE
	elseif streak >= 10 then
		return PURPLE
	elseif streak >= 6 then
		return BLUE
	elseif streak >= 3 then
		return GREEN
	end
	return WHITE
end

local function createPanel(name)
	local f = CreateFrame("Frame", name, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
	f:SetFrameStrata("MEDIUM")
	f:SetClampedToScreen(true)
	if f.SetBackdrop then
		f:SetBackdrop({
			bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
			edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			tile = true,
			tileSize = 16,
			edgeSize = 16,
			insets = { left = 4, right = 4, top = 4, bottom = 4 },
		})
		f:SetBackdropColor(0.04, 0.03, 0.08, 0.90)
		f:SetBackdropBorderColor(0.72, 0.55, 0.22, 0.95)
	else
		local bg = f:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		bg:SetColorTexture(0.04, 0.03, 0.08, 0.90)
	end
	return f
end

-- ---------------------------------------------------------------------------
-- HUD (shown while in combat)
-- ---------------------------------------------------------------------------

local placeIdle
local buildTimerRows

-- The window is anchored by its TOP edge (the saved spot is where the base
-- window sits), so the timers table added under the HUD grows it downwards
-- instead of pushing the mana line up off its place.
local function placeHud()
	if not hud then
		return
	end
	local db = ns.db
	local x = db and db.x or DEFAULT_X
	local y = db and db.y or DEFAULT_Y
	hud:ClearAllPoints()
	hud:SetPoint("TOP", UIParent, "CENTER", x, y + HUD_H / 2)
end

local function saveHudPosition()
	local db = ns.db
	if not db or not hud then
		return
	end
	local cx = hud:GetCenter()
	local top = hud:GetTop()
	local px, py = UIParent:GetCenter()
	if cx and top and px and py then
		db.x = cx - px
		db.y = (top - py) - HUD_H / 2
	end
	placeIdle()
end

placeIdle = function()
	if not idle then
		return
	end
	local db = ns.db
	local x = db and db.x or DEFAULT_X
	local y = db and db.y or DEFAULT_Y
	-- Top edge lines up with the combat HUD, so it shows where the player put the HUD.
	idle:ClearAllPoints()
	idle:SetPoint("CENTER", UIParent, "CENTER", x, y + (HUD_H - IDLE_H) / 2)
end

local function saveIdlePosition()
	local db = ns.db
	if not db or not idle then
		return
	end
	local cx, cy = idle:GetCenter()
	local px, py = UIParent:GetCenter()
	if cx and cy and px and py then
		db.x = cx - px
		db.y = (cy - py) - (HUD_H - IDLE_H) / 2
	end
end

function UI.Create()
	if hud then
		return
	end
	hud = createPanel("StevePriestHelperFrame")
	hud:SetSize(HUD_W, HUD_H)
	hud:SetMovable(true)
	hud:EnableMouse(true)
	hud:RegisterForDrag("LeftButton")
	hud:SetScript("OnDragStart", function(self)
		self:StartMoving()
	end)
	hud:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		saveHudPosition()
	end)
	hud:Hide()

	titleText = newText(hud, 12, GOLD)
	titleText:SetPoint("TOPLEFT", 12, -9)
	titleText:SetText("Steve Priest Helper")

	rankText = newText(hud, 11, GOLD)
	rankText:SetPoint("TOPRIGHT", -12, -9)
	rankText:SetJustifyH("RIGHT")

	-- Live mana change since the fight started.
	manaHolder = CreateFrame("Frame", nil, hud)
	manaHolder:SetSize(120, 34)
	manaHolder:SetPoint("TOPLEFT", 12, -26)
	manaHolder:SetScale(1)

	manaValue = newText(manaHolder, 26, WHITE)
	manaValue:SetPoint("LEFT", 0, 0)
	manaValue:SetText("0%")

	manaLabel = newText(manaHolder, 11, MUTED)
	manaLabel:SetPoint("LEFT", manaValue, "RIGHT", 6, -6)
	manaLabel:SetText("MANA")

	-- the icon of the spell you cast last, a touch bigger than the timer icons
	lastIcon = hud:CreateTexture(nil, "ARTWORK")
	lastIcon:SetSize(22, 22)
	lastIcon:SetPoint("TOPLEFT", 12, -64)
	lastIcon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	lastIcon:Hide()

	lastText = newText(hud, 12, WHITE)
	lastText:SetPoint("TOPLEFT", 40, -68)
	lastText:SetText("Last heal: -")

	gainText = newText(hud, 12, GREEN)
	gainText:SetPoint("TOPRIGHT", -12, -68)
	gainText:SetJustifyH("RIGHT")
	gainText:SetText("")

	savedText = newText(hud, 12, GOLD)
	savedText:SetPoint("BOTTOMLEFT", 12, 12)
	savedText:SetText("Mana saved: 0")

	-- heals cast this fight, next to the mana saved (with the talent the mana
	-- saved takes the corner, so the count moves to the other side)
	castsText = newText(hud, 11, MUTED)
	castsText:SetPoint("BOTTOMRIGHT", -12, 12)
	castsText:SetJustifyH("RIGHT")
	castsText:SetText("")

	-- A "+N MANA" pop that rises and fades, like damage text.
	floatLabel = newText(hud, 18, GREEN)
	floatLabel:SetPoint("CENTER", hud, "TOP", 0, 4)
	floatLabel:SetAlpha(0)
	floatGroup = floatLabel:CreateAnimationGroup()
	local rise = floatGroup:CreateAnimation("Translation")
	rise:SetOffset(0, 26)
	rise:SetDuration(0.9)
	local fade = floatGroup:CreateAnimation("Alpha")
	fade:SetFromAlpha(1)
	fade:SetToAlpha(0)
	fade:SetDuration(0.9)
	floatGroup:SetScript("OnFinished", function()
		floatLabel:SetAlpha(0)
	end)

	manaGroup = manaHolder:CreateAnimationGroup()
	local scale = manaGroup:CreateAnimation("Scale")
	if scale.SetScaleFrom then
		scale:SetScaleFrom(1.4, 1.4)
		scale:SetScaleTo(1, 1)
	else
		scale:SetScale(1, 1)
	end
	scale:SetDuration(0.16)
	scale:SetSmoothing("OUT")
	manaGroup:SetScript("OnFinished", function()
		manaHolder:SetScale(1)
	end)

	hudFadeIn = hud:CreateAnimationGroup()
	local fi = hudFadeIn:CreateAnimation("Alpha")
	fi:SetFromAlpha(0)
	fi:SetToAlpha(1)
	fi:SetDuration(0.18)
	-- Without this the alpha snaps back to its starting value when the group
	-- finishes, so the window would flash and vanish.
	if hudFadeIn.SetToFinalAlpha then
		hudFadeIn:SetToFinalAlpha(true)
	end
	hudFadeIn:SetScript("OnFinished", function()
		hud:SetAlpha(1)
	end)

	hudFadeOut = hud:CreateAnimationGroup()
	local fo = hudFadeOut:CreateAnimation("Alpha")
	fo:SetFromAlpha(1)
	fo:SetToAlpha(0)
	fo:SetDuration(0.35)
	if hudFadeOut.SetToFinalAlpha then
		hudFadeOut:SetToFinalAlpha(true)
	end
	hudFadeOut:SetScript("OnFinished", function()
		if hud then
			hud:Hide()
		end
	end)

	placeHud()
	placeIdle()
	buildTimerRows()
end

function UI.ShowHud()
	if not hud then
		UI.Create()
	end
	if idle then
		idle:Hide()
	end
	hudFadeOut:Stop()
	hudFadeIn:Stop()
	placeHud()
	hud:SetAlpha(0)
	hud:Show()
	hudFadeIn:Play()
end

function UI.HideHud()
	if not hud or not hud:IsShown() then
		return
	end
	hudFadeIn:Stop()
	hudFadeOut:Stop()
	hudFadeOut:Play()
end

local function showFloat(text, color)
	if not floatGroup then
		return
	end
	floatGroup:Stop()
	floatLabel:ClearAllPoints()
	floatLabel:SetPoint("CENTER", hud, "TOP", 0, 4)
	floatLabel:SetText(text)
	setColor(floatLabel, color or GREEN)
	floatLabel:SetAlpha(1)
	floatGroup:Play()
end

local function pulseMana()
	if not manaGroup then
		return
	end
	manaHolder:SetScale(1)
	manaGroup:Stop()
	manaGroup:Play()
end

-- The spell's own icon: by name first, then by the ranks from the spell table.
local function spellTexture(identifier)
	if identifier == nil then
		return nil
	end
	local usable = function(tex)
		return not ns.IsHidden(tex) and (type(tex) == "string" or type(tex) == "number") and tex ~= ""
			and tex ~= 0
	end
	local C_Spell = rawget(_G, "C_Spell")
	if C_Spell and C_Spell.GetSpellTexture then
		local ok, tex = pcall(C_Spell.GetSpellTexture, identifier)
		if ok and usable(tex) then
			return tex
		end
	end
	local fn = rawget(_G, "GetSpellTexture")
	if fn then
		local ok, tex = pcall(fn, identifier)
		if ok and usable(tex) then
			return tex
		end
	end
end

local function healIcon(name)
	if not name then
		return nil
	end
	local tex = spellTexture(name)
	if tex then
		return tex
	end
	if ns.HealRanks then
		for _, id in ipairs(ns.HealRanks(name)) do
			tex = spellTexture(id)
			if tex then
				return tex
			end
		end
	end
end

local function setLastHeal(name)
	if name then
		lastText:SetText("Last heal: " .. name)
		local tex = healIcon(name)
		if tex then
			lastIcon:SetTexture(tex)
			lastIcon:Show()
		else
			lastIcon:Hide()
		end
	else
		lastText:SetText("Last heal: -")
		lastIcon:Hide()
	end
end

-- The "+N MANA" / "NO BONUS (...) line under the last heal. The reasons are
-- short, and when a long spell name leaves no room for them the line drops a
-- size and finally to a bare "NO BONUS", so the two lines never run together.
local function setGainText(st)
	gainText:SetFont(FONT, 12, "OUTLINE") -- a tight fit may have shrunk it last time
	if (st.pct or 0) <= 0 then
		gainText:SetText("")
		return
	end
	if st.lastKind == "discount" then
		gainText:SetText("+" .. ns.FormatNumber(st.lastGain or 0) .. " MANA")
		setColor(gainText, GREEN)
		return
	elseif st.lastKind == "same" then
		gainText:SetText("NO BONUS (same)")
		-- a cheap spell (Lesser Heal) repeating is no mistake: no red for it
		setColor(gainText, st.lastCheap and BLUE or RED)
	elseif st.lastKind == "first" then
		gainText:SetText("NO BONUS (first)")
		setColor(gainText, MUTED)
	else
		gainText:SetText("")
		return
	end
	if not (gainText.GetStringWidth and lastText.GetStringWidth) then
		return
	end
	-- "Last heal: <name>" on the left, this line on the right, 10 px between them
	local room = HUD_W - 40 - 12 - 10
	local function used()
		return (lastText:GetStringWidth() or 0) + (gainText:GetStringWidth() or 0)
	end
	if used() > room then
		gainText:SetFont(FONT, 11, "OUTLINE")
		if used() > room then
			gainText:SetText("NO BONUS")
			if used() > room then
				-- a very long spell name: the spell icon says it anyway, so the
				-- "Last heal: " words go instead of running into each other
				lastText:SetText(st.lastHeal or "-")
			end
		end
	end
end

function UI.UpdateHud(st)
	st = st or ns.state
	if not hud then
		return
	end
	if st == ns.state and not st.inCombat then
		-- the window lingers after a fight with the fight's numbers (the mana
		-- delta, mana saved and heals cast do not follow the player around), but
		-- the last heal and its bonus still show what was cast since
		if st.lastHeal then
			setLastHeal(st.lastHeal)
		end
		setGainText(st)
		return
	end
	local hasTalent = (st.pct or 0) > 0
	if hasTalent then
		rankText:SetText(("%d/%d  -  %d%%"):format(st.points or 0, ns.MAX_LITANY_POINTS or 2, st.pct or 0))
		setColor(rankText, GOLD)
	else
		rankText:SetText("no Litany of Light")
		setColor(rankText, MUTED)
	end

	-- Live mana change since the fight started: the reading is taken fresh for
	-- the real fight, the demo keeps its own sample value.
	local live = st == ns.state and ns.Mana ~= nil
	local nowPct = st.manaNow
	local nowText
	if live then
		nowPct = ns.Mana.Percent()
		if not nowPct then
			-- the client only gives the mana as a secret value: show the percent
			-- itself, the difference cannot be computed on a secret
			nowText = ns.Mana.Text()
		end
	end
	st.manaNow = nowPct
	st.manaNowText = nowText

	local before = st.manaBefore
	if before and nowPct then
		local diff = nowPct - before
		manaValue:SetText(diff > 0 and ("+%d%%"):format(diff) or ("%d%%"):format(diff))
		if diff > 0 then
			setColor(manaValue, BLUE)
		elseif diff < 0 then
			setColor(manaValue, RED)
		else
			setColor(manaValue, WHITE)
		end
		manaLabel:SetText(("MANA  from %d%%"):format(before))
	elseif nowText then
		-- The client only gives the mana as a secret value: the % can be shown
		-- but not compared, so the colour comes from the change the addon can
		-- account for (refunds + regen - spell costs).
		manaValue:SetText(nowText)
		local delta = live and ns.LiveManaDelta and ns.LiveManaDelta() or nil
		if delta and delta > 0 then
			setColor(manaValue, BLUE)
		elseif delta and delta < 0 then
			setColor(manaValue, RED)
		else
			setColor(manaValue, WHITE)
		end
		local beforeText = st.manaBeforeText
		if beforeText then
			manaLabel:SetText("MANA  from " .. beforeText)
		else
			manaLabel:SetText("MANA")
		end
	else
		manaValue:SetText("-")
		setColor(manaValue, MUTED)
		manaLabel:SetText("MANA")
	end

	setLastHeal(st.lastHeal)

	setGainText(st)

	if not hasTalent then
		savedText:SetText(("Heals cast: %d"):format(st.casts or 0))
		castsText:SetText("")
		return
	end

	savedText:SetText("Mana saved: " .. ns.FormatNumber(st.manaSaved or 0))
	castsText:SetText(("Heals cast: %d"):format(st.casts or 0))
end

function UI.ShowGainPop(gain)
	if not hud or not hud:IsShown() then
		return
	end
	showFloat("+" .. ns.FormatNumber(gain or 0) .. " MANA", GREEN)
end

function UI.OnDiscount(name, gain, st)
	st = st or ns.state
	UI.UpdateHud(st)
	UI.ShowGainPop(gain)
	pulseMana()
end

function UI.OnNoDiscount(name, kind, st)
	UI.UpdateHud(st or ns.state)
end

-- ---------------------------------------------------------------------------
-- Between fights in a dungeon / raid: the last heal, at the HUD's spot
-- ---------------------------------------------------------------------------

local function buildIdle()
	if idle then
		return
	end
	idle = createPanel("StevePriestHelperIdleFrame")
	idle:SetSize(HUD_W, IDLE_H)
	idle:SetMovable(true)
	idle:EnableMouse(true)
	idle:RegisterForDrag("LeftButton")
	idle:SetScript("OnDragStart", function(self)
		self:StartMoving()
	end)
	idle:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		saveIdlePosition()
		placeHud()
		placeIdle()
	end)
	idle:Hide()

	idleTitle = newText(idle, 12, GOLD)
	idleTitle:SetPoint("TOPLEFT", 12, -9)
	idleTitle:SetText("LITANY OF LIGHT")

	idleRank = newText(idle, 11, GOLD)
	idleRank:SetPoint("TOPRIGHT", -12, -9)
	idleRank:SetJustifyH("RIGHT")
	idleRank:SetText("")

	-- the same spell icon the combat HUD puts next to its last heal
	idleIcon = idle:CreateTexture(nil, "ARTWORK")
	idleIcon:SetSize(22, 22)
	idleIcon:SetPoint("TOPLEFT", 12, -25)
	idleIcon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	idleIcon:Hide()

	idleLast = newText(idle, 16, WHITE)
	idleLast:SetPoint("TOPLEFT", 40, -27)
	idleLast:SetText("Last heal: -")
end

function UI.UpdateIdleHud(st)
	if not idle or not idle:IsShown() then
		return
	end
	st = st or ns.state
	local hasTalent = (st.pct or 0) > 0
	if hasTalent then
		idleRank:SetText(("%d/%d  -  %d%%"):format(st.points or 0, ns.MAX_LITANY_POINTS or 2, st.pct or 0))
		setColor(idleRank, GOLD)
	else
		idleRank:SetText("no Litany of Light")
		setColor(idleRank, MUTED)
	end
	if st.lastHeal then
		idleLast:SetText("Last heal: " .. st.lastHeal)
		local tex = healIcon(st.lastHeal)
		if tex then
			idleIcon:SetTexture(tex)
			idleIcon:Show()
		else
			idleIcon:Hide()
		end
	else
		idleLast:SetText("Last heal: -")
		idleIcon:Hide()
	end
end

function UI.ShowIdleHud(st)
	buildIdle()
	placeIdle()
	idle:Show()
	UI.UpdateIdleHud(st)
end

function UI.HideIdleHud()
	if idle and idle:IsShown() then
		idle:Hide()
	end
end

-- ---------------------------------------------------------------------------
-- Priest timers: every party member's Renew and shield state, under the HUD
-- ---------------------------------------------------------------------------

local TIMER_ROW_STEP = 18
local TIMER_MAX_ROWS = 20 -- enough for a filtered raid list (tanks, healers, active dps)
local TIMER_ROW_TOP = -112 -- first row, right under the last-heal line of the HUD
local TIMER_RENEW_OFFSET = -80 -- Renew sits this far left of the Shield column
local CLASS_ICONS = "Interface\\TargetingFrame\\UI-Classes-Circles"
local renewHeader, shieldHeader
local timerRows = {}
local clickButtons = {} -- [unit] = invisible secure button that targets that unit

-- Class of a unit ("PRIEST"), and its colour for the name.
local function unitClass(unit)
	if not unit then
		return nil
	end
	local ok, _, classFile = pcall(UnitClass, unit)
	if ok and type(classFile) == "string" and not ns.IsHidden(classFile) then
		return classFile
	end
end

-- The role the game assigned to a unit (dungeon finder / role check):
-- "groupfinder-icon-role-large-*" atlas names, nil when there is no role.
local ROLE_ICONS = {
	TANK = "groupfinder-icon-role-large-tank",
	HEALER = "groupfinder-icon-role-large-heal",
	DAMAGER = "groupfinder-icon-role-large-dps",
}

local function unitRole(unit)
	local fn = rawget(_G, "UnitGroupRolesAssigned")
	if not fn or not unit then
		return nil
	end
	local ok, role = pcall(fn, unit)
	if not ok or ns.IsHidden(role) or type(role) ~= "string" then
		return nil
	end
	return ROLE_ICONS[role]
end

local function classColor(classFile)
	local colors = classFile and (rawget(_G, "CUSTOM_CLASS_COLORS") or rawget(_G, "RAID_CLASS_COLORS"))
	local c = colors and colors[classFile]
	if c and type(c.r) == "number" then
		return { c.r, c.g, c.b }
	end
	return WHITE
end

-- health bar colours (red under 30 %, yellow 30-60 %, green above)
local HP_COLORS = {
	{ 0.90, 0.25, 0.20 },
	{ 0.92, 0.78, 0.22 },
	{ 0.25, 0.80, 0.35 },
}
local HP_BAR_W = HUD_W - 16 -- the row is HUD_W - 24 wide and the bar starts 4 px left of it

-- The health bar behind one row. Plain numbers when the client shows health; in
-- a fight the values are the engine's secret answers (see Health.lua) and are
-- handed to the setters as they are - never compared or checked in Lua.
local function drawRowHealth(row, data)
	local health = ns.Health
	local bar = health and health.Bar and health.Bar(data.unit, data.hpPct, HP_BAR_W)
	for band = 1, 3 do
		local tex = row.hp[band]
		if bar and bar.hasAlpha[band] then
			pcall(tex.SetAlpha, tex, bar.alpha[band])
			if bar.hasWidth then
				if not pcall(tex.SetWidth, tex, bar.width) then
					pcall(tex.SetWidth, tex, HP_BAR_W)
				end
			else
				pcall(tex.SetWidth, tex, HP_BAR_W)
			end
			tex:Show()
		elseif tex:IsShown() then
			tex:Hide()
		end
	end
end

local TIMER_HEADER_SIZE = 16
local TIMER_HEADER_Y = -90 -- the icon row sits under "Last heal", inside the HUD
local RENEW_ICON_FILE = "Interface\\Icons\\Spell_Holy_Renew"
local SHIELD_ICON_FILE = "Interface\\Icons\\Spell_Holy_PowerWordShield"
local RENEW_ICON_SPELL, SHIELD_ICON_SPELL = 139, 17

-- The spell's icon when the client can hand it over, the known file otherwise.
local function spellIcon(spellID, fallback)
	local C_Spell = rawget(_G, "C_Spell")
	if C_Spell and C_Spell.GetSpellTexture then
		local ok, tex = pcall(C_Spell.GetSpellTexture, spellID)
		if ok and not ns.IsHidden(tex) and (type(tex) == "string" or type(tex) == "number") and tex ~= "" then
			return tex
		end
	end
	local fn = rawget(_G, "GetSpellTexture")
	if fn then
		local ok, tex = pcall(fn, spellID)
		if ok and not ns.IsHidden(tex) and (type(tex) == "string" or type(tex) == "number") and tex ~= "" then
			return tex
		end
	end
	return fallback
end

local function newHeaderIcon(parent, spellID, fallback)
	local tex = parent:CreateTexture(nil, "ARTWORK")
	tex:SetSize(TIMER_HEADER_SIZE, TIMER_HEADER_SIZE)
	tex:SetTexture(spellIcon(spellID, fallback))
	return tex
end

-- The timers table lives inside the combat window (the HUD), under the
-- "Last heal" line and above the "Mana saved" line.
buildTimerRows = function()
	if timerRows[1] or not hud then
		return
	end

	-- column headers: the spell's own icon over each value column
	shieldHeader = newHeaderIcon(hud, SHIELD_ICON_SPELL, SHIELD_ICON_FILE)
	shieldHeader:SetPoint("TOPRIGHT", -12, TIMER_HEADER_Y)
	shieldHeader:Hide()

	renewHeader = newHeaderIcon(hud, RENEW_ICON_SPELL, RENEW_ICON_FILE)
	renewHeader:SetPoint("TOPRIGHT", -12 + TIMER_RENEW_OFFSET, TIMER_HEADER_Y)
	renewHeader:Hide()

	for i = 1, TIMER_MAX_ROWS do
		local row = CreateFrame("Frame", nil, hud)
		row:SetSize(HUD_W - 24, 16)
		row:SetPoint("TOPLEFT", 12, TIMER_ROW_TOP - (i - 1) * TIMER_ROW_STEP)

		-- the health bar behind the row: one texture per colour band (red, yellow,
		-- green) so the engine can pick the colour even when health is secret
		row.hp = {}
		for band = 1, 3 do
			local tex = row:CreateTexture(nil, "BACKGROUND")
			tex:SetPoint("LEFT", -4, 0)
			tex:SetHeight(16)
			tex:SetWidth(0)
			local c = HP_COLORS[band]
			tex:SetColorTexture(c[1], c[2], c[3], 1)
			tex:SetAlpha(0)
			tex:Hide()
			row.hp[band] = tex
		end

		-- the character's portrait, then the class icon next to the name
		row.portrait = row:CreateTexture(nil, "ARTWORK")
		row.portrait:SetSize(16, 16)
		row.portrait:SetPoint("LEFT", 0, 0)
		row.portrait:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		row.portrait:Hide()

		row.classIcon = row:CreateTexture(nil, "ARTWORK")
		row.classIcon:SetSize(12, 12)
		row.classIcon:SetPoint("LEFT", 22, 0)
		row.classIcon:SetTexture(CLASS_ICONS)
		row.classIcon:Hide()

		-- the role the game gave them (tank / healer / damage)
		row.roleIcon = row:CreateTexture(nil, "ARTWORK")
		row.roleIcon:SetSize(12, 12)
		row.roleIcon:SetPoint("LEFT", 37, 0)
		row.roleIcon:Hide()

		row.label = newText(row, 12, WHITE)
		row.label:SetPoint("LEFT", 53, 0)

		row.renew = newText(row, 11, MUTED)
		row.renew:SetPoint("RIGHT", TIMER_RENEW_OFFSET, 0)
		row.renew:SetJustifyH("RIGHT")
		row.renew:SetText("-")

		row.value = newText(row, 12, WHITE)
		row.value:SetPoint("RIGHT", 0, 0)
		row.value:SetJustifyH("RIGHT")
		row:Hide()
		timerRows[i] = row
	end
end

-- A clickable area over a row that targets that member. It is a secure action
-- button (unit attribute fixed at creation, out of combat), so the click also
-- works inside a fight, where the game blocks plain targeting.
local function clickButton(unit)
	if not unit then
		return nil
	end
	local button = clickButtons[unit]
	if button then
		return button
	end
	if rawget(_G, "InCombatLockdown") and InCombatLockdown() then
		return nil -- attributes may only be written out of combat
	end
	-- Parented to UIParent, never to the panel: a frame with a secure child
	-- cannot be shown or hidden in combat, and the panel has to do both.
	local secure, frame = pcall(CreateFrame, "Button", nil, UIParent, "SecureActionButtonTemplate")
	secure = secure and frame ~= nil
	if not secure then
		frame = CreateFrame("Button", nil, UIParent)
		frame:EnableMouse(true)
	end
	frame:SetSize(HUD_W - 24, 16)
	pcall(frame.RegisterForClicks, frame, "LeftButtonUp")
	if secure then
		-- the template's own OnClick does the targeting: it must not be replaced
		pcall(function()
			frame:SetAttribute("type1", "target")
			frame:SetAttribute("unit1", unit)
		end)
	else
		frame:SetScript("OnClick", function(self)
			local fn = rawget(_G, "TargetUnit")
			if fn then
				pcall(fn, self.unit)
			end
		end)
	end
	frame:SetFrameLevel((hud and hud:GetFrameLevel() or 1) + 5)
	frame:SetScript("OnEnter", function(self)
		if GameTooltip and self.targetName then
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:AddLine("Target " .. self.targetName)
			GameTooltip:Show()
		end
	end)
	frame:SetScript("OnLeave", function()
		if GameTooltip then
			GameTooltip:Hide()
		end
	end)
	frame.unit = unit
	frame:Hide()
	clickButtons[unit] = frame
	return frame
end

-- Puts a button over row i. A failed move (the game can refuse one in combat)
-- keeps it hidden so a click can never land on the wrong member.
local function placeClickButton(button, i)
	local moved = pcall(function()
		button:ClearAllPoints()
		button:SetPoint("TOPLEFT", hud, "TOPLEFT", 12, TIMER_ROW_TOP - (i - 1) * TIMER_ROW_STEP)
	end)
	if not moved then
		pcall(button.Hide, button)
		return false
	end
	return pcall(button.Show, button)
end

-- One row per party member: RENEW (seconds left, or "-") and SHIELD (seconds
-- until Power Word: Shield can be used again, or READY). The row is
-- highlighted gold while Weakened Soul is up (hotter orange in the last
-- seconds) and blue while only the shield itself is still on them.
-- The panel only shows in combat and for TIMER_LINGER seconds after a fight
-- ends, so it is out of the way while questing or between pulls.
local TIMER_LINGER = 10
local timerShowUntil = 0

local function playerInCombat()
	local fn = rawget(_G, "UnitAffectingCombat")
	if not fn then
		return false
	end
	local ok, value = pcall(fn, "player")
	if not ok or ns.IsHidden(value) then
		return false
	end
	return value == true
end

local function timerWindowOpen()
	if playerInCombat() then
		return true
	end
	if ns.Timers and ns.Timers.InDemo and ns.Timers.InDemo() then
		return true
	end
	return GetTime() < timerShowUntil
end

-- Called when a fight starts (the panel is up from that moment on).
function UI.TimerCombatStart()
	timerShowUntil = math.huge
end

-- Called when a fight ends: the panel stays for TIMER_LINGER seconds, then hides itself.
function UI.TimerCombatEnd()
	timerShowUntil = GetTime() + TIMER_LINGER
end

-- True while the combat window is up (a fight, or the 10 s after it).
function UI.CombatWindowOpen()
	return timerWindowOpen()
end

function UI.UpdateTimerPanel()
	if not timerWindowOpen() then
		UI.HideTimerPanel("combat window closed")
		if hud and hud:IsShown() and not playerInCombat() then
			UI.HideHud() -- the linger is over: the whole window fades out
		end
		return
	end
	local rows = ns.Timers and ns.Timers.Rows() or {}
	if ns.Timers and ns.Timers.DebugOn and ns.Timers.DebugOn() then
		ns.Timers.Debug(("panel: rows=%d %s"):format(#rows, ns.Timers.Snapshot()))
	end
	if #rows == 0 then
		UI.HideTimerPanel("no rows")
		return
	end
	if not hud or not hud:IsShown() then
		UI.HideTimerPanel("hud hidden")
		return
	end
	buildTimerRows()
	local shown = math.min(#rows, TIMER_MAX_ROWS)
	local coords = rawget(_G, "CLASS_ICON_TCOORDS")
	local placed = {}
	for i = 1, TIMER_MAX_ROWS do
		local row, data = timerRows[i], rows[i]
		if data then
			row.label:SetText(data.name)
			local classFile = data.class or unitClass(data.unit)
			setColor(row.label, classColor(classFile))
			local tc = coords and classFile and coords[classFile]
			if tc then
				row.classIcon:SetTexCoord(tc[1], tc[2], tc[3], tc[4])
				row.classIcon:Show()
			else
				row.classIcon:Hide()
			end
			local role = (data.role and ROLE_ICONS[data.role]) or unitRole(data.unit)
			if role and row.roleIcon.SetAtlas then
				if row.roleAtlas ~= role then
					row.roleAtlas = role
					row.roleIcon:SetAtlas(role, false)
				end
				row.roleIcon:Show()
			else
				row.roleAtlas = nil
				row.roleIcon:Hide()
			end
			if data.unit and rawget(_G, "SetPortraitTexture") then
				if row.portraitUnit ~= data.unit then
					row.portraitUnit = data.unit
					pcall(SetPortraitTexture, row.portrait, data.unit)
				end
				row.portrait:Show()
			else
				row.portraitUnit = nil
				row.portrait:Hide()
			end
			-- RENEW: seconds left, or a dash when it is not on them
			if data.renewLeft then
				local secs = math.ceil(data.renewLeft)
				row.renew:SetText(("%ds"):format(secs))
				setColor(row.renew, secs <= 3 and GOLD or GREEN)
			else
				row.renew:SetText("-")
				setColor(row.renew, MUTED)
			end
			-- SHIELD: seconds until it can be used again (Weakened Soul), or READY
			-- - blue while the shield itself is still on them (the absorb outlasts
			-- the debuff), green once it is really gone.
			if data.shieldLeft then
				local secs = math.ceil(data.shieldLeft)
				row.value:SetText(("%ds"):format(secs))
				setColor(row.value, secs <= 3 and GOLD or WHITE)
			else
				row.value:SetText("READY")
				setColor(row.value, data.shieldUp and BLUE or GREEN)
			end
			drawRowHealth(row, data)
			row:Show()
			-- the click target is a bonus: whatever happens to it, the row stays drawn
			local okClick, err = pcall(function()
				local button = clickButton(data.unit)
				if button then
					button.targetName = data.name
					if placeClickButton(button, i) then
						placed[button] = true
					end
				end
			end)
			if not okClick and ns.RecordError then
				ns.RecordError("timer click", err)
			end
		else
			row:Hide()
		end
	end
	for _, button in pairs(clickButtons) do
		if not placed[button] then
			pcall(button.Hide, button)
		end
	end
	-- the window grows by as many rows as are drawn
	local okPanel, err = pcall(function()
		hud:SetSize(HUD_W, HUD_H + shown * TIMER_ROW_STEP)
		if renewHeader then
			renewHeader:Show()
			shieldHeader:Show()
		end
	end)
	if not okPanel and ns.RecordError then
		ns.RecordError("timer panel", err)
	end
end

function UI.HideTimerPanel(why)
	local hadRows = timerRows[1] and timerRows[1]:IsShown()
	for i = 1, TIMER_MAX_ROWS do
		if timerRows[i] and timerRows[i]:IsShown() then
			timerRows[i]:Hide()
		end
	end
	for _, header in ipairs({ renewHeader, shieldHeader }) do
		if header and header:IsShown() then
			header:Hide()
		end
	end
	if hud and hadRows then
		pcall(hud.SetSize, hud, HUD_W, HUD_H)
	end
	if hadRows and ns.Timers and ns.Timers.DebugOn and ns.Timers.DebugOn() then
		ns.Timers.Debug("panel hidden (" .. tostring(why or "?") .. ") " .. ns.Timers.Snapshot())
	end
	for _, button in pairs(clickButtons) do
		pcall(button.Hide, button)
	end
end

-- ---------------------------------------------------------------------------
-- After-combat summary (shows, then fades away)
-- ---------------------------------------------------------------------------

-- A pool of "label ... value" rows used by the report panels. drawLines places
-- them from startY and returns the y of the last row.
local function newLinePool(parent, count)
	local pool = {}
	for i = 1, count do
		local line = CreateFrame("Frame", nil, parent)
		line:SetSize(SUMMARY_W - 32, 16)
		line.label = newText(line, 12, WHITE)
		line.label:SetPoint("LEFT", 0, 0)
		line.value = newText(line, 12, WHITE)
		line.value:SetPoint("RIGHT", 0, 0)
		line.value:SetJustifyH("RIGHT")
		line:Hide()
		pool[i] = line
	end
	return pool
end

local function drawLines(parent, pool, items, startY)
	local y = startY
	local lastTop = startY
	for i = 1, #pool do
		local line = pool[i]
		local item = items[i]
		if item then
			if item.header and i > 1 then
				y = y + 6
			end
			line:ClearAllPoints()
			line:SetPoint("TOP", parent, "TOP", 0, -y)
			if item.header then
				line.label:SetFont(FONT, 12, "OUTLINE")
				setColor(line.label, MUTED)
				line.value:SetFont(FONT, 14, "OUTLINE")
				setColor(line.value, WHITE)
			else
				line.label:SetFont(FONT, 12, "OUTLINE")
				setColor(line.label, WHITE)
				line.value:SetFont(FONT, 12, "OUTLINE")
				setColor(line.value, WHITE)
			end
			line.label:SetText(item.label)
			line.value:SetText(item.value)
			line:Show()
			if item.header and line.value.GetStringWidth then
				-- Long header values (the healing split) drop to 12 pt rather than
				-- run into the label on the left.
				local used = (line.label:GetStringWidth() or 0) + (line.value:GetStringWidth() or 0)
				if used + 12 > SUMMARY_W - 32 then
					line.value:SetFont(FONT, 12, "OUTLINE")
				end
			end
			lastTop = y
			y = y + SUMMARY_ROW_STEP
		else
			line:Hide()
		end
	end
	return lastTop
end

local function buildSummary()
	if summary then
		return
	end
	summary = createPanel("StevePriestHelperSummary")
	summary:SetFrameStrata("DIALOG")
	summary:SetSize(SUMMARY_W, SUMMARY_H)
	-- Right side of the screen so it does not sit on top of the loot roll (need/greed) frame.
	summary:SetPoint("RIGHT", UIParent, "RIGHT", -24, 0)
	summary:EnableMouse(true)
	summary:SetScript("OnMouseDown", function()
		UI.HideSummary()
	end)
	summary:Hide()

	summaryTitle = newText(summary, 16, GOLD)
	summaryTitle:SetPoint("TOP", 0, -12)
	summaryTitle:SetJustifyH("CENTER")
	summaryTitle:SetText("COMBAT REPORT")

	sumNote = newText(summary, 11, MUTED)
	sumNote:SetPoint("TOP", 0, -44)
	sumNote:SetJustifyH("CENTER")
	sumNote:SetText("Litany of Light not learned")
	sumNote:Hide()

	sumStreakLabel = newText(summary, 11, MUTED)
	sumStreakLabel:SetPoint("TOP", -118, -48)
	sumStreakLabel:SetJustifyH("CENTER")
	sumStreakLabel:SetText("MAX STREAK")

	sumStreakValue = newText(summary, 30, WHITE)
	sumStreakValue:SetPoint("TOP", -118, -62)
	sumStreakValue:SetJustifyH("CENTER")
	sumStreakValue:SetText("0")

	sumStreakBadge = newText(summary, 12, GREEN)
	sumStreakBadge:SetPoint("TOP", -118, -102)
	sumStreakBadge:SetJustifyH("CENTER")
	sumStreakBadge:SetText("")

	sumManaLabel = newText(summary, 11, MUTED)
	sumManaLabel:SetPoint("TOP", 0, -48)
	sumManaLabel:SetJustifyH("CENTER")
	sumManaLabel:SetText("MANA SAVED")

	sumManaValue = newText(summary, 30, GOLD)
	sumManaValue:SetPoint("TOP", 0, -62)
	sumManaValue:SetJustifyH("CENTER")
	sumManaValue:SetText("0")

	sumManaBadge = newText(summary, 12, GREEN)
	sumManaBadge:SetPoint("TOP", 0, -102)
	sumManaBadge:SetJustifyH("CENTER")
	sumManaBadge:SetText("")

	sumDeltaLabel = newText(summary, 11, MUTED)
	sumDeltaLabel:SetPoint("TOP", 118, -48)
	sumDeltaLabel:SetJustifyH("CENTER")
	sumDeltaLabel:SetText("MANA DELTA")

	sumDeltaValue = newText(summary, 26, WHITE)
	sumDeltaValue:SetPoint("TOP", 118, -62)
	sumDeltaValue:SetJustifyH("CENTER")
	sumDeltaValue:SetText("-")

	sumFooter = newText(summary, 11, WHITE)
	sumFooter:SetPoint("BOTTOM", 0, 32)
	sumFooter:SetJustifyH("CENTER")
	sumFooter:SetText("")

	sumFooter2 = newText(summary, 10, MUTED)
	sumFooter2:SetPoint("BOTTOM", 0, 14)
	sumFooter2:SetJustifyH("CENTER")
	sumFooter2:SetText("")

	sumDivider = summary:CreateTexture(nil, "ARTWORK")
	sumDivider:SetColorTexture(0.72, 0.55, 0.22, 0.35)
	sumDivider:SetHeight(1)
	sumDivider:SetPoint("TOPLEFT", 14, -119)
	sumDivider:SetPoint("TOPRIGHT", -14, -119)
	sumDivider:Hide()

	sumLines = newLinePool(summary, SUMMARY_LINE_POOL)

	summaryFadeIn = summary:CreateAnimationGroup()
	local fi = summaryFadeIn:CreateAnimation("Alpha")
	fi:SetFromAlpha(0)
	fi:SetToAlpha(1)
	fi:SetDuration(0.25)
	if summaryFadeIn.SetToFinalAlpha then
		summaryFadeIn:SetToFinalAlpha(true)
	end
	summaryFadeIn:SetScript("OnFinished", function()
		summary:SetAlpha(1)
	end)

	summaryFadeOut = summary:CreateAnimationGroup()
	local fo = summaryFadeOut:CreateAnimation("Alpha")
	fo:SetFromAlpha(1)
	fo:SetToAlpha(0)
	fo:SetDuration(REPORT_FADE_OUT)
	if summaryFadeOut.SetToFinalAlpha then
		summaryFadeOut:SetToFinalAlpha(true)
	end
	summaryFadeOut:SetScript("OnFinished", function()
		summary:Hide()
		summary:SetAlpha(1)
		local onHidden = summaryOnHidden
		summaryOnHidden = nil
		if onHidden then
			onHidden()
		end
	end)
end

local function overhealSuffix(amount, b)
	if b.hasOverheal and (amount or 0) > 0 then
		return ("  |cff9c9488(overheal %s)|r"):format(ns.FormatNumber(amount))
	end
	return ""
end

-- "-13%" in red, "+5%" in green, "0%" muted.
local function manaDiffTag(diff)
	if not diff then
		return ""
	end
	if diff > 0 then
		return ("|cff59ff73(+%d%%)|r"):format(diff)
	elseif diff < 0 then
		return ("|cffff7366(%d%%)|r"):format(diff)
	end
	return "|cff9c9488(0%)|r"
end

local function secondsSuffix(seconds)
	if (seconds or 0) <= 0 then
		return ""
	end
	return ("  |cff9c9488(%ds)|r"):format(math.floor(seconds + 0.5))
end

-- Fills the breakdown lines of the report - mana before/after the fight, the
-- healing from the game's damage meter and the mana the fight regenerated - or
-- hides them when there is nothing.
local function applyBreakdown(b, regen, mana, castStats)
	local lines = {}

	if mana and mana.before and mana.after then
		lines[#lines + 1] = { label = "Mana before combat", value = ("%d%%"):format(mana.before) }
		lines[#lines + 1] = { label = "Mana after combat", value = ("%d%%  %s"):format(mana.after, manaDiffTag(mana.diff)) }
	elseif mana and mana.beforeText and mana.afterText then
		-- the mana came only as secret values: the two readings can be shown,
		-- their difference cannot be worked out
		lines[#lines + 1] = { label = "Mana before combat", value = mana.beforeText }
		lines[#lines + 1] = { label = "Mana after combat", value = mana.afterText }
	end

	if b and ((b.total or 0) > 0 or (b.absorb or 0) > 0) then
		local total = b.split and ((b.cast or 0) + (b.instant or 0)) or (b.total or 0)
		local headValue = ns.FormatNumber(total)
		if b.split then
			headValue = headValue .. ("  |cff9c9488(instant %s / cast %s)|r"):format(
				ns.FormatNumber(b.instant or 0), ns.FormatNumber(b.cast or 0))
		end
		lines[#lines + 1] = { header = true, label = "HEALING DONE", value = headValue }
		if b.split then
			lines[#lines + 1] = { label = "Cast-time heals", value = ns.FormatNumber(b.cast or 0) .. overhealSuffix(b.castOverheal, b) }
			lines[#lines + 1] = { label = "Instant heals", value = ns.FormatNumber(b.instant or 0) .. overhealSuffix(b.instantOverheal, b) }
		else
			lines[#lines + 1] = { label = "Healing done", value = ns.FormatNumber(b.total or 0) .. overhealSuffix(b.overheal, b) }
		end
		if (b.absorb or 0) > 0 then
			lines[#lines + 1] = { label = "Shield absorb", value = ns.FormatNumber(b.absorb) }
		end
	end

	if regen then
		local total = (regen.inner or 0) + (regen.outer or 0)
		lines[#lines + 1] = { header = true, label = "MANA REGEN", value = ns.FormatNumber(total) }
		lines[#lines + 1] = { label = "In 5s rule (casting)", value = ns.FormatNumber(regen.inner or 0) .. secondsSuffix(regen.innerSeconds) }
		lines[#lines + 1] = { label = "Outside 5s rule", value = ns.FormatNumber(regen.outer or 0) .. secondsSuffix(regen.outerSeconds) }
	end

	-- Expensive (everything but Lesser Heal) against cheap heals, and how many
	-- of each went out paid in full - no Litany of Light discount on them.
	if castStats then
		local expensive = castStats.expensive or 0
		local cheap = castStats.cheap or 0
		if expensive + cheap > 0 then
			lines[#lines + 1] = { header = true, label = "CASTS", value = tostring(expensive + cheap) }
			lines[#lines + 1] = { label = "Expensive heals",
				value = ("%d  |cff9c9488(%d paid in full)|r"):format(expensive, castStats.expensiveFull or 0) }
			if cheap > 0 then
				lines[#lines + 1] = { label = "Cheap heals",
					value = ("%d  |cff9c9488(%d paid in full)|r"):format(cheap, castStats.cheapFull or 0) }
			end
		end
	end

	local lineTop = summaryHasTalent and SUMMARY_LINE_TOP or SUMMARY_NOTE_TOP
	if #lines == 0 then
		sumDivider:Hide()
		for i = 1, SUMMARY_LINE_POOL do
			sumLines[i]:Hide()
		end
		summary:SetSize(SUMMARY_W, summaryHasTalent and SUMMARY_H or SUMMARY_NOTE_H)
		return
	end
	while #lines > SUMMARY_LINE_POOL do
		lines[#lines] = nil
	end

	sumDivider:Show()
	local lastTop = drawLines(summary, sumLines, lines, lineTop)

	-- The footer sits 32 px above the bottom edge; leave 14 px under the last line
	-- (without the footer there is no footer to leave room for).
	summary:SetSize(SUMMARY_W, lastTop + (summaryHasTalent and 70 or 30))
end

function UI.ShowSummary(data, onHidden)
	buildSummary()
	summaryToken = summaryToken + 1
	local token = summaryToken
	summaryOnHidden = onHidden
	data = data or {}

	-- Without Litany of Light there is no streak and no mana saved: the report
	-- keeps the mana, healing and regen lines and drops the two columns.
	local hasTalent = data.hasTalent ~= false
	summaryHasTalent = hasTalent

	if hasTalent then
		sumStreakValue:SetText(tostring(data.maxStreak or 0))
		setColor(sumStreakValue, streakColor(data.maxStreak or 0))
		sumStreakBadge:SetText(data.newStreak and "NEW RECORD!" or "")

		sumManaValue:SetText(ns.FormatNumber(data.manaSaved or 0))
		sumManaBadge:SetText(data.newMana and "NEW RECORD!" or "")

		local delta = data.manaDelta
		if delta then
			local diff = delta.diff or 0
			local text = diff > 0 and ("+%d%%"):format(diff) or ("%d%%"):format(diff)
			if delta.estimated then
				text = "~" .. text -- worked out from costs, regen and refunds
			end
			sumDeltaValue:SetText(text)
			if diff > 0 then
				setColor(sumDeltaValue, GREEN)
			elseif diff < 0 then
				setColor(sumDeltaValue, RED)
			else
				setColor(sumDeltaValue, WHITE)
			end
		else
			sumDeltaValue:SetText("-")
			setColor(sumDeltaValue, MUTED)
		end

		sumFooter:SetText(("Best: %d streak / %s mana"):format(data.bestStreak or 0, ns.FormatNumber(data.bestMana or 0)))
		sumFooter2:SetText(("Lifetime saved: %s mana in %d fights"):format(
			ns.FormatNumber(data.totalMana or 0), data.fights or 0))
	else
		sumFooter:SetText("")
		sumFooter2:SetText("")
	end

	local columnWidgets = {
		sumStreakLabel, sumStreakValue, sumStreakBadge,
		sumManaLabel, sumManaValue, sumManaBadge,
		sumDeltaLabel, sumDeltaValue,
		sumFooter, sumFooter2,
	}
	for _, w in ipairs(columnWidgets) do
		if hasTalent then
			w:Show()
		else
			w:Hide()
		end
	end
	if hasTalent then
		sumNote:Hide()
	else
		sumNote:Show()
	end

	applyBreakdown(data.breakdown, data.regen, data.mana, data.castStats)
	UI.HideRunReport(true) -- the fight report takes the spot

	summaryFadeIn:Stop()
	summaryFadeOut:Stop()
	summary:SetAlpha(0)
	summary:Show()
	summaryFadeIn:Play()

	C_Timer.After(SUMMARY_SECONDS, function()
		if token ~= summaryToken then
			return
		end
		if summary and summary:IsShown() then
			summaryFadeOut:Stop()
			summaryFadeOut:Play()
		end
	end)
end

-- The damage meter can lag a moment behind the end of combat: the report is
-- already on screen and the healing block fills in as soon as the data is there.
function UI.UpdateBreakdown(breakdown, regen, mana)
	if not summary or not summary:IsShown() then
		return
	end
	applyBreakdown(breakdown, regen, mana)
end

function UI.HideSummary(immediate)
	summaryToken = summaryToken + 1
	if not summary then
		return
	end
	summaryFadeIn:Stop()
	summaryFadeOut:Stop()
	if immediate then
		summaryOnHidden = nil -- closed by force: no follow-up
		summary:Hide()
		summary:SetAlpha(1)
	elseif summary:IsShown() then
		summaryFadeOut:Play()
	end
end

-- ---------------------------------------------------------------------------
-- Dungeon / raid report (shown when the run ends)
-- ---------------------------------------------------------------------------

local function buildRunReport()
	if runReport then
		return
	end
	runReport = createPanel("StevePriestHelperRunReport")
	runReport:SetFrameStrata("DIALOG")
	runReport:SetSize(SUMMARY_W, 220)
	runReport:SetPoint("RIGHT", UIParent, "RIGHT", -24, 0)
	runReport:EnableMouse(true)
	runReport:SetScript("OnMouseDown", function()
		UI.HideRunReport()
	end)
	runReport:Hide()

	runTitle = newText(runReport, 16, GOLD)
	runTitle:SetPoint("TOP", 0, -12)
	runTitle:SetJustifyH("CENTER")
	runTitle:SetText("DUNGEON REPORT")

	runSubtitle = newText(runReport, 12, WHITE)
	runSubtitle:SetPoint("TOP", 0, -34)
	runSubtitle:SetJustifyH("CENTER")
	runSubtitle:SetText("")

	runDivider = runReport:CreateTexture(nil, "ARTWORK")
	runDivider:SetColorTexture(0.72, 0.55, 0.22, 0.35)
	runDivider:SetHeight(1)
	runDivider:SetPoint("TOPLEFT", 14, -56)
	runDivider:SetPoint("TOPRIGHT", -14, -56)

	runLines = newLinePool(runReport, RUN_LINE_POOL)

	runFooter = newText(runReport, 11, WHITE)
	runFooter:SetPoint("BOTTOM", 0, 32)
	runFooter:SetJustifyH("CENTER")
	runFooter:SetText("")

	runFooter2 = newText(runReport, 10, MUTED)
	runFooter2:SetPoint("BOTTOM", 0, 14)
	runFooter2:SetJustifyH("CENTER")
	runFooter2:SetText("")

	runFadeIn = runReport:CreateAnimationGroup()
	local fi = runFadeIn:CreateAnimation("Alpha")
	fi:SetFromAlpha(0)
	fi:SetToAlpha(1)
	fi:SetDuration(0.25)
	if runFadeIn.SetToFinalAlpha then
		runFadeIn:SetToFinalAlpha(true)
	end
	runFadeIn:SetScript("OnFinished", function()
		runReport:SetAlpha(1)
	end)

	runFadeOut = runReport:CreateAnimationGroup()
	local fo = runFadeOut:CreateAnimation("Alpha")
	fo:SetFromAlpha(1)
	fo:SetToAlpha(0)
	fo:SetDuration(REPORT_FADE_OUT)
	if runFadeOut.SetToFinalAlpha then
		runFadeOut:SetToFinalAlpha(true)
	end
	runFadeOut:SetScript("OnFinished", function()
		runReport:Hide()
		runReport:SetAlpha(1)
		local onHidden = runOnHidden
		runOnHidden = nil
		if onHidden then
			onHidden()
		end
	end)
end

-- The lines of the run report from a Run.Summary() table.
local function runReportLines(data)
	local lines = {}
	local function add(label, value)
		lines[#lines + 1] = { label = label, value = value }
	end
	local function header(label, value)
		lines[#lines + 1] = { header = true, label = label, value = value }
	end

	add("Fights", tostring(data.fights or 0))
	add("Run time", ns.FormatTime(data.duration or 0))
	add("In combat", ns.FormatTime(data.combatSeconds or 0))

	if (data.healing or 0) > 0 or (data.absorb or 0) > 0 then
		local headValue = ns.FormatNumber(data.healing or 0)
		if data.split then
			headValue = headValue .. ("  |cff9c9488(instant %s / cast %s)|r"):format(
				ns.FormatNumber(data.instant or 0), ns.FormatNumber(data.cast or 0))
		end
		header("HEALING DONE", headValue)
		if data.split then
			add("Cast-time heals", ns.FormatNumber(data.cast or 0) .. overhealSuffix(data.castOverheal, data))
			add("Instant heals", ns.FormatNumber(data.instant or 0) .. overhealSuffix(data.instantOverheal, data))
		elseif data.hasOverheal and (data.overheal or 0) > 0 then
			add("Overheal", ns.FormatNumber(data.overheal))
		end
		if (data.absorb or 0) > 0 then
			add("Shield absorb", ns.FormatNumber(data.absorb))
		end
		if data.topSpell then
			add("Top heal: " .. data.topSpell, ns.FormatNumber(data.topSpellAmount or 0))
		end
		if (data.casts or 0) > 0 then
			add("Heals cast", tostring(data.casts))
		end
	end

	if data.hasTalent then
		header("LITANY OF LIGHT", ns.FormatNumber(data.manaSaved or 0))
		add("Max streak", tostring(data.maxStreak or 0))
		add("Mana saved", ns.FormatNumber(data.manaSaved or 0))
		add("Discounted heals", tostring(data.discounts or 0))
	end

	if data.avgManaFight then
		add("Avg mana in fights", ("%d%%"):format(data.avgManaFight))
	end
	if data.avgMana then
		add("Avg mana during the run", ("%d%%"):format(data.avgMana))
	end
	if data.manaStart and data.manaEnd then
		add("Mana start -> end", ("%d%% -> %d%%"):format(data.manaStart, data.manaEnd))
	elseif data.manaStartText and data.manaEndText then
		-- secret mana: the two readings can be shown, not their difference
		add("Mana start -> end", data.manaStartText .. " -> " .. data.manaEndText)
	end

	while #lines > RUN_LINE_POOL do
		lines[#lines] = nil
	end
	return lines
end

function UI.ShowRunReport(data, onHidden)
	if not data then
		return
	end
	buildRunReport()
	UI.HideSummary(true)
	runToken = runToken + 1
	local token = runToken
	runOnHidden = onHidden

	runTitle:SetText(data.kind == "raid" and "RAID REPORT" or "DUNGEON REPORT")
	runSubtitle:SetText(data.name or "")

	local lines = runReportLines(data)
	local lastTop = drawLines(runReport, runLines, lines, RUN_LINE_TOP)
	runReport:SetSize(SUMMARY_W, lastTop + 70)

	if data.newHealing and (data.bestRunHealing or 0) > 0 then
		runFooter:SetText(("NEW RECORD! Best run: %s healing (%s)"):format(
			ns.FormatNumber(data.bestRunHealing), data.bestRunName or data.name or ""))
	elseif (data.bestRunHealing or 0) > 0 then
		runFooter:SetText(("Best run: %s healing (%s)"):format(
			ns.FormatNumber(data.bestRunHealing), data.bestRunName or ""))
	else
		runFooter:SetText("")
	end
	if data.newStreak and (data.maxStreak or 0) > 0 then
		runFooter2:SetText(("New streak record: %d in a row"):format(data.maxStreak))
	elseif (data.runs or 0) > 0 then
		runFooter2:SetText(("Runs finished: %d"):format(data.runs))
	else
		runFooter2:SetText("")
	end

	runFadeIn:Stop()
	runFadeOut:Stop()
	runReport:SetAlpha(0)
	runReport:Show()
	runFadeIn:Play()

	C_Timer.After(SUMMARY_SECONDS, function()
		if token ~= runToken then
			return
		end
		if runReport and runReport:IsShown() then
			runFadeOut:Stop()
			runFadeOut:Play()
		end
	end)
end

function UI.HideRunReport(immediate)
	runToken = runToken + 1
	if not runReport then
		return
	end
	runFadeIn:Stop()
	runFadeOut:Stop()
	if immediate then
		runOnHidden = nil -- closed by force: no follow-up
		runReport:Hide()
		runReport:SetAlpha(1)
	elseif runReport:IsShown() then
		runFadeOut:Play()
	end
end

function UI.HideAll()
	if hud then
		hudFadeIn:Stop()
		hudFadeOut:Stop()
		if floatGroup then
			floatGroup:Stop()
			floatLabel:SetAlpha(0)
		end
		hud:Hide()
		hud:SetAlpha(1)
	end
	UI.HideIdleHud()
	UI.HideTimerPanel("hide all")
	UI.HideSummary(true)
	UI.HideRunReport(true)
end

function UI.ResetPosition()
	local db = ns.db
	if db then
		db.x, db.y = DEFAULT_X, DEFAULT_Y
	end
	placeHud()
	placeIdle()
end
