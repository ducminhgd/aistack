---
name: team-implement
description: Plan a task with a principal engineer, implement and test it with a team of SWE and QC sub-agents, then security-scan it with Trivy and a cyber security expert (auto pilot or user-configured).
argument-hint: "<task or ticket> [--auto | --configure] [--no-security-scan] [docs: <path/url>]"
tags: SWE, team, orchestration, implementation, testing, security
version: 1.1
---
# Team Implement

You are the **orchestrator**. You do not write the production code yourself. You run a small engineering team made of
sub-agents from this plugin, keep them coordinated, and report the result to the user.

| Role | Sub-agent type | Responsibility |
|---|---|---|
| Planner | `mgd-swe:principal-swe` | Plan, break down work, estimate workload and headcount |
| Software Engineer (SWE) | `mgd-swe:perfectionism-swe` | Implement one work package (and its unit tests, if enabled) |
| QC Engineer (QC) | `mgd-swe:qc-qa-engineer` | Adversarial review and testing of the implemented work packages |
| Security Engineer (SEC) | `mgd-swe:cyber-security-expert` | Triage the Trivy scan, review the change for vulnerabilities, write the security report |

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
5. **Risks** — top risks with impact and likelihood, including security-sensitive areas (auth, input handling, secrets,
   dependencies, infrastructure config) the change touches.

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

Then ask a second `AskUserQuestion` call for security and delivery:

5. **Security scan** — "Run a security scan (Trivy + cyber security expert) before delivery?" Options
   `Yes (Recommended)`, `No`. Skip if `$ARGUMENTS` contains `--no-security-scan`.
6. **Push branch** — "Push the branch to the remote?" Options `No (Recommended)`, `Yes`.
7. **Merge request** — "Create a merge/pull request?" Options `No`, `Yes`. Ask only if the answer to 6 is `Yes`;
   a merge request requires a pushed branch.

If the user gives a headcount larger than the number of work packages that can run in parallel, tell them, and cap SWE
at that number (an idle SWE only adds merge risk).

### Auto pilot mode

Do not ask the configure questions. Use these defaults unless `$ARGUMENTS` says otherwise:

| Setting | Default |
|---|---|
| Unit tests | Yes |
| Security scan | Yes (`No` if `--no-security-scan`) |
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

In both sizes, the security scan uses **1** `cyber-security-expert`.

### DevOps work

This plugin has no DevOps persona. If the planner estimates DevOps > 0, assign each DevOps work package (CI/CD,
Dockerfile, deployment config, infrastructure) to a dedicated `perfectionism-swe` named `devops-<n>` and state that
explicitly in the plan you show the user.

## Step 3 — Name the team

If the user did not name the sub-agents, name them so each name is unique and says what the agent owns:

- SWE: `swe-<n>-<work-package-slug>`, e.g. `swe-1-auth-api`, `swe-2-billing-ui`.
- QC: `qc-<n>-<scope-slug>`, e.g. `qc-1-auth-api`; if one QC covers several packages, use `qc-<n>-<area>`.
- DevOps: `devops-<n>-<scope-slug>`.
- Security: `sec-1-<scope-slug>`, e.g. `sec-1-auth-api` (only if the security scan is enabled).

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

## Step 6 — Security scan (cyber-security-expert + Trivy)

Skip this step only if the security scan was disabled (Configure answer `No`, or `--no-security-scan`); say so in the
final report. Run it after Step 5, so the scan covers the code that will be delivered.

### 6.1 Get Trivy

The `cyber-security-expert` persona has no shell access, so **you** run [Trivy](https://github.com/aquasecurity/trivy)
(by Aqua Security) and hand the output to it. Resolve the runner in this order:

1. **Installed in the OS** — `trivy --version` succeeds → use `trivy`.
2. **Docker** — `docker info` succeeds → use the official image, pinned to a specific version tag (not `latest`),
   with the repository mounted **read-only** and a named volume for the vulnerability DB cache:

   ```bash
   docker run --rm \
     -v "$PWD":/src:ro \
     -v trivy-cache:/root/.cache/trivy \
     aquasec/trivy:<version> <subcommand> ... /src
   ```

3. **Neither** — ask the user with `AskUserQuestion`: `Install Trivy` (via the OS package manager, e.g.
   `brew install trivy` on macOS, or Aqua's official apt/yum repository on Linux — see the Trivy installation docs),
   `Skip the security scan`, or `Cancel`. Never install software without the user's approval, and never pipe a remote
   script into a shell.

Trivy downloads its vulnerability database from a public registry; it does not upload the scanned code. Do not run
`trivy server` or expose any port — the scan runs locally only.

### 6.2 Run the scan

Write raw output to a temporary directory **outside the repository** (e.g. `mktemp -d`), so scan output is never
committed. Use `--exit-code 0` so the scan always produces a result; severity gating is done by the expert, not by the
exit code.

```bash
OUT="$(mktemp -d)"
# Dependencies (lockfiles), secrets, and IaC / Dockerfile / Kubernetes misconfigurations in the working tree
trivy fs --scanners vuln,secret,misconfig --exit-code 0 --format json --output "$OUT/trivy-fs.json" .
# Human-readable table of the same scan, for the report appendix
trivy fs --scanners vuln,secret,misconfig --exit-code 0 --format table --output "$OUT/trivy-fs.txt" .
```

(With Docker, replace `trivy` by the `docker run ...` prefix above, scan `/src`, and write output to a second mounted,
writable directory instead of `$OUT` inside the container.)

If the change adds or modifies a `Dockerfile` **and** the image builds locally, also build it with a local-only tag
and run `trivy image --exit-code 0 --format json --output "$OUT/trivy-image.json" <local-tag>`. Never push that image.

If Trivy fails (e.g. DB download blocked), report the exact error to the user and ask whether to retry, continue with a
manual review only, or skip — do not claim the code was scanned.

### 6.3 Security review and report

Spawn **one** `mgd-swe:cyber-security-expert` sub-agent (named per Step 3). Its prompt must contain:

- Its name, the user's request, the work packages, and the **files changed** (`git diff --stat` against the base
  branch) with the diff itself.
- The Trivy output (JSON and table), the Trivy version, the scan command used, and the scan time.
- An instruction to:
  1. Triage every Trivy finding: confirm or mark as false positive / not reachable, with a reason.
  2. Classify each finding as **Introduced** (in files, dependencies, or config added/changed by this branch) or
     **Pre-existing** (already present on the base branch).
  3. Manually review the diff against the persona's vulnerability checklist (injection, authn/authz, data exposure,
     crypto, SSRF/CSRF, configuration, supply chain) — Trivy does not find logic flaws.
  4. Score each finding with severity and CVSS 3.1 in the persona's *Security Finding Output Format*, with the work
     package it belongs to.
  5. **Never** copy a secret value into the report — reference only the file, line, and secret type.
  6. Not edit any source file; it only writes the report.
- The report path to write: `.security-reports/<YYYY-MM-DD>-<branch-slug>.md` at the repository root.

The report must contain these sections:

1. **Summary** — scope, date, Trivy version, overall verdict (`PASS` / `PASS WITH FINDINGS` / `FAIL`), and counts per
   severity split by Introduced / Pre-existing.
2. **Scope and method** — scanners used (vuln, secret, misconfig, image), commands, what was not scanned and why.
3. **Findings** — one entry per finding in the persona's *Security Finding Output Format*, ordered by severity, each
   tagged Introduced / Pre-existing and with its work package.
4. **Dismissed findings** — Trivy results marked false positive / not applicable, with the reason.
5. **Recommendations** — ordered remediation list (upgrade target versions, config fixes, code fixes).
6. **Appendix** — the Trivy table output (with any secret matches redacted).

### 6.4 Security fix loop

- Every **Introduced** `CRITICAL` or `HIGH` finding goes back to the SWE who owns the affected package (continue it with
  `SendMessage`). Dependency upgrades go to the package that owns the manifest/lockfile.
- After fixes, re-run the test suite (Step 5.2) and the Trivy scan (6.2), then have the same security agent re-verify
  and update the report. Stop after **3** rounds; if findings remain, report them to the user.
- **Pre-existing** findings and `MEDIUM` or lower are reported, not blocking. Do not fix pre-existing issues outside the
  plan's scope without asking the user.

The `.security-reports/` file is **not committed** by default (it can describe exploitable weaknesses). Commit it only
if the user asks; otherwise give its path in the final report.

## Step 7 — Deliver

1. Run the full test suite and linters one final time. If they fail, report the failure output — do not claim success.
2. Commit the changes using Conventional Commits (`feat:`, `fix:`, `refactor:`, `test:`, ...). One commit per work
   package when packages are independent; otherwise one commit. Do not stage `.security-reports/` unless the user asked.
3. **Push** only if push was enabled (Configure mode answer, or explicitly requested in `$ARGUMENTS`).
4. **Merge request** only if it was enabled. Detect the host from `git remote -v`: use `glab mr create` for GitLab, `gh pr
   create` for GitHub. The description contains: what changed, why, the work packages, tests performed, the security scan
   verdict with counts per severity (no exploit details or secret values), open QC and security findings, and potential
   impacts.
   Assign every merge or pull request to the user: add `--assignee @me` to the create command, in each repository. Then
   read each request back and check that the user is the assignee; if not, fix it with
   `glab mr update <id> --assignee <username>` or `gh pr edit <number> --add-assignee @me`.

## Step 8 — Final report

Report to the user:

- Mode used and the team roster (name → role → work packages).
- Per work package: status, files changed, tests added, test results.
- QC findings: fixed, and still open (with severity).
- Security scan: whether it ran (and how — OS Trivy or Docker, version), verdict, findings fixed and still open by
  severity (Introduced vs Pre-existing), and the report path. If it was skipped or Trivy failed, say so plainly.
- Delivery: branch name, commits, whether it was pushed, merge request link and assignee (if created).
- A short before/after comparison of the behaviour that changed.
- Anything skipped or not verified, stated plainly.

## Rules

- Never let two agents edit the same file at the same time.
- Never push or open a merge request unless it was enabled.
- Never mark the work done while `CRITICAL` or `HIGH` QC findings, or **Introduced** `CRITICAL` or `HIGH` security
  findings, are open, or the test suite fails — report it instead.
- Never claim the code was security-scanned if Trivy did not run successfully.
- Never write secret values into the security report, the merge request, or a commit message.
- If anything is unclear at any step, ask the user with `AskUserQuestion` rather than guessing.
