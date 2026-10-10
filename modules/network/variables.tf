variable "name" { type = string }
variable "vpc_cidr" { type = string }
variable "azs" { type = list(string) }
variable "public_cidrs" { type = list(string) }
variable "app_cidrs" { type = list(string) }
variable "db_cidrs" { type = list(string) }
variable "tags" { type = map(string) }

variable "enable_nat_gateway" { type = bool }
