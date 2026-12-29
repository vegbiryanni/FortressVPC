provider "aws" {
  region                      = "us-east-1"
  access_key                  = "terraform-test"
  secret_key                  = "terraform-test"
  skip_credentials_validation = true
  skip_metadata_api_check     = true
  skip_requesting_account_id  = true
}

variables {
  name               = "fortressvpc"
  vpc_cidr           = "10.40.0.0/16"
  azs                = ["us-east-1a", "us-east-1b"]
  public_cidrs       = ["10.40.0.0/24", "10.40.1.0/24"]
  app_cidrs          = ["10.40.10.0/24", "10.40.11.0/24"]
  db_cidrs           = ["10.40.20.0/24", "10.40.21.0/24"]
  enable_nat_gateway = false
  tags               = { Project = "FortressVPC" }
}

run "defaults_create_two_az_tiers_without_nat" {
  command = plan

  module {
    source = "./modules/network"
  }

  assert {
    condition     = aws_vpc.this.cidr_block == "10.40.0.0/16"
    error_message = "VPC CIDR must match the input."
  }

  assert {
    condition     = length(aws_subnet.public) == 2 && length(aws_subnet.app) == 2 && length(aws_subnet.db) == 2
    error_message = "Six subnets (two per tier) are required."
  }

  assert {
    condition     = alltrue([for s in aws_subnet.public : s.map_public_ip_on_launch == false]) && alltrue([for s in aws_subnet.app : s.map_public_ip_on_launch == false]) && alltrue([for s in aws_subnet.db : s.map_public_ip_on_launch == false])
    error_message = "No subnet should auto-assign public IP addresses."
  }

  assert {
    condition     = length(aws_nat_gateway.this) == 0 && length(aws_eip.nat) == 0 && length(aws_route.app_nat) == 0
    error_message = "NAT gateways, EIPs and NAT routes must not be created while enable_nat_gateway is false."
  }

  assert {
    condition     = length(aws_default_security_group.locked.ingress) == 0 && length(aws_default_security_group.locked.egress) == 0
    error_message = "The VPC default security group must be locked down."
  }
}

run "nat_enabled_adds_one_gateway_per_az" {
  command = plan

  module {
    source = "./modules/network"
  }

  variables {
    enable_nat_gateway = true
  }

  assert {
    condition     = length(aws_nat_gateway.this) == 2 && length(aws_eip.nat) == 2 && length(aws_route.app_nat) == 2
    error_message = "Enabling NAT should create one EIP, NAT gateway and app route per AZ."
  }
}
