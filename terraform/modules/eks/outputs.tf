output "cluster_name" { value = aws_eks_cluster.main.name }
output "cluster_arn" { value = aws_eks_cluster.main.arn }
output "cluster_endpoint" { value = aws_eks_cluster.main.endpoint }
output "cluster_security_group_id" {
  description = "SG primário do cluster (usado pelos nós) — origem permitida no RDS"
  value       = aws_eks_cluster.main.vpc_config[0].cluster_security_group_id
}
output "oidc_provider_arn" { value = aws_iam_openid_connect_provider.eks.arn }
output "oidc_provider_url" { value = aws_eks_cluster.main.identity[0].oidc[0].issuer }
output "node_group_name" { value = aws_eks_node_group.main.node_group_name }
output "cluster_autoscaler_role_arn" { value = aws_iam_role.cluster_autoscaler.arn }
