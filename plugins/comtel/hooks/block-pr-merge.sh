#!/usr/bin/env bash
#  PreToolUse guard: a person merges and approves Bitbucket pull requests, never
#  Claude. Covers the REST API, the twg CLI and the Atlassian MCP tools. Local
#  `git merge` is not affected.
#
#  This catches mistakes, not deliberate workarounds: it matches the text of the call.
#  Exit 2 refuses the call and returns stderr to Claude as the reason.
#
#  Matches the raw payload with grep because jq and Python are not on every machine.

payload=$(cat)

block() {
  echo "Blocked by the comtel plugin: a person merges and approves pull requests, never Claude. Give the user the PR link so they can do it in Bitbucket. Do not try another route." >&2
  exit 2
}

if [ "${1:-}" = "mcp" ]; then
  block
fi

#  The skills run this exact command to find out whether the guard is loaded.
if printf '%s' "$payload" | grep -Eq '"command"[[:space:]]*:[[:space:]]*"echo comtel-pr-merge-guard-check"'; then
  echo "PR_MERGE_GUARD_ACTIVE: the comtel merge guard is working. This block is the expected result." >&2
  exit 2
fi

if printf '%s' "$payload" | grep -Eqi 'pullrequests/[^/[:space:]]+/(merge|approve)([^a-z]|$)'; then
  block
fi

if printf '%s' "$payload" | grep -Eqi 'twg(\.exe)?[[:space:]][^;|&]*pull-requests[[:space:]]+(merge|approve)([^a-z]|$)'; then
  block
fi

exit 0
