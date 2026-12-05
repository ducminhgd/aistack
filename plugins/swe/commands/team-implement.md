---
name: team-implement
description: Plan a task with a principal engineer, then implement and test it with a team of SWE and QC sub-agents (auto pilot or user-configured).
argument-hint: "<task or ticket> [--auto | --configure] [docs: <path/url>]"
tags: SWE, team, orchestration, implementation, testing
version: 1.0
---
# Team Implement

You are the **orchestrator**. You do not write the production code yourself. You run a small engineering team made of
sub-agents from this plugin, keep them coordinated, and report the result to the user.

| Role | Sub-agent type | Responsibility |
|---|---|---|
| Planner | `mgd-swe:principal-swe` | Plan, break down work, estimate workload and headcount |
| Software Engineer (SWE) | `mgd-swe:perfectionism-swe` | Implement one work package (and its unit tests, if enabled) |
| QC Engineer (QC) | `mgd-swe:qc-qa-engineer` | Adversarial review and testing of the implemented work packages |

The user's request: $ARGUMENTS

## Context

- Current branch: !`git branch --show-current`
- Git status: !`git status --short`
- Remotes: !`git remote -v`
- Recent commits: !`git log --oneline -5`

---

## Step 1 — Plan (principal-swe)

Spawn **one** `mgd-swe:principal-swe` sub-agent named `planner` (unless the user named it). Give it the user's request,
any requirement/document locations the user mentioned, and the context above. Ask it to read the relevant code and
return a plan containing exactly these sections:

1. **Requirement restated** — in its own words, plus open questions / ambiguities.
2. **Work packages** — a numbered list. For each package: goal, files/modules it owns, dependencies on other packages,
   acceptance criteria, and edge cases to cover.
   - File ownership between packages that can run in parallel **must be disjoint**. If two packages must touch the same
     file, mark them as sequential (one depends on the other).
3. **Workload estimate** — per package and in total, and an overall size: `S` (small task), `M`, `L`, or `XL` (epic).
4. **Headcount estimate** — recommended number of **SWE**, **QC**, and **DevOps**, with a one-line justification each.
5. **Risks** — top risks with impact and likelihood.

If the planner reports blocking ambiguities, ask the user with `AskUserQuestion` before continuing. Do not guess.

## Step 2 — Show the plan and choose the mode

Show the plan to the user (work packages, size, headcount, risks). Then decide the mode:

- If `$ARGUMENTS` contains `--auto` → **Auto pilot mode**.
- If `$ARGUMENTS` contains `--configure` → **Configure mode**.
- Otherwise, ask with `AskUserQuestion`: *"How should the team run?"* — options `Auto pilot` (use the planner's
  headcount and safe defaults) and `Configure` (choose the team and delivery options).

### Configure mode

Ask in **one** `AskUserQuestion` call (max 4 questions), skipping any question the user already answered in
`$ARGUMENTS`:

1. **SWE headcount** — "How many SWE agents?" Options: the planner's recommendation (mark it `(Recommended)`) plus
   nearby values, e.g. `1`, `2`, `3`.
2. **QC headcount** — "How many QC agents?" Same pattern.
3. **Requirements / documents** — "Where are the requirements or documents?" Ask **only** if the user did not mention
   them. Options such as `Only the task description`, `A file in this repo`, `A URL / ticket`; the user types the actual
   location via "Other".
4. **Unit tests** — "Should the SWE agents implement unit tests?" Options `Yes (Recommended)`, `No`.

Then ask a second `AskUserQuestion` call for delivery:

5. **Push branch** — "Push the branch to the remote?" Options `No (Recommended)`, `Yes`.
6. **Merge request** — "Create a merge/pull request?" Options `No`, `Yes`. Ask only if the answer to 5 is `Yes`;
   a merge request requires a pushed branch.

If the user gives a headcount larger than the number of work packages that can run in parallel, tell them, and cap SWE
at that number (an idle SWE only adds merge risk).

### Auto pilot mode

Do not ask the configure questions. Use these defaults unless `$ARGUMENTS` says otherwise:

| Setting | Default |
|---|---|
| Unit tests | Yes |
| Push branch | No |
| Merge request | No |
| Requirements | The task description and whatever the user referenced |

Choose the team from the planner's size estimate:

- **Small task / low workload (`S`, or `M` with a single work package)** → spawn **1** `perfectionism-swe` to implement
  and **1** `qc-qa-engineer` to test.
- **Big epic (`L`, `XL`, or several independent work packages)** → spawn **multiple** `perfectionism-swe` and
  **multiple** `qc-qa-engineer`:
  - SWE count = the planner's SWE estimate, capped at the number of work packages that can run in parallel, and capped
    at **4**.
  - QC count = the planner's QC estimate, capped at the SWE count (default: one QC per two SWE, rounded up).

### DevOps work

This plugin has no DevOps persona. If the planner estimates DevOps > 0, assign each DevOps work package (CI/CD,
Dockerfile, deployment config, infrastructure) to a dedicated `perfectionism-swe` named `devops-<n>` and state that
explicitly in the plan you show the user.

## Step 3 — Name the team

If the user did not name the sub-agents, name them so each name is unique and says what the agent owns:

- SWE: `swe-<n>-<work-package-slug>`, e.g. `swe-1-auth-api`, `swe-2-billing-ui`.
- QC: `qc-<n>-<scope-slug>`, e.g. `qc-1-auth-api`; if one QC covers several packages, use `qc-<n>-<area>`.
- DevOps: `devops-<n>-<scope-slug>`.

Show the final roster (name → role → work packages) before spawning anyone.

## Step 4 — Implement (perfectionism-swe)

1. If the current branch is the default branch (`main` / `master`), create a feature branch first
   (`feature/<short-slug>`).
2. Spawn the SWE agents. Packages with no unmet dependency run **in parallel** (send all their `Agent` calls in one
   message); dependent packages start only after their prerequisites finish.
3. Each SWE prompt must contain:
   - Its name, its work package (goal, acceptance criteria, edge cases), and the requirement/document locations.
   - The files it **owns**, and an explicit instruction **not to edit files owned by other packages**. If it needs a
     change outside its ownership, it must stop and report back instead.
   - Whether to implement unit tests (and to run them, plus the existing test suite, before reporting).
   - An instruction **not** to commit, push, or open a merge request — the orchestrator does that.
   - The expected report: files changed, tests added and their results, edge cases covered, anything left open.
4. If a SWE reports a cross-ownership need or a blocker, resolve it (re-sequence, reassign, or ask the user) before
   continuing.

## Step 5 — Test (qc-qa-engineer)

1. Spawn the QC agents once the packages they cover are implemented. Each QC prompt must contain:
   - Its name, the work packages it covers, their acceptance criteria and edge cases, and the files changed.
   - The test results reported by the SWE agents.
   - The expected output: findings in the QC persona's format with severity (`CRITICAL` / `HIGH` / `MEDIUM` / `LOW` /
     `INFORMATIONAL`), each with reproduction steps and the work package it belongs to.
2. The QC persona has no shell access. Run the project's test suite (and linters, if configured) yourself and pass the
   output to the QC agents; do not ask them to run commands.
3. **Fix loop:** send every `CRITICAL` and `HIGH` finding back to the SWE who owns that package (continue the same agent
   with `SendMessage` so it keeps its context), then have the QC re-verify. Stop after **3** rounds; if findings remain,
   stop and report them to the user instead of looping further. `MEDIUM` and lower are reported, not blocking.

## Step 6 — Deliver

1. Run the full test suite and linters one final time. If they fail, report the failure output — do not claim success.
2. Commit the changes using Conventional Commits (`feat:`, `fix:`, `refactor:`, `test:`, ...). One commit per work
   package when packages are independent; otherwise one commit.
3. **Push** only if push was enabled (Configure mode answer, or explicitly requested in `$ARGUMENTS`).
4. **Merge request** only if it was enabled. Detect the host from `git remote -v`: use `glab mr create` for GitLab, `gh pr
   create` for GitHub. The description contains: what changed, why, the work packages, tests performed, open QC findings,
   and potential impacts.

## Step 7 — Final report

Report to the user:

- Mode used and the team roster (name → role → work packages).
- Per work package: status, files changed, tests added, test results.
- QC findings: fixed, and still open (with severity).
- Delivery: branch name, commits, whether it was pushed, merge request link (if created).
- A short before/after comparison of the behaviour that changed.
- Anything skipped or not verified, stated plainly.

## Rules

- Never let two agents edit the same file at the same time.
- Never push or open a merge request unless it was enabled.
- Never mark the work done while `CRITICAL` or `HIGH` findings are open or the test suite fails — report it instead.
- If anything is unclear at any step, ask the user with `AskUserQuestion` rather than guessing.
