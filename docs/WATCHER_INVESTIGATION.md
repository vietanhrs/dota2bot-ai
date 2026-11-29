# Vision Watcher investigation

Investigated on 2026-11-29 at repository commit `cb814c6`.
Scope: the small vision Watchers, as confirmed by the reporter.

## Finding

At the inspected commit, the scripts had no explicit vision Watcher interaction implementation. The
existing `WatchTower` names refer to Outposts. Separately, the idle recovery
function can detect a stalled bot without issuing a recovery order.

These are confirmed code gaps. They do **not** establish which order takes the
reported bots to a Watcher, or prove a new engine regression. That part requires
an in-game capture of the bot's mode, action, target, and nearby objective.
Gameplay code was left unchanged during the original investigation. The
follow-up implementation below adds bounded interactions; it does not establish
which order caused the originally reported stall.

## Current behavior after the in-game failure report

The first implementation (`4765b5f`) was tested in a real game by the reporter:
bots still failed to capture Watchers and wasted time. The game installation's
`vscripts/bots` symlink was checked and points to this checkout.

A local reproduction demonstrated a timeout hole: keeping `ability_lamp_use`
flagged as channeling retained desire 0.7 even after 100 seconds. Mode cleanup
also refused to stop that order. The original 45-second cooldown was per bot/unit
handle, allowing repeated failed attempts across the team. This revision
addresses those paths; it has not yet been tested in another live match.

`bots/FunLib/aba_watcher.lua` now handles Watchers through the existing
`mode_outpost_generic.lua`, before the Outpost tier-2 prerequisite:

- Require an exposed, castable `ability_lamp_use` with a positive usable range.
  A missing handle produces no approach, attack, or capture order.
- Only test an unverified interaction on an already-in-range Watcher. Approaches
  within 600 units become eligible only after a bot has observed both a channel
  and the expected Watcher state change in this match.
- Capture Watchers with `modifier_lamp_ready`. Skip disabled Watchers and active
  Watchers with unobservable ownership. An active Watcher is eligible for
  disabling only when the API explicitly reports the opposing team as its owner.
- Resolve the ability at action time and use its current cast range. Issue one
  ability order. The unverified attack-order fallback has been removed.
- A cast that has not started a recognizable channel is abandoned after
  1.5 seconds. Watcher interactions, including reported channel/casting/using
  states, have a hard three-second limit. Verified approaches have a four-second
  limit. Timers start when the mode acts, not while evaluating desire.
- After a failure, disable automatic Watcher capture for the team for the rest
  of the match. Share that result so other bots, new controller instances, and
  fresh Watcher handles do not restart the retry loop.
- The shared idle check runs `RecoverStalledInteraction` even if the objective
  mode has ended. This can stop a Watcher cast started outside this controller.
  Identified long hero/item channels, such as Black Hole and TP, are preserved.
- Yield to combat and important objectives, and recheck allied claims before
  issuing an order to avoid simultaneous duplicate attempts.

Run the regression checks with:

```sh
lua tests/watcher_interaction_test.lua
```

All 21 revised checks passed under Lua 5.1.5. They record orders with a mocked
engine and include the actual objective-mode entry point and shared idle-check
function. They cover rejected orders, stuck channels, mode changes, cross-bot
failure propagation, fresh handles, confirmed captures, and unrelated spell
preservation. The 100-second reproduction now returns desire 0 and issues a stop
order. Lua syntax checks also apply to the modified gameplay files.
No TypeScript-generated Lua was changed.

A fresh in-game custom lobby remains necessary to validate this revision. The
code does not assume that an exposed hidden ability is usable by bots, and does
not claim to repair an unavailable engine interaction. It stops further
automatic attempts after a failure and bounds the busy-state hang.

## Project orientation

Read `ARCHITECTURE.md`, `PATCH_UPDATE_GUIDE.md`, and the relevant sections of
`BOT_API_REFERENCE.md` before tracing the behavior.

| Area | Entry points and responsibility |
| --- | --- |
| Initialization and summons | `bots/bot_generic.lua` loads a hero's `BotLib` module and delegates minion control. |
| Behavior selection | `bots/mode_*_generic.lua` provide mode desires and actions. The highest selected desire determines the active behavior. |
| Hero spells and item use | `bots/BotLib/hero_*.lua` and `bots/ability_item_usage_generic.lua`. |
| Shared decisions | `bots/FunLib/jmz_func.lua` aggregates utilities, action guards, targeting, and idle recovery. |
| Special units | `bots/FunLib/aba_special_units.lua`, called by team roam, handles attacks on wards and summons. It has no Watcher interaction branch. |
| Map helpers | `typescript/bots/FunLib/aba_site.ts` generates `bots/FunLib/aba_site.lua`. Both must stay synchronized for future changes. |
| Enhanced difficulty | `bots/Buff/` and `bots/FretBots/` handle bonuses and neutral items; they are not a separate Watcher controller. |

## Patch verification

The repository's documented baseline is **7.41a**. Valve's
[patch list](https://www.dota2.com/datafeed/patchnoteslist?language=english)
returned **7.42a** as the latest entry when checked.

Fetched and searched the notes for 7.41, 7.41b–f, 7.42, and 7.42a for Watchers,
Outposts, capture changes, and bot scripting changes. The relevant entries were:

- **7.41:** the safe lane Watcher near the Tormentor was repositioned between
  stairs leading to the Tormentor and Twin Gate.
- **7.42:** Outposts can be captured while silenced.
- **7.42a:** no matching Watcher interaction change.

Sources: [7.41 data](https://www.dota2.com/datafeed/patchnotes?version=7.41&language=english),
[7.42 data](https://www.dota2.com/datafeed/patchnotes?version=7.42&language=english),
[7.42a data](https://www.dota2.com/datafeed/patchnotes?version=7.42a&language=english).
This was a focused objective investigation, not a full patch compatibility audit.
The notes do not establish that the reported stall was introduced in 7.42a.

## Evidence in the scripts and game data

### 1. Watchers use a different interaction ability

Current extracted [game ability definitions](https://raw.githubusercontent.com/dotabuff/d2vpkr/master/dota/scripts/npc/npc_abilities.txt)
define the following distinct abilities:

| Objective | Ability | Base range | Channel information |
| --- | --- | --- | --- |
| Vision Watcher | `ability_lamp_use` | 200 | `AbilityChannelTime = 1.0` |
| Outpost | `ability_capture` | 300 | `base_capture_time = 6.0` |

The Watcher ability is hidden, targets units on either team, and explicitly
allows invulnerable targets. Ordinary combat target filters are therefore not
suitable for discovering all valid Watcher interactions. Ability values should
be read from the game when implementing support, rather than copied as constants.

A repository-wide search found **no** lookup or cast of `ability_lamp_use`, and
no discovery logic for the `npc_dota_lantern` entity class described in the
[game's entity definitions](https://raw.githubusercontent.com/SteamTracking/GameTracking-Dota2/master/game/dota/dota.fgd).
The actual bot-visible unit name and availability of a usable ability handle
still need runtime verification; an entity class is not proof of what
`GetUnitName()` returns through the Bot API.

Direct Liquipedia access returned 403. During implementation its indexed
[Watcher page](https://liquipedia.net/dota2/Watcher) and
[Russian Watcher page](https://liquipedia.net/dota2gameru/%D0%A1%D0%BC%D0%BE%D1%82%D1%80%D0%B8%D1%82%D0%B5%D0%BB%D1%8C)
were used to cross-check the unit/ability names and ready/on/off modifier names.
Current ranges and channel timing were checked against the extracted game data;
older wiki pages still show obsolete numerical values.

### 2. Existing WatchTower helpers only discover Outposts

`typescript/bots/FunLib/aba_site.ts:97` builds `nWatchTowerList` by matching only:

```text
#DOTA_OutpostName_North
#DOTA_OutpostName_South
```

`GetNearestWatchTower()` and `GetAllWatchTower()` return those Outposts.
`jmz_func.lua` also uses this list when evaluating teleport destinations.
Replacing these entries with vision Watchers would break that meaning.

`bots/mode_outpost_generic.lua:61` discovers the same Outpost names. Its capture
path uses `ability_capture`, or falls back to an attack order. Consequently,
this mode's capture logic does not implement vision Watcher interaction.
Its 300-unit distance and enemy tier-2 prerequisite should not be copied into
Watcher support.

### 3. Idle detection can leave a failed action running

`bots/FunLib/jmz_func.lua:6510` implements `J.CheckBotIdleState()`.
After at least three seconds with no more than 100 units of movement, and while
neither attacking nor casting/channeling, it recognizes an idle bot. However,
it clears orders and queues lane movement only when:

```lua
bot:GetCurrentActionType() == BOT_ACTION_TYPE_IDLE
or botMode == BOT_MODE_ITEM
or botMode == BOT_MODE_FARM
```

For other mode/action combinations it prints an unknown-idle message and
returns `true` without issuing any recovery order. Physical stillness need not
correspond to `BOT_ACTION_TYPE_IDLE`: an ineffective movement or ability order
can leave a bot stationary with another action type.

Additionally, the early `return true` skips updating the sample location/time.
The caller in `mode_team_roam_generic.lua:96` reevaluates immediately whenever
the previous result was true. Persistent stalls can therefore repeatedly enter
the same branch, rather than take fresh three-second samples.

This explains how some stalls can persist, but it is not evidence that the
reported Watcher stall uses a particular mode or action type.

## Local verification

Ran a temporary Lua harness against the actual extracted `CheckBotIdleState`
function with mocked bot state and action recording. All four assertions passed:

| Scenario | Observed result |
| --- | --- |
| Stationary Outpost mode, non-IDLE action, no casting/attack | Idle detected; zero recovery orders. |
| Stationary Rune mode, non-IDLE action, no casting/attack | Idle detected; zero recovery orders. |
| Actual channeling | Excluded from idle recovery. |
| Stationary `BOT_ACTION_TYPE_IDLE` | Orders cleared; lane attack-move queued. |

The mode names above are synthetic test cases, not observations from the
reported match. The harness ran under local Lua 5.5; it verifies this branch's
control flow, not Dota's Lua runtime or engine interaction. No in-game test was
available in this investigation.

## Runtime evidence needed to finish the causal diagnosis

In a locally hosted custom lobby running these scripts, capture one affected
bot before changing its orders. Confirm its `.OHA` name and record:

1. Hero, game time, position, active mode and desire, current action type, queued
   action types, `GetTarget()` and `GetAttackTarget()` names.
2. Casting, using-ability, channeling, stun, and attack state. Preserve a real
   channel rather than classifying every stationary bot as stuck.
3. Whether `bot:GetAbilityByName('ability_lamp_use')` returns a handle. If it
   does, record its name, level, cast range, hidden state, and castability.
4. Nearby entries from `GetUnitList(UNIT_LIST_ALL)`, including name, team,
   visibility, invulnerability, and modifiers. Do not prefilter out
   invulnerable buildings. Determine whether the Watcher is exposed at all.
5. The bot's movement destination if it is pursuing Wisdom or Tormentor logic;
   proximity to a Watcher alone does not establish that it is the target.

Then, in a controlled test, verify whether an exposed Watcher and ability handle
accept a single `Action_UseAbilityOnEntity` order. Also verify the engine's attack
order interaction separately. Extracted ability data does not prove either Bot
API route works, and a nil handle does not alone establish an engine bug.

## Original fix direction

- If the Bot API exposes a working interaction, implement a separate,
  opportunistic Watcher controller with runtime discovery, ownership/disabled
  state checks, and the correct ability/range. Avoid combat target filters and
  preserve actual channels.
- Bound approach and interaction attempts. Release desire and temporarily skip
  an objective when commands fail, so it cannot monopolize a bot indefinitely.
- If the interaction is unavailable through the Bot API, skip the objective
  rather than repeatedly walking to it. Do not emulate server-only addon APIs
  inside ordinary bot scripts.
- Repair idle sampling and recovery for the demonstrated failing mode/action
  combination after obtaining the runtime trace. Avoid a blanket rule that
  interrupts legitimate stationary behaviors, such as Wisdom collection.

Changing Outpost capture alone would not add vision Watcher support. The
follow-up above provides the separate controller and bounded attempts; the
in-game trace and runtime verification remain outstanding.
