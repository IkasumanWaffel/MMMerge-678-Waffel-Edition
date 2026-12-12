# Summoner master specification

**Version 1.0, accepted Phase 6G production specification.** The shipped gameplay is the frozen Phase 6E.2 implementation. The immutable release candidate is identified in SNAPSHOT_6E2.md. Evidence and native integration are indexed in the [regression register](SUMMONER_REGRESSION_REGISTER.md) and [native inventory](SUMMONER_NATIVE_INTEGRATION.md).

## Eligibility and progression

The virtual Summoning page is available to native Druids and custom classes with the 25-point Summoner kit. Native school restrictions still govern access. Each summon requires the relevant learned magic school. Nature’s Bond is restricted to native Druid class IDs 36 (base), 37 (first promotion), and 38, 40 and 42 (final promotion). The HP and duration factors are 1.00, 1.05 and 1.10 respectively. Custom Summoners have factor 1.00 even if their kit uses the Druid resource Kind.

Native mastery is 1–4. Legendary school mastery is maintained separately per character and checked with MF.IsLegendary. At training it requires learned GM, rank 20, character level 100, second promotion and the existing one-Legendary-skill rule. An eligible Legendary school uses summon tier 5 and retains native mastery 4 for native spells. Spawn rank and native mastery come from the effective school value once the school is learned. Sacrifice separately checks current learned GM, then uses current effective rank and summon tier for its damage term. A school bonus cannot substitute for learned GM.

| School / ability | Model IDs by tier 1–5 | HP / AC / damage-count factors | Speed | Basic recovery factor |
| --- | --- | --- | ---: | --- |
| Fire | 73 / 74 / 75 / 75 / 75 | .80 / .80 / 1.30 | 300 | 1.00 |
| Air | 82 / 83 / 84 / 84 / 84 | .80 / .90 / 1.10 | 320 | .80, Legendary .70 |
| Water | 76 / 77 / 78 / 78 / 78 | 1.00 / 1.00 / 1.00 | 260 | 1.00 |
| Earth | 79 / 80 / 81 / 81 / 81 | 1.60 / 1.50 / .75 | 180 | 1.25 |
| Light | 241 / 242 / 243 / 243 / 243 | 1.15 / 1.10 / .85 | 260 | .95 |
| Dark / Summon Undead | 397 / 398 / 269 / 289 / 566 | 1.10 / 1.00 / 1.15 | 240 | 1.00 |

Elementals progress from Lesser to standard to Greater models. Dark progresses through Skeleton, Skeleton Warrior, Specter, Lich and Doom Knight. Every summon costs 20 / 25 / 35 / 50 / 65 SP by tier and assigns 100 nominal player recovery. Casting and replacing a servant share the same school action and cost.

## Spawn calculations and persistence

Let L be the caster's base level, at least 1, S the effective school rank, and T the internal summon tier. Power P = S × T.

- HP = min(30000, floor(floor((30 + 5L + 2P) × school HP factor) × Nature’s Bond)).
- AC = floor((10 + .6L + .5P) × school AC factor).
- Basic attack = clamp(floor((1 + L/10 + P/12) × school damage factor), 1, 255)d8 + min(255, floor(L/4 + P/6)). The damage type comes from the school.
- Combat Level = min(255, L + floor(P/4)). The native monster Level remains the caster's capped base level. Combat Level enters only eligible monster-to-monster basic accuracy, preserving native rolls and other modifiers.
- Resistance baseline is min(100, 10 + 2S). Own school and Mind are immune. Dark servants also have Body immunity and zero Light resistance. Earth Physical resistance is capped at 150 after its bonus.
- Duration in engine ticks is floor((10 + 2S) × const.Minute × Legendary factor × Nature’s Bond + .5). Legendary factor is 1.20 at tier 5 and 1.00 otherwise. HP rounds down before and after the class factor, then caps. Duration rounds once after both multipliers.

Save data records the owner by roster identity, map, servant instance and spawn statistics, including class stage, tier, Combat Level, baseline resistance and baseline damage. Configured native attack and spell profiles are derived from that saved spawn data. Expiry and Empower timestamps use game time. Load preserves the recorded baseline and live HP. Older records fall back through compatibility handling. Owner rank, promotion and Legendary changes affect current readiness and new summon previews. Existing servants retain their saved profile while their owner remains eligible. Owner loss or class ineligibility, death, expiry, dismissal, replacement and map departure clear the matching record. One servant per owner is supported. Distinct owners are independent. Standard Reanimate and unregistered allies use native behavior.

## Commands

| Ability | SP / nominal recovery | Current rule |
| --- | --- | --- |
| Recall | 0 / 50 | Relocate the owner’s live servant by the native placement path. TB requires a safe servant action state. Standing animations and positive initiative alone allow Recall. Outstanding unsafe movement, work or owned live projectiles can block it. |
| Reinforce | 10 / 100 | Heal max(1, floor(.35 × servant max HP)), capped at missing HP. Full HP refuses. Uses the Heal audiovisual profile at the servant. |
| Empower | 15 / 100 | First promotion required. For five game minutes, add max(1, round(.25 × baseline average basic damage)) to the baseline flat bonus, capped at 255. Basic recovery multiplies by .80. Expiry restores baseline damage and ends the recovery factor. Uses the Bless audiovisual profile. |
| Sacrifice | 10 / 100 | Second promotion and learned GM in the active servant’s school. Raw damage is floor(.5 × current servant HP + 2 × current school power), with a raw minimum of 1. The current rank and tier can differ from the saved spawn tier. The range is 400 plus actor radii, with vertical overlap. No eligible hostiles refuses. An all-immune group still permits consumption and SP expenditure. |
| Dismiss | 0 / 0 | Immediately retire the owned live servant. In TB it uses a settled action ticket with no recovery assignment. |

Sacrifice captures eligible hostiles and verifies identity, life and current hostility before damage. It uses deterministic resistance separately for each target. For normalized resistance R, p = R/(R+30) and the multiplier is 1 − (.5p + .25p² + .125p³ + .0625p⁴). Round the adjusted damage to the nearest integer. Immune targets take zero. The deferred real-time path carries source context after consumption. The TB path requires the production action adapter, retains native player recovery and uses the scoped retirement and damage settlement path. It preserves exact damage and immunity feedback, has no source XP or loot, and excludes weapon procs and Legendary caster leech. Nature’s Bond influences Sacrifice and Reinforce via actual servant HP.

All six summons and five commands support the validated turn-based action flow. Turn-based actions wait for a settled, eligible native player opportunity. Spellbook requests revalidate after it closes. Refusals leave SP and recovery intact. The MMExtension real-time wrapper converts nominal recovery by multiplying by 2.1333333333333333 and the installed recovery factor before native integer conversion. With factor 1.0, nominal 100 reads 213 and nominal 50 reads 106 immediately after assignment. TB uses the nominal delay. The servant recovery modifier matches a basic dispatch to its native refill in TB and composes school and Empower factors in one rounding pass, minimum 1 for a positive interval. Native Slow participates before this adjustment. Native spell and nonoffensive recovery remain native.

## Passive and autonomous profiles

The saved summon tier governs the following values. The 6F.4 matrix is the consolidated reference for attribution and controls.

| School | Passive and values by tier |
| --- | --- |
| Fire | **Burning Splash** 0/10/15/20/25% on a damaging basic hit. Each secondary uses 30% of primary raw damage and its own Fire resistance. Select up to three nearest eligible hostiles within 250 of the impact, with actor slot tie-break. Exclude the primary, revalidate selections without substitutes, and cap actual damage to remaining HP. Settle at the next playable real-time Tick or after the TB native attack list clears. |
| Air | **Swiftness** basic recovery ×.80/.80/.80/.80/.70, with separate movement speed 320. |
| Water | **Chilling Touch** 0/10/15/20/25% on a damaging basic hit against a surviving nonimmune actor failing the native Water status save. Apply native Slow skill 3, power 2 for 0/1/1.5/2/3 game minutes. Refresh without stacking or shortening a stronger existing Slow. |
| Earth | **Stone Resilience** +30/+30/+30/+30/+50 Physical resistance over baseline, capped at 150. |
| Light | **Undead Bane** +10/15/20/25/35% raw basic Light damage against verified Undead. Apply once, before native resistance and immunity. |
| Dark | **Life Drain** 0/5/10/15/20% of actual eligible HP loss, rounded down, capped at the attacking servant’s missing HP. Undead, Elementals, Constructs and unclassified actors are excluded. |

Eligible secondary damage, Sacrifice and autonomous spells are outside the basic passive path. Ordinary player spell passives remain separate. The approved profiles are Fire Incinerate (11, object 1100), Air Lightning Bolt (18, 2060), Water Ice Bolt (26, 3030) and its second spell Acid Burst (29, 3060), Earth Blades (39, 4050), and Dark GM Lich Toxic Cloud (90, 9010). Eligibility is tier and model specific. Selection is 0/10/15/20/25% where enabled. Where Acid Burst is available, Water splits the GM and Legendary budgets: Ice Bolt rolls 12% or 14%, followed on failure by Acid Burst at 9% or 13%, respectively. Rank is floored at 50% of effective rank through GM and 60% at Legendary, clamped to 1–255 under the installed skill storage extension where enabled. Native mastery stays at or below 4. Autonomous spells use no owner SP, follow native recovery and hit on valid contact subject to resistance and immunity. Empower modifies basic attacks. Uncontrolled specials and extra spell profiles remain disabled.

Light and Lich have approved basic projectiles (objects 535 and 540). Legendary Doom Knight keeps its servant-scaled secondary Dark basic projectile (object 540, native selector 1, 20% selection). Basic projectiles still use native hit rolls. Registered Light and Lich primary bolts use ±4 horizontal and ±8 vertical units without party-motion spread when precision is enabled. Doom Knight retains the inherited spread. Party and friendly interception protection, native aiming and collision, and identity validation apply.

## UI, attribution and historical differences

Eleven spellbook abilities remain visible, with shared readiness for color and refusal text, detailed RMB descriptions and disabled-ability inspection. Assignment eligibility is intentionally broader than immediate readiness. The five existing quickslots use stable virtual ability keys per character in Player.Attrs.MMMWE_SummoningQuickSlots. Base slot 0 keeps the ordinary native byte clear while virtually assigned. Native key, Shift-click and Shooter Mode share the virtual activation path. Numeric spells and conventional attack fallback remain in their native domains. The live overlay displays each owner’s actual current servant, HP, AC, damage and time remaining. Combat Log uses localized names and native damage-type colors, caps recorded loss at actual HP lost, and reports applicable passives, immunity and Sacrifice without duplicate ordinary combat events.

Allied kill XP uses installed ExpFromKillByReanimated behavior. Sacrifice uses the existing native player-credit XP calculation for legitimate hostile kills. The consumed servant itself yields no XP or loot. Town Hall bounties require player credit and map quest handlers differ, so servant kills have no universal quest-credit guarantee.

Historically, Phase 6D.3’s ten-ability wording describes the then-implemented set. Phase 6E.1 adds Sacrifice as the eleventh TB ability, including the already validated zero-recovery Dismiss. Phase 5.4E’s spell candidates included options absent from the final active profile, including Implosion and Destroy Undead. Early Burning Splash applied only in real time before Phase 6E.2. Phase 5.7’s “both final branches” describes promotion behavior, while the actual installed class table uses three stage-two IDs. Chilling Touch’s original “living” wording was corrected to “surviving.” Fire has no supported basic projectile. Native Reanimate raises independently of the registered Summoner subsystem.
