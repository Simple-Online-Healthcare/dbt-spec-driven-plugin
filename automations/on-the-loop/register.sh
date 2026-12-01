#!/usr/bin/env bash
# Register the on-the-loop responder cloud automation.
#
# This script is user-agnostic: it detects the current Snowflake user and
# derives all user-specific paths (secrets, workspace) automatically.
#
# Prerequisites:
#   1. cortex CLI installed and authenticated
#   2. A GITHUB_PAT secret in your personal DB (USER$<you>.PUBLIC.GITHUB_PAT)
#   3. A _ci_secrets.env file uploaded to your workspace stage
#      (same prerequisites as the CI failure automation)
#
# For full setup instructions, see automations/on-the-loop/set_up.md
#
# Usage:
#   bash automations/on-the-loop/register.sh
#   bash automations/on-the-loop/register.sh -c my-connection
#   bash automations/on-the-loop/register.sh --recreate [-c my-connection]
#     (drop + create instead of updating in place; needed when the GitHub
#      secret or pre-run hook changes)

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
AUTO_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
NAME=on_the_loop_responder
SCHEDULE="weekdays at 9am"
TIMEZONE=Europe/London

RECREATE=false
if [ "${1:-}" = "--recreate" ]; then
  RECREATE=true
  shift
fi
CONN_ARGS=("$@")

# Load config (non-secret values: repo URL, Jira domain, etc.)
CONFIG_FILE="${AUTO_DIR}/config.env"
if [ ! -f "$CONFIG_FILE" ]; then
  echo "Missing ${CONFIG_FILE}"
  echo "Copy automations/config.env.example to automations/config.env and fill in your values."
  exit 1
fi
# shellcheck source=../config.env
source "$CONFIG_FILE"

# The prompt is fetched from this repo's default branch on every fire, so
# merged PRs take effect without re-registering.
PLUGIN_REPO_URL="${PLUGIN_REPO_URL:-$(git -C "$AUTO_DIR" remote get-url origin)}"
PROMPT_PATH=/workspace/plugin/automations/on-the-loop/on-the-loop-prompt.md

# Detect current Snowflake user
# Set SF_USER to skip detection. cortex exec reads stdin, so give it
# /dev/null or it swallows the answers to the prompts below.
if [ -z "${SF_USER:-}" ]; then
echo "Detecting Snowflake user..."
SF_USER=$(cortex exec --max-turns 1 --no-history --format json ${CONN_ARGS[@]+"${CONN_ARGS[@]}"} \
  "Run this SQL and return ONLY the result value, nothing else: SELECT CURRENT_USER()" </dev/null 2>/dev/null \
  | python3 -c "import sys,json
for line in sys.stdin:
  try:
    d=json.loads(line)
    if d.get('type')=='result' and d.get('result'):
      print(d['result'].strip()); break
  except: pass" 2>/dev/null || true)
fi

if [ -z "$SF_USER" ]; then
  echo "Could not detect Snowflake user. Falling back to \$USER."
  echo "Enter your Snowflake username (uppercase):"
  read -r SF_USER
  SF_USER=$(echo "$SF_USER" | tr '[:lower:]' '[:upper:]')
fi

echo "Snowflake user: $SF_USER"

GITHUB_SECRET="USER\$${SF_USER}.PUBLIC.GITHUB_PAT"

echo ""
echo "Configuration:"
echo "  User:          $SF_USER"
echo "  GitHub secret: $GITHUB_SECRET"
echo "  Workspace:     USER\$${SF_USER}.PUBLIC.DEFAULT\$ (/_ci_secrets.env)"
echo "  Prompt:        ${PLUGIN_REPO_URL} (automations/on-the-loop/on-the-loop-prompt.md, fetched each fire)"
echo "  Repo:          $REPO_URL"
echo "  Jira domain:   $JIRA_DOMAIN"
echo "  Schedule:      $SCHEDULE $TIMEZONE"
echo ""
read -p "Continue? [y/N] " -r
[[ $REPLY =~ ^[Yy]$ ]] || { echo "Aborted."; exit 0; }

# Each fire: fetch the latest prompt, fill in this team's config values, then
# re-clone the dbt project. /workspace persists between fires, so a leftover
# repo/ would make git clone fail.
PRE_RUN_HOOK="source /workspace/_ci_secrets.env \
&& rm -rf /workspace/plugin \
&& git clone --depth 1 ${PLUGIN_REPO_URL} /workspace/plugin \
&& sed -i \
  -e 's|https://github.com/your-org/your-dbt-project.git|${REPO_URL}|g' \
  -e 's|your-domain.atlassian.net|${JIRA_DOMAIN}|g' \
  ${PROMPT_PATH} \
&& rm -rf /workspace/repo \
&& cd /workspace && git clone ${REPO_URL} repo && cd repo"

# The stored prompt is only a pointer to the fetched file.
PROMPT_TMP=$(mktemp)
trap 'rm -f "$PROMPT_TMP"' EXIT
cat > "$PROMPT_TMP" <<EOF
Your instructions are maintained in GitHub and were fetched by the pre-run hook.

Read \`${PROMPT_PATH}\` in full and follow it exactly.

If that file is missing or empty, do nothing else: report that the pre-run
hook failed to fetch the prompt and stop.
EOF

create_automation() {
  cortex automation create \
    --name "$NAME" \
    --prompt-file "$PROMPT_TMP" \
    --schedule "$SCHEDULE" \
    --timezone "$TIMEZONE" \
    --github "${GITHUB_SECRET}" \
    --pre-run-hook "$PRE_RUN_HOOK" \
    ${CONN_ARGS[@]+"${CONN_ARGS[@]}"}
}

# Prefer updating in place: drop + create resets the task to SUSPENDED and
# loses its run history. `cortex automation update` only exists in CLI >= 1.2.18
# and only changes the prompt/schedule, so use --recreate when the GitHub
# secret or pre-run hook changes.
if EXISTING=$(cortex automation describe "$NAME" ${CONN_ARGS[@]+"${CONN_ARGS[@]}"} 2>/dev/null); then
  # Automations registered before prompts were fetched from GitHub have the
  # old pre-run hook, which `update` can't change, so they must be recreated.
  if ! grep -q "/workspace/plugin/automations" <<<"$EXISTING"; then
    RECREATE=true
  fi
  if [ "$RECREATE" = false ] && cortex automation update --help 2>&1 | grep -q "^cortex automation update"; then
    echo "Updating existing automation in place..."
    cortex automation update "$NAME" \
      --prompt-file "$PROMPT_TMP" \
      --schedule "$SCHEDULE" \
      --timezone "$TIMEZONE" \
      ${CONN_ARGS[@]+"${CONN_ARGS[@]}"}
  else
    echo "Recreating automation..."
    cortex automation drop "$NAME" ${CONN_ARGS[@]+"${CONN_ARGS[@]}"}
    create_automation
  fi
else
  echo "Creating automation..."
  create_automation
fi

# Always end in a started state, whichever path ran above.
echo "Resuming automation..."
cortex automation resume "$NAME" ${CONN_ARGS[@]+"${CONN_ARGS[@]}"}

echo ""
echo "Done. Verify with: cortex automation describe $NAME"
echo ""
echo "If you haven't set up secrets yet, see: automations/ci-failure/set_up.md"
echo "(The on-the-loop automation shares the same prerequisites.)"
