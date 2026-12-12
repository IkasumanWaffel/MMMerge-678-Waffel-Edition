# Summoner regression register

**Version 1.0, accepted Phase 6G regression register.** The evidence weights below apply to the frozen Phase 6E.2 overlay. The isolated final controls and their measured values are in PHASE_6F5.md. “Live” covers the named observed condition. “Automated” covers an executable Lua fixture. “Static” describes verified source behavior. “Partial” identifies the exact portion left outside the live sample.

## Frozen automated regression

All 19 passed before and after the final live controls using the bundled runner and matching installed 32-bit Lua 5.1 DLL. Mock observations are automated evidence. Before · After

| # | Frozen suite | Principal coverage |
| ---: | --- | --- |
| 1 | Phase 6B/Tests/TurnTrace.lua | Native turn trace and player observations |
| 2 | Tests/Phase54B_Summoning.lua | Movement, recovery, identity and load |
| 3 | Tests/Phase54C_Sacrifice.lua | RT resistance, deferred validation, Combat Log |
| 4 | Tests/Phase54D_LegendarySummoning.lua | Legendary tier, UI, saved profile |
| 5 | Tests/Phase54E4_ServantCombatLog.lua | Native attribution, resistance and logging |
| 6 | Tests/Phase54E5_SummonPassives.lua | Six profiles, native ordering, exclusions |
| 7 | Tests/Phase54E6_SummonSpells.lua | Autonomous single-contact spells and saves |
| 8 | Tests/Phase54E_SummoningRanged.lua | Basic bolt ownership, precision, accuracy and friendly protection |
| 9 | Tests/Phase55_SummoningDetails.lua | Native popup layout, detailed metadata and readiness |
| 10 | Tests/Phase56_SummoningQuickSlots.lua | Mixed assignments, slot 0, persistence, presentation and Nature’s Bond |
| 11 | Tests/Phase6C1_SummoningTurnBased.lua | Adapter readiness, Reinforce, Empower, Recall and refusal |
| 12 | Tests/Phase6D1B_SummonLifecycle.lua | Allocation, identity, release and lifecycle fixtures |
| 13 | Tests/Phase6D2_ProductionSummoning.lua | Production summoning, pending work, dismissal and forward routing |
| 14 | Tests/Phase6D3B_ActionCorrelation.lua | Actual dispatch, refill correlation, cancellation and staleness |
| 15 | Tests/Phase6D3C_RecoveryModifier.lua | Native arithmetic, exclusions and exact writes |
| 16 | Tests/Phase6D3E_ProductionInitialization.lua | Startup, ownership, failure and lifecycle |
| 17 | Tests/Phase6D3_RecoveryObservation.lua | Event-only recovery observations |
| 18 | Tests/Phase6E1_TurnBasedSacrifice.lua | Action tickets, geometry, resistance, XP and identity |
| 19 | Tests/Phase6E2_BurningSplash.lua | Settlement boundary, damage, exclusions and attribution |

## Production milestones and historical evidence

| Area | Classification and disposition |
| --- | --- |
| RT Summoner and shared UI | Live accepted through 5.8. Includes six models/schools, visuals, resistances, Nature’s Bond, five quickslots, overlay and detailed RMB descriptions. Prior fire/air/earth Sacrifice on Trees measured 182/113/0. Frozen mocks extend identity and numerical boundaries. 5.8 stabilization |
| Phase 6D.3 recovery | Live automatic startup, standing round initialization, independent player recovery and natural RT expiry. GM Air 70 → 56, GM Earth 70 → 88, Legendary Air 70 → 49, and native Slow and Empower composition were observed across accepted captures. Native ordinary quickspell, fallback and pass preserved. Startup and exact-write edge cases also automated. 6D.3E · 6F.4 |
| Phase 6E.1 Sacrifice | Live learned-GM rules in both modes, resistance/immunity, native TB transaction, hostile XP, source retirement and co-owner preservation. Frozen automation additionally covers unsupported, duplicate, stale and mixed-target paths. 6E.1 |
| Phase 6E.2 Burning Splash | Live production TB boundary, independent secondary damage, guarded native XP and ordinary spell exclusion. Frozen automation covers isolated pending source retirement and replacement. 6E.2 |
| Phase 6F.4 passives | Live six-school matrix and learned/effective mastery, native Reanimate, ordinary allied attacks and XP, two-owner save/load with active Empower, replacement, expiry, Dismiss and transitions. Some finer immunity, cap, status and kind checks retain automation/static evidence as detailed by school. 6F.4 matrix |
| RT nominal 100 → live 213 | Resolved in 6F.4 by source and live samples. MMExtension real-time wrapper uses ×2.1333333333333333 × factor 1.0, with native integer conversion. Recall 50 → 106. Native TB nominal intervals remain separately verified. Recovery finding |
| Localization | English live checked for readiness, named abilities, colored and formatted damage, immunity, passive feedback and boss display names. Translation plumbing is static evidence. Exhaustive translated strings and rendering are unverified. Missing English literals in standalone files do not establish failed localization. 6F.4 localization |

## Sixteen inherited categories

| # | Category | Evidence and final acceptance disposition |
| ---: | --- | --- |
| 1 | Physical projectile miss | **Live** Light actor noncontact and a matched native refill. **Partial** projectile removal with no native contact-entry invocation remains unobserved, distinct from actor noncontact. Accepted with this exact live scope. Fire basic projectile is **inapplicable**. |
| 2 | Canceled attack and unrelated refill | **Live** native windup canceled without dispatch. **Automated** cancellation followed by an unrelated positive refill, including no recovery write. Accepted on automated evidence. |
| 3 | Pursuit | **Live** indoor and outdoor native movement with existing countdown and no new modifier. |
| 4 | Fleeing | **Live** native state transition and movement under controlled HP/AI configuration, with unchanged countdown and a later correctly modified dispatched attack. |
| 5 | Unregistered allied monsters | **Live** ordinary refill and same-model native melee/spell, normal XP and no servant passives in observed samples. **Static and automated** exact negative accuracy path and retirement exclusion. |
| 6 | Native Reanimate | **Live** ordinary spell 89 raises the confirmed corpse, preserves unregistered allied AI, restores after native save/restart, and awards +161 and +478 XP per party member on ordinary allied kills. Spell recovery is **inapplicable** for the no-spell Drone. Its eventual death was not isolated. |
| 7 | Spellbook Sacrifice | **Live** rendered/refused appropriately and executed exactly once after book close with 10 SP, 100 native recovery and 100 adjusted damage in the test. |
| 8 | Extra slots 1–4 Sacrifice | **Live** each binding, save/load, and numeric spell replacement. Native slot 0 has historical and production controls as separately recorded. |
| 9 | Pending native spell | **Partial** genuine pending Heal targeting blocked real input before dispatch. Direct activation into the pending-record guard remains **automated-only**. |
| 10 | Pending native melee | **Partial** native melee completed live. Direct refusal within its pending-list interval remains **automated-only**. |
| 11 | Sacrificed servant treasure and XP | **Live** no source corpse or treasure in 6F.2. In 6F.5, nonlethal explosion consumed the only source with XP unchanged. A subsequent normal lethal player attack awarded +161 to each. |
| 12 | Two Fire attacks in one batch | **Live** both procs settled, with the second skipping a shared victim killed by the first. |
| 13 | Source or target invalidated while Splash pending | **Live** source death/expiry and target movement, allegiance, Charm, Enslave, death, removal and legitimate slot reuse. **Automated-only** distinct retirement and registered source replacement in that narrow pending interval. 6F.5 class-ineligibility cleanup is a separate live lifecycle control. |
| 14 | Splash kills final hostile | **Live** native deaths/XP and normal combat exit and movement. |
| 15 | Outdoor production replay | **Live** RT and TB plus an unmodified native-run proc probability sample. |
| 16 | Native autonomous spell excluded | **Live** Incinerate and same-profile basic controls in 6F.3. 6F.5 additionally observed Incinerate and Lightning Bolt contacts with unchanged Splash serial. |

Sources by category. 6F.1, 1–6 · 6F.2, 7–11 · 6F.3, 12–16 · 6F.4 Reanimate and unregistered allies · 6F.5 fresh trace

## Known limitations and acceptance

A third-party script that rewrites all tracked actor fields identically while bypassing the shared allocator/retirement path can defeat identity comparison. This is a documented compatibility limitation. Town Hall bounties require native player attribution and quest-specific handlers vary. The fresh new-game fixture provides live missing-data initialization but does not establish compatibility with any particular historical pre-Summoner save.

No production defect was reproduced in these final controls. The five narrow automated-only timing checks are accepted on their existing evidence, and projectile removal without contact-entry observation remains a disclosed live gap. Accepting them does not promote them to live passes. There is no demonstrated release blocker in the frozen overlay.
