variable "name" { type = string }
variable "vpc_id" { type = string }
variable "app_subnet_ids" { type = list(string) }
variable "app_cidrs" { type = list(string) }
variable "app_route_table_ids" { type = list(string) }
variable "tags" { type = map(string) }
