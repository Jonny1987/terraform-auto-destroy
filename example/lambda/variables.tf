variable "lambda_function_name" {
  type        = string
  default     = "terraform_destroy"
  description = "The name of the lambda function in AWS"
}

variable "main_directory_name" {
  type        = string
  default     = "main"
  description = "The name of the directory in which is located the infrastructure that will be destroyed"
}

variable "region" {
  type        = string
  description = "The AWS region in which the lambda function is created. This must be the region of the infrastructure that will be destroyed"
}

variable "state_bucket" {
  type        = string
  description = "The name of the S3 bucket which holds the terraform state of the infrastructure that will be destroyed"
}

variable "state_lock_table" {
  type        = string
  default     = null
  description = "The name of the DynamoDB table used for locking the terraform state, if there is one"
}

variable "stack_policy_arns" {
  type        = list(string)
  default     = []
  description = "The ARNs of the IAM policies which allow the lambda function to destroy the resources in the main directory"
}
