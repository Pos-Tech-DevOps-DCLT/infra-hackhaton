# Backend parcial: bucket/região vêm de backend.hcl (gerado pelo bootstrap).
#   terraform init -backend-config=backend.hcl
terraform {
  backend "s3" {}
}
