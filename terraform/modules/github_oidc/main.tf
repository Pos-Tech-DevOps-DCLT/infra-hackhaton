# CI/CD sem chaves estáticas: GitHub Actions assume esta role via OIDC e só
# consegue fazer push nos repositórios ECR do projeto.
data "aws_caller_identity" "current" {}

resource "aws_iam_openid_connect_provider" "github" {
  count           = var.create_oidc_provider ? 1 : 0
  url             = "https://token.actions.githubusercontent.com"
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = ["6938fd4d98bab03faadb97b34396831e3780aea1"]
}

locals {
  provider_arn = var.create_oidc_provider ? aws_iam_openid_connect_provider.github[0].arn : "arn:aws:iam::${data.aws_caller_identity.current.account_id}:oidc-provider/token.actions.githubusercontent.com"
}

data "aws_iam_policy_document" "assume" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [local.provider_arn]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      # Dois formatos de "sub": o clássico (repo:Org/repo:...) e o com IDs
      # imutáveis que o GitHub emite para esta org (repo:Org@<id>/repo@<id>:...).
      values = flatten([for r in var.repositories : [
        "repo:${var.github_org}/${r}:*",
        "repo:${var.github_org}@*/${r}@*:*",
      ]])
    }
  }
}

resource "aws_iam_role" "ci" {
  name               = "${var.name_prefix}-github-ci"
  assume_role_policy = data.aws_iam_policy_document.assume.json
}

resource "aws_iam_role_policy" "ecr_push" {
  name = "ecr-push"
  role = aws_iam_role.ci.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = "ecr:GetAuthorizationToken", Resource = "*" },
      {
        Effect = "Allow"
        Action = [
          "ecr:BatchCheckLayerAvailability", "ecr:BatchGetImage", "ecr:CompleteLayerUpload",
          "ecr:GetDownloadUrlForLayer", "ecr:InitiateLayerUpload", "ecr:PutImage", "ecr:UploadLayerPart",
          "ecr:DescribeImages", "ecr:DescribeImageScanFindings"
        ]
        Resource = var.ecr_repository_arns
      }
    ]
  })
}

# ── Rightsizing (FinOps) ─────────────────────────────────────────────────────
# Role do workflow .github/workflows/rightsizing.yml (repo de infra, branch main):
# só lê o Prometheus do cluster via proxy da API do Kubernetes. Sem acesso a
# ECR nem permissão de escrita no cluster: as mudanças de requests/limits vão
# por PR no Git e quem aplica é o ArgoCD.
data "aws_region" "current" {}

data "aws_iam_policy_document" "rightsizing_assume" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [local.provider_arn]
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
        "repo:${var.github_org}/${var.infra_repository}:ref:refs/heads/main",
        "repo:${var.github_org}@*/${var.infra_repository}@*:ref:refs/heads/main",
      ]
    }
  }
}

resource "aws_iam_role" "rightsizing" {
  name               = "${var.name_prefix}-github-rightsizing"
  assume_role_policy = data.aws_iam_policy_document.rightsizing_assume.json
}

resource "aws_iam_role_policy" "rightsizing_eks" {
  name = "eks-describe"
  role = aws_iam_role.rightsizing.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "eks:DescribeCluster"
      Resource = "arn:aws:eks:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:cluster/${var.cluster_name}"
    }]
  })
}

# Sem access policy da AWS: a role entra no grupo abaixo, e o RBAC desse grupo
# (Role em charts/observability-extras) só libera GET em services/proxy no
# namespace monitoring.
resource "aws_eks_access_entry" "rightsizing" {
  cluster_name      = var.cluster_name
  principal_arn     = aws_iam_role.rightsizing.arn
  type              = "STANDARD"
  kubernetes_groups = [var.rightsizing_k8s_group]
}
