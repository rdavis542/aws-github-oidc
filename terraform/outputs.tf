output "oidc_provider_arn" {
  description = "ARN of the GitHub Actions OIDC provider"
  value       = aws_iam_openid_connect_provider.github.arn
}

output "packer_role_arn" {
  description = "ARN of the Packer IAM role — set this as AWS_PACKER_ROLE_ARN in each repo's GitHub secrets"
  value       = aws_iam_role.packer.arn
}

output "terraform_role_arn" {
  description = "ARN of the Terraform IAM role — set this as AWS_TERRAFORM_ROLE_ARN in each repo's GitHub secrets"
  value       = aws_iam_role.terraform.arn
}

output "terraform_plan_role_arn" {
  description = "ARN of the read-only plan role. No secret needed: the shared workflow derives it from AWS_TERRAFORM_ROLE_ARN"
  value       = aws_iam_role.terraform_plan.arn
}

output "github_secret_instructions" {
  description = "Where to add secrets in each repo"
  value       = <<-EOT
    AWS_PACKER_ROLE_ARN (aws-ec2-base, aws-ec2-toolbox):
      Value: ${aws_iam_role.packer.arn}

    AWS_TERRAFORM_ROLE_ARN (all aws-* terraform repos):
      Value: ${aws_iam_role.terraform.arn}

    Set at: https://github.com/${var.github_org}/<repo>/settings/secrets/actions
  EOT
}
