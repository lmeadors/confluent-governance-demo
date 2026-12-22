# Proposed Claude Code changes

Proposal only. Nothing below has been implemented. Written for the layout in `restructure-plan.md`, not the current one. Sorted by value (benefit relative to effort), highest first.

- **Guard hook:** ask before commands that change infrastructure, state, or releases, or that print secrets
- **Secret read rules:** deny Claude read access to local state and credential files
- **`add-module` skill:** add a module with its tests, documentation, and PR checks
- **Format hook:** format `.tf` and `.hcl` files after each edit
- **Terraform MCP server:** current provider docs for `confluentinc/confluent`

## 1. Guard hook

- **Type:** PreToolUse hook, in both repos
- **Effort:** low (one script, one settings entry)
- **Benefit:** high. Changes are meant to go through a PR with a reviewed plan. This stops Claude from bypassing that by accident, and from printing keys into the conversation.

A hook is preferable to a permission rule such as `Bash(terragrunt apply:*)`, because prefix rules miss forms like `terragrunt run --all apply`.

`.claude/hooks/guard-infra.sh` (make it executable; requires `jq`):

```bash
#!/bin/bash
cmd=$(jq -r '.tool_input.command // empty')

ask() {
  jq -n --arg r "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "ask", permissionDecisionReason: $r}}'
  exit 0
}

if grep -Eq '(terragrunt|terraform|tofu)' <<<"$cmd"; then
  grep -Eqw '(apply|destroy|import|taint|untaint|force-unlock|state +(rm|mv|push))' <<<"$cmd" &&
    ask "This changes real infrastructure or Terraform state."
  grep -Eqw '(output|show|state +(pull|show))' <<<"$cmd" &&
    ask "This may print secrets from Terraform state."
fi

grep -Eq 'gh +workflow +run' <<<"$cmd" &&
  ask "This may bring an environment up or down."
grep -Eq 'gitty +(r|release)\b|git +push.*(--all|--mirror|--tags|--follow-tags| (refs/tags/)?[0-9]+\.[0-9]+\.[0-9]+)' <<<"$cmd" &&
  ask "This creates or publishes a module release."
grep -Eq 'aws +(ssm +(get|put|delete)-parameter|s3 +(rm|mv|cp|sync)|s3api +(get-object|put|delete))' <<<"$cmd" &&
  ask "This reads or changes stored credentials or state."
exit 0
```

`.claude/settings.json`:

```json
{
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "Bash",
        "hooks": [
          { "type": "command", "command": "\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/guard-infra.sh" }
        ]
      }
    ]
  }
}
```

This guards against accidents. It is not a security boundary: a command hidden inside a script would pass, and it sometimes asks when it does not need to. After installing, confirm that a prompt appears in the permission mode you normally use.

In the modules repo, also consider copying `guard-version-tags.py` from gitty. It blocks moving or deleting version tags.

## 2. Deny reads of files that contain secrets

- **Type:** permission rules, in both repos
- **Effort:** very low (settings only)
- **Benefit:** medium. State moves to S3, but the bootstrap starts with local state, and saved plans or an `.envrc` can hold secrets.

Merge into `.claude/settings.json`:

```json
{
  "permissions": {
    "deny": [
      "Read(**/*.tfstate)",
      "Read(**/*.tfstate.backup)",
      "Read(**/*.tfplan)",
      "Read(**/.envrc)"
    ]
  }
}
```

These rules do not reliably cover every shell command that could print the files.

## 3. `add-module` skill

- **Type:** skill in the modules repo, invocable by both the user and Claude
- **Effort:** low, once the first module sets the pattern
- **Benefit:** medium. Adding modules is the most repeated task in the design, and a module without tests or Dependabot coverage would be easy to miss.

`.claude/skills/add-module/SKILL.md`:

```markdown
---
name: add-module
description: Add a new reusable Terraform module to this repo, with tests and documentation. Use when asked to create or scaffold a module.
---

1. Confirm which team uses it and what it creates. Extend an existing module instead if it already fits.
2. Copy the file layout of the closest existing module. Pin exact provider versions, and do not add provider blocks.
3. Take names, regions, prefixes, and limits as inputs. Never hardcode a domain or environment.
4. Give every variable a type and description. Mark outputs that expose keys as sensitive.
5. Write `terraform test` cases with mocked providers, including one that a validation rule must reject.
6. Write a short README: purpose, inputs, outputs, and one example.
7. Confirm that the PR checks and `dependabot.yml` pick up the new directory.
8. Run the same checks as the PR workflow, then open a PR. Never tag a release.
```

## 4. Format hook

- **Type:** PostToolUse hook
- **Effort:** low, after installing `terraform` and `terragrunt`
- **Benefit:** medium. It keeps formatting out of review. Useful in both repos, since the PR checks fail on unformatted files.

`.claude/hooks/format.sh` (make it executable; requires `jq`):

```bash
#!/bin/bash
f=$(jq -r '.tool_input.file_path // empty')
[ -f "$f" ] || exit 0
cd "$(dirname "$f")" || exit 0
case "$f" in
  *.tf)  command -v terraform  >/dev/null && terraform fmt "$(basename "$f")" ;;
  *.hcl) command -v terragrunt >/dev/null && terragrunt hcl fmt --file "$(basename "$f")" ;;
esac
exit 0
```

Add under `hooks` in `.claude/settings.json`:

```json
"PostToolUse": [
  {
    "matcher": "Edit|Write",
    "hooks": [
      { "type": "command", "command": "\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/format.sh" }
    ]
  }
]
```

`hcl fmt --file` is the current Terragrunt syntax. Older versions use `hclfmt --hclfmt-file`. The hook skips silently when a tool is missing, and it does not run for files edited through shell commands.

## 5. Terraform MCP server

- **Type:** MCP server (HashiCorp)
- **Effort:** low; requires Docker to be running
- **Benefit:** low to medium. It gives Claude registry documentation for provider resources. It is most useful when upgrading the Confluent provider, which is pinned at 1.76.0 today, and least useful for routine edits.

```shell
claude mcp add terraform -s project -t stdio -- docker run -i --rm hashicorp/terraform-mcp-server
```

HashiCorp documents running it without authentication, so registry lookups should not need `TFE_TOKEN`. Pin an image tag before committing the resulting `.mcp.json`; check HashiCorp's releases for the current one.

## Considered and not recommended

- **A plan skill:** the plan comments on PRs do this job.
- **Custom subagents:** both repos will be small, and the built-in `/code-review` covers review.
- **AWS MCP server:** AWS is used only for state, parameters, and roles.
- **GitHub MCP server:** the `gh` CLI is already installed.
