output "cluster_name" {
  description = "The name of the EKS cluster."
  value       = module.eks.cluster_name
}

output "cluster_endpoint" {
  description = "The endpoint for the EKS cluster's Kubernetes API."
  value       = module.eks.cluster_endpoint
  sensitive   = true
}

output "cluster_ca_certificate" {
  description = "The base64 encoded CA certificate for the EKS cluster."
  value       = module.eks.cluster_certificate_authority_data
  sensitive   = true
}

output "kubectl_config_command" {
  description = "Command to configure kubectl for this cluster"
  value       = "aws eks update-kubeconfig --name ${module.eks.cluster_name} --region ${var.aws_region}"
}

output "api_server_access" {
  description = "Effective Kubernetes API endpoint access passed to EKS: whether the public endpoint is enabled and the CIDRs it accepts (null when it is disabled). The private endpoint is always enabled."
  value = {
    public_endpoint_enabled = local.endpoint_public_access
    public_access_cidrs     = local.endpoint_public_access_cidrs
  }
}

# =============================================================================
# Networking
# =============================================================================

output "vpc_id" {
  description = "ID of the VPC the module creates for the cluster."
  value       = module.vpc.vpc_id
}

output "vpc_cidr_block" {
  description = "IPv4 CIDR block of the VPC, for routes and security group rules in peered networks."
  value       = module.vpc.vpc_cidr_block
}

output "private_subnet_ids" {
  description = "IDs of the private subnets, one per availability zone. Nodes, pods and internal load balancers use them."
  value       = module.vpc.private_subnets
}

output "private_route_table_ids" {
  description = "IDs of the private subnets' route tables, one per availability zone. Add peering or Transit Gateway routes to all of them."
  value       = module.vpc.private_route_table_ids
}

output "public_route_table_ids" {
  description = "IDs of the public subnets' route tables."
  value       = module.vpc.public_route_table_ids
}

# =============================================================================
# GPU Node Pool
# =============================================================================

output "gpu_node_group_name" {
  description = "Name of the GPU managed node group"
  value       = "gpu"
}

output "gpu_instance_type" {
  description = "EC2 instance type used for GPU nodes"
  value       = var.gpu_instance_type
}

output "gpu_capacity_type" {
  description = "Capacity type for GPU nodes (ON_DEMAND or SPOT)"
  value       = var.gpu_capacity_type
}

output "gpu_node_group_disk_sizes_gb" {
  description = "Root EBS volume size in GiB for each effective GPU node group."
  value       = { for g in local.effective_gpu_groups : g.name => g.disk_size_gb }
}

# =============================================================================
# Container Registry
# =============================================================================

output "ecr_server_repository_url" {
  description = "ECR repository URL for sie-server images"
  value       = local.ecr_server_repository_url
}

output "ecr_gateway_repository_url" {
  description = "ECR repository URL for sie-gateway images"
  value       = local.ecr_gateway_repository_url
}

output "ecr_config_repository_url" {
  description = "ECR repository URL for sie-config images"
  value       = local.ecr_config_repository_url
}

# =============================================================================
# Model cache (S3)
# =============================================================================

output "model_cache_bucket_name" {
  description = "Name of the S3 bucket used as the cluster model cache (null when create_model_cache=false)."
  value       = try(module.model_cache_bucket[0].s3_bucket_id, null)
}

output "model_cache_bucket_url" {
  description = "S3 URL of the model cache bucket WITH the /models prefix - pass to Helm as workers.common.clusterCache.url, and to sie-admin as --target."
  value       = try("s3://${module.model_cache_bucket[0].s3_bucket_id}/models", null)
}

output "payload_store_url" {
  description = "S3 URL of the payload store (the model cache bucket under the /payloads prefix). The chart auto-derives this from clusterCache.url, so a Helm install does not need to set it; output is exposed for visibility and for the rare override case."
  value       = try("s3://${module.model_cache_bucket[0].s3_bucket_id}/payloads", "")
}
