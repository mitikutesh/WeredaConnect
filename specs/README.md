# 📋 Feature Specifications

## Purpose
This directory contains **detailed specifications** for features, decisions, and architectural changes. It serves as the project's memory for "why we built it this way."

---

## Directory Structure

```
specs/
├── README.md              # This file
├── features/              # Feature specifications
│   └── [feature-name].md
├── decisions/             # Architecture decision records (ADRs)
│   └── [YYYY-MM-DD]-[decision].md
├── migrations/            # Breaking changes and migration guides
│   └── [version]-[change].md
└── templates/             # Templates for new specs
    └── feature-spec.md    # Factory feature spec (front matter + Given/When/Then)
```

---

## Creating a Feature Spec

1. Run `/spec <#issue | TASK id | BACKLOG id>` to draft one, or copy
   `templates/feature-spec.md` to `features/<id>-<slug>.md`
2. Fill in the front matter (roles, platforms, languages, `scope.paths`,
   `risk_tier`) and every section, with at least one `### AC-n` scenario
3. Lint it from the repo root: `bash scripts/factory/check-spec.sh specs/features/<file>.md`
4. Link to it from `TASK.md` when implementing

### Feature Spec Sections
- **Problem**: What user problem does this solve?
- **Scope** and **Non-goals**: what changes, what does not
- **Offline Behavior**: Critical for WeredaConnect
- **Localization**: How is it adapted for Amharic/Oromo?
- **Acceptance scenarios**: Given/When/Then, one per behavior

### Approving a Spec (owner only)

A spec is the AI factory's only input, and only the owner approves it:

1. Set `status: approved`, `approved_by: <your GitHub login>` and
   `approved_at: YYYY-MM-DD` in the front matter
2. Open a PR that changes only `specs/features/` files, from a branch of this
   repository (not a fork)
3. Read the PR's head commit, then add the `spec-approved` label yourself. The
   label approves the head as it is when you add it: the check compares the
   time of your label with the time the head commit was pushed to the branch
   (GitHub's issue events and repository activity), so a push after your
   label needs the label removed and added again. The `factory/risk-tier`
   check fails if anyone else added the label last, if it is not later than
   the push of the head commit, or if the PR changes other files
4. Merge it. The spec is approved once it is on `main`

Editing a spec that is already approved (a wider scope, new scenarios) needs
the same steps: the check treats any change to an approved spec as a new
approval. Renaming a spec keeps its id; it counts as a change too.

`risk_tier` can never be below the tier computed from `scope.paths`
(`.ai/risk-tiers.md`). Agents never change specs on `factory/*` branches: the
check fails on any edit, delete or rename under `specs/features/`.

Older specs in `features/` have no `risk_tier` and are not factory input;
the lint skips them.

---

## Creating an Architecture Decision Record (ADR)

1. Start from the sections below (there is no ADR template file yet)
2. Name it with date: `2026-02-09-use-isar-for-offline-storage.md`
3. Document the decision, context, and consequences
4. Reference it in code comments when relevant

### ADR Sections
- **Status**: Proposed, Accepted, Deprecated, Superseded
- **Context**: What problem are we solving?
- **Decision**: What did we decide?
- **Consequences**: What are the trade-offs?
- **Alternatives Considered**: What else did we evaluate?

---

## Migration Guides

When making breaking changes:
1. Create a migration guide in `migrations/`
2. Document the old behavior, new behavior, and migration steps
3. Include code examples
4. Link from release notes

---

## Best Practices

### Write for Future You
- Assume you'll forget why you made this decision
- Document the context, not just the outcome
- Include links to relevant discussions, issues, or research

### Ethiopian Context
- Always include a section on offline behavior
- Document localization considerations
- Note any cultural adaptations

### Keep It Updated
- Mark specs as "Implemented" when done
- Update ADRs if decisions change (mark old ones as "Superseded")
- Archive outdated specs to `specs/archive/`

---

## Examples

### Good Feature Spec Title
✅ `offline-report-creation.md` - Clear, descriptive

### Bad Feature Spec Title
❌ `feature-1.md` - Not descriptive
❌ `reports.md` - Too vague

### Good ADR Title
✅ `2026-02-09-use-isar-for-offline-storage.md` - Dated, clear

### Bad ADR Title
❌ `database-decision.md` - No date, vague

---

**Last Updated**: 2026-02-09  
**Version**: 1.0.0
