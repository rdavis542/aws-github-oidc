variable "region" {
  type        = string
  description = "AWS region for IAM resources (IAM is global but provider requires a region)"
  default     = "us-east-1"
}

variable "github_org" {
  type        = string
  description = "GitHub username or organization name"
  default     = "rdavis542"
}

variable "packer_repos" {
  type        = list(string)
  description = "GitHub repos allowed to assume the Packer role (repo name only, no org prefix)"
  default     = ["aws-ec2-toolbox", "aws-ec2-base"]
}

variable "github_owner_id" {
  type        = string
  description = "Numeric GitHub ID of github_org, used in immutable subject claims"
  default     = "52836009"
}

variable "terraform_apply_repos" {
  type        = list(string)
  description = "Repos whose approved jobs may use the admin role. Before adding one, create its production environment with a required reviewer and main as the only allowed branch: GitHub creates a missing environment without any protection."
  default = [
    "aws-dynamo-db",
    "aws-ec2-toolbox",
    "aws-notes-pipeline",
    "aws-static-site",
    "aws-vpc",
  ]
}

variable "apply_environment" {
  type        = string
  description = "GitHub environment that apply and destroy jobs run in"
  default     = "production"
}

variable "state_bucket" {
  type        = string
  description = "S3 bucket holding Terraform state, where plans create lock files"
  default     = "tf-state-replication-source-350726165848"
}

variable "plan_denied_objects" {
  type        = list(string)
  description = "S3 object ARNs the plan role may not read: the notes and their photos"
  default = [
    "arn:aws:s3:::notes-pipeline-raw-350726165848/*",
    "arn:aws:s3:::rdconsult-ing-350726165848/transcripts/index.json",
    "arn:aws:s3:::rdconsult-ing-350726165848/transcripts/*/*",
  ]
}
