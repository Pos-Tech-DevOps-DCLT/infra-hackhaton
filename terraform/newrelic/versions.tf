# Configuração do New Relic como código (AIOps / Applied Intelligence).
#
# Raiz Terraform SEPARADA da infra AWS (../): tem o próprio state e não exige a
# chave do New Relic para quem só roda o `terraform apply` da AWS.
#
# Autenticação pela env var NEW_RELIC_API_KEY (User key, NRAK-...):
#   export NEW_RELIC_API_KEY=NRAK-...
#   terraform init && terraform apply
terraform {
  required_version = ">= 1.10.0"

  required_providers {
    newrelic = {
      source  = "newrelic/newrelic"
      version = "~> 3.0"
    }
  }
}

provider "newrelic" {
  account_id = var.account_id
  region     = "US"
}
