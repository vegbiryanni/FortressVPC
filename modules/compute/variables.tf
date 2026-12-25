variable "name" { type = string }
variable "vpc_id" { type = string }
variable "public_subnet_ids" { type = list(string) }
variable "app_subnet_ids" { type = list(string) }
variable "alb_sg_id" { type = string }
variable "app_sg_id" { type = string }
variable "instance_profile_name" { type = string }
variable "app_instance_type" { type = string }
variable "app_port" { type = number }
variable "certificate_arn" { type = string }
variable "enable_deletion_protection" {
  type        = bool
  description = "Enable deletion protection on the ALB."
}
variable "alb_logs_force_destroy" {
  type        = bool
  description = "Allow deletion of the ALB access-log bucket and its objects during destroy."
}
variable "tags" { type = map(string) }
