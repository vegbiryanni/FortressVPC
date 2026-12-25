locals {
  common_tags         = merge(var.tags, { Environment = var.environment_name })
  create_self_signed  = var.certificate_arn == ""
  alb_certificate_arn = var.certificate_arn != "" ? var.certificate_arn : module.certificate[0].certificate_arn
  certificate_source  = local.create_self_signed ? "self-signed-acm" : "provided-acm"
}

module "certificate" {
  source = "./modules/certificate"
  count  = local.create_self_signed ? 1 : 0
  name   = var.project_name
  tags   = local.common_tags
}

module "network" {
  source             = "./modules/network"
  name               = var.project_name
  vpc_cidr           = var.vpc_cidr
  azs                = var.availability_zones
  public_cidrs       = var.public_subnet_cidrs
  app_cidrs          = var.app_subnet_cidrs
  db_cidrs           = var.db_subnet_cidrs
  enable_nat_gateway = var.enable_nat_gateway
  tags               = local.common_tags
}
module "endpoints" {
  source              = "./modules/endpoints"
  name                = var.project_name
  vpc_id              = module.network.vpc_id
  app_subnet_ids      = module.network.app_subnet_ids
  app_cidrs           = var.app_subnet_cidrs
  app_route_table_ids = module.network.app_route_table_ids
  tags                = local.common_tags
}
module "security" {
  source             = "./modules/security"
  name               = var.project_name
  vpc_id             = module.network.vpc_id
  endpoint_sg_id     = module.endpoints.endpoint_security_group_id
  s3_prefix_list_id  = module.endpoints.s3_prefix_list_id
  enable_nat_gateway = var.enable_nat_gateway
  app_port           = var.app_port
  db_port            = 5432
  tags               = local.common_tags
}
module "iam" {
  source     = "./modules/iam"
  name       = var.project_name
  aws_region = var.aws_region
  tags       = local.common_tags
}
module "compute" {
  source                     = "./modules/compute"
  name                       = var.project_name
  vpc_id                     = module.network.vpc_id
  public_subnet_ids          = module.network.public_subnet_ids
  app_subnet_ids             = module.network.app_subnet_ids
  alb_sg_id                  = module.security.alb_sg_id
  app_sg_id                  = module.security.app_sg_id
  instance_profile_name      = module.iam.instance_profile_name
  app_instance_type          = var.app_instance_type
  app_port                   = var.app_port
  certificate_arn            = local.alb_certificate_arn
  enable_deletion_protection = var.enable_deletion_protection
  alb_logs_force_destroy     = var.alb_logs_force_destroy
  tags                       = local.common_tags
}
module "database" {
  source                     = "./modules/database"
  name                       = var.project_name
  db_subnet_ids              = module.network.db_subnet_ids
  db_sg_id                   = module.security.db_sg_id
  db_name                    = var.db_name
  username                   = var.db_username
  password                   = var.db_password
  instance_class             = var.db_instance_class
  allocated_storage          = var.db_allocated_storage
  enable_deletion_protection = var.enable_deletion_protection
  skip_final_snapshot        = var.skip_final_snapshot
  tags                       = local.common_tags
}
module "observability" {
  source                  = "./modules/observability"
  name                    = var.project_name
  vpc_id                  = module.network.vpc_id
  alb_arn_suffix          = module.compute.alb_arn_suffix
  target_group_arn_suffix = module.compute.target_group_arn_suffix
  db_instance_id          = module.database.db_instance_id
  autoscaling_group_name  = module.compute.autoscaling_group_name
  tags                    = local.common_tags
}
