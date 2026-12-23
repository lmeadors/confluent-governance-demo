# Values specific to this copy of the demo are in terraform.tfvars.

variable "region" {
  type        = string
  description = "AWS region for the state bucket and the SSM parameters."
}

variable "state_bucket" {
  type        = string
  description = "Name of the S3 bucket for Terraform state. Must be unique across all of AWS."
}

variable "github_subject" {
  type        = string
  description = "How GitHub identifies this repo to AWS, without what follows: repo:<owner>@<owner id>/<repo>@<repo id>. The README shows how to look it up."

  # A wildcard here could let other repos assume the roles.
  validation {
    condition     = can(regex("^repo:[^*?:]+/[^*?:]+$", var.github_subject))
    error_message = "Use repo:<owner>@<owner id>/<repo>@<repo id>, with no wildcards."
  }
}

variable "domains" {
  type        = set(string)
  description = "Domain teams. Adding a name here creates its roles."

  validation {
    condition     = alltrue([for d in var.domains : can(regex("^[a-z][a-z0-9-]*$", d)) && d != "governance"])
    error_message = "Use lowercase letters, digits, and hyphens, starting with a letter. The name governance is taken."
  }
}

# The next two are private, so set them as TF_VAR_ environment variables.

variable "maintainer_arn" {
  type        = string
  description = "ARN of the IAM user or role that may assume the development roles from a laptop."

  # An account's root ARN would let every identity in the account in.
  validation {
    condition     = can(regex("^arn:aws:iam::[0-9]{12}:(user|role)/[^*]+$", var.maintainer_arn))
    error_message = "Use the ARN of one IAM user or role."
  }
}

variable "alert_email" {
  type        = string
  description = "Address for budget alerts."
}
