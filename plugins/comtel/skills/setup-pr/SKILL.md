---
name: setup-pr
description: One-time guided setup for the Bitbucket pull request skills. Walks the user through creating a Bitbucket API token and storing it encrypted on their machine, then tests it. Use when the user wants to set up, install, fix or replace the token behind ready-for-review or review-pr, or when bitbucket-pr.ps1 prints NOT_CONFIGURED or PERSONAL_TOKEN_REQUIRED or returns 401 or 403.
---

# Set up pull request access

Go one step at a time, and wait for the user to confirm each step. Windows and
Bitbucket Cloud only; for anything else, say so and stop.

## Rules

- Never ask for the token in the conversation, and never read or decrypt the stored
  one. If the user pastes a token, tell them to revoke it and make a new one.
- Never run the script's `setup` action. The user runs it in a separate PowerShell
  window, not with the `!` prefix, which would put the session in the transcript.
- Do not push, or create, change or comment on any pull request.

The script is `bitbucket-pr.ps1` in the `review-pr` skill's folder, next to this
skill's folder. Work out its full path once and use it below.

## Steps

1. **Merge guard.** The plugin has a hook that stops Claude from merging or approving
   Bitbucket pull requests. Check that it is loaded by running exactly this with the
   Bash tool:

   ```bash
   echo comtel-pr-merge-guard-check
   ```

   - Blocked with `PR_MERGE_GUARD_ACTIVE`: it works. Go on.
   - The text is printed: the guard is **not** loaded. Do not go on, because the token
     in step 4 may be able to merge. Have the user run
     `/plugin marketplace update comtel-systems`, restart Claude Code, and run
     `/comtel:setup-pr` again. If it is still not loaded, check that Git Bash is
     installed and that hooks are not disabled (`disableAllHooks`) in their settings.

2. **Existing setup.** From inside a Bitbucket repo, run the read-only check:

   ```powershell
   powershell.exe -NoProfile -ExecutionPolicy Bypass -File "<full path>\bitbucket-pr.ps1" list
   ```

   If it works, say so and ask whether they want to replace the token. If not, stop.

3. **Git access.** Run `git fetch origin`. If it fails, help fix it before going on.
   The other skills stop when fetch fails.

4. **Create the token** at https://id.atlassian.com/manage-profile/security/api-tokens

   - Choose **Create API token with scopes**, then **Bitbucket** as the app. Access
     tokens made in repository or workspace settings will not work for creating PRs.
   - Scopes, and nothing else:

     | Use | Scopes |
     |---|---|
     | Create PRs and review | `read:pullrequest:bitbucket`, `write:pullrequest:bitbucket`, `read:repository:bitbucket` |
     | Review only | `read:pullrequest:bitbucket` |

     Ask which they need. Mention that the write scope also allows merging wherever
     their account can merge, so review only is the better choice for someone who
     rarely opens PRs. Without it, `ready-for-review` gives them a link to paste into.
   - Set an expiry date and suggest a calendar reminder.
   - The token is shown only once. Keep the page open until step 6 passes.

5. **Store it.** Give the exact command, with the full path filled in, to run in a
   separate PowerShell window:

   ```powershell
   powershell.exe -NoProfile -ExecutionPolicy Bypass -File "<full path>\bitbucket-pr.ps1" setup
   ```

   It asks for their **Atlassian account email**, which may differ from their git
   email and must not be left blank, then for the token at a hidden prompt. It
   replaces any token stored before, encrypted for their Windows user.

6. **Test it.** When they say it is saved, run `list` again.

   - `401`: wrong email or an incomplete token. Repeat step 5.
   - `403`: a scope is missing. Make a new token.
   - `404`: their account or token cannot see this repository.

7. **Finish.** Summarize what works and that this one token covers every repo they can
   access in the workspace. Creating a PR stays untested until their first real one.
   Remind them to revoke any token this one replaced. Then explain the use:
   `/comtel:ready-for-review` on a finished branch, `/comtel:review-pr` to review
   someone else's. They do the pushing. An open PR means ready to merge; a draft means
   not ready.
