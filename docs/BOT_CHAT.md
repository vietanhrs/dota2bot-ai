# Event dialogue

Bots react to memorable outcomes with friendly team chat. The default language
in this fork is Vietnamese; `!sp en` and `!sp vi` switch the shared language.
The new event catalog falls back to English for `zh`, `ru` and `ja`.

There are **1,200 composed variants per language**: each of 12 categories has
20 authored cores and five compatible follow-up sentences. This is 240 cores
and 60 follow-ups per language, composed on demand rather than storing 1,200
full strings. Hero and item names provide additional context but are not
included in that count.

| Event | Evidence used |
| --- | --- |
| Kill | Player kill counter increases, independent of gold |
| Multi-kill | Multiple kills in a single sample or a chain within 12 seconds |
| Death | Player death counter increases |
| Respawn / buyback | The primary hero changes from dead to alive |
| Assist | Player assist counter increases |
| Rune | An uncontested pickup attempt within 80 units, followed by the rune becoming missing within 3 seconds while the bot remains nearby |
| Item acquired / completed | A newly observed finished item costing at least 1,400 gold, or Blink Dagger, in inventory, backpack or stash |
| Healing an ally | A recognized support spell/item enters cooldown and another ally gains its heal modifier or at least 60 health from an instant heal |
| Buffing an ally | A recognized support spell/item enters cooldown and another ally gains the matching buff |
| Being healed | The same support evidence, with this bot as recipient |
| Being buffed | The same support evidence, with this bot as recipient |
| Reply to thanks | An allied human thanks a bot that helped that human in the last 20 seconds |

Examples:

- `Có Black King Bar rồi nhé. Xem bản đồ đang có cơ hội gì nhé.`
- `Cảm ơn hồi máu nhé, Omniknight. Mình sẽ cố tận dụng cho tốt.`
- `Mình bước hơi quá rồi. Mình nằm thì mọi người đánh chắc nhé.`
- `Thanks for the buff, Ogre Magi. Let's put it to good use.`

After a bot helps you, `ty`, `thanks`, `thank you`, `cam on`, `cảm ơn` or
`cảm ơn bạn` can trigger a short acknowledgement from that bot. Ordinary human
chat keeps its existing reply path. Language commands keep their existing
priority. Event dialogue runs locally and does not require GPT or a network
service.

## Settings

The defaults in `bots/Customize/general.lua` are:

```lua
Customize.Event_Chat = {
    Enable = true,
    Chance = 60,
    BotCooldown = 24,
    TeamCooldown = 7,
    EventCooldown = 45,
    AllChat = false,
}
```

Cooldowns are in seconds. Chance is a percentage per eligible event. To keep
your own settings across script updates, include this table in your existing
`game/Customize/general.lua` override. Overrides without this table use the
same defaults. Set `Enable = false` to disable event dialogue. Set `Chance`
to zero to suppress spontaneous reactions while allowing replies to thanks.

Team chat is the default. Set `AllChat = true` to make event dialogue public;
support dialogue can reveal item timings or team activity if made public.
These friendly reactions are independent of `Allow_Trash_Talk`,
`Trash_Talk_Level` and `Allow_AI_GPT_Response`. The original kill/death taunts
are skipped while event dialogue is enabled, preventing duplicate reactions.
Tactical messages and existing human chat remain separate systems.

Each bot keeps one pending reaction, with a random 0.8–2 second delay and a
9-second expiry. Combat events replace less important pending events. Events
blocked by a bot/category cooldown are dropped. Team cooldowns are coordinated
through allied hero fields; there is no long backlog. The last eight variants
per category/language are avoided. Replies to recent thanks can bypass the
24-second bot cooldown, but still respect the team cooldown and a three-second
minimum since that bot's last event speech.

## Support attribution and limits

Recognized ongoing heals: Warlock's Shadow Word, Treant's Living Armor and
Legion Commander's Press the Attack. Recognized buffs/saves: Ogre Magi's
Bloodlust, Magnus's Empower, Lich's Frost Shield, Invoker's Alacrity, Glimmer
Cape, Abaddon's Aphotic Shield, Dazzle's Shallow Grave and Oracle's False
Promise. Recognized instant heals: Omniknight's Purification, Dazzle's Shadow
Wave, Mekansm and Guardian Greaves. Ability slots are inspected at runtime, so
the same named effects can also be observed on Rubick or Ability Draft heroes.
Both human and bot support casters are eligible.

The observer compares snapshots at half-second intervals. A heal/buff requires
a cooldown transition **and** a matching effect on a different allied hero.
Fresh hero handles, dead/hidden recipients, stale snapshots, fountain healing,
self-casts, passive auras and ambiguous multiple sources are excluded. Instant
heals obscured by incoming damage, effects shorter than a polling interval,
buff refreshes with no gap and spells outside the allowlist may be missed.
Adding a support spell means extending the small `support` table after checking
its current internal ability/modifier names.

The rune API does not expose pickup ownership. Rune attribution is conservative:
another hero within 250 units of the rune before or during the observed attempt
cancels the reaction. It is still an inference from local pickup evidence,
not an engine ownership event. Contested pickups and automatic Wisdom Shrine
rewards are intentionally omitted.

Item messages describe newly acquired completed equipment, including items
delivered after purchase. Courier purchases are observed on delivery. A
lifetime count per item name prevents backpack/stash moves or dropping and
recovering an item from repeating its announcement. This also suppresses
selling and rebuying an identical single item. Basic components, consumables,
neutral slots and immediately consumed upgrades are not announced.

The observer only calls `ActionImmediate_Chat`. It never inserts waits or
changes movement, attack, cast, purchase or mode decisions. Illusions, Tempest
Doubles and secondary Meepo handles cannot speak.

Internal names were checked against the relevant Liquipedia hero pages,
including [Ogre Magi](https://liquipedia.net/dota2/Ogre_Magi),
[Warlock](https://liquipedia.net/dota2/Warlock),
[Dazzle](https://liquipedia.net/dota2/Dazzle),
[Abaddon](https://liquipedia.net/dota2/Abaddon) and
[Oracle](https://liquipedia.net/dota2/Oracle). The local
[Bot API reference](BOT_API_REFERENCE.md) documents the score, modifier,
cooldown, inventory and chat APIs used here.

## Verification

Run `lua tests/chat_events_test.lua` with Lua 5.1. The tests enumerate every
variant in both languages and cover the real event observer, timing,
attribution, configuration, clone filtering, runtime language changes and
extracted production chat/courier callbacks.

In a fresh local lobby:

1. Set `Chance = 100` temporarily to make eligible reactions easy to observe.
2. Get a kill, assist and death; check that one appropriate reaction appears
   and the old gold-based taunts do not also fire.
3. Let a bot collect an uncontested regular rune and finish a major item.
4. Heal/buff a bot with one of the recognized spells, then have a support bot
   help you. Check both giver and recipient reactions across several events.
5. After a support bot helps you, type `cảm ơn` or `thanks`. Check its reply.
6. Switch `!sp en` / `!sp vi`, check team-only delivery and cooldown spacing,
   then restore your preferred chance.

Mocked tests cannot validate engine callback scheduling, handle identity or
actual chat delivery. Those checks still require an in-game match.
