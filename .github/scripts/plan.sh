#!/usr/bin/env bash
# Plans what merging HEAD into <base> would change, and prints a PR comment.
# Usage: plan.sh <base>
#
# Uses each environment's plan role, so it cannot change anything. In GitHub it
# logs in with OIDC and needs AWS_ACCOUNT_ID. On a laptop it assumes the role with
# your own AWS login, which works for development only.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

base=$(git merge-base "$1" HEAD)
changed=$(git diff --name-only --no-renames "$base" HEAD)
tmp=$(mktemp -d)
trap 'git worktree remove --force "$tmp/base" 2>/dev/null || true; rm -rf "$tmp"' EXIT
git worktree add --quiet --detach "$tmp/base" "$base"

fail() { echo "::error::$1" >&2; echo "**Not planned:** $1"; exit 1; }
matches() { grep -Eq "$1" <<<"$changed"; }

# Prints true or false for <checkout> <environment>. No file means down.
is_up() {
  local file="$1/governance/$2/status.hcl" value
  [ -f "$file" ] || { echo false; return; }
  value=$(sed -nE 's/^[[:space:]]*up[[:space:]]*=[[:space:]]*(true|false)[[:space:]]*$/\1/p' "$file")
  case "$value" in true | false) echo "$value" ;; *) return 1 ;; esac
}

# Lists the unit directories in <checkout> <environment>.
units() {
  (cd "$1" && find "governance/$2" -name terragrunt.hcl -not -path '*/.terragrunt-cache/*' 2>/dev/null || true) |
    xargs -r -n1 dirname | sort
}

# Switches to the plan role for <environment>, then reads the Cloud API key with it.
login() {
  local account=${AWS_ACCOUNT_ID:-} role token creds
  unset AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN
  [ -n "$account" ] || account=$(aws sts get-caller-identity --query Account --output text)
  role="arn:aws:iam::$account:role/governance-demo-governance-$1-plan"
  local query='Credentials.[AccessKeyId,SecretAccessKey,SessionToken]'
  if [ -n "${ACTIONS_ID_TOKEN_REQUEST_URL:-}" ]; then
    token=$(curl -fsS -H "Authorization: bearer $ACTIONS_ID_TOKEN_REQUEST_TOKEN" \
      "$ACTIONS_ID_TOKEN_REQUEST_URL&audience=sts.amazonaws.com" | jq -r .value)
    creds=$(aws sts assume-role-with-web-identity --role-arn "$role" --role-session-name plan \
      --web-identity-token "$token" --query "$query" --output text)
  else
    creds=$(aws sts assume-role --role-arn "$role" --role-session-name plan --query "$query" --output text)
  fi
  read -r AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN <<<"$creds"
  export AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN
  CONFLUENT_CLOUD_API_KEY=$(parameter confluent_cloud_api_key)
  CONFLUENT_CLOUD_API_SECRET=$(parameter confluent_cloud_api_secret)
  export CONFLUENT_CLOUD_API_KEY CONFLUENT_CLOUD_API_SECRET
  if [ -n "${GITHUB_ACTIONS:-}" ]; then
    printf '::add-mask::%s\n' "$AWS_SECRET_ACCESS_KEY" "$AWS_SESSION_TOKEN" \
      "$CONFLUENT_CLOUD_API_KEY" "$CONFLUENT_CLOUD_API_SECRET" >&2
  fi
}

parameter() {
  aws ssm get-parameter --region us-west-2 --with-decryption --name "/governance/$1" \
    --query Parameter.Value --output text
}

failed=0
# Plans one unit: <checkout> <unit> [extra terraform flags]. Appends to $tmp/plans
# and $tmp/removals.
plan() {
  local dir="$1/$2" unit=$2 out="$tmp/out" summary
  shift 2
  echo "planning $unit $*" >&2
  # No lock, because taking one writes to the bucket.
  if terragrunt run --non-interactive --no-color --log-level error --tf-forward-stdout --working-dir "$dir" \
    -- plan -input=false -lock=false -no-color "$@" >"$out" 2>&1; then
    summary=$(grep -E '^(Plan:|No changes\.|Changes to Outputs:)' "$out" | head -1)
    # Drop the output of init.
    sed -i.bak -nE '/^(Terraform used the selected providers|No changes\.|Changes to Outputs:)/,$p' "$out"
  else
    summary="**plan failed**"
    failed=1
  fi
  sed -nE "s,^  # (.*(will be destroyed|must be replaced).*),- \`$unit\`: \1,p" "$out" >>"$tmp/removals"
  {
    printf '<details><summary><code>%s</code>: %s</summary>\n\n````text\n' "$unit" "$summary"
    # A comment holds 65,536 characters; keep the end, where errors and totals are.
    [ "$(wc -c <"$out")" -le 20000 ] || echo "(start cut off; the full plan is in the workflow log)"
    tail -c 20000 "$out"
    printf '````\n\n</details>\n\n'
  } >>"$tmp/plans"
  cat "$out" >&2
}

touch "$tmp/plans" "$tmp/removals"

# Remove this check when the first domain is added.
! matches '^domains/' || fail "plans for domains/ are not supported yet."

if matches '^governance/[^/]+/status\.hcl$'; then
  while read -r file; do
    # Adding or removing an environment brings its status file along.
    if git cat-file -e "$base:$file" 2>/dev/null && git cat-file -e "HEAD:$file" 2>/dev/null; then
      [ "$changed" = "$file" ] || fail "a PR that changes \`$file\` must change nothing else."
    fi
  done < <(grep -E '^governance/[^/]+/status\.hcl$' <<<"$changed")
fi

for env in development production; do
  matches "^governance/(root\.hcl|$env/)" || continue
  before=$(units "$tmp/base" "$env")
  after=$(units . "$env")
  [ -n "$before$after" ] || continue
  if ! { was=$(is_up "$tmp/base" "$env") && now=$(is_up . "$env"); }; then
    fail "\`governance/$env/status.hcl\` must set \`up\` to \`true\` or \`false\`."
  fi
  login "$env"

  if [ "$was" = true ] && [ "$now" = false ]; then
    echo "**$env is going down.** Merging destroys everything in it." >>"$tmp/status"
    for unit in $before; do plan "$tmp/base" "$unit" -destroy; done
    continue
  fi

  case "$was$now" in
    falsetrue) echo "**$env is coming up.** Merging creates everything below." ;;
    falsefalse) echo "**$env is down.** Merging changes nothing there; the plans show what bringing it up would create." ;;
    truetrue) echo "**$env is up.** Merging applies the plans below." ;;
  esac >>"$tmp/status"
  for unit in $after; do plan . "$unit"; done
  # Units deleted while the environment is up are destroyed with their old code.
  if [ "$was" = true ]; then
    for unit in $(comm -23 <(echo "$before") <(echo "$after")); do plan "$tmp/base" "$unit" -destroy; done
  fi
done

echo "## Plan"
echo
if [ ! -s "$tmp/status" ]; then
  echo "This PR changes no environment."
  exit 0
fi
sed 's/$/\n/' "$tmp/status"
if [ -s "$tmp/removals" ]; then
  echo "### Destroyed or replaced"
  echo
  cat "$tmp/removals"
  echo
fi
cat "$tmp/plans"
exit "$failed"
