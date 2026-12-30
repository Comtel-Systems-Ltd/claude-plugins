---
name: ready-for-review
description: Author side of a pull request. Brings the branch up to date, runs the repo's merge checklist, build and tests, gets a fresh-context code review from a different model, writes the PR description, and opens the PR or hands over the link. Use when the user says a branch is ready, wants to open, submit or update a PR, or wants their work reviewed or merged. Not for reviewing someone else's PR (use review-pr) or for a plain git push.
argument-hint: "[draft] [what the change is for]"
---

# Ready for review

Goal: an open PR the reviewer can trust. **An open PR means ready to merge; a
draft means it is not.** Find and fix problems here, before the reviewer sees them.

## Rules

- **A person merges, never Claude.** Do not merge or approve a PR, turn on auto-merge, or
  merge the branch into its target locally, even if asked and by any route: the host's
  API, a CLI, a connected tool, a browser or git. If asked, say that a person does this
  step and give the PR link.
  Merging the target into the author's branch in step 3 is fine.
- Never rebase or force-push. Branches are shared.
- Never push. Give the author the command and wait. If the repo's instructions and
  the author both allow Claude to push, you may.
- When the remote has a `develop` branch, never prepare, link to or open a PR into
  `master` or `main`, even if asked. Releases and hotfixes reach those through the
  repo's release process. Say so and stop.
- Follow the repo's commit rules. If they say nothing, show the message and wait
  for a yes before each commit.
- Report failures as they are. Never describe a check that did not run as passed.

## 1. Set up

1. Run `git status`. If there are uncommitted changes, ask the author what to do
   with them. Never stash or discard them yourself.
2. Run `git fetch origin`. If it fails, stop and help the author fix it (usually a
   sign-in problem). Do not continue on old local refs: the checklist, the conflict
   check and the review would all be against an outdated target.
3. Pick the target branch: the one the author names, else `develop` if
   `origin/develop` exists, else the remote's default branch. Written `<target>` below.
4. Stop if the current branch is the target, `master`, `main`, `release/*` or
   `hotfix/*`, and ask which branch holds the work.
5. Read the guidance **from the target, not from the checked-out branch**, which
   may be old:

   ```bash
   git show origin/<target>:docs/merge-checklist.md
   git show origin/<target>:AGENTS.md
   git show origin/<target>:CLAUDE.md
   ```

   Any of these may be missing. With no merge checklist, use the generic steps
   here and say so in the PR. The repo's guidance overrides this skill's defaults.
6. Find out whether the branch already has an open PR. For Bitbucket Cloud on Windows,
   run the `list` action of `bitbucket-pr.ps1`, which is in the `review-pr` skill's
   folder next to this one:

   ```powershell
   powershell.exe -NoProfile -ExecutionPolicy Bypass -File "<this skill's folder>\..\review-pr\bitbucket-pr.ps1" list
   ```

   If it prints `NOT_CONFIGURED`, mention `/comtel:setup-pr` once and carry on without
   it. In that case, or if the host is different, use another signed-in tool
   for the host, otherwise ask. Never ask for a token in the conversation or read the
   stored one. If the branch has an open PR, follow
   [Updating an open PR](#updating-an-open-pr).

## 2. Is it still needed?

Look at the branch's own changes, `git diff origin/<target>...HEAD`, and check:

- **Obsolete**: has the target already solved this another way?
- **Overlap**: do other recent remote branches change the same files? Do any plans
  in `plans/` on the target cover or contradict this work?
- **Scope**: does the branch mix unrelated changes, or carry stray edits such as
  debug code or formatting? Suggest splitting or dropping them. The author decides.

Raise anything that could make the PR pointless before spending time on the rest.

## 3. Bring it up to date

If the branch is behind the target:

1. Run `git merge --no-commit --no-ff origin/<target>`.
2. Resolve conflicts. Regenerate generated files instead of merging them by hand.
   Ask the author when a conflict turns on intent.
3. Leave the merge uncommitted until step 4 passes, so regenerated files land in
   the merge commit. Then commit it under the commit rules above.

## 4. Checklist, build and tests

Work through every checklist item that applies to the diff, then run its build and
test commands exactly as written. Test filters often exist because some tests touch
real services. With no checklist, use the build and test commands from the repo's
own docs or CI config.

Fix what the branch broke. If a test also fails on a clean target, say so and list
it for the reviewer.

## 5. Code review

The session that wrote the code tends to approve it, so always use a subagent with
fresh context. Suggest a **different model family** from this session's:

| This session | Suggest |
|---|---|
| Opus | Fable |
| Fable | Opus |
| Sonnet or Haiku | Opus or Fable |

Ask once, with the suggested model as the first option and "same model, fresh
context" as the other. If the model is unavailable, use the same model and say so.
Set the choice with the Agent tool's `model` parameter.

Tell the reviewer:

- The repo path, and to review `git diff origin/<target>...HEAD`, reading
  surrounding code as needed. If there is an uncommitted merge, commit it first.
- To read the guidance from `origin/<target>` as in step 1.
- What the change is meant to do, in one or two neutral sentences. Leave out your
  own opinion of it and any problems you already suspect.
- To look for bugs, data loss, security and tenancy or permission gaps, missing
  tests, and broken repo rules.
- To return each finding with file, line, failure scenario and severity, and to
  change nothing.

Check each finding against the code yourself. Drop the ones that are wrong. Show
the rest to the author, fix what they agree to, and rerun step 4 after any fix.

## 6. Draft or ready

Open as a **draft** only when:

- the build or tests fail, or could not be run;
- the change can lose or corrupt data and has no rollback; or
- the author asked for a draft.

Everything else unresolved goes under **Reviewer attention** and the PR opens ready.

## 7. Description

Someone who knows the project should be able to read it in about a minute. Put why
before what, and leave out anything the diff already shows. If the reason for the
change is not clear from the session or commits, ask the author; do not invent it.
If the repo has a PR template, fill that in and add any sections below that it lacks.

```markdown
## What and why

<two to four sentences>

## Risk and reward

- **Reward:** <what users or developers gain>
- **Risk:** <low | medium | high>: <reason>
- **Could break:** <affected features or services>
- **One-way door:** <no | yes: what cannot be undone, and the recovery plan>
- **Deployment:** <migrations, config or manual steps, or none>

## Testing

<commands run and their results; what was checked by hand and by whom, or
"No manual testing">

Reviewed by: <model> (author session: <model>), at <short commit>

## Reviewer attention

- <open findings, missing evidence, overlapping branches, decisions needed>
```

Omit **Reviewer attention** when it is empty. One-way doors include dropped or
rewritten columns, deleted data, and changes to a published contract.

Follow the repo's commit subject style for the title. Do not put secrets, customer
data or live links in the description.

## 8. Open the PR

1. Show the author the source and target branches, title, description, and draft or
   ready state. Check the target against the rule on `master` and `main` again.
2. Give them the push command, `git push -u origin HEAD`, and wait until it is done.
   Then fetch, and check that `origin/<branch>` is the commit you reviewed.

   Before using the script to create or update a PR, run exactly
   `echo comtel-pr-merge-guard-check` with the Bash tool. A block saying
   `PR_MERGE_GUARD_ACTIVE` is the good result. If the text is printed instead, the
   plugin's merge guard is missing: tell the author to run
   `/plugin marketplace update comtel-systems` and restart Claude Code. Until they have,
   do not use the script to create or update; use the link in item 4.
3. Write the description to a UTF-8 file in the scratchpad or temp folder, never the
   repo. Once the author says yes to what step 1 showed, create the PR. For Bitbucket
   Cloud on Windows, use the same script as in step 1.6:

   ```powershell
   ... bitbucket-pr.ps1 create -Source '<branch>' -Target '<target>' -Title '<title>' -BodyFile '<file>' [-Draft]
   ```

   Check that the `draft` and `target` it returns are right, and pass on a
   `NO_REVIEWERS` message with the reviewer named in the checklist. For another host,
   use a signed-in CLI or connected tool. Never search for credentials.
4. If that is not set up or fails, say why, check with `list` that no PR was created,
   and let the author create it from a link. Copy the description to the clipboard. On
   Windows use PowerShell, because `clip.exe` garbles non-ASCII text:

   ```powershell
   Get-Content -Raw -Encoding UTF8 '<file>' | Set-Clipboard
   ```

   Then give the author, in this order:

   - The link. For Bitbucket Cloud, with branch names URL-encoded. It fills in only
     the branches; Bitbucket ignores a title or description in the link.

     `https://bitbucket.org/<workspace>/<repo>/pull-requests/new?source=<branch>&dest=<target>`
   - The title on its own line, to copy.
   - What to do: paste the description from the clipboard, confirm the target is
     `<target>`, add the reviewer named in the checklist if not already there, and
     tick the draft option if step 6 calls for it.

Finish with the branch, commit, PR link if known, risk, and anything left open.

## Updating an open PR

- Run steps 1 to 4 again.
- For step 5, review only the changes since the commit on the PR's `Reviewed by`
  line, leaving out what came in from the target. If that commit is missing or is no
  longer in the branch, review the whole diff.
- Check the reviewer's comments, with the script's `comments -Id <n>` action or pasted
  by the author, and say how each was handled.
- Start from the PR's current description (`get -Id <n>`), which someone may have
  edited. Change the title and any section that is no longer true, including
  `Reviewed by`.
- Move a draft to ready once step 6 no longer requires a draft.
- Show the author the changes, wait for the push, then apply them with
  `update -Id <n> [-Title '<title>'] [-BodyFile '<file>'] [-Ready | -Draft]`, or give
  them the text to paste.
