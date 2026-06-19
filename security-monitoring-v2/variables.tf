variable "aws_region" {
  description = "The AWS region to deploy into"
  type        = string
  default     = "us-east-1"
}

variable "sns_email" {
  description = "Email address for SNS subscription"
  type        = string
  default     = "fikyakbar1402@gmail.com"
}
