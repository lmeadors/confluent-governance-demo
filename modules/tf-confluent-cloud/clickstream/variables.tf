variable "environment" {
  type = string
  description = "what environment are we building?"
}

variable "user_event_partition_count" {
  default = 1
  description = "partition count"
  type = number
}