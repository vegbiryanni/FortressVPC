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
variable "tags" { type = map(string) }
