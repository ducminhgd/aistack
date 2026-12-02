---
name: git-update-branch
description: Update a git branch, rebase to the newest base.
tags: SWE,git
version: 1.0
---
# Git Update Branch

Workflow:
- Pull the **current branch** (let's call it **CB**) from remote.
- Switch to **default branch** (master or main), pull to get the latest update.
- Switch back to the **previous branch** (**CB**), rebase it with the **default branch**.
- Run those processes if any: linting, testing, pre-commit hook.
- Push force the **CB**.

If there is any blocker at any step, try to resolve it, and report to the user, ask the user if they accept the solutions or not.