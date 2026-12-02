variable "name" { type = string }
variable "vpc_id" { type = string }
variable "alb_arn_suffix" { type = string }
variable "target_group_arn_suffix" { type = string }
variable "db_instance_id" { type = string }
variable "autoscaling_group_name" { type = string }
variable "tags" { type = map(string) }
