data "aws_caller_identity" "current" {}

# GitHub Actions OIDC provider — one per AWS account
resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
  # AWS auto-manages thumbprints for this provider; list is required but ignored
  thumbprint_list = ["6938fd4d98bab03faadb97b34396831e3780aea1"]

  tags = {
    Name = "github-actions-oidc"
  }
}

# Trust policy: only the specified repos on any branch/event can assume this role
data "aws_iam_policy_document" "packer_trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values   = [for repo in var.packer_repos : "repo:${var.github_org}/${repo}:*"]
    }
  }
}

resource "aws_iam_role" "packer" {
  name               = "github-actions-packer"
  description        = "Assumed by GitHub Actions to run Packer AMI builds"
  assume_role_policy = data.aws_iam_policy_document.packer_trust.json

  tags = {
    Name = "github-actions-packer"
  }
}

# Packer needs EC2 permissions to launch builder instances and create AMIs
resource "aws_iam_policy" "packer" {
  name        = "github-actions-packer-policy"
  description = "Permissions required by Packer to build EC2 AMIs"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "EC2PackerBuild"
        Effect = "Allow"
        Action = [
          "ec2:RunInstances",
          "ec2:StopInstances",
          "ec2:TerminateInstances",
          "ec2:StartInstances",
          "ec2:RebootInstances",
          "ec2:CreateImage",
          "ec2:RegisterImage",
          "ec2:DeregisterImage",
          "ec2:CreateSnapshot",
          "ec2:DeleteSnapshot",
          "ec2:CopyImage",
          "ec2:CreateKeyPair",
          "ec2:DeleteKeyPair",
          "ec2:CreateSecurityGroup",
          "ec2:DeleteSecurityGroup",
          "ec2:AuthorizeSecurityGroupIngress",
          "ec2:AuthorizeSecurityGroupEgress",
          "ec2:RevokeSecurityGroupIngress",
          "ec2:RevokeSecurityGroupEgress",
          "ec2:CreateTags",
          "ec2:ModifyImageAttribute",
          "ec2:ModifyInstanceAttribute",
          "ec2:Describe*",
          "ec2:GetConsoleOutput",
          "ec2:GetPasswordData",
        ]
        Resource = "*"
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "packer" {
  role       = aws_iam_role.packer.name
  policy_arn = aws_iam_policy.packer.arn
}

# Trust policy: any aws-* repo owned by github_org can assume the Terraform role.
# Scoped by repo name pattern so new projects work automatically without updating this config.
#
# Two sub-claim formats are matched because GitHub rolled out immutable subject
# claims for OIDC tokens on 2026-07-15: repos created (or renamed/transferred)
# after that date get "repo:owner@ownerId/repo@repoId:ref:..." instead of the
# classic "repo:owner/repo:ref:...". Existing repos keep the classic format
# unless they explicitly opt in, so both must stay accepted.
# https://github.blog/changelog/2026-04-23-immutable-subject-claims-for-github-actions-oidc-tokens/
data "aws_iam_policy_document" "terraform_trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values = [
        "repo:${var.github_org}/aws-*:*",     # classic subject claim
        "repo:${var.github_org}@*/aws-*@*:*", # immutable subject claim
      ]
    }
  }
}

resource "aws_iam_role" "terraform" {
  name               = "github-actions-terraform"
  description        = "Assumed by GitHub Actions to run Terraform in any aws-* repo"
  assume_role_policy = data.aws_iam_policy_document.terraform_trust.json

  tags = {
    Name = "github-actions-terraform"
  }
}

# AdministratorAccess is appropriate here: Terraform manages diverse services across all
# aws-* projects (VPC, RDS, DynamoDB, EC2, S3, CloudFront, Lambda, IAM, etc.).
# The OIDC trust policy is the real security boundary — only GitHub Actions in aws-* repos
# can assume this role; no human or long-lived credential can.
resource "aws_iam_role_policy_attachment" "terraform" {
  role       = aws_iam_role.terraform.name
  policy_arn = "arn:aws:iam::aws:policy/AdministratorAccess"
}
