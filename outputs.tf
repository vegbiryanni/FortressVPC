output "vpc_id" { value = module.network.vpc_id }
output "public_subnet_ids" { value = module.network.public_subnet_ids }
output "app_subnet_ids" { value = module.network.app_subnet_ids }
output "db_subnet_ids" { value = module.network.db_subnet_ids }
output "alb_dns_name" { value = module.compute.alb_dns_name }
output "alb_url" { value = "https://${module.compute.alb_dns_name}" }
output "certificate_source" { value = local.certificate_source }
output "rds_endpoint" {
  value     = module.database.endpoint
  sensitive = true
}
output "flow_log_id" { value = module.observability.flow_log_id }
output "alb_access_log_bucket_name" { value = module.compute.alb_access_log_bucket_name }
