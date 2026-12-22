# AI Stack

MGD's AI Stack plugins

## Installation

```bash
# Add marketplace
claude plugins marketplace add --scope user https://github.com/ducminhgd/aistack
# or
claude plugins marketplace add --scope user ./path/to/local/aistack

# install plugins
claude plugin install mgd-swe@mgd-marketplace
claude plugin install mgd@mgd-marketplace
claude plugin install mgd-product@mgd-marketplace
```

Skills and agents start on their own when your request matches what they do. You can also call them by name:

- **Skill or command**: type `/<plugin>:<name>`, e.g. `/mgd:task-note`.
- **Agent**: ask for it, e.g. "use the `mgd-swe:principal-swe` agent to review this module".

## Start here

| Name | Plugin | What it is for | When to use | How to use |
| --- | --- | --- | --- | --- |
| `perfectionism-swe` (agent) | `mgd-swe` | Writes and refines code, obsessed with correctness and simplicity | You want working code optimized and polished | "Use perfectionism-swe to optimize `parser.go`" |
| `principal-swe` (agent) | `mgd-swe` | Strict, pragmatic engineering that covers every edge case | Correctness matters more than speed; not for prototypes | "Use principal-swe to plan the refund API" |
| `cyber-security-expert` (agent) | `mgd-swe` | Threat modelling, security review, hardening, incident response | Before shipping sensitive changes, or during an incident | "Use cyber-security-expert to review the login flow" |
| `task-note` (skill) | `mgd` | Personal task tracker in Markdown files on your disk | Note tasks, log progress, plan a day, see what happened | "Note a task: renew the SSL cert by Friday", "plan my day", "export my tasks to HTML" |
| `team-implement` (command) | `mgd-swe` | A team of agents that plans, implements, tests and security-scans a task | A task is big enough to split up | `/mgd-swe:team-implement <task or ticket> [--auto \| --configure]` |

## Plugins

### `mgd-swe`: software engineering

| Name | Type | Use it to |
| --- | --- | --- |
| `cto` | Agent | Decide tech strategy, build vs buy, budget and org design |
| `hoe` | Agent | Plan delivery, hiring, team process and engineering metrics |
| `qc-qa-engineer` | Agent | Find where a change breaks, leaks or slows down |
| `cyber-security-trainer` | Agent | Teach security; design exercises and CTF challenges |
| `prd-software` | Skill | Write a PRD for a software project or feature |
| `arch-design` | Skill | Design an architecture, tech stack and diagrams |
| `adr-interview` | Skill | Be interviewed about a decision, then get an ADR |
| `swe-solution` | Skill | Get a solution to a technical problem |
| `swe-implement` | Skill | Turn a task, design or spec into code |
| `swe-caveman` | Skill | Same as `swe-implement`, with short, no-filler replies |
| `swe-team-implement` | Skill | Take a ticket or spec to a merge request with a team of agents, optional TDD, QC and security review, and your approval at each step |
| `swe-code-review` | Skill | Get a structured review of a diff, PR or file |
| `write-ddd` | Skill | Generate a Database Design Document from code or migrations |
| `write-unit-test`, `unit-test-expand` | Command | Cover untested branches and edge cases |
| `commit`, `pr`, `git-update-branch` | Command | Commit, prepare a pull request, rebase on the newest base |
| `optimize-docker` | Command | Improve a Docker image |

### `mgd`: notes and planning

| Name | Type | Use it to |
| --- | --- | --- |
| `context-note` | Skill | Summarize a meeting, conversation or document |
| `second-brain` | Skill | Organize notes in second-brain format (Foam Markdown) |
| `specs-define` | Skill | Write requirements, design and tasks before coding |
| `kpi-builder` | Skill | Define S.M.A.R.T. KPIs for a department, team or person |
| `grill-me` | Command | Have your plan or design questioned until it holds up |

### `mgd-product`: product

| Name | Type | Use it to |
| --- | --- | --- |
| `product-ideation` | Skill | Brainstorm, critique or sharpen a product idea |
| `project-planning` | Skill | Break a project into epics, tasks and a delivery plan |
