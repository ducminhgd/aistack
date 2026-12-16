---
name: task-note
description: >
  Personal, persistent task tracker kept as Markdown files with YAML front-matter on the local disk. Use this skill
  whenever the user wants to note down, add, log, track, update, close, find or review their own tasks, to-dos, epics or
  sub-tasks across sessions, even if they never say "task-note": e.g. "note a task: renew the SSL cert by Friday", "add
  a todo for the checkout project", "mark the login bug as done", "bump the migration epic to critical", "log progress
  on X", "get back to X on Thursday", "what's still in progress?", "what's on my plate today?", "what's due this week?",
  "what happened yesterday?", "give me my daily brief", "plan my day", "make a plan for tomorrow",
  or "export my tasks to HTML / Excel / an artifact".
  Also runs the first-time setup (storage folder, priorities, types, statuses). Not for summarizing meetings or
  documents (use context-note) and not for Claude's own in-session plan or todo list.
version: 1.4
metadata:
  effort: medium
  tags:
    - productivity
    - planner
    - note
    - note taker
tools:
  - Read
  - Grep
  - Glob
  - Edit
  - Write
  - Bash
  - AskUserQuestion
  - Skill
---

# Task note

Keep the user's tasks as plain Markdown files they own and can read, grep and version without Claude. Every change is a
small file edit, so the store stays useful even when edited by hand.

Be quick. Noting a task should feel like jotting it on paper: infer what you can from the message, fill the rest with
defaults, write the file, and confirm in one or two lines. Ask only when you genuinely cannot proceed, such as when an
update could match more than one task.

## 1. Load settings (every time)

Settings live at a fixed path under the user's home folder, so they can always be found, even when the user keeps their
notes somewhere else. `memory_dir` inside it says where the notes are (call it `MEMORY_DIR`). Resolve the home folder
for the operating system you are on, and write the full resolved path into `memory_dir` (never a literal `~` or `$HOME`,
which some tools don't expand):

| OS            | Home folder                            | Settings file                                    |
| ------------- | -------------------------------------- | ------------------------------------------------ |
| macOS / Linux | `$HOME` (e.g. `/Users/me`, `/home/me`) | `$HOME/.claude/task-notes/settings.json`         |
| Windows       | `%USERPROFILE%` (e.g. `C:\Users\me`)   | `%USERPROFILE%\.claude\task-notes\settings.json` |

- If the file exists, read it and go on to the user's request.
- If it does not, run the setup (section 2) first, then carry on with the request that triggered it. Don't make the user
  repeat themselves.

## 2. First-time setup

Ask everything in **one** AskUserQuestion call (it takes up to four questions), and make the defaults the first,
recommended option so a user who just wants to start can accept them all in one go:

1. **Storage folder**: default `.claude/task-notes/` in the home folder (see the table above).
2. **Priorities**, lowest to highest: default `Low, Medium, High, Critical`, with `Medium` as the default priority.
3. **Types**, one name for each of the three levels: default `Epic, Task, Sub-task`, with `Task` as the default type.
4. **Statuses**, in workflow order: default `To do, In progress, Done, Cancelled`, with `To do` as the default status.

Users choose "Other" to type a custom list. Then write `settings.json`:

```json
{
  "version": 1,
  "memory_dir": "/Users/me/.claude/task-notes",
  "priorities": [
    { "name": "Low", "color": { "light": "#64748b", "dark": "#94a3b8" } },
    { "name": "Medium", "color": { "light": "#2563eb", "dark": "#60a5fa" } },
    { "name": "High", "color": { "light": "#d97706", "dark": "#fbbf24" } },
    { "name": "Critical", "color": { "light": "#dc2626", "dark": "#f87171" } }
  ],
  "default_priority": "Medium",
  "types": [
    { "name": "Epic", "level": 1, "storage": "directory" },
    { "name": "Task", "level": 2, "storage": "file" },
    { "name": "Sub-task", "level": 3, "storage": "inline" }
  ],
  "default_type": "Task",
  "statuses": [
    { "name": "To do", "closed": false, "color": { "light": "#64748b", "dark": "#94a3b8" } },
    { "name": "In progress", "closed": false, "color": { "light": "#2563eb", "dark": "#60a5fa" } },
    { "name": "Done", "closed": true, "color": { "light": "#16a34a", "dark": "#4ade80" } },
    { "name": "Cancelled", "closed": true, "color": { "light": "#9ca3af", "dark": "#6b7280" } }
  ],
  "default_status": "To do"
}
```

On Windows, `memory_dir` is a path such as `C:\\Users\\me\\.claude\\task-notes` (backslashes escaped in JSON).

Notes on custom values:

- **Colors.** Give every priority and status a light-theme and a dark-theme color when it is defined, so exports look
  right in both themes without a second pass. Keep them readable as text on white (light) and on near-black (dark), and
  make the priority scale feel like it escalates.
- **Type levels.** There are always exactly three levels, and each level has a fixed storage: level 1 is a `directory`
  (default name Epic), level 2 is a `file` (Task), level 3 is `inline` in its parent's file (Sub-task). The user may
  rename the levels ("Initiative, Story, Step"), but not add or remove one: the folder layout below depends on it. If
  they offer a different number of types, explain this and ask which name goes on each level.
- **Closed statuses.** Mark the statuses that mean the work is over (Done, Cancelled, Won't do) as `closed: true`;
  listings hide them unless asked. Done and Cancelled are both closed, but keep them apart in reports: cancelled work
  was not delivered.

The user can change settings later ("add a Blocked status", "rename High to Urgent"). Update `settings.json`, and when a
value is renamed, update the task files that use it too (find them with Grep), otherwise those tasks fall out of filters
and exports.

## 3. Where things are stored

```
MEMORY_DIR/
├── settings.json                      # only when MEMORY_DIR is the default folder
├── _daily/                            # one file per day: its plan and its summary (section 7)
│   └── 2026-12-12.md
├── default/                           # tasks with no project
│   └── 2026-12-13-renew-ssl-cert.md
└── checkout/                          # one folder per project (slug of its name)
    ├── 2026-12-10-fix-login-timeout.md          # a Task with no epic
    └── 2026-12-01-payment-migration/            # an Epic is a directory...
        ├── _epic.md                             # ...holding its own note
        └── 2026-12-02-move-refunds-api.md       # Tasks of the epic
```

- **IDs.** A task's ID is its file name without `.md`: the creation date plus a short kebab-case slug of the title (an
  epic's ID is its directory name). If the name is taken, add `-2`. IDs never change, even when the title does, so
  references stay valid.
- **Projects.** Use the project the user names. If they name none, use `default/`, unless the conversation clearly
  points at one (they are working in a repo named like an existing project folder, say), in which case use it and say so
  in your confirmation.
- **Level 1 (Epic)** is a directory inside its project; its own note is `_epic.md`. **Level 2 (Task)** is a file, either
  inside its epic's directory or directly in the project folder when it belongs to no epic. **Level 3 (Sub-task)** lives
  in its parent task's file, in the `## Sub-tasks` section, never in a file of its own.
- **Day files** in `_daily/` are not tasks, and `_daily` is not a project: leave them out of task searches, reports and
  the Task Board.

## 4. The task file

```markdown
---
id: 2026-12-10-fix-login-timeout
title: Fix login timeout
project: checkout # omit when there is none
epic: 2026-12-01-payment-migration # omit when there is none
type: Task
priority: High
status: In progress
tags: [auth, backend] # optional
due: 2026-12-19 # optional, only if the user gave one
next_back: 2026-12-15T14:00:00+07:00 # optional, "Next back time": when to get back to this task
created: 2026-12-10T09:12:00+07:00
updated: 2026-12-13T16:05:00+07:00
---

# Fix login timeout

Sessions expire after 5 min instead of 30 on mobile.

## Sub-tasks

- [x] Reproduce on staging · Done · Medium
- [ ] Patch token refresh · In progress · High

## Notes

- 2026-12-10T09:12:00+07:00 · Created.
- 2026-12-13T16:05:00+07:00 · Status To do → In progress. Root cause is the refresh token TTL.
```

- Required: `id`, `title`, `type`, `priority`, `status`, `created`, `updated`. Values must be names from
  `settings.json`; map loose wording to them ("urgent" → the highest priority, "finished" → a closed status) and say
  what you chose.
- Sub-task lines are `- [ ] title · status · priority`. Tick the box (`[x]`) for Done; for Cancelled, leave it unticked
  and strike the title through (`- [ ] ~~title~~ · Cancelled · priority`), so it never reads as finished.
- `## Notes` is an append-only log, newest last. Every change of status, priority, type, due date or next back time gets
  a line there with the old and new value, and any context the user gave. This history is what makes the file useful
  later (the Daily Brief is built from it), so don't rewrite or delete old lines.

### Next back time

`next_back` says when the user wants to look at the task again, which is not when it must be finished (`due`): "wait
for Sam's reply, check again Thursday" sets `next_back`, not `due`. Set it only when the user gives a time to get
back; don't invent one. Store a date (`2026-12-17`) when they give only a day, or a full timestamp when they give a
time.

A task is **over its next back time** when all of these hold:

- its status is not closed;
- `next_back` has passed: a timestamp is earlier than now, or a date is earlier than today (a date lasts the whole day);
- nothing was updated since: `updated` is earlier than `next_back` (for a date, earlier than the start of that day).

So any update made at or after that time clears the flag by itself, with no need to remove the field. When the user
updates a task that has reached its next back time, keep the old value unless they give a new one, and don't ask for
one.

### Timestamps

Use ISO-8601 with the device's own offset. Get the current time from the machine rather than guessing it:

```bash
# macOS / Linux
date +%Y-%m-%dT%H:%M:%S%z | sed -E 's/([+-][0-9]{2})([0-9]{2})$/\1:\2/'
```

```powershell
# Windows (PowerShell)
Get-Date -Format "yyyy-MM-ddTHH:mm:sszzz"
```

When the user says when something happened ("yesterday at 3pm", "this morning"), resolve it against that current time
and use it as the note's time, while `updated` still gets the real time of the edit. A `due` or `next_back` given as
"Friday" becomes the next such date; "in 2 hours" or "tomorrow at 9" becomes a full timestamp.

## 5. Operations

Pick the operation from what the user says; several can happen in one message ("add X and close Y").

- **Add.** Infer title, project, type, priority, tags, due date and next back time from the message; default the rest,
  and leave the optional fields out when the user gave nothing for them. Create the file
  (or the epic directory and its `_epic.md`, or a sub-task line in its parent), with a first "Created." note.
- **Update.** Find the task (see below), change the front-matter, set `updated`, and log the change in `## Notes`.
- **Log progress.** Append a timestamped line to `## Notes` and set `updated`. If the note implies a status change
  ("finished the refund API"), make it and mention it.
- **Find / list.** Search the front-matter under `MEMORY_DIR` with the Grep tool (pattern `^status: In progress`, say),
  which works the same on every OS, and filter by project, status, priority, type, tag, due date or next back time. Hide
  closed tasks unless asked. Present a compact table (ID, title, project, priority, status, due, next back time), sorted
  by priority from highest, then by due date. When a task is over its next back time (section 4), make that value stand
  out: `**2026-12-15 14:00 (over)**`. For "what's on today / this week", use Report (section 6) instead; for "what
  happened" or "plan my day", use Daily brief (section 7).
- **Show.** Print the task file, or a short summary of it if it is long.
- **Delete.** Ask first, naming the file. Suggest setting it to Cancelled instead, since that keeps the history.

**Finding the task to change.** Match the user's words against titles and IDs (Grep `^title:` lines). One clear match:
use it. Several: ask with AskUserQuestion, listing the candidates with their project and status. None: say so and offer
to add it as a new task.

After every write, confirm briefly with the ID, what changed and the file path, so the user can open it.

## 6. Report

A report answers "what should I work on next?", so it reads as a short agenda, soonest first. Use it when the user asks
what is on for a period, or for an overview with no filter: "what's on my plate today?", "what's due this week?", "give
me a task report". A lookup by field ("show my high-priority tasks", "what's in progress?") is Find / list instead.

1. **Pick the window** from the wording: today, this week (today through Sunday), or a range the user names ("next 3
   days"). No period named means no window. Apply any project or tag the user mentions on top. Take "today" from the
   machine's clock (see Timestamps), not from memory.
2. **Collect open tasks and epics** (skip sub-tasks: they have no due date of their own):
   - **Overdue**: due before today. Always include these and flag them with how late they are, since they are the
     easiest to lose track of.
   - **Due in the window.**
   - **Time to get back**: over its next back time (section 4), or its `next_back` falls in the window.
   - **In progress with no due date**: active work that a date filter would otherwise hide. Leave it out when its
     `next_back` is after the window: the user has parked it until then.

   With no window, include every open task.
3. **Order** by due date, soonest first (so overdue tasks lead), then by priority from highest, following the order in
   `settings.json`. Tasks with no due date go last, again by priority.
4. **Read where each task stands and suggest the next step.** Open each listed file and look at its last `## Notes`
   line, its open sub-tasks and how long ago `updated` was. Then write one short, concrete suggestion that moves the
   task forward from that point. A report that only repeats the front-matter tells the user nothing new; the value is
   in "here is what to do next". Ground every suggestion in what the file says, and don't invent facts:
   - **A blocker or a wait in the last note** ("waiting for credentials"): suggest chasing it, or working on something
     else until it clears.
   - **Open sub-tasks**: name the next unticked one.
   - **In progress, no update for 7+ days**: ask whether it is still active, or should be re-dated or cancelled.
   - **Overdue**: suggest finishing it today or setting a realistic new due date.
   - **Over its next back time**: say so, and suggest getting back to it now, starting from what the last note was
     waiting for.
   - **No notes yet** (or only the creation line): propose a first step that follows from the title, worded as a
     suggestion.
5. **Add what was closed** in the window (for no window, the last 7 days): tasks with a closed status whose closing
   line in `## Notes` falls in that period. Count Done and Cancelled apart, since cancelled work was not delivered.

Present it as a heading with the window and date, one table, then a closing line. Keep "Last update" to the date and a
few words from the latest note:

```markdown
**Today, Wed 2027-03-10**

| Due                  | Task                      | Priority | Status      | Last update                  | Next step                                       |
| -------------------- | ------------------------- | -------- | ----------- | ---------------------------- | ----------------------------------------------- |
| 2027-03-08 (2d late) | Send Q1 invoices          | High     | To do       | none yet                     | Send them today, or move the due date           |
| 2027-03-10 (today)   | Fix search paging (shop)  | Critical | In progress | 03-09 · cursor bug found     | Finish "Write regression test" (next sub-task)  |
| 2027-03-10 (today)   | Reply to auditor          | Medium   | To do       | 03-09 · waiting on bank PDF  | Chase the bank statement before replying        |
| —                    | Draft API v2 notes (shop) | Medium   | In progress | 02-24 · outline done         | No update for 2 weeks: still active?            |

Closed today: 1 Done (Rotate API keys), 1 Cancelled (Old logo refresh).
```

Suggestions are advice only: don't change any task while reporting. If the user acts on one ("ok, push it to
Friday"), that is an Update.

If nothing is open in the window, say so in one line and mention the next due task, so the answer is still useful.

## 7. Daily brief

A daily brief has two parts for each day: **Today**, what there is to do that day, and **Summary**, what happened that
day. It is a tab of every HTML and artifact export (section 8). In chat, give only the part the user asks for: "what
happened yesterday?" is a Summary, "give me my daily brief" is both. "What's on my plate today?" stays a Report. "Plan
my day" or "make a plan for Friday" is a Plan, which also saves the result (see below).

**Which day.** Use the day the user names. If they name none, use today; for the Summary, when nothing was logged today,
use the latest day that has updates, and say which day it is.

### Today: what to do, grouped by priority

Group by priority from highest, skipping empty groups. Within a group, order by due date. List the tasks that were open
at the start of day D, or created on D, when at least one of these holds, and give the reason in a few words:

- due on or before D ("2d late", "due today");
- `next_back` falls on D, or is earlier and the task had no update from then until D ("get back at 14:00");
- in progress (any open status other than `default_status`) with no due date, unless `next_back` is after D. Skip epics
  under this rule, since an epic stays in progress for weeks and would fill every day.

A task that was closed during D stays in the list, struck through with its closing status, so the day reads as a
checklist. For a past day, work out status, priority, due date and next back time as they were then, from the changes
logged in `## Notes`; where no change was logged, use the current value. Never list a task before its `created` date or
its first note, whichever is earlier.

### Summary: what happened, grouped by task

Take every `## Notes` line dated on D, including those of closed tasks and epics, and group them under the task's title,
highest priority first. Use the date of the line, not `updated`: an event recorded later still belongs to the day it
happened. Under each task, write one to three short bullets that say what changed and why it matters, merging lines
about the same thing, and show the status the task ended the day with if it changed. Skip lines that only record
bookkeeping ("Created.", "Tags added"), and drop a task left with nothing. Don't add anything the notes don't say.

```markdown
**Summary, Tue 2027-03-09**

- **Fix search paging** (In progress)
  - Found the cause: the cursor skips rows with equal timestamps.
- **Reply to auditor**
  - Asked the bank for the February statement; waiting for the PDF.
```

### Day files

Plans and summaries are saved in `MEMORY_DIR/_daily/YYYY-MM-DD.md`, one file per day:

```markdown
# 2027-03-09

## Today

- **Critical**
  - Fix search paging · in progress

## Summary

- **Fix search paging** (In progress)
  - Found the cause: the cursor skips rows with equal timestamps.
```

- Either section may be missing: a day that was only planned has no `## Summary`. A day **has a Summary** when its file
  has that heading with something under it. When nothing happened, write "No updates.", so the day counts as covered.
- When one section is written, leave the other as it is.
- Keep summaries true to the notes. When a note is logged for a day that already has a Summary, today included, refresh
  that Summary in the same step.

### Plan a day

When the user asks for a plan for day D ("plan my day" is today, "plan tomorrow", "make a plan for Friday"):

1. **Find the days with no Summary before D.** Check every calendar day from the first day to the day before D, but never
   later than today. The first day is `brief_from` in `settings.json` when set, otherwise the date of the earliest note.
   When D is after today, today counts too, and its Summary is always rewritten, since the day isn't over.
2. **Backfill them**, so the plan starts from a complete picture of what happened:
   - **7 days or fewer**: write them all without asking.
   - **More than 7 days**: ask first with AskUserQuestion, giving the number of days and the date range. Offer: backfill
     all of them, only the 7 most recent, or none. Write nothing to `_daily/` until the user answers. If they choose the
     7 most recent or none, set `brief_from` in `settings.json` to the first day that was not skipped (D when they choose
     none, or today if D is later), so the same old days aren't asked about every time.

   Write each Summary by the rules above, from the notes dated on that day. Read the task files once and split the notes
   by date, rather than reading them again for each day. Don't write a `## Today` for past days: nobody planned them.
3. **Write the plan for D** in its `## Today` section, by the rules of "Today" above. Add or drop what the user asks for
   ("leave the invoices out", "start with the audit"). If D already has a plan, update it and keep what the user put in
   by hand.
4. **Reply** with the plan, then one line on the backfill ("Backfilled 3 summaries: 2027-03-06 to 2027-03-08"), and the
   file path. A plan doesn't change any task: "push it to Friday" is an Update.

## 8. Export

If the user doesn't name a format, offer these, in this order:

1. **HTML**: one self-contained file (inline CSS and JavaScript, no external requests) that follows the system theme
   through `prefers-color-scheme`, using the light and dark colors from `settings.json` for priority and status badges.
   It has two tabs, described below.
2. **Claude Artifact**: the same page, with both tabs, published as an artifact, for viewing or sharing in claude.ai.
3. **Markdown**: one file with a table per project.
4. **Excel**: use the `xlsx` skill if it is available. One row per task (sub-tasks as their own rows with a parent
   column), the front-matter fields as columns, priority and status cells filled with the light-theme colors, a frozen
   header row and filters.

Export open tasks unless the user asks for everything or for a filter ("only checkout", "done this week"). Save file
exports to the current directory unless the user names a place, and give the path.

### The HTML page: Task Board and Daily Brief

Two tabs sit side by side under the page title, **Task Board** (open at load) and **Daily Brief**. Only the selected
tab's content shows. Make them real tabs (`role="tablist"`, arrow keys work) and show the snapshot time above them.

**Task Board** is a table of the exported tasks, with search, filters and sortable columns: title, latest state (one
line from the last notes), project, epic, type, priority, status, due, **Next back time** and updated. Sort by
priority from highest at load; tasks with no due date or next back time go last when sorting by that column.

- For a task over its next back time (section 4), highlight the value in the Next back time cell: a filled warning
  background that is readable in both themes, plus the word "over", so it doesn't rely on color alone. Highlight only
  that cell, not the row.
- Work this out in the page's script from the viewer's clock, not when exporting. A page opened tomorrow must flag what
  went over since.

**Daily Brief** is a table with one row per day, newest first, built by the rules in section 7:

| Column  | Content                                                                    |
| ------- | -------------------------------------------------------------------------- |
| Day     | `YYYY-MM-DD`                                                               |
| Today   | what to do that day, grouped by priority; "Nothing planned" when empty     |
| Summary | what happened that day, grouped by task; "No updates" when empty           |

- **Range filter.** From and To date inputs, and buttons for Last 3 days, Last 7 days, Last 14 days, This week (from
  Monday) and This month. Last 7 days is selected at load. "Last N days" includes the export day. Picking a button fills
  in the two dates; editing a date clears the selected button. Count from the export day, not the viewer's clock,
  because the page holds nothing later.
- **Pages of 7 days**, with previous and next buttons and "Page 1 of 3". Changing the range goes back to page 1.
- **Coverage.** Include every day from the earliest note to the export day, and no future days. If the history is longer
  than 90 days, cover the last 90 and say so in the reply. Days with nothing in them still get a row.
- **Closed tasks.** The brief always reads closed tasks too, even when the board exports only open ones; otherwise
  finished work would vanish from the Summary. A filter such as "only checkout" applies to both tabs.
- **Saved days.** Use a day's saved `## Today` and `## Summary` (section 7) when they exist, and work out only what is
  missing. Always work out today's Summary afresh. With a filter, work everything out from the notes instead, because
  saved days cover all projects. Exporting never writes day files, so it never asks about backfilling.

Build the page so it holds up:

- Put the data in one `<script type="application/json">` block and render from it. Escape `<` as `\u003c` inside that
  block, and escape every value before it goes into HTML, since titles and notes can contain markup.
- Handle days as `YYYY-MM-DD` text or local dates. `new Date("2026-12-15")` is read as UTC, and `toISOString()` converts
  to UTC; either can shift a day.
- It must work on a phone: no sideways page scroll, and wide tables scroll inside their own box.
- Before handing it over, check that the script runs without errors, that both tabs show, and that the latest day's
  Summary matches the notes.
