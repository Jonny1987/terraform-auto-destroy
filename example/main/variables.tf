variable "n_proxies" {
  type        = number
  description = "The number of proxy servers that will be created"
}

variable "bastion_ami" {
  type        = string
  description = "The AMI of the bastion instance"
}

variable "proxy_ami" {
  type        = string
  description = "The AMI of the proxy instance"
}

variable "lb_ami" {
  type        = string
  description = "The AMI of the load balancer instance"
}

variable "region" {
  type        = string
  description = "The AWS region"
}

variable "key_name" {
  type        = string
  description = "The name of the EC2 key pair used for the instances"
}

variable "state_bucket" {
  type        = string
  description = "The name of the S3 bucket which holds the terraform states"
}
