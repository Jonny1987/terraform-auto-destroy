# Backend blocks cannot use variables, so replace the placeholders with your own state bucket and region
terraform {
  backend "s3" {
    bucket = "REPLACE_WITH_YOUR_STATE_BUCKET"
    key    = "state_proxies"
    region = "REPLACE_WITH_YOUR_REGION"
    dynamodb_table = "terraform-lock"
    encrypt = true
  }
}
