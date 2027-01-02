# Steve Priest Helper

![WoW Forever](https://img.shields.io/badge/WoW%20Forever-1.60.1%20(interface%2016001)-blue)
![License](https://img.shields.io/badge/license-MIT-green)
![Lua](https://img.shields.io/badge/Lua-5.1%20(WoW)-orange)

A Holy Priest companion for **World of Warcraft: Forever** built around the **Litany of Light** talent.

It watches the last heal you cast, tells you whether the talent's mana refund landed, keeps your **streak**
going, and after every fight shows a **combat report** with the mana you saved, your healing breakdown, the
mana the fight regenerated and how much mana you had before and after.

![Preview](docs/preview.svg)

## What it does

- Runs for **Priests** in a **party or raid** only (other classes, or solo: off — `/sph demo` still works
  solo). Inside that, **Litany of Light** (1/2 or 2/2, rank 1 = 5%, rank 2 = 10% mana back) switches the
  **mana saving** on: the streak, the mana saved and its records. Without the talent the addon still tracks and
  shows everything that does not need it — the last heal, the live mana change, mana before/after combat, the
  healing breakdown and the mana regen — and the report drops the MAX STREAK / MANA SAVED columns.
- Tracks the last healing spell cast — the talent's "previous heal" (ranks of one spell count as the same spell).
- **While in combat** it shows (the panel is titled `Steve Priest Helper`, with your Litany of Light rank on the right):
  - the **live mana** since the fight started, coloured **red** while you are below the mana you started the
    fight with and **blue** while you are above it: the change in percent (`-13%` / `+4%`) when the client
    lets addons read mana as numbers, otherwise the current mana % next to the mana % you started the fight at
    (`84%   MANA from 96%`, the colour then comes from the change the addon can account for) - see
    [Mana before / after](#mana-before--after),
  - the **last heal**, with the **spell's own icon** next to it (a little bigger than the timer column icons), and
    whether it got the **mana discount** (`+N MANA`, or why not: `NO BONUS (first)` in
    muted grey, `NO BONUS (same)` in red - or in blue when the repeated spell was a cheap one, Lesser Heal). The
    reason is short and drops a size, then to a bare `NO BONUS` (and in the worst case the `Last heal: ` words go),
    rather than ever running into the spell name),
  - the **party timers table** (see [Priest timers](#priest-timers)), right under the last-heal line,
  - the **mana saved** this fight, with **`Heals cast: N`** next to it (the same label the HUD shows when Litany of
    Light is not learned) - how many heals you cast this fight, at the bottom of the window.
  - A `+N MANA` pop rises and fades on every discounted heal, and the mana delta pulses on each discount.
  - The window **stays 10 s after the fight ends** (the timers keep running, the mana delta / mana saved / heals
    cast numbers stay as they were at the last cast, while the `Last heal:` line **and its `+N MANA` / `NO BONUS`
    bonus** keep following the heals you cast after the fight, with the same `+N MANA` pop), then fades out and the
    between-pulls panel takes the spot over.
  - The **streak** is still counted in the background (it is part of the records and the combat report), it is
    just not shown on the live HUD.
- **In dungeons and raids, between pulls**: a small panel sits at the HUD's position (top-aligned with it, same
  saved spot — drag it or the HUD, they move together) showing the **last heal** you cast, with the **spell's own
  icon** next to it just like on the combat HUD. Tanks pull fast, so this keeps the talent's "previous heal" in
  sight while you run to the next pack. It hides in the open world and during combat (the full HUD takes over).
- **After combat** it shows a **combat report** on the right side of the screen (vertically centred, 24 px from
  the edge, so it does not cover the need/greed loot roll frame). It stays ~1 minute (click to close sooner; either
  way it fades out in 0.3 s):
  - the fight's **max streak** and **mana saved**, with `NEW RECORD!` badges, and the fight's **mana
    delta** next to them - green when the fight ended with more mana than it started with, red when it ended
    with less (`-13%` / `+4%`),
  - **mana % before combat** and **after combat**, with the difference in green when the fight gained mana and
    red when it spent it,
  - the **healing breakdown** from the game's built-in damage meter: the **HEALING DONE** line with the total
    plus the **instant** and **cast-time** totals (`12.8k  (instant 3.1k / cast 9.7k)`), then
    **cast-time heals** (Heal, Greater Heal, Flash Heal, Prayer of Healing, Penance), **instant heals**
    (Renew and its ticks, Prayer of Mending, Holy Nova, Desperate Prayer, procs), **shield absorb**
    (Power Word: Shield and other absorbs), and the **overheal** of each heal row when the client reports it,
  - the **mana regen** split by the 5-second rule: `In 5s rule (casting)` and `Outside 5s rule`, each with the
    seconds the fight spent there,
  - a **CASTS** section: how many of the fight's heals were **expensive** (everything except Lesser Heal) and how
    many **cheap** (Lesser Heal), and for each how many went out **paid in full** — no Litany of Light discount on
    them (`Expensive heals  12  (5 paid in full)`). The cheap line only appears when you actually cast one.
- **After a dungeon or raid run** (when you leave the instance) it shows a **run report**: fights, run time,
  time in combat, total healing (cast-time / instant / absorb / overheal), the top heal, heals cast, and with
  Litany of Light the best streak, the mana saved and the discounted heals, plus the average mana (in fights
  and over the run) when the client allows reading it and the mana start -> end readings. It stays ~1 minute
  and fades out in 0.3 s once its time is up or you click it, like the combat report.
- **Priest timers**, inside the combat window: the table under the last-heal line lists **every party member,
  yourself included** with **yourself on top and then the game's own party frame order** (party member 1, 2, 3, 4) —
  never only the ones you happened to shield. Each row carries
  the character's **portrait**, **class icon**, **party role icon** (tank / healer / damage, as the game assigns it)
  and name in the class colour, then the two columns (each headed by the spell's own icon: Renew,
  Power Word: Shield):
  - `RENEW` — seconds left on your Renew on that character (`12s` in green, gold in the last 3 s), or `-` when they
    do not have it.
  - `SHIELD` — seconds until you can shield them again (`8s` in white, gold in the last 3 s), or `READY` — in
    **blue** while the shield itself is still on them (the absorb outlasts Weakened Soul), green once it is gone.
  Behind each row runs a **health bar**: the width is the character's health and the colour is the status —
  **green** above 60 %, **yellow** 30-60 %, **red** under 30 %. It shows **in combat** and for the 10 s the window
  stays up after a fight ends, so you can follow the group's health while you heal. In a **raid** the table lists
  only the people you can watch — **you, the tanks and the healers always**, everyone else **only while a Renew or
  shield timer is running on them**.
- **Large numbers are shortened** the way the game's own UI does: `980` stays `980`, then `1k`, `1.5k`,
  `12.8k`, `2.3m` — in the HUD, the combat and run reports, and the chat lines.
- Keeps **per-character records**: best streak, best mana saved in one fight, lifetime mana saved, fights, best
  run healing, best run streak, runs finished.
- One-line summaries are also printed to chat so the numbers survive the report fading.

## Installation

The addon goes in `World of Warcraft/_forever_/Interface/AddOns/steve-priest-helper/`.

**With git** (updates with `git pull`):

```sh
cd "World of Warcraft/_forever_/Interface/AddOns"
git clone https://github.com/omss24/steve-helper-priest.git steve-priest-helper
```

**With a ZIP**: on GitHub click **Code → Download ZIP**, extract it, rename the folder to `steve-priest-helper`
and put it in `Interface/AddOns/`.

Then `/reload` in game (or restart the client).

## Commands

| Command | Action |
| --- | --- |
| `/sph` | Status and records |
| `/sph demo` | Preview the HUD and the combat report out of combat, then the dungeon report once the combat report goes away, with the between-pulls panel ("Last heal: ...", the way it looks between pulls in a dungeon) beside the reports (does not touch records). Shows the talent version when you have Litany of Light, or the heals + mana version without it |
| `/sph meter` | Show the game's damage meter numbers for the current session (per-spell healing, surplus/overheal) |
| `/sph regen` | Show your current mana regen rates (outside / inside the 5-second rule) |
| `/sph timers` (or `/sph shield`, `/sph ws`) | Show the Renew / shield timers per party member, the aura state, the last cast and the full tracked state |
| `/sph debug` (or `/sph shieldlog`) | Print every timers panel refresh in chat - for bug reports (toggle) |
| `/sph errors` | Show any Lua error the addon caught this session (also the last one saved) |
| `/sph diag` | What the client lets the addon read (mana and health - hp, max, %, absorb, dead - secret or plain, regen, instance) - for bug reports |
| `/sph run` | Show the last dungeon / raid report again |
| `/sph reset` | Clear your records |
| `/sph pos` | Put the window (and the dungeon/raid last-heal panel) back in its default place |

`/stevepriesthelper` works too. Drag the window to move it.

## Compatibility

| | |
| --- | --- |
| Game | World of Warcraft: Forever (Classic+), 1.60.1 |
| Interface | `16001` |
| Class | Priest (any spec, the talent lives in the Holy tree) |
| Other clients (Retail / Classic Era / TBC / WotLK) | Not supported |

## How the talents and numbers work

### Litany of Light

> When you cast a healing spell, gain Mana equal to 5/10% of the base cost of the spell if your previous heal
> was a different spell.

- The refund is `floor(base cost * percent / 100)`, using the spell's flat base mana cost (all ranks of every
  healing spell are in `Spells.lua`).
- Ranks of the same spell are the same spell (the talent compares names).
- Penance heals allies and hurts enemies — only the friendly cast counts.
- **Cheap vs expensive**: **Lesser Heal** is the only cheap heal; every other heal is expensive. A cast is
  **paid in full** when no Litany of Light discount came with it — the first heal of the fight, a repeated spell, or
  any cast without the talent.
- **Power Word: Shield does not count as a heal**: it does not break a streak and does not start one. So
  `Renew → Shield → Heal` still gets the discount, while `Renew → Shield → Renew` does not.

### Healing breakdown

Read from the game's built-in damage meter (`C_DamageMeter`): the local player's `HealingDone` session split by
spell (cast-time vs instant) plus the `Absorbs` session for shields. The built-in **Damage Meter** has to be
available (the `damageMeterEnabled` setting; `/sph meter` says whether it is) — if it is off or has no data,
the report simply shows without the healing block, and the next report tries again. The meter can lag a moment
behind the end of combat, so the block fills in as soon as the data shows up.

Spells are grouped by their cast time from the client spell data; Penance is channelled and has no cast time in
the spell data, so it is counted as a cast-time heal.

Overheal comes from the meter's per-spell surplus value (`overkillAmount`); it is only shown when the client
actually reports some.

### Dungeon / raid report

Entering a dungeon (`party`) or a raid (`raid`) instance starts a run; leaving it ends the run and shows the
report on the right side of the screen (same look as the combat report, click to close, `/sph run` to see it
again). **Dying does not end the run**: while your ghost is at the graveyard the run stays open, and walking
back into the instance (as a ghost, or after a spirit-healer res) carries on the same run. A run left behind
alive outside the instance (e.g. ressed at the graveyard and walking off) is closed after 30 seconds.

It sums up every fight of the run:

| Line | What it is |
| --- | --- |
| `Fights`, `Run time`, `In combat` | fights the addon tracked, total time in the instance, time in combat |
| `HEALING DONE` | total healing of the fights, with the instant / cast-time split |
| `Cast-time heals`, `Instant heals` | the two totals, each with its overheal when the meter reports it |
| `Shield absorb` | Power Word: Shield and other absorbs |
| `Top heal: <spell>` | the spell that healed the most over the run |
| `Heals cast` | healing casts the addon saw |
| `LITANY OF LIGHT` (talent only) | mana saved over the run |
| `Max streak`, `Discounted heals` | best streak of the run, number of discounted heals |
| `Avg mana in fights`, `Avg mana during the run` | one sample per second, when the client gives plain numbers |
| `Mana start -> end` | mana % when the run started and when it ended (works with secret mana too) |

The footer shows your best run so far (most healing in a single run) and a new record when you beat it. The
run's records are saved per character (`bestRunHealing`, `bestRunStreak`, `runs`). The healing numbers come
from the game's damage meter per fight, so a run without the meter simply shows the other lines.

`/sph demo` previews it out of combat: the demo fight plays the HUD, then the combat report, and once that
report goes away (click it, or after its minute) the dungeon report sample appears - without touching your
records. While the reports are up the **between-pulls panel** is shown as it looks in a dungeon, with just the
spell you cast last (`Last heal: Flash Heal`); it goes away again when the last report does (or as soon as you
start a fight), whether or not you are in a party or a dungeon.

## Priest timers

Power Word: Shield leaves **Weakened Soul** on its target for 15 seconds — while it is up that target cannot be
shielded again — and Renew runs for 15 seconds and can be refreshed any time. The timers table lives **inside the
combat window**, under the last-heal line and above `Mana saved`: the mana delta, the last spell, the party timers
and `Mana saved / Heals cast` are one window, dragged and shown together. It answers both questions for the whole
group: **every party member is always listed** (you included), **yourself first** and then the **same order as the
game's own party frames** (`party1`, `party2`, ...), so the table lines up with the frames you already read and
never reshuffles while you heal. In a **raid** the list is filtered instead of showing 25/40 rows: **you, the tanks
and the healers are always listed**, and **everyone else only while a Renew or shield timer is running on them**
(a damage dealer with nothing on them is not read at all, and the row drops again when the timer ends). The role
comes from `UnitGroupRolesAssigned` (`TANK` / `HEALER` / `DAMAGER`) and is cached, so a fight (where the client can
hide it) does not lose the list; a member with no role assigned is treated like a damage dealer.

The window is **only visible in combat**, plus 10 s after a fight ends (the whole window lingers with the timers
still running, then hides itself and a new fight brings it back); `/sph demo` bypasses that so you can preview it
anywhere. The window grows downwards by one 18 px row per member, so the HUD lines never move.

Every row carries the character's **portrait** (`SetPortraitTexture`), the **class icon** (`UI-Classes-Circles` +
`CLASS_ICON_TCOORDS`), the **role icon** (`UnitGroupRolesAssigned` -> the `groupfinder-icon-role-large-tank/heal/dps`
atlas; no icon when the game has no role assigned) and the name in the **class colour**, then the columns, headed
by the spell icon (`Spell_Holy_Renew`, `Spell_Holy_PowerWordShield`, or whatever texture the client hands over for
the spell):

- `RENEW` — `12s` in green (gold in the last 3 seconds) while your Renew is on them, or `-`.
- `SHIELD` — `8s` in white (gold in the last 3 seconds) until Weakened Soul drops, or `READY` - **blue** while the
  shield is still up on them (absorb outlasts the debuff), green once it is really gone.

**The health bar behind a row** is the character's health: it runs from the left edge as wide as the health is
and colours the status - **green** above 60 %, **yellow** 30-60 %, **red** under 30 %. Where the client lets
addons read health (out of combat) the numbers come straight from `UnitHealth` / `UnitHealthMax`; in a fight
health is a **secret value** the addon cannot read, so the engine does the comparison instead: `UnitHealthPercent`
with a `C_CurveUtil` curve (`Health.lua`) returns a secret width (a linear curve 0..1 -> 0..bar width) and a
secret alpha per colour band (three step curves), which go straight into `SetWidth` / `SetAlpha`. If the client
answers neither way the row is simply plain - nothing is guessed.

**Click a row to target that character.** The click goes through a secure target button (one per group member,
bound out of combat), so it also works inside a fight, where the game blocks addon targeting. Hovering a row shows
`Target <name>`.

Where the numbers come from:

- **Your own casts**: the addon times every Power Word: Shield and Renew you cast (any rank, detected by spell name,
  or by the name the client reports for a rank the spell table does not list)
  from the moment the cast lands — the column starts counting down on the cast itself, no waiting for a tick. This
  works everywhere, including boss fights. If the client cannot name the spell for us (another language, a brand new
  rank) the addon learns the spell ID from the aura the first time it sees the effect appear on that target, and it
  learns the real durations the same way.
- **The real aura**: whenever the client lets addons read auras, the timers are corrected against the actual
  Weakened Soul, Power Word: Shield and Renew auras (exact remaining time, the real duration learned from them, and
  a cleanse, dispel or an early Renew refresh noticed at once). An aura the client reports without a usable
  expiration time (`0`, or a nonsense far-future stamp) is ignored for timing: the addon keeps its own cast timers
  rather than ending them. This runs per unit on the `UNIT_AURA` event; the once-a-second ticker is only the safety
  net. A party member carrying your Renew or another priest's Weakened Soul gets the real numbers even though the
  addon did not cast it.
- **No Prayer of Mending column**: it has no row any more. Forever refuses every aura read while a fight is
  running (`C_UnitAuras.GetAuraDataBySpellName` returns nothing, `GetAuraDataByIndex` / `BySlot` throw "Auras
  cannot be accessed", `UnitAura` does not exist, and the `UNIT_AURA` update list carries no readable names in
  combat), so a bounce could only be guessed from the cast you made - a row that sat on the wrong member for the
  whole fight. Prayer of Mending is still counted as one of your heals (mana, streak and the report), it just has
  no timer column.
- **The shield eaten by damage**: the aura going away is the first sign (it is gone from the shield state in the
  same moment, which is what the blue/green `READY` says). Where the client hides auras — a boss fight — the addon
  reads `UnitGetTotalAbsorbs` instead and drops the shield as soon as the absorb it reports is used up
  (`UNIT_ABSORB_AMOUNT_CHANGED`), instead of keeping it up for the rest of the 30 s cast timer. If the client will
  not report the absorb either, nothing is guessed: the columns keep working off the cast timers.
- **Boss fights / PvP**: Forever hands auras out as **secret values** there - every read comes back secret, aura or
  not, so the addon cannot tell from the aura whether it is there, and the `UNIT_AURA` update list comes back
  without readable names as well. The panel then runs off your own cast timers (the shield state is held for the
  30 s the shield can last) and snaps to the real auras the moment the fight is over.
  `/sph timers` prints the current rows, per member, and whether auras are readable right now.
- The rows keep the party frame order the whole fight (a row that turns `READY` or loses its Renew keeps its place
  instead of jumping up), so the panel does not reshuffle while you heal.
- A member out of range reports no auras at all, which is not a dropped debuff: the panel checks the distance
  (`UnitInRange`) and keeps the cast timer going instead of flipping to `READY`.
- Members are only dropped when the group really ends (`IsInGroup` answering a plain false), or when the group
  reads fine and the member is not in it — if the client hides group data in a fight (`IsInGroup`, `UnitName` or
  `GetNumGroupMembers` coming back secret) the list is kept instead of being emptied, and the party / raid unit
  tokens are probed so the portraits, class, role and click-to-target keep working.
- Outside a group the addon switches itself off (that is what `/sph demo` is for). In a **raid** the rows are
  filtered (you, tanks and healers always; everyone else only with a Renew or shield timer), up to **20 rows**
  instead of 10, and the members the panel does not show are not read at all. `/sph demo` still draws the whole
  panel the way the live one looks, **your own row on top** (your real name, class colour, role and portrait),
  then a sample shield and renew row to show the columns.
- The click buttons live on `UIParent` (only anchored to the rows): a frame with a secure child cannot be shown or
  hidden in combat, so the panel itself never parents them. Starting a fight no longer hides the windows either
  (only a running `/sph demo` is stopped), and the panel is redrawn as soon as combat begins.
- If something does go wrong, the addon catches the error instead of breaking: it prints `error in <event>: ...`
  once in chat and `/sph errors` lists it (the last one is kept in the saved variables as `lastError`).
- **Debugging it**: `/sph debug` turns on a chat log of every panel refresh - the rows, every tracked member with
  its unit, the aura states the client reports (`present` / `absent` / `unknown`) and the timers left. Casts,
  group drops and `HideAll` are logged too, and if the panel ever has nothing to draw while members are still
  tracked it says so in red without the toggle. The same lines (last 150, with a clock stamp) are kept in the saved
  variables as `StevePriestHelperDB.shieldLog`, so after a `/reload` they can be read straight from
  `WTF/Account/<account>/<realm>/<character>/SavedVariables/steve-priest-helper.lua` - nothing to copy by hand.
  `/sph timers` prints the current state and how many log lines are saved. `/sph debug` also writes the first 15
  `UNIT_HEALTH` events of a fight (`health event party1 hp=... max=... pct=...`, a value shown as `SECRET` when the
  client hides it), so one fight says whether a party member's health can be read at all in combat.

## Mana regen and the 5-second rule

The report integrates the client's own regeneration rates (`GetManaRegen`, mana per second outside and inside
the 5-second rule) over the time the fight spent in each state:

- Any spell that **costs mana** (checked with `C_Spell.GetSpellPowerCost`) starts the **5-second rule** when the
  cast lands; every such cast restarts it. Spells that cost nothing do not.
- **In 5s rule (casting)**: the rate the client gives for casting — mana per 5 sec from gear/buffs plus the
  Spirit regeneration **Meditation** lets through (Disc row 3, 3 ranks, 50% at 3/3). With 0 points in
  Meditation and no MP5 gear this is 0, so the line reads `0`.
- **Outside 5s rule**: the full Spirit regeneration.

The client's two rates come straight from the server's own regeneration numbers, so they match what the game
actually regenerates. The client makes those rates secret while in combat, so the last out-of-combat reading
is kept and used for the fight. It is still an estimate from the rates, not a log of every mana change:
potions, Shadowfiend, Hymn of Hope and the Litany of Light refund are not part of it, and regen while sitting
at full mana still counts.

### Mana before / after

The **before** value is the mana % the addon last saw out of combat (refreshed every second and right before a
cast is sent), so it is the mana from before the pull cast was paid for. The **after** value is read when
combat ends, and the difference is shown next to it: green `(+N%)` when mana went up, red `(-N%)` when it went
down.

The **MANA DELTA** column of the combat report shows that difference on its own (green when the fight gained
mana, red when it spent it). When the client only gives secret mana the difference cannot be computed, so the
column shows an estimate marked with `~`: Litany of Light refunds + the mana the fight regenerated − the mana
spent on spells (spell costs are readable in combat through `C_Spell.GetSpellPowerCost`). Potions and other
mana gains outside of regen are not in the estimate.

**Secret mana.** WoW Forever hands addons the player's mana as a *secret value*: it may be formatted and shown,
but never compared or used in arithmetic (that is a Lua error), so `UnitPower` cannot simply be subtracted.
The addon then reads the mana % through the game's own curve API (`UnitPowerPercent` with
`CurveConstants.ScaleTo100`) and shows the two readings instead: the current mana % on the HUD
(`84%   MANA from 96%`) and `Mana before combat` / `Mana after combat` in the report. The HUD colours that
percentage **red** while it is below the mana you started the fight with and **blue** while it is above it; the
sign comes from the same tracked change as the report's MANA DELTA column (refunds + regen − spell costs), so
a potion can throw the colour off for a moment. `/sph diag` shows which
mode the client is in (`UnitPower=SECRET` or a number).

## FAQ

**Why is the addon off when I'm playing solo?**
It only tracks in a group (party or raid). Solo it hides itself and writes nothing to chat besides one line
when you log in; joining a party turns it on and leaving turns it off again. `/sph demo` works solo so you can
still see the windows.

**Do I need Litany of Light for the addon to work?**
No. Any Priest gets the last heal, the live mana change, the healing breakdown, the mana regen and the mana
before/after lines. Only the streak, the mana saved and the records need the talent; without it the HUD shows
`no Litany of Light` and counts your heals instead.

**Why is "In 5s rule (casting)" 0?**
Because with 0 points in Meditation (and no MP5 gear) the game does not regenerate any mana in the 5 seconds
after a spell that cost mana — that is exactly what the line is showing.

**I have no healing breakdown in the report.**
The game's built-in Damage Meter must be enabled (`damageMeterEnabled`). Run `/sph meter` after a fight: it
shows whether the meter is available and the raw per-spell numbers.

**Does the addon see my other characters' data or send anything anywhere?**
No. Everything is local, per character (`StevePriestHelperDB` saved variables), and the addon only reads your
own numbers.

**Where are my records saved?**
`WTF/Account/<account>/<realm>/<character>/SavedVariables/StevePriestHelperDB.lua`.

**Why does the HUD show `84%  MANA from 96%` instead of a `-12%` delta?**
WoW Forever gives addons the player's mana as a *secret value*: it can be shown but never compared or used in
arithmetic, so the difference between two readings cannot be computed. The addon reads the mana % through the
game's own curve API (`UnitPowerPercent` + `CurveConstants.ScaleTo100`) and shows the current % next to the %
you started the fight with. When the client allows plain numbers (and in `/sph demo`) the delta itself is
shown (`-12%`). Either way the number is coloured red while you are below the starting mana and blue while you
are above it; with secret mana the colour comes from the tracked change (refunds + regen − spell costs), so a
potion or another gain outside regen can leave it red for a moment. `/sph diag` tells you which mode the client
is in.

**Why is my streak broken after two Renews?**
The talent only pays when the previous heal was a *different* spell. Alternate your heals (Renew → Flash Heal →
Renew …) to keep the streak.

## Files

| File | What it is |
| --- | --- |
| `steve-priest-helper.toc` | Addon manifest (interface 16001, saved variables, load order) |
| `Core.lua` | Events, gate, streak and mana tracking, records, commands, demo |
| `Talent.lua` | Class / talent / point check (modern `C_Traits` tree, ignores uncommitted preview points) |
| `Spells.lua` | Every healing spell and rank with the 1.60.1 base mana cost |
| `Meter.lua` | Reads the built-in damage meter (`C_DamageMeter`) for the healing breakdown |
| `Regen.lua` | Tracks the 5-second rule and the mana the fight regenerated |
| `Run.lua` | Dungeon / raid run tracking and its report data |
| `Mana.lua` | Reads the player's mana (plain numbers, or the secret curve reading) |
| `Health.lua` | Character health for the row bars (plain numbers, or the secret curve reading) |
| `Timers.lua` | Renew + Weakened Soul / Power Word: Shield timers for the whole party (own cast timers + real auras when readable) |
| `UI.lua` | Combat HUD, after-combat report, animations |
| `Util.lua` | Number formatting, hidden-value guard |

Local patches for other addons (not part of this addon, kept here for safekeeping):

| Folder | What it is |
| --- | --- |
| `patches/FMFManaPercent/` | Tiny addon for **Full Mana Forever**: switches its "Mana text" setting to *Both* so the mana label also shows the percentage (`45%   412 / 664`). It edits none of Full Mana Forever's files, so that addon's updates do not break it. Copy the folder into `Interface/AddOns/` to install; `/fmfpct` sets it again if you change the text back |

## Changelog

See [CHANGELOG.md](CHANGELOG.md).

## License

[MIT](LICENSE). Not affiliated with or endorsed by Blizzard Entertainment.
