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

# --- Terraform roles ---
# Plans run on every push and pull request, so they get a read-only role. Applies
# and destroys get the admin role, and only from a job in the `production`
# GitHub environment, which waits for approval and only accepts main.
#
# Two sub-claim formats are matched because GitHub rolled out immutable subject
# claims for OIDC tokens on 2026-07-15: repos created (or renamed/transferred)
# after that date get "repo:owner@ownerId/repo@repoId:..." instead of the
# classic "repo:owner/repo:...". Existing repos keep the classic format
# unless they explicitly opt in, so both must stay accepted.
# https://github.blog/changelog/2026-04-23-immutable-subject-claims-for-github-actions-oidc-tokens/
locals {
  terraform_plan_subjects = [
    "repo:${var.github_org}/aws-*:*",
    "repo:${var.github_org}@${var.github_owner_id}/aws-*@*:*",
  ]

  terraform_apply_subjects = flatten([
    for repo in var.terraform_apply_repos : [
      "repo:${var.github_org}/${repo}:environment:${var.apply_environment}",
      "repo:${var.github_org}@${var.github_owner_id}/${repo}@*:environment:${var.apply_environment}",
    ]
  ])
}

data "aws_iam_policy_document" "terraform_trust" {
  for_each = {
    plan  = local.terraform_plan_subjects
    apply = local.terraform_apply_subjects
  }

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
      values   = each.value
    }
  }
}

resource "aws_iam_role" "terraform" {
  name               = "github-actions-terraform"
  description        = "Assumed by GitHub Actions to run Terraform in any aws-* repo"
  assume_role_policy = data.aws_iam_policy_document.terraform_trust["apply"].json

  tags = {
    Name = "github-actions-terraform"
  }
}

# Terraform manages many services across the aws-* projects, including IAM, so
# applies need AdministratorAccess. The trust policy above is what limits its use.
resource "aws_iam_role_policy_attachment" "terraform" {
  role       = aws_iam_role.terraform.name
  policy_arn = "arn:aws:iam::aws:policy/AdministratorAccess"
}

# The shared workflow finds this role by adding "-plan" to the admin role's ARN,
# so keep the two names in step.
resource "aws_iam_role" "terraform_plan" {
  name               = "${aws_iam_role.terraform.name}-plan"
  description        = "Read-only role assumed by GitHub Actions to run Terraform plans in any aws-* repo"
  assume_role_policy = data.aws_iam_policy_document.terraform_trust["plan"].json

  tags = {
    Name = "${aws_iam_role.terraform.name}-plan"
  }
}

resource "aws_iam_role_policy_attachment" "terraform_plan" {
  role       = aws_iam_role.terraform_plan.name
  policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}

data "aws_iam_policy_document" "terraform_plan" {
  statement {
    # A plan locks the state while it runs, but never writes the state itself.
    sid       = "LockState"
    actions   = ["s3:PutObject", "s3:DeleteObject"]
    resources = ["arn:aws:s3:::${var.state_bucket}/*.tflock"]
  }

  statement {
    # ReadOnlyAccess can read every object. Plans never need these.
    sid       = "DenyPrivateContent"
    effect    = "Deny"
    actions   = ["s3:GetObject", "s3:GetObjectVersion"]
    resources = var.plan_denied_objects
  }
}

resource "aws_iam_role_policy" "terraform_plan" {
  name   = "terraform-plan"
  role   = aws_iam_role.terraform_plan.id
  policy = data.aws_iam_policy_document.terraform_plan.json
}
