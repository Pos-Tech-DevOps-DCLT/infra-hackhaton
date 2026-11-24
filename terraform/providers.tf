provider "aws" {
  region = var.aws_region
  default_tags { tags = local.primary_tags }
}

# Região de DR (warm standby). Sempre declarado; só cria recursos se enable_dr = true.
provider "aws" {
  alias  = "dr"
  region = var.dr_region
  default_tags { tags = local.dr_tags }
}
