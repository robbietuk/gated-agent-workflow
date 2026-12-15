#!/usr/bin/env bash
# session-start.sh - Claude Code SessionStart hook for the gated agent workflow plugin.
# Claude Code has no always-on rules (Grok Build loads rules/agentic-workflow.mdc itself), so this adds the
# same guardrails to every session, plus how the kit's Grok Build (formerly Cursor) names map to Claude Code.
# Output: plain text on stdout (Claude Code adds it as context). Always exits 0.
set -u
cat >/dev/null 2>&1 || true   # discard the JSON input
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RULE="${HERE}/../rules/agentic-workflow.mdc"

echo "The gated-agent-workflow plugin is installed. In Claude Code (and other hosts that load it as a Claude Code plugin, such as the Grok Build CLI) its names map as follows:"
echo "- A skill written as /wf-<name> (for example /wf-start, /wf-escalate) is the /gated-agent-workflow:wf-<name> skill."
echo "- A subagent written as /verifier, /researcher or /slice-builder is the gated-agent-workflow:<name> subagent, started with the Agent tool."
echo "- 'Start a new chat' means /clear or a new session; all workflow state is on disk in .workflow/."
echo "- /wf-build writes each slice in this session (BUILD_MODE=chat); the Stop hook gates it with wf.sh, and the verifier is launched as a subagent."
echo "- Claude Code has no chat-rename tool: where the rules say to name the chat, print 'Name this chat: /rename <title>' for the user to run."
echo
[ -f "$RULE" ] || exit 0
# The rule file without its .mdc frontmatter.
awk 'NR==1 && $0=="---" {fm=1; next} fm && $0=="---" {fm=0; next} !fm' "$RULE"
exit 0
