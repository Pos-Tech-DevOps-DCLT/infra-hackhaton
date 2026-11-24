# Global Table (v2019): réplica ativa na região de DR, RPO ~ 1s para voluntários.
# Custo de réplica = apenas escritas replicadas (PAY_PER_REQUEST) + storage.
resource "aws_dynamodb_table" "main" {
  name         = var.table_name
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = var.hash_key

  attribute {
    name = var.hash_key
    type = "S"
  }

  stream_enabled   = length(var.replica_regions) > 0
  stream_view_type = length(var.replica_regions) > 0 ? "NEW_AND_OLD_IMAGES" : null

  point_in_time_recovery { enabled = true }
  server_side_encryption { enabled = true }

  dynamic "replica" {
    for_each = var.replica_regions
    content {
      region_name            = replica.value
      point_in_time_recovery = true
    }
  }
}
