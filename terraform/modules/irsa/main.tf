# Convenção (igual ao tc4): namespace == nome do serviço == nome do ServiceAccount.
# Sem chaves estáticas: cada pod assume sua role via IRSA com privilégio mínimo.
# ngo-service não acessa nenhum serviço AWS (apenas PostgreSQL) -> sem role.
locals {
  oidc_host = replace(var.oidc_provider_url, "https://", "")
  service_accounts = {
    donation_service  = "system:serviceaccount:donation-service:donation-service"
    volunteer_service = "system:serviceaccount:volunteer-service:volunteer-service"
    external_secrets  = "system:serviceaccount:external-secrets:external-secrets"
  }
}

data "aws_iam_policy_document" "assume" {
  for_each = local.service_accounts
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [var.oidc_provider_arn]
    }
    condition {
      test     = "StringEquals"
      variable = "${local.oidc_host}:sub"
      values   = [each.value]
    }
    condition {
      test     = "StringEquals"
      variable = "${local.oidc_host}:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

# donation-service: publica eventos na fila
resource "aws_iam_role" "donation_service" {
  name               = "${var.name_prefix}-donation-service"
  assume_role_policy = data.aws_iam_policy_document.assume["donation_service"].json
}

resource "aws_iam_role_policy" "donation_service" {
  name = "sqs-send"
  role = aws_iam_role.donation_service.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["sqs:SendMessage", "sqs:GetQueueUrl", "sqs:GetQueueAttributes"]
      Resource = var.sqs_queue_arn
    }]
  })
}

# volunteer-service: put_item + scan/query na tabela
resource "aws_iam_role" "volunteer_service" {
  name               = "${var.name_prefix}-volunteer-service"
  assume_role_policy = data.aws_iam_policy_document.assume["volunteer_service"].json
}

resource "aws_iam_role_policy" "volunteer_service" {
  name = "dynamodb-rw"
  role = aws_iam_role.volunteer_service.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["dynamodb:PutItem", "dynamodb:GetItem", "dynamodb:UpdateItem", "dynamodb:Query", "dynamodb:Scan"]
      Resource = [var.dynamodb_table_arn, "${var.dynamodb_table_arn}/index/*"]
    }]
  })
}

# External Secrets Operator: entrega DATABASE_URL (Secrets Manager) como Secret K8s
resource "aws_iam_role" "external_secrets" {
  name               = "${var.name_prefix}-external-secrets"
  assume_role_policy = data.aws_iam_policy_document.assume["external_secrets"].json
}

resource "aws_iam_role_policy" "external_secrets" {
  name = "secretsmanager-read"
  role = aws_iam_role.external_secrets.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["secretsmanager:GetSecretValue", "secretsmanager:DescribeSecret"]
      Resource = var.secrets_arn_pattern
    }]
  })
}
