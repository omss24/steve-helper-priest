local _, ns = ...

-- Dungeon / raid run tracking: everything the addon sees between entering an
-- instance and leaving it, summed up into one report shown when the run ends.
local Run = {}
ns.Run = Run

local current -- the run in progress
Run.last = nil -- the last finished run (shown again by /sph run)

local function newRun(name, kind, mapID)
	return {
		name = name,
		kind = kind, -- "party" (dungeon) or "raid"
		mapID = mapID,
		startedAt = GetTime(),
		fights = 0,
		combatSeconds = 0,
		casts = 0,
		discounts = 0,
		manaSaved = 0,
		maxStreak = 0,
		hasTalent = false,
		healing = 0,
		cast = 0,
		instant = 0,
		absorb = 0,
		overheal = 0,
		castOverheal = 0,
		instantOverheal = 0,
		hasOverheal = false,
		split = false,
		spellTotals = {},
		manaSamples = 0,
		manaSum = 0,
		fightManaSamples = 0,
		fightManaSum = 0,
		manaStart = nil,
		manaEnd = nil,
		manaStartText = nil,
		manaEndText = nil,
	}
end

function Run.Current()
	return current
end

function Run.IsActive()
	return current ~= nil
end

-- Entering an instance starts a run, unless it is the same instance as the one
-- already tracked (a /reload inside, or moving between its areas).
function Run.Enter(name, kind, mapID)
	if current and (current.name == name or (mapID and current.mapID == mapID)) then
		return current
	end
	if current then
		Run.Leave()
	end
	current = newRun(name or "Instance", kind or "party", mapID)
	return current
end

local function round(n)
	return math.floor((n or 0) + 0.5)
end

local function addBreakdown(run, b)
	if not b then
		return
	end
	do
		if b.split then
			run.split = true
			run.cast = run.cast + (b.cast or 0)
			run.instant = run.instant + (b.instant or 0)
			run.healing = run.healing + (b.cast or 0) + (b.instant or 0)
			run.castOverheal = run.castOverheal + (b.castOverheal or 0)
			run.instantOverheal = run.instantOverheal + (b.instantOverheal or 0)
		else
			run.healing = run.healing + (b.total or 0)
		end
		run.absorb = run.absorb + (b.absorb or 0)
		if b.hasOverheal then
			run.hasOverheal = true
			run.overheal = run.overheal + (b.overheal or 0)
		end
		for _, spell in ipairs(b.spells or {}) do
			if spell.name and spell.amount then
				run.spellTotals[spell.name] = (run.spellTotals[spell.name] or 0) + spell.amount
			end
		end
	end
end

-- A fight finished (called from EndCombat): add its numbers to the run.
function Run.NoteFight(data, duration)
	if not current or not data then
		return
	end
	local run = current
	run.fights = run.fights + 1
	run.combatSeconds = run.combatSeconds + (duration or 0)
	run.casts = run.casts + (data.casts or 0)
	run.discounts = run.discounts + (data.discounts or 0)
	run.manaSaved = run.manaSaved + (data.manaSaved or 0)
	if (data.maxStreak or 0) > run.maxStreak then
		run.maxStreak = data.maxStreak
	end
	if data.hasTalent then
		run.hasTalent = true
	end
	if data.breakdown then
		addBreakdown(run, data.breakdown)
		data.breakdownCounted = true
	end
end

-- The game's damage meter can show up a moment after the fight ended: add a
-- breakdown that arrived late to the run (once).
function Run.NoteBreakdown(data)
	if not current or not data or data.breakdownCounted or not data.breakdown then
		return
	end
	data.breakdownCounted = true
	addBreakdown(current, data.breakdown)
end

-- Once a second while a run is on: the mana samples for the averages (plain
-- numbers only) and the two text readings (which also work on secret mana).
function Run.SampleMana(inCombat)
	if not current then
		return
	end
	local run = current
	local pct = ns.Mana and ns.Mana.Percent() or nil
	if pct then
		run.manaSamples = run.manaSamples + 1
		run.manaSum = run.manaSum + pct
		if run.manaStart == nil then
			run.manaStart = pct
		end
		run.manaEnd = pct
		if inCombat then
			run.fightManaSamples = run.fightManaSamples + 1
			run.fightManaSum = run.fightManaSum + pct
		end
	else
		local text = ns.Mana and ns.Mana.Text() or nil
		if text then
			if not run.manaStartText then
				run.manaStartText = text
			end
			run.manaEndText = text
		end
	end
end

-- The finished run as the report shows it.
function Run.Summary(run)
	local avgRun, avgFight
	if run.manaSamples > 0 then
		avgRun = round(run.manaSum / run.manaSamples)
	end
	if run.fightManaSamples > 0 then
		avgFight = round(run.fightManaSum / run.fightManaSamples)
	end
	local topName, topAmount
	for name, amount in pairs(run.spellTotals) do
		if not topAmount or amount > topAmount then
			topName, topAmount = name, amount
		end
	end
	return {
		name = run.name,
		kind = run.kind,
		duration = run.endedAt and (run.endedAt - run.startedAt) or 0,
		fights = run.fights,
		combatSeconds = run.combatSeconds,
		healing = run.healing,
		cast = run.cast,
		instant = run.instant,
		absorb = run.absorb,
		overheal = run.overheal,
		castOverheal = run.castOverheal,
		instantOverheal = run.instantOverheal,
		hasOverheal = run.hasOverheal,
		split = run.split,
		topSpell = topName,
		topSpellAmount = topAmount,
		casts = run.casts,
		discounts = run.discounts,
		manaSaved = run.manaSaved,
		maxStreak = run.maxStreak,
		hasTalent = run.hasTalent,
		avgMana = avgRun,
		avgManaFight = avgFight,
		manaStart = run.manaStart,
		manaEnd = run.manaEnd,
		manaStartText = run.manaStartText,
		manaEndText = run.manaEndText,
	}
end

-- Leaving the instance: finish the run, keep its records and hand the summary
-- to the UI. Returns the summary, or nil when nothing happened in the run.
function Run.Leave()
	if not current then
		return nil
	end
	local run = current
	current = nil
	run.endedAt = GetTime()

	if run.fights <= 0 and run.healing <= 0 and run.casts <= 0 then
		return nil
	end

	local db = ns.db
	local newHealing, newStreak = false, false
	if db then
		if run.healing > (db.bestRunHealing or 0) then
			db.bestRunHealing = run.healing
			db.bestRunName = run.name
			newHealing = true
		end
		if run.maxStreak > (db.bestRunStreak or 0) then
			db.bestRunStreak = run.maxStreak
			newStreak = true
		end
		db.runs = (db.runs or 0) + 1
	end

	local data = Run.Summary(run)
	data.newHealing = newHealing and run.healing > 0
	data.newStreak = newStreak and run.maxStreak > 0
	data.bestRunHealing = db and db.bestRunHealing or 0
	data.bestRunName = db and db.bestRunName or nil
	data.runs = db and db.runs or 0
	Run.last = data

	if ns.UI and ns.UI.ShowRunReport then
		ns.UI.ShowRunReport(data)
	end
	if ns.Print then
		local parts = {}
		if data.healing > 0 then
			parts[#parts + 1] = ("%s healing"):format(ns.FormatNumber(data.healing))
		end
		parts[#parts + 1] = ("%d fights"):format(data.fights or 0)
		if data.hasTalent then
			parts[#parts + 1] = ("max streak %d"):format(data.maxStreak or 0)
			parts[#parts + 1] = ("%s mana saved"):format(ns.FormatNumber(data.manaSaved or 0))
		end
		ns.Print(("Run over (%s): %s"):format(data.name or "instance", table.concat(parts, ", ")))
	end
	return data
end
