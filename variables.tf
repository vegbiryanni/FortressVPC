variable "aws_region" {
  type    = string
  default = "us-east-1"
  validation {
    condition     = can(regex("^[a-z]{2}(-gov)?-[a-z]+-[0-9]+$", var.aws_region))
    error_message = "aws_region must use an AWS Region identifier such as us-east-1."
  }
}
variable "enable_nat_gateway" {
  type        = bool
  description = "Create one billable NAT Gateway per AZ for optional general app egress. Leave disabled to keep the application subnets without an internet route."
  default     = false
}
variable "project_name" {
  type    = string
  default = "fortressvpc"
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{2,20}$", var.project_name))
    error_message = "Use 3-21 lowercase letters, digits, and hyphens; start with a letter."
  }
}
variable "environment_name" {
  type        = string
  description = "Short environment label used in resource tags."
  default     = "example"
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,15}$", var.environment_name))
    error_message = "environment_name must be 2-16 lowercase letters, digits, or hyphens and start with a letter."
  }
}
variable "vpc_cidr" {
  type    = string
  default = "10.40.0.0/16"
  validation {
    condition     = try(!strcontains(var.vpc_cidr, ":") && cidrhost(var.vpc_cidr, 0) == split("/", var.vpc_cidr)[0] && ((startswith(cidrhost(var.vpc_cidr, 0), "10.") && startswith(cidrhost(var.vpc_cidr, -1), "10.")) || (can(regex("^172\\.(1[6-9]|2[0-9]|3[01])\\.", cidrhost(var.vpc_cidr, 0))) && can(regex("^172\\.(1[6-9]|2[0-9]|3[01])\\.", cidrhost(var.vpc_cidr, -1)))) || (startswith(cidrhost(var.vpc_cidr, 0), "192.168.") && startswith(cidrhost(var.vpc_cidr, -1), "192.168."))), false)
    error_message = "vpc_cidr must be a canonical IPv4 network wholly within RFC1918 private address space."
  }
}
variable "availability_zones" {
  type    = list(string)
  default = ["us-east-1a", "us-east-1b"]
  validation {
    condition     = length(var.availability_zones) == 2 && length(distinct(var.availability_zones)) == 2
    error_message = "Exactly two distinct AZs are required."
  }
}
variable "public_subnet_cidrs" {
  type    = list(string)
  default = ["10.40.0.0/24", "10.40.1.0/24"]
}
variable "app_subnet_cidrs" {
  type    = list(string)
  default = ["10.40.10.0/24", "10.40.11.0/24"]
}
variable "db_subnet_cidrs" {
  type    = list(string)
  default = ["10.40.20.0/24", "10.40.21.0/24"]
}
variable "db_name" {
  type    = string
  default = "fortress"
  validation {
    condition     = can(regex("^[A-Za-z][A-Za-z0-9]{0,62}$", var.db_name))
    error_message = "db_name must start with a letter and use at most 63 letters or digits."
  }
}
variable "db_username" {
  type      = string
  sensitive = true
  default   = "fortressadmin"
  validation {
    condition     = can(regex("^[A-Za-z][A-Za-z0-9_]{0,62}$", var.db_username))
    error_message = "db_username must start with a letter and contain at most 63 letters, digits, or underscores."
  }
}
variable "db_password" {
  type        = string
  sensitive   = true
  description = "RDS master password. Supply through TF_VAR_db_password and keep it out of version control."
}
variable "db_instance_class" {
  type    = string
  default = "db.t4g.micro"
  validation {
    condition     = startswith(var.db_instance_class, "db.")
    error_message = "db_instance_class must be an RDS DB instance class such as db.t4g.micro."
  }
}
variable "db_allocated_storage" {
  type    = number
  default = 20
  validation {
    condition     = var.db_allocated_storage >= 20 && var.db_allocated_storage <= 100
    error_message = "db_allocated_storage must be between 20 and the configured 100 GiB autoscaling cap."
  }
}
variable "app_instance_type" {
  type    = string
  default = "t3.micro"
}
variable "app_port" {
  type    = number
  default = 8080
  validation {
    condition     = var.app_port >= 1 && var.app_port <= 65535
    error_message = "app_port must be between 1 and 65535."
  }
}
variable "certificate_arn" {
  type        = string
  description = "Existing ACM certificate ARN for the HTTPS listener. Leave empty to generate and import a self-signed lab certificate (private key is stored in Terraform state)."
  default     = ""
  validation {
    condition     = var.certificate_arn == "" || can(regex("^arn:aws[a-z-]*:acm:[a-z0-9-]+:[0-9]{12}:certificate/.+$", var.certificate_arn))
    error_message = "certificate_arn must be empty or an ACM certificate ARN in an AWS partition."
  }
}
variable "enable_deletion_protection" {
  type        = bool
  description = "Enable deletion protection on the ALB and RDS instance. Kept false for a disposable lab; set true for production."
  default     = false
}
variable "skip_final_snapshot" {
  type        = bool
  description = "Skip the final RDS snapshot on destroy. Defaults to true for a disposable lab; set false when you want a final snapshot."
  default     = true
}
variable "alb_logs_force_destroy" {
  type        = bool
  description = "Allow terraform destroy to delete the ALB access-log bucket and its objects. Defaults to true for a disposable lab; set false to preserve logs."
  default     = true
}
variable "tags" {
  type    = map(string)
  default = { Project = "FortressVPC", ManagedBy = "Terraform" }
}
