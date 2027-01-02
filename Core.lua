local ADDON_NAME, ns = ...

-- how many UNIT_HEALTH events were written to the debug log this fight
local healthEventsLogged = 0

-- Same-cast guard: one heal cast can be reported twice, once for a hidden
-- follow-up spell with the same name. No real second cast is that fast.
local ECHO_WINDOW = 0.5

local state = {
	enabled = false, -- Priest + Litany of Light taken (1 or 2 points)
	points = 0,
	pct = 0,
	inCombat = false,
	lastHeal = nil, -- name of the last heal cast (the talent's "previous heal")
	lastCastAt = 0,
	lastKind = nil, -- "discount" | "same" | "first"
	lastGain = 0,
	streak = 0,
	maxStreak = 0,
	manaSaved = 0,
	casts = 0,
	discounts = 0,
	expensiveCasts = 0, -- heals that cost real mana (everything but Lesser Heal)
	expensiveFull = 0, -- ... of those, the ones paid in full (no discount)
	cheapCasts = 0, -- Lesser Heal casts
	cheapFull = 0,
	manaBefore = nil, -- mana percent when the fight started (plain number, when readable)
	manaNow = nil, -- live mana percent while in combat
	manaAfter = nil,
	fightStartedAt = 0,
	costs = 0, -- mana spent on spells this fight
	manaBeforeText = nil, -- the same as text, when the client only gives a secret value
	manaAfterText = nil,
	preCombatMana = nil, -- last mana percent seen out of combat
	preCombatManaText = nil,
	grouped = nil, -- in a party or raid (the addon only runs in a group)
}
ns.state = state

local function Print(msg)
	if DEFAULT_CHAT_FRAME then
		DEFAULT_CHAT_FRAME:AddMessage("|cff66d1ffSteve Priest Helper|r: " .. tostring(msg))
	end
end
ns.Print = Print

-- Anything that goes wrong inside the addon is caught, kept and said once in
-- chat, so a bug in a handler never breaks the rest of the addon and /sph
-- errors can show what happened.
local errors = {}
local errorsShown = {}

local function RecordError(where, err)
	local text = tostring(where) .. ": " .. tostring(err)
	if #errors >= 20 then
		table.remove(errors, 1)
	end
	errors[#errors + 1] = text
	if ns.db then
		ns.db.lastError = text
	end
	if not errorsShown[text] then
		errorsShown[text] = true
		Print("|cffff7366error|r in " .. text .. "  (/sph errors)")
	end
end
ns.RecordError = RecordError

local function InitDB()
	if type(StevePriestHelperDB) ~= "table" then
		StevePriestHelperDB = {}
	end
	local db = StevePriestHelperDB
	db.bestStreak = tonumber(db.bestStreak) or 0
	db.bestMana = tonumber(db.bestMana) or 0
	db.totalMana = tonumber(db.totalMana) or 0
	db.combats = tonumber(db.combats) or 0
	db.bestRunHealing = tonumber(db.bestRunHealing) or 0
	db.bestRunStreak = tonumber(db.bestRunStreak) or 0
	db.runs = tonumber(db.runs) or 0
	db.x = tonumber(db.x) or 0
	db.y = tonumber(db.y) or 180
	ns.db = db
end

-- The player's mana as a whole percentage, or nil when the client hides it
-- (in Forever the mana is a secret value: Mana.lua also has a text reading).
local function ManaPercent()
	return ns.Mana and ns.Mana.Percent() or nil
end
ns.ManaPercent = ManaPercent

-- The mana as text ("87%"), which works even when the value is secret.
local function ManaText()
	return ns.Mana and ns.Mana.Text() or nil
end

-- What a spell costs in mana (plain numbers from the client, cached per spell).
-- Used for the mana delta estimate when the client hides the mana itself.
local spellCostCache = {}

local function SpellManaCost(spellID)
	if spellID == nil or ns.IsHidden(spellID) then
		return 0
	end
	local cached = spellCostCache[spellID]
	if cached ~= nil then
		return cached
	end
	local cost = 0
	local C_Spell = rawget(_G, "C_Spell")
	local getter = (C_Spell and C_Spell.GetSpellPowerCost) or rawget(_G, "GetSpellPowerCost")
	if getter then
		local ok, costs = pcall(getter, spellID)
		if ok and type(costs) == "table" then
			for _, entry in ipairs(costs) do
				if type(entry) == "table" and entry.type == 0 then -- Enum.PowerType.Mana
					local needed = entry.requiredAuraID
					if needed == nil or needed == 0 or entry.hasRequiredAura ~= false then
						local value = entry.cost
						if value ~= nil and not ns.IsHidden(value) then
							cost = cost + (tonumber(value) or 0)
						end
					end
				end
			end
		end
	end
	spellCostCache[spellID] = cost
	return cost
end

-- Snapshot of the mana while out of combat, so the fight has the mana from
-- before the pull cast was paid for.
local function SnapshotPreCombatMana()
	state.preCombatMana = ManaPercent()
	state.preCombatManaText = state.preCombatMana and nil or ManaText()
end

-- How the fight's heals split up: expensive or cheap, and how many of each
-- were paid in full (no discount).
local function CastStats(st)
	st = st or state
	return {
		expensive = st.expensiveCasts or 0,
		expensiveFull = st.expensiveFull or 0,
		cheap = st.cheapCasts or 0,
		cheapFull = st.cheapFull or 0,
	}
end

local function ResetCombatStats()
	healthEventsLogged = 0
	state.costs = 0
	state.manaNow = nil
	state.streak = 0
	state.maxStreak = 0
	state.manaSaved = 0
	state.casts = 0
	state.discounts = 0
	state.expensiveCasts = 0
	state.expensiveFull = 0
	state.cheapCasts = 0
	state.cheapFull = 0
	state.lastKind = nil
	state.lastGain = 0
end

local function StartCombat()
	if not state.enabled or state.inCombat then
		return
	end
	state.inCombat = true
	ResetCombatStats()
	state.fightStartedAt = GetTime()
	if state.preCombatMana then
		state.manaBefore = state.preCombatMana
		state.manaBeforeText = nil
	elseif state.preCombatManaText then
		state.manaBefore = ManaPercent()
		state.manaBeforeText = state.manaBefore and nil or state.preCombatManaText
	else
		state.manaBefore = ManaPercent()
		state.manaBeforeText = state.manaBefore and nil or ManaText()
	end
	state.manaNow = state.manaBefore
	state.manaAfter = nil
	state.manaAfterText = nil
	state.preCombatMana = nil
	state.preCombatManaText = nil
	if ns.Regen then
		ns.Regen.Start()
	end
	if ns.UI then
		ns.UI.HideSummary(true)
		if ns.UI.HideRunReport then
			ns.UI.HideRunReport(true)
		end
		ns.UI.ShowHud()
		ns.UI.UpdateHud()
		if ns.UI.TimerCombatStart then
			ns.UI.TimerCombatStart() -- the timers panel shows from the pull on
		end
		if ns.UI.UpdateTimerPanel then
			ns.UI.UpdateTimerPanel()
		end
	end
end

-- The game's damage meter can be a moment behind the end of combat, so the
-- report asks for the healing numbers again a few times when the first read
-- came back empty.
local BREAKDOWN_RETRY = { 0.5, 1.5, 3.0 }

local function PrintBreakdown(breakdown)
	local line = ns.Meter and ns.Meter.ReportLine and ns.Meter.ReportLine(breakdown)
	if line then
		Print(line)
	end
end

local function RefreshBreakdown(data, attempt)
	local delay = BREAKDOWN_RETRY[attempt]
	if not delay then
		return
	end
	C_Timer.After(delay, function()
		if state.inCombat then
			return -- a new fight started, the report belongs to the last one
		end
		local breakdown = ns.Meter and ns.Meter.Breakdown()
		if breakdown then
			data.breakdown = breakdown
			if ns.Run and ns.Run.NoteBreakdown then
				ns.Run.NoteBreakdown(data) -- the damage meter was late: add it to the run
			end
			PrintBreakdown(breakdown)
			if ns.UI and ns.UI.UpdateBreakdown then
				ns.UI.UpdateBreakdown(breakdown, data.regen, data.mana)
			end
			return
		end
		RefreshBreakdown(data, attempt + 1)
	end)
end

-- Entering a dungeon or raid starts a run; leaving it ends the run and shows
-- the run report.
local function PlayerIsGhost()
	local fn = rawget(_G, "UnitIsDeadOrGhost")
	if not fn then
		return false
	end
	local ok, dead = pcall(fn, "player")
	if not ok or ns.IsHidden(dead) then
		return false
	end
	return dead == true
end

-- Dying in a dungeon sends the ghost to the graveyard, which is outside the
-- instance - that is not the end of the run. A run left open while the player
-- is alive outside (a spirit-healer resurrect, then walking off) is closed
-- after this long.
local OUTSIDE_GRACE = 30
local outsideSince

local function UpdateRunZone()
	if not ns.Run then
		return
	end
	local ok, inInstance, instanceType = pcall(IsInInstance)
	if not ok or ns.IsHidden(inInstance) or ns.IsHidden(instanceType) then
		return
	end
	if inInstance == true and (instanceType == "party" or instanceType == "raid") then
		outsideSince = nil
		local okInfo, name, _, _, _, _, _, _, mapID = pcall(GetInstanceInfo)
		if not okInfo then
			name, mapID = nil, nil
		end
		if ns.IsHidden(name) then
			name = nil
		end
		if ns.IsHidden(mapID) then
			mapID = nil
		end
		ns.Run.Enter(name or "Instance", instanceType, mapID)
	elseif PlayerIsGhost() then
		-- a dead player's ghost is parked at the graveyard: the run carries on
		outsideSince = nil
	else
		outsideSince = nil
		ns.Run.Leave()
	end
end

-- While a run is open but the player is outside any instance: a ghost keeps it
-- open (coming back in continues the same run); alive outside closes it after
-- the grace time (a spirit-healer resurrect, for example).
local function CheckRunOutside()
	if not (ns.Run and ns.Run.IsActive()) then
		outsideSince = nil
		return
	end
	local ok, inInstance = pcall(IsInInstance)
	if not ok or ns.IsHidden(inInstance) then
		return
	end
	if inInstance == true or PlayerIsGhost() then
		outsideSince = nil
		return
	end
	outsideSince = outsideSince or GetTime()
	if GetTime() - outsideSince >= OUTSIDE_GRACE then
		outsideSince = nil
		ns.Run.Leave()
	end
end

-- In a dungeon or raid the HUD is hidden between pulls, so a small panel at the
-- HUD's spot keeps the last heal (the talent's "previous heal") in sight.
-- /sph demo drives the between-pulls panel itself while it runs
local demoToken = 0
local demoRunning = false

local function RefreshIdleHud()
	if not ns.UI or not ns.UI.ShowIdleHud then
		return
	end
	if demoRunning then
		return -- the demo owns the between-pulls panel
	end
	-- the combat window (HUD + timers) stays 10 s after a fight: the between-pulls
	-- panel waits until it is gone instead of sitting on top of it
	if ns.UI.CombatWindowOpen and ns.UI.CombatWindowOpen() then
		ns.UI.HideIdleHud()
		return
	end
	if not state.enabled or state.inCombat or not ns.InDungeonOrRaid() then
		ns.UI.HideIdleHud()
		return
	end
	ns.UI.ShowIdleHud(state)
end

local function Round(n)
	if n >= 0 then
		return math.floor(n + 0.5)
	end
	return -math.floor(-n + 0.5)
end

-- The fight's mana change as the report shows it: exact when the client gives
-- the mana as plain numbers, otherwise the change the addon can account for
-- (Litany of Light refunds + regenerated mana - spell costs; potions and other
-- mana gains are not in it).
local function ManaDelta(mana, regen)
	if mana and mana.before and mana.after then
		return { diff = mana.after - mana.before, estimated = false }
	end
	local maxMana = UnitPowerMax("player", 0)
	if maxMana == nil or ns.IsHidden(maxMana) then
		return nil
	end
	maxMana = tonumber(maxMana) or 0
	if maxMana <= 0 or not regen then
		return nil
	end
	local refunds = state.manaSaved or 0
	local regenMana = (regen.inner or 0) + (regen.outer or 0)
	local spent = state.costs or 0
	local net = refunds + regenMana - spent
	return {
		diff = Round(net / maxMana * 100),
		estimated = true,
		net = net,
		refunds = refunds,
		regen = regenMana,
		spent = spent,
	}
end

-- The mana change since the fight started, for the live HUD colour: exact when
-- the client gives the mana as plain numbers, otherwise what the addon can
-- account for so far (Litany of Light refunds + regenerated mana - spell costs),
-- the same estimate the report's MANA DELTA column is built from.
local function LiveManaDelta()
	if state.manaBefore and state.manaNow then
		return state.manaNow - state.manaBefore, false
	end
	local maxMana = UnitPowerMax("player", 0)
	if maxMana == nil or ns.IsHidden(maxMana) then
		return nil
	end
	maxMana = tonumber(maxMana) or 0
	if maxMana <= 0 then
		return nil
	end
	local regen = ns.Regen and ns.Regen.Current and ns.Regen.Current() or nil
	if not regen then
		return nil
	end
	local net = (state.manaSaved or 0) + regen - (state.costs or 0)
	return Round(net / maxMana * 100), true
end
ns.LiveManaDelta = LiveManaDelta

local function EndCombat()
	if not state.inCombat then
		return
	end
	state.inCombat = false
	if ns.UI and ns.UI.TimerCombatEnd then
		ns.UI.TimerCombatEnd() -- keep the timers panel up for the linger (10 s)
	end

	local db = ns.db
	local data
	if state.casts > 0 and db then
		local hasTalent = (state.pct or 0) > 0
		if hasTalent then
			local newStreak = state.maxStreak > db.bestStreak
			local newMana = state.manaSaved > db.bestMana
			if newStreak then
				db.bestStreak = state.maxStreak
			end
			if newMana then
				db.bestMana = state.manaSaved
			end
			db.totalMana = db.totalMana + state.manaSaved
			db.combats = db.combats + 1
			data = {
				hasTalent = true,
				maxStreak = state.maxStreak,
				manaSaved = state.manaSaved,
				casts = state.casts,
				discounts = state.discounts,
				castStats = CastStats(),
				newStreak = newStreak and state.maxStreak > 0,
				newMana = newMana and state.manaSaved > 0,
				bestStreak = db.bestStreak,
				bestMana = db.bestMana,
				totalMana = db.totalMana,
				fights = db.combats,
			}
		else
			-- no talent: the report shows what does not need mana saving
			data = {
				hasTalent = false,
				casts = state.casts,
				castStats = CastStats(),
				bestStreak = db.bestStreak,
				bestMana = db.bestMana,
				totalMana = db.totalMana,
				fights = db.combats,
			}
		end

		state.manaAfter = ManaPercent()
		state.manaAfterText = state.manaAfter and nil or ManaText()
		if state.manaBefore and state.manaAfter then
			data.mana = {
				before = state.manaBefore,
				after = state.manaAfter,
				diff = state.manaAfter - state.manaBefore,
			}
		elseif state.manaBeforeText and state.manaAfterText then
			-- the mana only came as secret values: show the two readings, the
			-- difference cannot be computed
			data.mana = {
				beforeText = state.manaBeforeText,
				afterText = state.manaAfterText,
			}
		end

		if data.newStreak then
			Print(("New record: %d heals in a row!"):format(db.bestStreak))
		end
		if data.newMana then
			Print(("New record: %s mana saved in one fight!"):format(ns.FormatNumber(db.bestMana)))
		end
	end

	local regen = ns.Regen and ns.Regen.Stop() or nil

	if data then
		data.manaDelta = ManaDelta(data.mana, regen)
	end

	if ns.UI then
		-- the combat window stays up for the linger (10 s) with the timers (UI.HideHud comes
		-- from the ticker once that window closes)
		if data then
			data.breakdown = ns.Meter and ns.Meter.Breakdown() or nil
			data.regen = regen
			if ns.Run and ns.Run.IsActive() then
				ns.Run.NoteFight(data, GetTime() - (state.fightStartedAt or GetTime()))
			end
			ns.UI.ShowSummary(data)
			if data.breakdown then
				PrintBreakdown(data.breakdown)
			elseif ns.Meter then
				RefreshBreakdown(data, 1)
			end
			local regenLine = regen and ns.Regen.ReportLine and ns.Regen.ReportLine(regen)
			if regenLine then
				Print(regenLine)
			end
			if data.mana and data.mana.before then
				local diff = data.mana.diff
				Print(("Mana: %d%% before combat, %d%% after (%s%d%%)"):format(
					data.mana.before, data.mana.after, diff > 0 and "+" or "", diff))
			end
		end
	end

	if ns.UI and ns.UI.ShowIdleHud then
		-- the between-fights panel takes the spot over once the combat window
		-- (HUD + timers) has faded out; RefreshIdleHud waits for that
		RefreshIdleHud()
	end
end

local function ApplyGate(silent)
	if not ns.db then
		InitDB()
	end

	if not ns.IsPriest() then
		local was = state.enabled
		state.enabled, state.points, state.pct, state.grouped = false, 0, 0, nil
		if was then
			state.inCombat = false
			if ns.Regen then
				ns.Regen.Cancel()
			end
			if ns.Timers then
				ns.Timers.Clear()
			end
			if ns.UI then
				ns.UI.HideAll()
			end
			if not silent then
				Print("Off - this character is not a Priest.")
			end
		end
		return
	end

	local points = ns.GetLitanyPoints()
	if points == nil then
		return -- talent data not readable yet; keep the state we had
	end

	-- The addon runs for a Priest in a party or raid. Solo it stays out of the
	-- way (/sph demo still previews it). The talent only adds the mana saving
	-- (streak and mana saved); without it the last heal, the live mana change,
	-- the healing breakdown and the regen are still tracked and shown.
	-- in a fight IsInGroup can come back secret: then we do not know, and
	-- guessing "not in a party" would switch the addon off mid-fight
	local grouped = nil
	if ns.PartyState then
		grouped = ns.PartyState() -- true / false, or nil when the client will not say
	end
	if grouped == nil then
		return -- keep the state we had
	end
	local was = state.enabled
	local wasGrouped = state.grouped
	local wasPct = state.pct or 0
	state.points = points
	state.pct = ns.LitanyPercent(points)
	state.grouped = grouped
	state.enabled = grouped

	if state.enabled and not was then
		if ns.UI then
			ns.UI.Create()
		end
		if not silent then
			if state.pct > 0 then
				Print(("On - Litany of Light %d/%d (%d%% mana back)."):format(points, ns.MAX_LITANY_POINTS, state.pct))
			else
				Print("On - Litany of Light not learned, tracking heals and mana only.")
			end
		end
		if UnitAffectingCombat("player") then
			state.inCombat = false
			StartCombat()
		end
		if ns.UI then
			ns.UI.UpdateHud()
		end
	elseif was and not state.enabled then
		state.inCombat = false
		ResetCombatStats()
		if ns.Regen then
			ns.Regen.Cancel()
		end
		if ns.Timers then
			ns.Timers.Clear()
		end
		if ns.UI then
			ns.UI.HideAll()
		end
		if not silent then
			Print("Off - not in a party. (/sph demo still works solo.)")
		end
	elseif not state.enabled and wasGrouped == nil then
		-- first check after login and the player is solo
		if not silent then
			Print("Off - not in a party. (/sph demo still works solo.)")
		end
	elseif state.enabled then
		if state.pct ~= wasPct then
			if state.pct <= 0 then
				-- the streak and the mana saved belong to the talent
				state.streak, state.maxStreak, state.manaSaved, state.discounts = 0, 0, 0, 0
			end
			if not silent then
				if state.pct > 0 then
					Print(("Litany of Light %d/%d (%d%% mana back)."):format(points, ns.MAX_LITANY_POINTS, state.pct))
				else
					Print("Litany of Light not learned - mana saving off, still tracking heals and mana.")
				end
			end
		end
		if ns.UI then
			ns.UI.UpdateHud()
		end
	end

	if state.enabled then
		RefreshIdleHud()
	elseif ns.UI and ns.UI.HideIdleHud then
		ns.UI.HideIdleHud()
	end
end

-- One heal cast applied to a state table: updates the previous-heal tracker,
-- the streak, and the mana saved. Returns applied (boolean), or nil when the
-- cast is the echo of the previous one and must be ignored.
local function ApplyHealCast(st, name, cost, now)
	if st.lastHeal == name and now - (st.lastCastAt or 0) < ECHO_WINDOW then
		st.lastCastAt = now
		return nil
	end
	st.lastCastAt = now

	local prev = st.lastHeal
	local applied = prev ~= nil and prev ~= name
	st.lastHeal = name

	if not st.inCombat then
		-- nothing is counted for the fight out here, but the previous-heal rule
		-- still runs: the window that lingers after a fight shows whether the
		-- heal just cast got the discount
		st.lastCheap = ns.IsCheapHeal and ns.IsCheapHeal(name) == true
		if (st.pct or 0) <= 0 then
			st.lastKind = nil
			st.lastGain = 0
		elseif applied then
			st.lastKind = "discount"
			st.lastGain = ns.ManaGain(cost, st.pct)
		else
			st.lastKind = prev == nil and "first" or "same"
			st.lastGain = 0
		end
		return applied
	end

	st.casts = (st.casts or 0) + 1
	-- expensive or cheap, and paid in full when no Litany of Light discount
	-- came with it (no talent, first cast of the fight, or a repeated spell)
	local cheap = ns.IsCheapHeal and ns.IsCheapHeal(name)
	st.lastCheap = cheap == true
	local full = not (applied and (st.pct or 0) > 0)
	if cheap then
		st.cheapCasts = (st.cheapCasts or 0) + 1
		if full then
			st.cheapFull = (st.cheapFull or 0) + 1
		end
	else
		st.expensiveCasts = (st.expensiveCasts or 0) + 1
		if full then
			st.expensiveFull = (st.expensiveFull or 0) + 1
		end
	end
	if (st.pct or 0) <= 0 then
		-- no Litany of Light: the previous-heal tracker runs, nothing to save
		st.lastKind = nil
		st.lastGain = 0
		return applied
	end
	if applied then
		local gain = ns.ManaGain(cost, st.pct)
		st.lastKind = "discount"
		st.lastGain = gain
		st.streak = (st.streak or 0) + 1
		if st.streak > (st.maxStreak or 0) then
			st.maxStreak = st.streak
		end
		st.manaSaved = (st.manaSaved or 0) + gain
		st.discounts = (st.discounts or 0) + 1
	else
		st.lastKind = prev == nil and "first" or "same"
		st.lastGain = 0
		st.streak = 0
	end
	return applied
end

local function OnHealCast(spellID, sentTo)
	if not state.enabled then
		return
	end
	local name, cost = ns.HealInfo(spellID, sentTo)
	if ns.Timers and ns.Timers.DebugOn and ns.Timers.DebugOn() then
		-- /sph debug: every cast the addon sees, so an unknown spell ID shows up
		ns.Timers.Debug(("cast %s (target %s) -> %s%s"):format(tostring(spellID), tostring(sentTo),
			tostring(name or "not a heal the addon knows"),
			name and (", cost " .. tostring(cost)) or ""), true)
	end
	if not name then
		return
	end
	local applied = ApplyHealCast(state, name, cost, GetTime())
	if applied == nil then
		return
	end
	if not state.inCombat then
		if ns.UI and ns.UI.UpdateIdleHud then
			ns.UI.UpdateIdleHud()
		end
		if ns.UI and ns.UI.UpdateHud then
			ns.UI.UpdateHud(state) -- the lingering combat window shows the new last heal + bonus
		end
		if state.lastKind == "discount" and ns.UI and ns.UI.ShowGainPop then
			ns.UI.ShowGainPop(state.lastGain)
		end
		return
	end
	if (state.pct or 0) <= 0 then
		if ns.UI and ns.UI.UpdateHud then
			ns.UI.UpdateHud(state)
		end
		return
	end
	if applied then
		if ns.UI then
			ns.UI.OnDiscount(name, state.lastGain, state)
		end
	else
		if ns.UI then
			ns.UI.OnNoDiscount(name, state.lastKind, state)
		end
	end
end

-- ---------------------------------------------------------------------------
-- Demo: plays a sample fight out of combat so the window can be seen.
-- It never touches the saved records.
-- ---------------------------------------------------------------------------

local DEMO_CASTS = {
	{ "Flash Heal", 125 },
	{ "Renew", 30 },
	{ "Flash Heal", 125 },
	{ "Prayer of Healing", 410 },
	{ "Holy Nova", 185 },
	{ "Renew", 30 },
	{ "Renew", 30 },
	{ "Flash Heal", 125 },
	{ "Greater Heal", 370 },
	{ "Renew", 30 },
	{ "Flash Heal", 125 },
	{ "Prayer of Healing", 410 },
	{ "Holy Nova", 185 },
	{ "Renew", 30 },
	{ "Flash Heal", 125 },
}

-- Sample healing numbers for the demo report (amount, overheal), matching the
-- demo casts above.
local DEMO_HEAL = {
	["Flash Heal"] = { 1250, 120 },
	["Renew"] = { 700, 90 },
	["Prayer of Healing"] = { 1700, 60 },
	["Holy Nova"] = { 480, 0 },
	["Greater Heal"] = { 2100, 240 },
}
local DEMO_CAST_TIME = {
	["Flash Heal"] = true,
	["Greater Heal"] = true,
	["Prayer of Healing"] = true,
}

local function demoBreakdown()
	local b = {
		split = true,
		total = 0,
		cast = 0,
		castOverheal = 0,
		instant = 0,
		instantOverheal = 0,
		overheal = 0,
		hasOverheal = true,
		absorb = 2400,
		spells = {},
	}
	for _, cast in ipairs(DEMO_CASTS) do
		local heal = DEMO_HEAL[cast[1]]
		if heal then
			local amount, overheal = heal[1], heal[2]
			b.total = b.total + amount
			b.overheal = b.overheal + overheal
			if DEMO_CAST_TIME[cast[1]] then
				b.cast = b.cast + amount
				b.castOverheal = b.castOverheal + overheal
			else
				b.instant = b.instant + amount
				b.instantOverheal = b.instantOverheal + overheal
			end
			b.spells[#b.spells + 1] = {
				name = cast[1],
				amount = amount,
				overheal = overheal,
				kind = DEMO_CAST_TIME[cast[1]] and "cast" or "instant",
			}
		end
	end
	return b
end

-- Sample numbers for the demo dungeon report (never touches the records).
local function demoRun(hasTalent)
	local db = ns.db or {}
	local bestHealing = (db.bestRunHealing or 0) > 0 and db.bestRunHealing or 48200
	local bestName = db.bestRunName or "demo run"
	return {
		name = "The Deadmines (demo)",
		kind = "party",
		duration = 25 * 60 + 12,
		fights = 5,
		combatSeconds = 13 * 60 + 48,
		healing = 48200,
		cast = 36900,
		instant = 11300,
		absorb = 8700,
		overheal = 5000,
		castOverheal = 4100,
		instantOverheal = 900,
		hasOverheal = true,
		split = true,
		topSpell = "Greater Heal",
		topSpellAmount = 15400,
		casts = 86,
		hasTalent = hasTalent,
		discounts = hasTalent and 71 or 0,
		manaSaved = hasTalent and 212 or 0,
		maxStreak = hasTalent and 9 or 0,
		avgManaFight = 62,
		avgMana = 71,
		manaStart = 96,
		manaEnd = 64,
		newHealing = false,
		newStreak = false,
		bestRunHealing = bestHealing,
		bestRunName = bestName,
		runs = db.runs or 0,
	}
end

local DEMO_TOTAL_COST = 0
for _, cast in ipairs(DEMO_CASTS) do
	DEMO_TOTAL_COST = DEMO_TOTAL_COST + (cast[2] or 0)
end
local DEMO_MANA_SPENT = 14 -- the demo fight spends 14% mana (100% -> 86%)

-- Cancels a running demo. Only touches the windows when a demo was actually on
-- screen: this runs on every combat start, and hiding everything there would
-- take the Weakened Soul panel (and the HUD) away for no reason.
local function StopDemo()
	demoToken = demoToken + 1
	local wasRunning = demoRunning
	demoRunning = false
	if ns.Timers then
		ns.Timers.SetDemo(nil)
	end
	if wasRunning and ns.UI then
		ns.UI.HideAll()
	end
end

local function RunDemo()
	if not ns.IsPriest() then
		Print("The demo works for Priests only.")
		return
	end
	if state.inCombat then
		Print("The demo only works out of combat.")
		return
	end
	if not ns.UI then
		return
	end

	demoToken = demoToken + 1
	demoRunning = true
	local token = demoToken
	local demo = {
		points = state.points,
		pct = state.pct,
		inCombat = true,
		lastHeal = nil,
		lastCastAt = 0,
		lastKind = nil,
		lastGain = 0,
		streak = 0,
		maxStreak = 0,
		manaSaved = 0,
		casts = 0,
		discounts = 0,
		manaBefore = 100,
		manaNow = 100,
		spentCost = 0,
	}

	ns.UI.HideSummary(true)
	ns.UI.ShowHud()
	ns.UI.UpdateHud(demo)
	if ns.Timers then
		-- You on top, exactly as the live panel draws your own row (real name,
		-- class colour, role and portrait), then two made-up members.
		local selfName = "You"
		local nameOf = rawget(_G, "UnitName")
		if nameOf then
			local ok, value = pcall(nameOf, "player")
			if ok and type(value) == "string" and not ns.IsHidden(value) then
				selfName = value
			end
		end
		ns.Timers.SetDemo({
			-- hp is the sample health behind the row: green, yellow, red
			{ name = selfName, unit = "player", hp = 0.85 },
			{ name = "Tank", renew = 12, shield = 8, shieldTime = 26, shieldUp = true, hp = 0.45,
				class = "WARRIOR", unit = "player", role = "TANK" },
			{ name = "Mage", shieldTime = 2, shieldUp = true, hp = 0.22, class = "MAGE", unit = "player",
				role = "DAMAGER" },
		})
		ns.UI.UpdateTimerPanel()
	end

	local i = 0
	local function step()
		if token ~= demoToken then
			return
		end
		i = i + 1
		local cast = DEMO_CASTS[i]
		if not cast then
			local db = ns.db or {}
			if ns.Timers then
				ns.Timers.SetDemo(nil)
				ns.UI.UpdateTimerPanel()
			end
			ns.UI.HideHud()
			-- the between-pulls panel, as it looks in a dungeon while the reports
			-- are up: just the spell you cast last
			local function showDemoIdle()
				if ns.UI.ShowIdleHud then
					ns.UI.ShowIdleHud(demo)
				end
			end
			ns.UI.ShowSummary({
				-- without the talent the demo is the heals + mana preview:
				-- no streak, no mana saved, no record columns in the report
				hasTalent = (demo.pct or 0) > 0,
				maxStreak = demo.maxStreak,
				manaSaved = demo.manaSaved,
				casts = demo.casts,
				discounts = demo.discounts,
				castStats = CastStats(demo),
				newStreak = false,
				newMana = false,
				bestStreak = db.bestStreak or 0,
				bestMana = db.bestMana or 0,
				totalMana = db.totalMana or 0,
				fights = db.combats or 0,
				breakdown = demoBreakdown(),
				regen = {
					inner = 0,
					outer = 72,
					innerSeconds = 14,
					outerSeconds = 1,
					base = 72,
					casting = 0,
				},
				mana = { before = 100, after = 86, diff = -14 },
				manaDelta = { diff = -14, estimated = false },
			}, function()
				-- once the combat report is gone, preview the dungeon report
				if token ~= demoToken then
					return
				end
				ns.UI.ShowRunReport(demoRun((demo.pct or 0) > 0), function()
					-- the demo is done: the between-pulls panel goes with the report
					if token ~= demoToken then
						return
					end
					demoRunning = false
					if ns.UI.HideIdleHud then
						ns.UI.HideIdleHud()
					end
				end)
				showDemoIdle()
			end)
			showDemoIdle()
			return
		end
		demo.spentCost = demo.spentCost + (cast[2] or 0)
		demo.manaNow = 100 - math.floor(demo.spentCost * DEMO_MANA_SPENT / DEMO_TOTAL_COST + 0.5)
		local applied = ApplyHealCast(demo, cast[1], cast[2], GetTime())
		if applied == nil then
			-- echo of the previous cast, nothing to redraw
		elseif (demo.pct or 0) <= 0 then
			ns.UI.UpdateHud(demo)
		elseif applied then
			ns.UI.OnDiscount(cast[1], demo.lastGain, demo)
		else
			ns.UI.OnNoDiscount(cast[1], demo.lastKind, demo)
		end
		ns.UI.UpdateTimerPanel()
		C_Timer.After(1.0, step)
	end
	C_Timer.After(1.0, step)
end

-- ---------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------

local events = CreateFrame("Frame")
local handlers = {}
local sentTo, sentAt
local RefreshManaNow

function handlers.ADDON_LOADED(name)
	if name == ADDON_NAME then
		InitDB()
		events:UnregisterEvent("ADDON_LOADED")
	end
end

function handlers.PLAYER_LOGIN()
	ApplyGate(false)
	UpdateRunZone()
	C_Timer.After(2, function()
		ApplyGate(true)
		RefreshIdleHud()
	end)
	-- Keep a fresh "before combat" mana reading while out of combat, so the
	-- report has the mana from before the pull cast was paid for.
	if C_Timer and C_Timer.NewTicker then
		C_Timer.NewTicker(1.0, function()
			if not state.enabled then
				return
			end
			local ok, err = pcall(function()
				CheckRunOutside()
				if ns.Timers then
					ns.Timers.Refresh() -- check the timers against the real auras
					if ns.UI and ns.UI.UpdateTimerPanel then
						ns.UI.UpdateTimerPanel()
					end
				end
				if not state.inCombat then
					RefreshIdleHud() -- the combat window may just have closed itself
				end
				if ns.Run and ns.Run.IsActive() and not PlayerIsGhost() then
					ns.Run.SampleMana(state.inCombat)
				end
				if state.inCombat then
					RefreshManaNow()
				else
					SnapshotPreCombatMana()
					if ns.Regen and ns.Regen.CacheRates then
						ns.Regen.CacheRates() -- regen rates are secret in combat
					end
				end
			end)
			if not ok then
				RecordError("ticker", err)
			end
		end)
	end
end

-- While in combat the HUD shows the live mana change; this re-reads it and only
-- redraws when the whole percentage actually moved.
RefreshManaNow = function()
	local pct = ManaPercent()
	if pct ~= nil then
		if pct == state.manaNow then
			return
		end
		state.manaNow = pct
	end
	-- with a secret mana there is no plain number to compare: redraw each tick
	if state.inCombat and ns.UI and ns.UI.UpdateHud then
		ns.UI.UpdateHud(state)
	end
end

function handlers.UNIT_AURA(unit, updateInfo)
	if not state.enabled or not ns.Timers then
		return
	end
	if type(unit) == "string" and unit ~= "player" and not unit:match("^party") and not unit:match("^raid") then
		return
	end
	-- just that member: no waiting for the next tick (in a raid a member the
	-- panel does not show is not read, and then nothing is redrawn)
	if ns.Timers.RefreshUnit(unit, updateInfo) and ns.UI and ns.UI.UpdateTimerPanel then
		ns.UI.UpdateTimerPanel()
	end
end

function handlers.UNIT_ABSORB_AMOUNT_CHANGED(unit)
	if not state.enabled or not ns.Timers then
		return
	end
	if type(unit) == "string" and unit ~= "player" and not unit:match("^party") and not unit:match("^raid") then
		return
	end
	if ns.Timers.NoteAbsorb(unit) and ns.UI and ns.UI.UpdateTimerPanel then
		ns.UI.UpdateTimerPanel() -- the shield ate damage: it may be used up now
	end
end

function handlers.UNIT_POWER_FREQUENT(unit, powerToken)
	if unit and unit ~= "player" then
		return
	end
	if powerToken and powerToken ~= "MANA" then
		return
	end
	if state.enabled and state.inCombat then
		RefreshManaNow()
	end
end

function handlers.PLAYER_ENTERING_WORLD()
	ApplyGate(true)
	UpdateRunZone()
	if state.enabled and UnitAffectingCombat("player") and not state.inCombat then
		StartCombat()
	end
	RefreshIdleHud()
end

function handlers.ZONE_CHANGED_NEW_AREA()
	RefreshIdleHud()
end

function handlers.PLAYER_REGEN_DISABLED()
	StopDemo()
	ApplyGate(true)
	StartCombat()
end

function handlers.PLAYER_REGEN_ENABLED()
	EndCombat()
end

function handlers.PLAYER_LOGOUT()
	if state.inCombat then
		EndCombat()
	end
end

local function onTalentChange()
	spellCostCache = {} -- cost modifiers can change with the talents
	-- not silent: learning or dropping Litany of Light says so once
	ApplyGate(false)
end

local function onGroupChange()
	-- joins / leaves say so; roster updates in between stay quiet
	ApplyGate(false)
end
handlers.GROUP_JOINED = onGroupChange
handlers.GROUP_LEFT = onGroupChange
handlers.GROUP_ROSTER_UPDATE = onGroupChange
handlers.TRAIT_CONFIG_UPDATED = onTalentChange
handlers.ACTIVE_TALENT_GROUP_CHANGED = onTalentChange
handlers.SPELLS_CHANGED = onTalentChange
handlers.PLAYER_SPECIALIZATION_CHANGED = onTalentChange
handlers.ACTIVE_PLAYER_SPECIALIZATION_CHANGED = onTalentChange
handlers.PLAYER_TALENT_UPDATE = onTalentChange
handlers.CHARACTER_POINTS_CHANGED = onTalentChange

function handlers.UNIT_SPELLCAST_SENT(unit, target)
	sentTo = target
	sentAt = GetTime()
	if not state.inCombat then
		SnapshotPreCombatMana()
	end
end

function handlers.UNIT_SPELLCAST_SUCCEEDED(unit, castGUID, spellID)
	if unit and unit ~= "player" then
		return
	end
	if ns.Regen then
		ns.Regen.NoteCast(spellID)
	end
	if state.enabled and state.inCombat then
		state.costs = (state.costs or 0) + SpellManaCost(spellID)
	end
	-- the cast's own target: instant casts do not always send the event, so an
	-- old value must not be taken for this cast's target
	local castTarget
	if sentTo and sentAt and GetTime() - sentAt <= 0.5 then
		castTarget = sentTo
	end
	if state.enabled and ns.Timers and ns.Timers.OnCast(spellID, castTarget) then
		if ns.UI and ns.UI.UpdateTimerPanel then
			ns.UI.UpdateTimerPanel()
		end
	end
	OnHealCast(spellID, sentTo)
end

events:SetScript("OnEvent", function(_, event, ...)
	local handler = handlers[event]
	if handler then
		local ok, err = pcall(handler, ...)
		if not ok then
			RecordError(tostring(event), err)
		end
	end
end)

for _, event in ipairs({
	"ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA",
	"GROUP_JOINED", "GROUP_LEFT", "GROUP_ROSTER_UPDATE",
	"PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_LOGOUT",
	"TRAIT_CONFIG_UPDATED", "ACTIVE_TALENT_GROUP_CHANGED", "SPELLS_CHANGED",
	"PLAYER_SPECIALIZATION_CHANGED", "ACTIVE_PLAYER_SPECIALIZATION_CHANGED",
	"PLAYER_TALENT_UPDATE", "CHARACTER_POINTS_CHANGED", "UNIT_AURA",
	"UNIT_ABSORB_AMOUNT_CHANGED", "UNIT_HEALTH",
}) do
	pcall(events.RegisterEvent, events, event)
end

if events.RegisterUnitEvent then
	pcall(events.RegisterUnitEvent, events, "UNIT_SPELLCAST_SUCCEEDED", "player")
	pcall(events.RegisterUnitEvent, events, "UNIT_SPELLCAST_SENT", "player")
	pcall(events.RegisterUnitEvent, events, "UNIT_POWER_FREQUENT", "player")
else
	pcall(events.RegisterEvent, events, "UNIT_SPELLCAST_SUCCEEDED")
	pcall(events.RegisterEvent, events, "UNIT_SPELLCAST_SENT")
	pcall(events.RegisterEvent, events, "UNIT_POWER_FREQUENT")
end

-- ---------------------------------------------------------------------------
-- Commands
-- ---------------------------------------------------------------------------

-- The addon's own version, so /sph says which build is loaded.
local function addonVersion()
	local name = ADDON_NAME
	local meta
	local C_AddOns = rawget(_G, "C_AddOns")
	if C_AddOns and C_AddOns.GetAddOnMetadata then
		local ok, value = pcall(C_AddOns.GetAddOnMetadata, name, "Version")
		if ok then
			meta = value
		end
	end
	if not meta then
		local fn = rawget(_G, "GetAddOnMetadata")
		if fn then
			local ok, value = pcall(fn, name, "Version")
			if ok then
				meta = value
			end
		end
	end
	if type(meta) == "string" and meta ~= "" and not ns.IsHidden(meta) then
		return meta
	end
	return nil
end

local function statusText()
	ApplyGate(true)
	local db = ns.db or {}
	local head
	if not ns.IsPriest() then
		head = "Off: this character is not a Priest."
	elseif state.grouped == false then
		head = "Off: solo - join a party or raid to track. /sph demo still works."
	elseif not state.enabled then
		head = "On: waiting for talent data."
	elseif (state.pct or 0) <= 0 then
		head = "On (heals only): Litany of Light is not learned."
	else
		head = ("On: Litany of Light %d/%d (%d%% mana back)."):format(
			state.points or 0, ns.MAX_LITANY_POINTS or 2, state.pct or 0)
	end
	local msg = ("%s Records: best streak %d, best fight %s mana, lifetime %s mana (%d fights)."):format(
		head, db.bestStreak or 0, ns.FormatNumber(db.bestMana or 0),
		ns.FormatNumber(db.totalMana or 0), db.combats or 0)
	local version = addonVersion()
	if version then
		msg = msg .. (" Steve Priest Helper v%s."):format(version)
	end
	if state.inCombat then
		msg = msg .. (" This fight: streak %d (max %d), %s mana saved, %d heals."):format(
			state.streak or 0, state.maxStreak or 0, ns.FormatNumber(state.manaSaved or 0), state.casts or 0)
	end
	return msg
end

local function printHelp()
	Print("/sph - status and records")
	Print("/sph demo - preview the window out of combat")
	Print("/sph meter - show the game's damage meter numbers for this fight")
	Print("/sph regen - show your current mana regen rates")
	Print("/sph timers - show the Renew and shield timers for the party")
	Print("/sph debug - print what the Weakened Soul tracker sees (for bug reports)")
	Print("/sph diag - what the client lets the addon read (for bug reports)")
	Print("/sph errors - show any error the addon caught")
	Print("/sph run - show the last dungeon / raid report again")
	Print("/sph reset - clear your records")
	Print("/sph pos - put the window back in its default place")
	Print("Drag the window to move it.")
end

local function printErrors()
	if #errors == 0 then
		local last = ns.db and ns.db.lastError
		if last then
			Print("No errors this session. Last one saved: " .. tostring(last))
		else
			Print("No errors recorded.")
		end
		return
	end
	Print(("Errors this session (%d):"):format(#errors))
	for _, line in ipairs(errors) do
		Print("|cffff7366" .. line .. "|r")
	end
end

local function printMeter()
	if not ns.Meter then
		Print("Damage meter reader not loaded.")
		return
	end
	for _, line in ipairs(ns.Meter.Describe()) do
		Print(line)
	end
end

-- Is a unit's health readable (a plain number) or a secret value right now?
local function healthProbe(unit)
	local function show(v)
		if v == nil then
			return "nil"
		end
		if ns.IsHidden(v) then
			return "SECRET"
		end
		return tostring(v)
	end
	local function read(name, ...)
		local fn = rawget(_G, name)
		if not fn then
			return "no-api"
		end
		local ok, value = pcall(fn, ...)
		if not ok then
			return "error"
		end
		return show(value)
	end
	-- UnitHealthPercent has two shapes in the wild: (unit, usePredicted, curve)
	-- and (unit, curve); the first that answers is the one this client has
	local function percent()
		local value = read("UnitHealthPercent", unit, false)
		if value == "error" then
			value = read("UnitHealthPercent", unit)
		end
		return value
	end
	return ("%s hp=%s max=%s pct=%s absorb=%s dead=%s"):format(tostring(unit), read("UnitHealth", unit),
		read("UnitHealthMax", unit), percent(), read("UnitGetTotalAbsorbs", unit),
		read("UnitIsDeadOrGhost", unit))
end

-- UNIT_HEALTH: does the client tell us a party member's health changed, and is
-- the number readable? /sph debug writes the first few events into the log, so
-- one fight answers whether "who got hit" can be tracked.
function handlers.UNIT_HEALTH(unit)
	if not state.enabled then
		return
	end
	if type(unit) == "string" and unit ~= "player" and not unit:match("^party") and not unit:match("^raid") then
		return
	end
	if not (ns.Timers and ns.Timers.DebugOn and ns.Timers.DebugOn()) then
		return
	end
	if healthEventsLogged >= 15 then
		return
	end
	healthEventsLogged = healthEventsLogged + 1
	ns.Timers.Debug("health event " .. healthProbe(unit), true)
end

-- What the client lets addons read, for a bug report: mana (secret or plain),
-- regen rates and the instance state. Never prints a secret value itself.
local function printDiag()
	local function show(v)
		if v == nil then
			return "nil"
		end
		if ns.IsHidden(v) then
			return "SECRET"
		end
		return tostring(v)
	end
	local okInst, inInstance, instanceType = pcall(IsInInstance)
	local partyState = ns.PartyState and ns.PartyState()
	Print(("diag: instance=%s type=%s inParty=%s combat=%s"):format(
		okInst and show(inInstance) or "error",
		okInst and show(instanceType) or "error",
		partyState == nil and "unknown" or tostring(partyState),
		tostring(InCombatLockdown and InCombatLockdown())))

	if ns.Mana then
		Print("diag: mana " .. ns.Mana.Describe())
	end

	local getter = rawget(_G, "GetManaRegen") or rawget(_G, "GetPowerRegen")
	if getter then
		local ok, base, casting = pcall(getter)
		Print(("diag: regen %s/%s"):format(ok and show(base) or "error", ok and show(casting) or "error"))
	else
		Print("diag: regen API missing")
	end

	local C_Spell = rawget(_G, "C_Spell")
	local costGetter = C_Spell and C_Spell.GetSpellPowerCost
	if costGetter then
		local ok, costs = pcall(costGetter, 2061) -- Flash Heal, rank 1
		local costText = "none"
		if ok and type(costs) == "table" and costs[1] then
			costText = show(costs[1].cost)
		end
		Print("diag: Flash Heal cost=" .. costText)
	end
	Print(("diag: state inCombat=%s before=%s beforeText=%s after=%s afterText=%s"):format(
		tostring(state.inCombat), show(state.manaBefore), show(state.manaBeforeText),
		show(state.manaAfter), show(state.manaAfterText)))

	-- health: readable (a plain number) or secret, for you and a group member
	local probes = { "player" }
	local exists = rawget(_G, "UnitExists")
	for _, unit in ipairs({ "party1", "raid1" }) do
		if exists then
			local okEx, yes = pcall(exists, unit)
			if okEx and not ns.IsHidden(yes) and yes == true then
				probes[#probes + 1] = unit
			end
		end
	end
	for _, unit in ipairs(probes) do
		Print("diag: health " .. healthProbe(unit))
		if ns.Health and ns.Health.Describe then
			Print("diag: healthbar " .. ns.Health.Describe(unit, 284))
		end
	end
end

SLASH_STEVEPRIESTHELPER1 = "/sph"
SLASH_STEVEPRIESTHELPER2 = "/stevepriesthelper"
SlashCmdList["STEVEPRIESTHELPER"] = function(msg)
	local cmd = (msg or ""):match("^%s*(.-)%s*$"):lower()
	if cmd == "" or cmd == "status" then
		Print(statusText())
	elseif cmd == "demo" then
		RunDemo()
	elseif cmd == "meter" then
		printMeter()
	elseif cmd == "regen" then
		if ns.Regen then
			Print(ns.Regen.Describe())
		end
	elseif cmd == "timers" or cmd == "shield" or cmd == "ws" then
		if ns.Timers then
			Print(ns.Timers.Describe())
		end
	elseif cmd == "debug" or cmd == "shieldlog" then
		if ns.Timers then
			local on = ns.Timers.SetDebug(not ns.Timers.DebugOn())
			Print(on and ("Timers debug on - every panel refresh is printed here and saved ("
				.. tostring(ns.Timers.LogCount()) .. " lines kept). /sph debug again turns it off.")
				or "Timers debug off.")
		end
	elseif cmd == "diag" then
		printDiag()
	elseif cmd == "errors" or cmd == "error" then
		printErrors()
	elseif cmd == "run" then
		if ns.Run and ns.Run.last and ns.UI and ns.UI.ShowRunReport then
			ns.UI.ShowRunReport(ns.Run.last)
		else
			Print("No finished dungeon or raid run yet.")
		end
	elseif cmd == "reset" then
		if ns.db then
			ns.db.bestStreak, ns.db.bestMana, ns.db.totalMana, ns.db.combats = 0, 0, 0, 0
		end
		Print("Records reset.")
	elseif cmd == "pos" or cmd == "resetpos" then
		if ns.UI then
			ns.UI.ResetPosition()
		end
		Print("Window position reset.")
	elseif cmd == "help" then
		printHelp()
	else
		printHelp()
	end
end
