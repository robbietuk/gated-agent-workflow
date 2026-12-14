# Skill review: size, duplication and conditional loading

Date: 2026-12-14. Scope: the 12 `/wf-*` skills in `plugin/skills/`. Goal: cut tokens where the literature
says they cost the most, without losing any skill's goal, background or safety rules.

## What the literature says

- **Descriptions load on every turn; bodies only when the skill runs; reference files only when read.**
  Keep the body short and move detail the agent needs only sometimes into `references/`, with a line that
  says *when* to read it ("Read `references/x.md` if ..."), not a bare "see references/".
  ([Anthropic, Skill authoring best practices](https://platform.claude.com/docs/en/agents-and-tools/agent-skills/best-practices);
  [agentskills.io best practices](https://agentskills.io/skill-creation/best-practices.md);
  [Cursor / Grok Build skills docs](https://docs.grok.com/build/agents-window/skills.md))
- **Body budget:** under 500 lines and about 5,000 tokens (agentskills.io spec). References one level deep.
- **Description = what it is + "Use when ..." triggers, third person, max 1,024 characters.** It should
  not summarise the workflow: an agent that reads a step-by-step summary in the description tends to follow
  the summary and skip the body ([obra/superpowers writing-skills](https://tessl.io/registry/skills/github/obra/superpowers/writing-skills)).
- **Focused beats exhaustive:** curated skills raised pass rates by 16.6 points on average, and "focused
  Skills with at most three modules outperform larger or exhaustive bundles"
  ([SkillsBench, arXiv 2602.12670](https://arxiv.org/abs/2602.12670)).
- **Keep the why.** Explaining the purpose behind a rule helps the agent apply it in cases the rule does
  not name (agentskills.io, "Calibrating control"). So the opening paragraph of each skill (its goal and
  background) was left alone.

## Rubric (1 to 5 each)

| Criterion | 5 means |
|---|---|
| Description | What + "Use when" triggers, no workflow summary, short |
| Size | Body well under 5,000 tokens and 500 lines |
| Conditional loading | Detail needed only sometimes lives in `references/` behind a "read when" line |
| Goal and background | The skill says what it is for and why, up front |
| Steps and checks | Numbered steps, a validation loop or gate, defaults rather than menus, a Never list |
| Duplication | Nothing repeated from the always-on rule or other skills beyond short reminders |

Token counts are estimates (characters / 4).

## Before and after

| Skill | Description tokens (every turn) | Body tokens (when run) | Description | Size | Conditional loading | Goal and background | Steps and checks | Duplication | Overall |
|---|---|---|---|---|---|---|---|---|---|
| wf-start | 75 → 67 | 1,734 → 1,114 | 2 → **5** | 4 → **5** | 2 → **4** | 5 | 5 | 4 | 3.7 → **4.7** |
| wf-research | 56 → 51 | 700 → 700 | 3 → **5** | 5 | 5 | 5 | 5 | 4 | 4.5 → **4.8** |
| wf-brainstorm | 70 → 61 | 979 → 979 | 3 → **5** | 5 | 5 | 5 | 5 | 4 | 4.5 → **4.8** |
| wf-plan | 105 → 76 | 1,383 → 1,383 | 2 → **5** | 5 | 4 | 5 | 5 | 4 | 4.2 → **4.7** |
| wf-build | 132 → 61 | 1,664 → 1,664 | 1 → **5** | 4 | 4 | 5 | 5 | 3 | 3.7 → **4.3** |
| wf-debug | 88 → 48 | 1,312 → 1,312 | 3 → **5** | 5 | 5 | 5 | 5 | 4 | 4.5 → **4.8** |
| wf-escalate | 86 → 61 | 805 → 805 | 3 → **5** | 5 | 5 | 4 | 5 | 4 | 4.3 → **4.7** |
| wf-pr | 107 → 52 | 1,708 → 1,708 | 1 → **5** | 4 | 4 | 5 | 4 | 3 | 3.5 → **4.2** |
| wf-retro | 240 → 80 | 5,069 → 3,985 | 1 → **5** | 2 → **4** | 2 → **5** | 5 | 4 | 3 → **4** | 2.8 → **4.5** |
| wf-rule | 130 → 74 | 2,582 → 2,582 | 2 → **5** | 3 | 3 | 5 | 4 | 3 | 3.3 → **3.8** |
| wf-audit | 179 → 83 | 1,913 → 1,913 | 1 → **5** | 4 | 4 | 5 | 5 | 3 | 3.7 → **4.3** |
| wf-update | 95 → 53 | 750 → 750 | 4 → **5** | 5 | 5 | 5 | 5 | 5 | 4.8 → **5.0** |
| **All 12** | **1363 → 767** | **20,599 → 18,895** | | | | | | | **4.0 → 4.6** |

Every agent turn in a repo with the kit now carries about 600 fewer tokens of skill descriptions
(1,363 to 767, -44%). `/wf-retro`, the only skill over the 5,000-token budget, is now at about 4,000.

## What changed

- **All 12 descriptions** rewritten to "what it is - ... Use when ...". The step-by-step summaries are
  gone (each body already has them). Trigger words (`/wf-*`, "keeps making the same mistake", track
  names, `RETRO_AFTER_PR`) are kept.
- **`wf-start`:** the first-run / migration / version-refresh setup (step 0) moved to
  `references/setup.md`. A repo that is already set up no longer loads it on every `/wf-start`.
- **`wf-retro`:** four conditional parts moved to `references/`, each behind a "read when" line in the step
  that needs it: `review-comments.md` (PR on GitHub and `gh` works), `rule-upkeep.md` (RULES shows a rule to
  act on, overlap, a removal or housekeeping), `gate-check.md` (GATE CHECK is `DUE`), `beyond-repo.md`
  (`LESSONS_EXPORT_DIR`, SHARED LESSONS or Bugbot). The body keeps a short summary of each, the "removing a
  rule is hard on purpose" rule and `--rule-retire`, `SCOPE=gate`, and all step numbers, so nothing that
  points at "step 6" or "step 7" breaks.
- **CI:** a new check keeps descriptions at 400 characters or fewer, with "Use when" and no `': '` (which
  breaks the YAML frontmatter), and every `SKILL.md` under 20,000 bytes (about 5,000 tokens).

## Considered and not done

- **Separate sub-skills for the conditional parts** (for example a `wf-gate-check` skill). Each new skill
  adds a description to every turn, and too-narrow skills force several to load for one task
  (agentskills.io, "Design coherent units"). Reference files give the same saving at no per-turn cost, so
  the conditional parts became `references/` files inside the skill that uses them.
- **Removing repeated safety lines** (the Never lists, evidence labels, "medical-device repos: this is a
  verification-toolchain change"). They overlap with the always-on rule, but each is a short reminder at
  the moment it matters; cutting them saves little and risks the behaviour.

## Follow-ups (not in this change)

- `wf-rule` is now the lowest score (3.8): its replay paragraph (step 3.3) is dense. A later pass could
  move the KEEP / WEAK / REFUSE handling into `references/replay.md`.
- `wf-pr` and `wf-build` repeat a few lines of the always-on rule (evidence labels, never push). Worth a
  look if those skills grow again.
