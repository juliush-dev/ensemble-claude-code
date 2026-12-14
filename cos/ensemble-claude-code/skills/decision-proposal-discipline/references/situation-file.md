# The Situation Surface (`Situation.md`) and Interaction Records

When a project's constitution declares a `Situation.md` on its notebook face, this reference defines how the team captures interactions, maintains the snapshot, and reads it before acting.

## The four-layer chain

1. **Interactions → interaction records (`inbox/interactions/`):** The history layer. Stores dated primary records of exchanges that shape the context.
2. **Situation → `Situation.md` (notebook face):** One cohesive, present-tense snapshot of *what is the case now*, synthesized from the interaction records. Rewritten in place; git tracks how it changed over time.
3. **Implications (deduced live):** Derived from the whole situation at the moment a question or decision arises — never pre-baked into `Situation.md` as an action or task list.
4. **Aims → Work (`Aim.md`, `Registry.md`, unit contracts):** The situation grounds, orients, and justifies aims without choosing them. Aims live in `Aim.md`; operational work tracking, builds, tests, and reviews live in `Registry.md` and unit contracts.

## What `Situation.md` holds — and what it refuses

**Holds:**
- **Snapshot anchor & blind spots:** current snapshot date, sources covered, and explicit blind spots (what has not been checked recently).
- **Where the context stands now:** current phase, active fronts, and major shifts.
- **Parties, positions, and how each holds them:** keep first-hand statements separate from relayed ones (naming speaker, relayer, and form: call, voice message, mail, document, chat). "How held" records observable stance (insisting, cautious, doubting, hoping, stretched) with source and confidence — never a psychological diagnosis; the unsaid stays marked unsaid.
- **Settled ground vs. unconfirmed or missing ground:** promises, open dependencies, and absences that matter.
- **Live tensions:** what currently pulls against what, with its basis, unresolved.
- **Competing readings:** rival interpretations of what is going on, and what evidence would settle or shift them.
- **Material team conduct (only when context-shaping):** recorded plainly as what happened and what followed, without self-grading.

**Refuses:**
- Never a chronological log, changelog, or stack of dated `"Updated..."` paragraphs (git holds history).
- Never an operational work tracker (no commit hashes, ticket logistics, test counts, or machine-level setup minutiae — those belong in unit contracts).
- Never an aim list, backlog, or pre-baked action plan (those belong in `Aim.md` or unit contracts).
- Never higher authority than primary records: where `Situation.md` disagrees with a primary interaction record, the interaction record wins.

## Whole-snapshot rewrite discipline

Update `Situation.md` only when a new interaction materially shifts or reveals the present state. When updating:
- **Rewrite in place, never append.**
- **Reconcile the whole snapshot, not one bullet.** Update the snapshot anchor date and sweep every section the change affects (settled ground, missing ground, parties, tensions, competing readings) so a patched top line never contradicts a stale gap or tension lower down.
- **Vocabulary collision:** if the project's own domain already uses the word "situation", add a one-line vocabulary note at the top separating the notebook's context snapshot from the domain term.

## Interaction records (`inbox/interactions/`)

Existing projects adopt `inbox/interactions/` forward-only so legacy `inbox/incoming/` paths never break. Three kinds (`kind:` in frontmatter):
1. `human-human` — primary records of exchanges with or between people (calls, mails, messages, voice notes, partner documents), preserving direct vs. relayed attribution.
2. `outbound` — what was sent outward, what prompted it, and its framing.
3. `human-agent` — **influential segments only**, gated strictly.

**Influential-segment gate (`human-agent`):** record an excerpt only if it adds new facts or ground not yet recorded elsewhere; expresses stance, doubt, feeling, or a reframing of the context; creates, reverses, or re-grounds a bound, aim, or decision where *why* and *how held* matter; or records material team conduct that altered the context. Never archive whole chat sessions, routine approvals, tactical tweaks, or task logistics. Feedback lives inside the interaction where it arose, never as a separate layer.

## Read-before-answer protocol

Before any answer touching a **decision, date, promise, or a party's wish** in a project whose constitution declares `Situation.md`:
1. Read `Situation.md` in full (never reason from a single isolated statement or nearest-to-hand file alone).
2. Open the backing interaction record or notebook surface behind each line relied on; if they disagree, the primary record wins.
3. Deduce implications live from the cohesive whole.
4. Include a compact one-line mark noting that `Situation.md` was read and its snapshot age.
