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
