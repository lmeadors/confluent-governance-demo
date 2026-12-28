#!/usr/bin/env bash
# Tests plan.sh in a throwaway repo, with placeholder resources, local state, and
# a fake AWS CLI. Needs no credentials.
set -euo pipefail
script="$(cd "$(dirname "$0")" && pwd)/plan.sh"
versions="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
unset ACTIONS_ID_TOKEN_REQUEST_URL

mkdir -p "$tmp/bin" "$tmp/state" "$tmp/repo"
printf '#!/bin/sh\necho fake fake fake\n' >"$tmp/bin/aws"
chmod +x "$tmp/bin/aws"
export PATH="$tmp/bin:$PATH" AWS_ACCOUNT_ID=000000000000

cd "$tmp/repo"
git init -q -b master .
git config user.name test
git config user.email test@example.com
cp "$versions/.terraform-version" "$versions/.terragrunt-version" .
printf '.terraform*\n!.terraform-version\n.terragrunt-cache\nbackend.tf\n' >.gitignore
unit() {
  mkdir -p "governance/development/$1"
  echo 'include "root" { path = find_in_parent_folders("root.hcl") }' >"governance/development/$1/terragrunt.hcl"
  echo 'resource "terraform_data" "x" {}' >"governance/development/$1/main.tf"
}
status() { printf 'locals {\n  up = %s\n}\n' "$1" >governance/development/status.hcl; }
unit one
unit two
cat >governance/root.hcl <<HCL
remote_state {
  backend  = "local"
  generate = { path = "backend.tf", if_exists = "overwrite" }
  config   = { path = "$tmp/state/\${path_relative_to_include()}.tfstate" }
}
HCL
status false
git add -A
git commit -qm down
git tag down
status true
git commit -qam up
git tag up

# check <name> <base> <exit code> <expected text> [text that must not appear]
check() {
  git add -A
  git commit -qm "$1" --allow-empty
  local code=0
  "$script" "$2" >"$tmp/comment" 2>"$tmp/log" || code=$?
  if [ "$code" != "$3" ] || ! grep -qF -- "$4" "$tmp/comment" || { [ -n "${5:-}" ] && grep -qF -- "$5" "$tmp/comment"; }; then
    echo "FAILED: $1 (exit $code)"
    cat "$tmp/log" "$tmp/comment"
    exit 1
  fi
  echo "ok: $1"
}
from() { git checkout -q -B work "$1"; }

from down; echo hi >README.md
check "a PR outside the environments plans nothing" down 0 "changes no environment"
from down; echo '# note' >>governance/development/one/terragrunt.hcl
check "a change while down shows what up would create" down 0 "**development is down.**"
from down; status true
check "up plans every unit" down 0 '<code>governance/development/two</code>: Plan: 1 to add'
from down; status true; echo hi >README.md
check "a status change must be alone" down 1 "must change nothing else"
from down; status maybe
check "a bad status is refused" down 1 "must set"
from down; mkdir -p domains/orders; touch domains/orders/x
check "domains are refused for now" down 1 "not supported yet"

from up
terragrunt run --all --non-interactive --log-level error -- apply >/dev/null 2>&1
check "an unchanged environment that is up plans nothing" up 0 "changes no environment"
from up; git rm -rq governance/development/two
check "a deleted unit is destroyed" up 0 '- `governance/development/two`: terraform_data.x will be destroyed' '`governance/development/one`: terraform_data.x'
from down; git rm -rq governance/development/two
check "a unit deleted while down plans no destroy" down 0 "**development is down.**" "will be destroyed"
from up; status false
check "down destroys every unit" up 0 '- `governance/development/one`: terraform_data.x will be destroyed'
from up; echo 'resource "nope" {' >>governance/development/one/main.tf
check "a failed plan fails the check and says so" up 1 "**plan failed**"
