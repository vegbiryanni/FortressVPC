variable "name" { type = string }
variable "vpc_id" { type = string }
variable "endpoint_sg_id" { type = string }
variable "s3_prefix_list_id" { type = string }
variable "enable_nat_gateway" { type = bool }
variable "app_port" { type = number }
variable "db_port" { type = number }
variable "tags" { type = map(string) }
