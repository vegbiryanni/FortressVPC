variable "name" { type = string }
variable "db_subnet_ids" { type = list(string) }
variable "db_sg_id" { type = string }
variable "db_name" { type = string }
variable "username" {
  type      = string
  sensitive = true
}
variable "password" {
  type      = string
  sensitive = true
}
variable "instance_class" { type = string }
variable "allocated_storage" { type = number }
variable "enable_deletion_protection" {
  type        = bool
  description = "Enable deletion protection on the RDS instance."
}
variable "skip_final_snapshot" {
  type        = bool
  description = "Skip the final RDS snapshot on destroy."
}
variable "tags" { type = map(string) }
