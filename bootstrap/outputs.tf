output "role_arns" {
  description = "Role ARNs by team, environment, and purpose, such as orders-development-plan."
  value       = { for name, role in aws_iam_role.this : name => role.arn }
}
