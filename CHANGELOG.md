# Changelog

## 1.17.0

- **The row highlight is now a health bar**: the bar behind each row shows the character's health (width = health)
  coloured by status - **green** above 60 %, **yellow** 30-60 %, **red** under 30 %. It replaces the gold/orange
  shield-duration highlight, which said little.
- Health is read as plain numbers where the client shows it (`UnitHealth` / `UnitHealthMax`, out of combat). In a
  fight health is a **secret value**, so `Health.lua` lets the engine compare it: `UnitHealthPercent` with a
  `C_CurveUtil` curve returns a secret bar width (linear curve) and a secret alpha per colour band (three step
  curves), passed straight into `SetWidth` / `SetAlpha`. When the client answers neither way the row stays plain
  and nothing is guessed.
- The **shield** is still readable in the `SHIELD` column: `READY` turns **blue** while the shield is still on
  them (absorb outlasts Weakened Soul), green once it is really gone.
- `/sph diag` adds a `healthbar <unit> pct=... bar=plain|curves|none` line, and `/sph demo` shows a green, a yellow
  and a red sample bar.

## 1.16.0

- **The timers table is back in raids, filtered**: instead of 25/40 rows it lists **you, the tanks and the healers
  always**, and **everyone else only while a Renew or shield timer is running on them** (a damage dealer with
  nothing on them is not read at all, and their row drops again when the timer runs out). The role comes from
  `UnitGroupRolesAssigned` and is cached per member, so a fight where the client hides it keeps the list; a member
  with no role assigned (`NONE`) is treated like a damage dealer.
- Raid rows are capped at **20** instead of 10 (`TIMER_MAX_ROWS`), so a filtered 25/40-man list fits.
- `UNIT_AURA` only repaints the panel when the tracker actually synced that member, and skipped raid members are
  never read (`Refresh` / `RefreshUnit` / `Rows` use the same filter, `NoteAbsorb` unchanged), so a raid does far
  less work per second than the old party code did per member.

## 1.15.23

- `/sph diag` and the `/sph debug` health events now also print the **absorb** (`UnitGetTotalAbsorbs`) and a
  **dead** flag (`UnitIsDeadOrGhost`), and the percent probe tries both `UnitHealthPercent` shapes this client may
  have (`(unit, false, curve)` and `(unit, curve)`).

## 1.15.22

- **Health diagnostics for "who got hit"**: the addon now listens to `UNIT_HEALTH`, and with `/sph debug` on it
  writes the first 15 health events of each fight into the log with the unit and whether `UnitHealth`,
  `UnitHealthMax` and `UnitHealthPercent` come back plain or as `SECRET` values. `/sph diag` prints the same
  readability line for you and a group member. Nothing else changed - the panel still does not use health.

## 1.15.21

- The **timers table is off in raids**: the combat window keeps the HUD numbers (mana delta, last heal, mana saved,
  heals cast) and drops the per-member rows entirely - a 25/40-man list was truncated to 10 rows anyway and read as
  noise mid-fight. The tracking stops with it (no per-member aura reads in a raid), and `/sph timers` says so;
  `/sph demo` still previews the rows.

## 1.15.20

- The **shield row highlight now runs on the shield's own expiry** instead of Weakened Soul: it is **gold** while
  the absorb still has time, hotter orange in its last 3 s, and it disappears when the shield is eaten or runs out.
  The old **blue** state (`Weakened Soul` gone but the absorb still up) is gone with it - the bar no longer cares
  about the debuff at all. The `SHIELD` column is unchanged and still counts Weakened Soul down to `READY`.

## 1.15.19

- Removed the grey hint line (`Next heal: any different spell = 10% mana back`) from the **between-pulls panel**:
  it is just the title, the rank and the last heal with its icon now, and the panel is the shorter for it.

## 1.15.18

- The **between-pulls panel** in dungeons and raids now shows the **spell icon** of your last heal, the same 22 px
  icon the combat HUD puts next to `Last heal:` (the text moves over to make room for it).

## 1.15.17

- The **`NO BONUS` reasons are shorter** so they stop running into the last-heal name: `NO BONUS (first heal)` is
  now `NO BONUS (first)`, `NO BONUS (same spell)` is `NO BONUS (same)`.
- The two lines now measure themselves (`GetStringWidth`): when a long spell name (Prayer of Healing, Prayer of
  Mending) leaves no room, the reason drops to 11 pt, then to a bare `NO BONUS`, and for an absurdly long name the
  `Last heal: ` words go instead. They never overlap.

## 1.15.16

- The **`+N MANA` / `NO BONUS` line no longer freezes when a fight ends**: in the window that lingers after combat
  it now follows the heal you just cast, the same way the `Last heal:` line always did - the previous-heal rule
  keeps running out of combat (a different heal shows its discount, the same spell shows `NO BONUS (same spell)`),
  and a discount also pops the `+N MANA` float. The fight's own numbers (mana delta, `Mana saved:`, `Heals cast:`)
  stay exactly as they were at the last cast, so nothing is counted twice.

## 1.15.15

- The combat window (HUD + timers panel) now stays **10 s** after a fight instead of 30 s (`TIMER_LINGER`): it is
  gone quickly once the fight is over, and the between-pulls last-heal panel takes the spot over. The combat report
  is unchanged - it still stays 60 s.

## 1.15.14

- **Removed the Prayer of Mending column** from the timers panel. The probe from 1.15.13 settled it: in a fight this
  client refuses *every* aura read (the newest call returns nothing, `GetAuraDataByIndex` / `GetAuraDataBySlot` /
  `AuraUtil` all throw "Auras cannot be accessed", `UnitAura` is gone, the `UNIT_AURA` update list carries no
  readable names, `UnitGetTotalAbsorbs` is a secret and `CombatLogGetCurrentEventInfo` is missing), so a bounce
  could only ever be guessed from the cast - a row that sat on the wrong member for the whole fight. The panel is
  now **Renew** and **Shield**, two columns, no shifting, no guessing.
  Prayer of Mending is still tracked as one of your heals (mana, streak, the combat and run reports) - only the
  timer column is gone, together with the code behind it (charge counting, holder tracking, the 3-column layout).
- The shield highlight is unchanged: it holds the 30 s cast timer while the client hides the auras (eaten shields
  cannot be seen in a fight either) and snaps to the real aura the moment combat ends.

## 1.15.13

- Diagnostics for the fight-only problems (Prayer of Mending jumps and the shield highlight when a shield is eaten):
  the log showed that in a fight `C_UnitAuras.GetAuraDataBySpellName` **throws** and the `UNIT_AURA` update list
  carries **no readable names**, so the addon currently has no way to see an aura in a fight.
  With `/sph debug` on, the first failed read now probes every other aura entry point and writes down what each one
  does (`probe party1/Renew err=... byName=ERR(...) byIndex1=... UnitAura=... absorbs=... combatlog=...`), so one
  more log will say whether any of them can answer in a fight (and whether the combat log can).

## 1.15.12

- Fixed the Prayer of Mending row only moving to the new holder **after the fight**: in a fight the client returns a
  secret value for **every** aura query (even for auras that are not there), so 1.15.8's "a non-nil answer means the
  aura is on them" made every party member look like they carried it - the row sat on the last member synced and
  only snapped to the real holder once the auras could be read again after combat.
  - a secret answer no longer means "present" (it means nothing at all);
  - the jump is now read from the **`UNIT_AURA` update list** (`addedAuras` / `removedAuras` / `updatedAuras`),
    which carries the spell names even when the aura data itself is secret: a `Prayer of Mending` add moves the row
    (and the 30 s, and the charge count), a removal clears it;
  - when the client hides even those names, the row stays on the target you cast it on, as it did before.
- `/sph debug` logs what each aura event carried (`Icy aura event: +[Prayer of Mending] ~[] -[]`, or "without
  readable names"), so a log tells us at once whether the client hands those out in a fight.

## 1.15.11

- Fixed the Prayer of Mending countdown reading a couple of seconds **too long**: its length was being "learned"
  from an aura read that can arrive cached (a 30 s heal came out as ~32 s), so every cast/jump started a timer 2 s
  too long. It is now the 30 s the tooltip promises, every time.
- The 30 s is also only restarted when the heal actually **jumps** (a new holder) or when the old timer runs out -
  before, in a fight where the aura carries no time, every refresh put it back to 30 s instead of letting it count
  down.
- `/sph debug` still prints both numbers per member (`md=<aura seconds>/<state>` and `mendLeft=<our timer>`), so if
  the aura the client reports and its own tooltip ever disagree again, the log says which one is off.

## 1.15.10

- The `Last heal:` line on the combat window now shows the **spell's own icon** (22 px, a touch bigger than the
  16 px timer icons), and the text moved right to make room for it. The icon comes from
  `C_Spell.GetSpellTexture` by spell name, then by the ranks from the spell table, so it works even when the client
  only answers for spell IDs.

## 1.15.9

- `/sph` now ends with the addon version (`Steve Priest Helper v1.15.9.`), so it is obvious which build is loaded
  after a `/reload`.

## 1.15.8

- **In a fight the client hands auras out as secret values** (the log shows every read as `secret`): the tracker was
  throwing those away as "unknown", so it lost the one thing that still counts - the aura *is* on that character.
  Now a non-nil answer from `C_UnitAuras` means "it is on them" even when the time/charges cannot be read:
  - **Prayer of Mending** follows the jump in fights again, 30 s refreshed per jump, and the charges are counted off
    (5, 4, 3 ...) when the aura does not give them;
  - the **shield highlight** holds while the aura is really there and drops the moment the aura is gone (a shield
    eaten by damage), instead of trusting the cast timer.
- `/sph debug` now says *why* an aura is unknown (`secret`, `no-time`, `time-0`, `time-odd`, `call`) and prints which
  member holds the mending and its charge count.
- The lingering combat window now also updates its `Last heal:` line with heals cast after the fight (a Lesser Heal
  between pulls used to be ignored there).

## 1.15.7

- Fixed the shield highlight vanishing a few seconds after the cast while the shield was still up: the absorb the
  client reports was being trusted even when it reports **nothing** (always 0). Now a 0 only means "the shield was
  used up" when the client had reported a positive absorb for that shield before; with no word from the client
  (auras hidden and no absorb figure) the cast timer holds the highlight instead.
- More `/sph debug` detail for the Prayer of Mending jumps: every `UNIT_AURA` now logs whether the unit carried it and
  what the timer is after the sync (`aura party2 (Jrizzie): mending yes -> +24.0s`), and every change of a member's
  state (renew / shield / ws / mending + highlight + absorb) is written down instead of being throttled.

## 1.15.6

- Fixed Prayer of Mending not following the jump when the client reports the aura **without a usable expiry**
  (`expirationTime` 0, or a nonsense value): the aura is still there, so it now counts as "on this member" with the
  30 s the tooltip promises after every jump, and the old row drops it as before.
- Heal ranks the spell table does not list (a new rank, or a server-side spell ID) are recognised by the **name the
  client gives the spell**, with its mana cost from `C_Spell.GetSpellPowerCost` - so e.g. a Lesser Heal rank that is
  not in the table still shows as `Last heal: Lesser Heal` and counts as a cheap cast.
- `/sph debug` now logs every cast the addon sees (`cast 401859 (target Tank) -> Prayer of Mending, cost 210`), and
  `not a heal the addon knows` when a spell cannot be placed - so a wrong spell ID shows up straight away.

## 1.15.5

- Back to **one holder** for Prayer of Mending: Forever's tooltip says *"This spell can only be placed on one target
  at a time per caster"*, so 1.15.4's "several at once" was wrong. Seeing the aura on someone clears it from the
  other rows again (and a second cast moves your one Prayer of Mending instead of adding another), while the fast
  jump sync stays so a bounce shows on the right row at once.

## 1.15.4

- Prayer of Mending is no longer assumed to be on one member at a time: the game only limits it **per target** (a
  member can take one every 20 s), so two or more can bounce around the party at once and each holder now shows
  their own charges and countdown. The fast "it jumped" sync stays.

## 1.15.3

- The MENDING column now shows **whenever you have Prayer of Mending**, instead of only while the heal was on
  somebody: the talent check asked the client about the retail spell IDs, and WoW Forever uses its own
  (`401859` / `1240826` / `1240827`), so the check always failed and the column came and went with the aura. The
  ranks of Renew / Power Word: Shield / Prayer of Mending now come from the spell table too, so all three are
  recognised even when the client cannot name a spell.
- Prayer of Mending is tracked as **one member at a time** (it is one heal that jumps): seeing the aura on someone
  clears it from the others, and when it leaves a member the rest of the party is checked right away instead of on
  the next tick, so a fast bounce no longer shows it on the wrong row.

## 1.15.2

- Fixed the `/sph demo` between-pulls panel ("Last heal: ...") staying on screen when the demo was run outside a
  party or a dungeon: the run report now tells the demo when it has gone away, and the demo takes the panel down
  with it (it also stops the 1 s ticker from replacing or hiding the demo's panel mid-demo).

## 1.15.1

- A repeated **cheap** heal (Lesser Heal) no longer shows `NO BONUS (same spell)` in red - it is drawn in blue, the
  same way the "first heal" message is already neutral grey. Repeated expensive heals stay red.

## 1.15.0

- The timers panel and the combat HUD are now **one window**: `Steve Priest Helper` on top, then the live mana
  delta, the last heal, the party timers table, and `Mana saved` / `Heals cast` at the bottom. No second frame to
  drag around - move the window and everything moves with it.
- The window grows downwards by one 18 px row per party member (it is anchored by its top edge now), so the mana
  line, the last-heal line and the bottom line keep their places.
- The whole window now stays **30 s after a fight ends** (with the timers still updating and the numbers frozen at
  the fight's last cast), then fades out; the between-pulls panel waits for it instead of sitting on top of it.
- `/sph demo` shows the merged window the same way.

## 1.14.1

- The combat HUD shows **`Heals cast: N`** next to `Mana saved: N` (bottom right), the same label the HUD already uses
  when Litany of Light is not learned - a running count of the heals cast this fight.

## 1.14.0

- Heals are now classified **expensive** / **cheap**: **Lesser Heal** is the only cheap one, everything else is
  expensive. During a fight the addon counts how many of each were cast and how many went out **paid in full** (no
  Litany of Light discount - first cast of the fight, a repeated spell, or no talent).
- The combat report has a new **CASTS** section with those numbers:
  `CASTS 12` / `Expensive heals 10 (4 paid in full)` / `Cheap heals 2 (1 paid in full)`. The cheap line only shows
  when a cheap heal was cast.
- The report's line pool grew from 12 to 14 rows so the new section always fits.

## 1.13.1

- The timers panel column headers are now the **spell icons** (Renew, Prayer of Mending, Power Word: Shield)
  instead of the `RENEW` / `MENDING` / `SHIELD` text. The icon comes from `C_Spell.GetSpellTexture` when the client
  can give it, otherwise the known icon file.

## 1.13.0

- New **MENDING** column on the priest timers panel for **Prayer of Mending**: the charges left and the seconds
  until it fades (`3x 18s` in blue, gold on the last charge, `-` when nobody carries it). The column only shows when
  you have Prayer of Mending (or when the addon has seen the aura on someone), so the panel stays two columns
  otherwise. The aura drives it: charges and time are read from it whenever the client lets addons read auras, your
  own cast starts it at 5 charges / 30 s, and the row follows the heal as it bounces from member to member.
- `/sph timers` and the `/sph debug` snapshot now print the mending state and charge count too, and `/sph demo`
  shows a mending sample on the tank row.

## 1.12.8

- The combat HUD is now titled `Steve Priest Helper` instead of `LITANY OF LIGHT` (the talent rank stays on the
  right side of the title line).

## 1.12.7

- `/sph demo` now also shows the dungeon between-pulls panel while the combat report (and the dungeon report after
  it) is on screen - the small panel that only names the spell you cast last - so the whole dungeon picture can be
  previewed out of combat.

## 1.12.6

- Removed the record line (`Record: N streak / N mana`) from the combat HUD - the records are still kept and shown
  in the combat and run reports (`NEW RECORD!`) and in `/sph`.

## 1.12.5

- `/sph demo` now shows your own row on the priest timers panel exactly like the live panel draws it - your real
  name, class colour, role icon and portrait - with the sample shield and renew rows under it.

## 1.12.4

- Fixed the row staying highlighted after the shield was **used up by damage**. The bar now means "my shield is
  really on that character": the Weakened Soul aura alone no longer lights the row up once the shield itself is
  gone, and the panel keeps the highlight only while the shield is confirmed (the Power Word: Shield aura, or -
  when the client hides auras in a fight - a positive `UnitGetTotalAbsorbs`). The `SHIELD` column still counts
  Weakened Soul down as before.
- Added `UNIT_ABSORB_AMOUNT_CHANGED` so a shield that eats its last damage drops off the panel at once instead of
  on the next tick.
- The debug snapshot (`/sph debug`, `/sph timers`) now also prints whether the row is highlighted and what the
  client reports for the absorb.

## 1.12.3

- Your own character is now the **top row** of the timers panel, with the rest of the party in the game's own party
  frame order underneath (in a raid you are pulled out of `raid1..N` to the top, the others keep their raid order).

## 1.12.2

- The priest timers panel now lists the party in the **same order as the game's own party frames** (party member 1,
  2, 3, 4, then you at the bottom; in a raid `raid1`..`raid10`) instead of alphabetical order, so you can read it
  side by side with the native frames.

## 1.12.1

- The priest timers panel now only shows **in combat** and for **30 seconds after a fight ends** - it hides itself
  after that and comes back on the next pull, so it stays out of the way while questing or between pulls
  (`/sph demo` still previews it out of combat).

## 1.12.0

- The Weakened Soul panel is now a generic **Priest timers** panel (`Timers.lua` replaces `Shield.lua`): it lists
  **every party member, yourself included**, always in the same alphabetical order, instead of only the members
  you had shielded. Nobody has to be cast on for a row to appear.
- Two columns per member: **RENEW** (seconds left, green, gold in the last 3 s, or `-` when they do not have it) and
  **SHIELD** (seconds until Weakened Soul drops, white/gold, or a green `READY`). The highlights are unchanged: gold
  bar while Weakened Soul is up (orange in the last 3 s), blue while the shield absorb is still on them.
- Renew is tracked the same way as the shield: your own cast starts the 15 s countdown at once (any rank, detected by
  spell name), the real aura corrects it whenever the client lets addons read auras and the real duration is learned
  from it. Refreshing a Renew moves its timer forward.
- A raid lists the first 10 names alphabetically.
- `/sph timers` (aliases `/sph shield`, `/sph ws`) prints the Renew / shield value for every member plus the aura
  state, the last cast and how many debug lines are saved.
- Fixed the Weakened Soul fallback re-arming a timer when the debuff was really gone: the own-timer is now only kept
  when the client actually hides the aura (a boss fight), not when the aura reads as absent.

## 1.11.17

- Fixed the tracker sometimes dropping out after a fight ends and the next one starts: the client can hand
  `IsInGroup` out as a **secret value** in a fight, which the addon read as "not in a group" - so the sync dropped
  every tracked member (panel empty) and `ApplyGate` could switch the whole addon off. New `ns.PartyState()`
  answers `true` / `false` / `nil` (unknown); the tracker only drops members on a plain `false` and `ApplyGate`
  keeps its state when the client will not say. `/sph diag` prints `inParty=unknown` for that case.
- When the group size cannot be read either, the tracker now probes the party / raid unit tokens so the portraits,
  class icons, role icons and click-to-target keep working.

## 1.11.16

- Fixed the Weakened Soul panel vanishing when a fight started: `PLAYER_REGEN_DISABLED` called `StopDemo()`, and
  that always ran `UI.HideAll()` - hiding the HUD, the idle panel and the **shield panel** on every combat start.
  The HUD was re-shown right away, the shield panel only came back on the next tick. `StopDemo()` now only hides
  the windows when a demo is actually running, and `StartCombat()` redraws the shield panel right after showing
  the HUD.
- Found with the `/sph debug` log: it showed the tracker holding rows the whole time (no hide, no drop, no error),
  which pointed at the visual side instead of the state.

## 1.11.15

- The Weakened Soul debug log is now **saved** in the addon's saved variables (`StevePriestHelperDB.shieldLog`,
  last 150 lines, each with a clock stamp): after `/sph debug`, reproducing the bug and a `/reload` (or logging out)
  the lines are in `WTF/Account/<account>/<realm>/<character>/SavedVariables/steve-priest-helper.lua` - nothing to
  copy out of chat. `/sph shield` shows how many lines are kept and `/sph debug` on says so too.

## 1.11.14

- Fixed another way the Weakened Soul panel could empty itself in a fight: the once-a-second sync dropped every
  tracked member whose name it could not find in the group, so if the client hides group data (`UnitName` or
  `GetNumGroupMembers` coming back secret in combat) the panel lost all its rows. Now members are only dropped when
  the group really ends or when the group is readable and the member is gone; a known unit token is also kept
  instead of being wiped.
- `/sph debug` says so when it keeps entries because the group members could not be read.

## 1.11.13

- Reverted the "shield absorb %" feature (1.11.9): the rows show the timer / `READY` again with no blue percentage,
  no `UnitGetTotalAbsorbs` reading and no `UNIT_ABSORB_AMOUNT_CHANGED` handler - the panel kept hiding when a
  shielded member took damage, and the helper is wanted working first. The rest of the tracker (portrait, class,
  role, colour, highlight, click to target, alphabet, debug log) is unchanged.

## 1.11.12

- Debugging for the Weakened Soul tracker: `/sph debug` (alias `/sph shieldlog`) toggles a chat log of every panel
  refresh - the rows, every tracked member with its unit, the aura states the client reports, the timers left and
  the absorb numbers; casts, group drops, the READY grace running out and `HideAll` are always logged while it is
  on.
- If the panel ever has nothing to draw while members are still tracked it now says so in red in chat
  (`[shield] panel had no rows while tracking ...`) even without the toggle.
- `/sph shield` prints the full tracked state as one line (`Shield.Snapshot()`), and `/sph help` lists the new
  command.

## 1.11.11

- Fixed the Weakened Soul panel hiding as soon as a shielded member took damage: when the client reports the aura
  without an expiration time (`expirationTime == 0`, which it does in a fight), the timer was set to "now" and the
  rows vanished. A zero (or absurdly far) expiration is now treated as "the client has no timer for us": the
  addon keeps its own cast timers.
- `Rows()` can no longer drop a member the addon still tracks: while an entry exists its row is drawn (READY once
  the timer is over) and a finished timer always gets its grace stamp, so the row goes away after the usual 15 s.

## 1.11.10

- Fixed the Weakened Soul panel not showing after the last reload: the click buttons were created as **children of
  the panel**, and the game refuses to show or hide a frame that has a secure (protected) child while in combat -
  so the panel could not appear during a fight. The buttons now live on `UIParent` and are only anchored to the
  panel's rows.
- The secure button's own `OnClick` handler is no longer replaced (that disabled the secure targeting; the
  `TargetUnit` fallback now exists only on the plain-button path).
- Creating and placing a click button can no longer stop the panel from drawing: it runs in `pcall` and a failure
  is recorded, so `/sph errors` shows `shield click: ...` instead of the panel vanishing.

## 1.11.9

- Weakened Soul rows now show how much of the shield is left to **absorb**, in blue after the timer
  (`Tank 8s 72%`, `Tank READY 35%`). The first reading of `UnitGetTotalAbsorbs` after the cast is taken as the
  shield's full size, and `UNIT_ABSORB_AMOUNT_CHANGED` updates the percentage every time the shield soaks damage,
  so it moves in real time. When the client hides the absorb number (secret values) the percentage is left out
  and the timer keeps running; `/sph demo` shows `8s 72%` and `READY 35%`.

## 1.11.8

- Every Weakened Soul row is now **clickable to target that character**: an invisible secure target button sits over
  each row (`SecureActionButtonTemplate`, `type1 = "target"`, `unit1 = <party/raid unit>`), so the click also works
  inside a fight, where the game blocks plain addon targeting. The buttons are bound out of combat (attributes are
  locked in combat); a unit first seen mid-fight gets its button as soon as combat ends, and a button the game
  refuses to move is kept hidden so a click can never target the wrong member. Hovering a row shows
  `Target <name>`.

## 1.11.7

- Weakened Soul tracker rows now show the **party role** icon (tank / healer / damage) between the class icon and
  the name, straight from `UnitGroupRolesAssigned` and the game's `groupfinder-icon-role-large-*` atlases; nothing
  is drawn when the game has no role assigned, and the icon follows a role change.

## 1.11.6

- The highlight now stays on `READY` rows while the shield itself is still on that character: Power Word: Shield
  (the absorb, ~30 s) outlasts Weakened Soul (15 s), so the tracker follows both - gold/orange while the debuff
  is up, blue while only the shield is left, plain once both are gone.
- The shield buff is read from the real aura when the client shows auras (a broken shield - all absorb used up -
  clears the highlight at once) and timed from your cast (30 s) in boss fights / PvP; another priest's shield
  gives a row too. `/sph demo` shows a blue `READY` row (Mage) next to the counting `Tank`.

## 1.11.5

- Weakened Soul tracker highlights the row of every character that currently has the debuff: a gold bar behind
  the row, hotter orange in the last 3 seconds; `READY` rows stay plain, so the highlighted rows are exactly the
  ones you cannot shield yet.

## 1.11.4

- Weakened Soul list is always in the same alphabetical order (case-insensitive, by name): rows no longer move
  up when they turn `READY` or when a timer runs out, and a new member slots in at its letter.

## 1.11.3

- Fixed the Weakened Soul timer sometimes not starting when someone was already on the list: the addon used the
  target of the last `UNIT_SPELLCAST_SENT` even when that event did not belong to this cast (instant casts do not
  always send it), so a shield on a second member could be timed on the first one. Only a fresh sent event
  (0.5 s) is used now, otherwise the current target.
- Fixed a member out of range flipping to `READY` right after the shield: the client reports no auras at all for
  a unit out of range, which looked like a dropped debuff. The distance is checked (`UnitInRange`) and the cast
  timer stands; when the client cannot tell the distance, `absent` only counts once the aura was actually seen.
- Errors are no longer silent: event handlers and the ticker run in `pcall`, an error prints
  `error in <event>: ...` once in chat and `/sph errors` lists them (plus the last one saved as `lastError`).
- `/sph shield` now shows the aura state per member (`Tank 8s [present]`) and the last cast the addon saw.

## 1.11.2

- Weakened Soul tracker updates on the cast itself: the row goes from `READY` to the countdown the moment the
  shield lands instead of after the next tick.
- `UNIT_AURA` now syncs just the unit whose auras changed (`Shield.RefreshUnit`), unthrottled, so the debuff
  landing (timer) and dropping (cleanse/dispel -> `READY`) are noticed immediately; the 1 s ticker stays as the
  safety net.
- If the client cannot name the shield spell (another language, a new rank), the addon learns the spell ID from
  the Weakened Soul aura the first time it appears on the cast target; `/sph shield` now also prints the last
  cast (`spell 17 "Power Word: Shield" on Tank - shield`).

## 1.11.1

- Weakened Soul tracker rows now show the character: the unit **portrait** (`SetPortraitTexture`), the **class
  icon** (`UI-Classes-Circles` with `CLASS_ICON_TCOORDS`) and the name in the **class colour**; the timer keeps
  its white / gold / green colours. The demo rows show both too (Tank = warrior, Mage = mage).

## 1.11.0

- Weakened Soul tracker for Power Word: Shield: a small panel right under the combat HUD lists each shielded
  party member with the seconds left on their Weakened Soul debuff, gold in the last 3 s, and turns the row
  green `READY` when the debuff drops (kept 15 s before the row goes away). It follows the HUD when you drag it
  and shows up to 6 rows.
- Timers come from your own Power Word: Shield casts (works in boss fights, where Forever hides aura data) and
  are corrected against the real Weakened Soul aura whenever the client lets addons read auras - which also
  picks up another priest's shield and notices a cleanse/dispel early. `/sph shield` shows the timers and
  whether auras are readable; `/sph demo` previews the panel (Tank counts down, Mage is READY).

## 1.10.7

- The dungeon / raid report now fades out in 0.3 s too (it was 1 s), the same quick fade the combat report
  uses once its minute is up or you click it.

## 1.10.6

- The combat report now fades out in 0.3 s instead of 1 s, both when its minute is up and when you click it (the
  fade-in is unchanged).

## 1.10.5

- Numbers of 1,000 and up are shown shortened with a `k` (and `m` past a million), like the game's own UI:
  `980` stays `980`, `1000` -> `1k`, `1500` -> `1.5k`, `12800` -> `12.8k`, `2300000` -> `2.3m`. Applies to
  the HUD, the combat report (healing done and its instant / cast split, overheal, shield absorb, mana regen,
  mana saved, the footer), the dungeon / raid report and the chat summary lines.

## 1.10.4

- Live combat HUD: the mana % is now coloured **red** while you are below the mana the fight started with and
  **blue** while you are above it (it was plain white with secret mana).
- With secret mana the two readings cannot be compared by an addon, so the colour comes from the change the
  addon can account for so far - Litany of Light refunds + regenerated mana - spell costs, the same estimate
  the report's MANA DELTA column uses; without regen data the % stays white. Potions and other gains outside
  regen are not in it, so the colour can lag the real mana for a moment.
- The plain-number reading (client without secret mana, `/sph demo`) shows the delta itself, now blue when the
  mana went up and red when it went down.

## 1.10.3

- Combat report: new **MANA DELTA** column next to MAX STREAK and MANA SAVED - green when the fight ended with
  more mana than it started with, red when it ended with less. Exact from the before/after readings when the
  client gives plain mana numbers (the demo included); with secret mana it is an estimate marked with `~`:
  Litany of Light refunds + the mana the fight regenerated - the mana spent on spells (spell costs tracked
  through `C_Spell.GetSpellPowerCost`; potions and other gains outside regen are not in it).
- The three columns share the report header (streak left, mana saved middle, mana delta right); the delta
  column hides with them when Litany of Light is not learned.

## 1.10.2

- Fixed the dungeon report showing when you died: releasing your spirit puts the ghost at the graveyard
  (outside the instance), which the addon took as "left the dungeon". While you are a ghost the run now stays
  open, walking back in continues the same run, and the run is only closed once you leave alive.
- A run left behind alive outside the instance (spirit-healer res, then walking off) is closed after 30 s.
- No mana samples are taken while dead.

## 1.10.1

- `/sph demo` now ends with the dungeon report: once the demo's combat report goes away (clicked, or after its
  minute) the run report sample appears. Same sample numbers, talent-aware (no Litany block without the
  talent) and it never touches the records.

## 1.10.0

- Dungeon / raid report: entering an instance starts a run, leaving it ends the run and shows a **DUNGEON
  REPORT** (or RAID REPORT) panel on the right - fights, run time, time in combat, total healing with the
  instant / cast split and overheal, shield absorb, the top heal spell, heals cast, and with Litany of Light the
  best streak, mana saved and discounted heals. Avg mana in fights and during the run are sampled once a second
  (plain numbers), and `Mana start -> end` works with secret mana too.
- Run records saved per character: best run healing (+ the run's name), best run streak, runs finished; the
  report footer shows the best run and a `NEW RECORD!` line; a one-line summary goes to chat at the end.
- New `/sph run` command reopens the last run report.
- The report panels share the line-list renderer; the combat report uses the same code as before.

## 1.9.0

- Fixed the mana delta never showing in a real fight: WoW Forever hands addons the player's mana as a **secret
  value** (showable, never comparable), so `UnitPower` could not be read. New `Mana.lua` reads the mana %
  through `UnitPowerPercent` + `CurveConstants.ScaleTo100`, and the HUD now shows the current mana % next to
  the mana % the fight started at (`84%   MANA from 96%`); the report shows `Mana before combat` /
  `Mana after combat` from the same readings. When the client allows plain numbers (and in `/sph demo`) the
  delta and its green/red colour are shown as before.
- Fixed the mana regen block missing in fights: `GetManaRegen` is secret while in combat, so the rates are now
  read out of combat and kept for the fight.
- New `/sph diag` command: what the client lets the addon read (mana secret or plain, curve reading, regen
  rates, instance state) - for bug reports. Never prints a secret value itself.

## 1.8.0

- Party gate: the addon now only runs for a Priest who is in a **party or raid** (`IsInGroup`). Solo it hides
  its HUD/report and tracks nothing; joining a party turns it on, leaving turns it off (GROUP_JOINED /
  GROUP_LEFT / GROUP_ROSTER_UPDATE).
- `/sph demo` still works solo (it only needs a Priest, out of combat).
- `/sph` says `Off: solo - join a party or raid to track. /sph demo still works.`

## 1.7.1

- `/sph demo` no longer needs Litany of Light: without the talent it previews the heals + mana version (last heal,
  live mana delta, `Heals cast`, and the report without the streak / mana saved columns). With the talent it is
  the same demo as before. Still refused for non-Priests and in combat.

## 1.7.0

- Talent gate refactored: the addon now runs for **any Priest**; Litany of Light only switches the mana saving on.
  Without the talent the addon still shows the last heal, the live mana change in combat, the between-pulls
  panel, mana before/after, the healing breakdown and the mana regen.
- HUD without the talent: `no Litany of Light` in the corner, `Heals cast: N` instead of mana saved, no
  discount text or record line.
- Report without the talent: MAX STREAK / MANA SAVED columns and the record footers are hidden, a
  `Litany of Light not learned` note replaces them; the rest of the report is unchanged.
- Learning / dropping the talent says so in chat and switches the HUD live; dropping it clears the fight's
  streak and mana saved. Demo `/sph demo` still needs the talent.
- Still off for non-Priests.

## 1.6.0

- In-combat HUD: the streak is gone from the live panel (it is still tracked, saved in the records and shown
  on the combat report). In its place the HUD shows the **live mana change since the fight started**
  (`-13%` red, `+4%` green) with the mana % you started at, refreshed on power updates and every second.
- The `+N MANA` pop is unchanged; the mana delta pulses on each discount.

## 1.5.0

- Dungeon / raid: between pulls a small panel sits at the HUD's position (top-aligned, same saved spot) and shows
  the **last heal** cast plus the hint that any different spell gets the bonus. It hides in the open world and
  during combat, updates when you cast out of combat, and drags together with the HUD.
- `ns.InDungeonOrRaid()` helper (`IsInInstance` -> `party` / `raid`).

## 1.4.2

- The combat report stays for a full minute (~60 seconds) before it fades out (click to close sooner).

## 1.4.1

- The combat report now stays twice as long: ~24 seconds before it fades out (click to close sooner).

## 1.4.0

- Report: the `HEALING DONE` line now shows the **instant** and **cast-time** totals next to the total
  (`12,800  (instant 3,100 / cast 9,700)`). The value drops to 12 pt if the numbers get too wide for the
  line.
- Report: moved to the right side of the screen (24 px from the edge, vertically centred) so it no longer sits
  on top of the need/greed loot roll frame.

## 1.3.0

- Report: mana % before combat and after combat, with the difference in green (gained) or red (spent).
- New `/sph regen` command showing the current mana regen rates outside / inside the 5-second rule.

## 1.2.0

- Report: mana regeneration during the fight, split by the 5-second rule (`In 5s rule (casting)` and
  `Outside 5s rule`, each with the seconds spent there), plus a chat line.
- Casts that cost mana now start the 5-second rule (`C_Spell.GetSpellPowerCost`).

## 1.1.0

- Report: healing breakdown from the game's built-in damage meter (`C_DamageMeter`) — total healing, cast-time
  heals, instant heals, shield absorb, and overheal per row when the client reports it.
- New `/sph meter` command for the raw meter numbers; `/sph demo` previews the new report.
- Report lines are a generic list, so the panel grows and shrinks with the blocks that have data.

## 1.0.0

- First release: Litany of Light helper for Holy Priests.
- HUD with last heal, discount result, streak, mana saved and records.
- `+N MANA` pop, streak pulse and colour tiers.
- After-combat report with max streak and mana saved, fading out after ~12 seconds.
- Per-character records (best streak, best mana saved, lifetime mana saved, fights).
- Commands: `/sph`, `/sph demo`, `/sph reset`, `/sph pos`.
