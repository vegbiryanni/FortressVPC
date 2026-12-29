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
  vpc_id             = "vpc-0123456789abcdef0"
  endpoint_sg_id     = "sg-0123456789abcdef0"
  s3_prefix_list_id  = "pl-0123456789abcdef0"
  enable_nat_gateway = false
  app_port           = 8080
  db_port            = 5432
  tags               = { Project = "FortressVPC" }
}

run "default_rules_limit_ingress_and_egress" {
  command = plan

  module {
    source = "./modules/security"
  }

  assert {
    condition     = aws_vpc_security_group_ingress_rule.alb_https.from_port == 443 && aws_vpc_security_group_ingress_rule.alb_https.to_port == 443 && aws_vpc_security_group_ingress_rule.alb_https.cidr_ipv4 == "0.0.0.0/0"
    error_message = "The ALB should expose only public HTTPS on 443."
  }

  assert {
    condition     = aws_vpc_security_group_ingress_rule.alb_http_redirect.from_port == 80 && aws_vpc_security_group_ingress_rule.alb_http_redirect.to_port == 80 && aws_vpc_security_group_ingress_rule.alb_http_redirect.cidr_ipv4 == "0.0.0.0/0"
    error_message = "The ALB should expose public HTTP on 80 for redirect only."
  }

  assert {
    condition     = aws_vpc_security_group_ingress_rule.app_from_alb.from_port == 8080 && aws_vpc_security_group_ingress_rule.app_from_alb.to_port == 8080
    error_message = "The app tier must accept traffic on app_port from the ALB security group."
  }

  assert {
    condition     = aws_vpc_security_group_ingress_rule.db_from_app.from_port == 5432 && aws_vpc_security_group_ingress_rule.db_from_app.to_port == 5432
    error_message = "The database tier must accept PostgreSQL only from the app security group."
  }

  assert {
    condition     = length(aws_vpc_security_group_egress_rule.app_https_via_optional_nat) == 0
    error_message = "No open internet egress rule should exist while NAT is disabled."
  }

  assert {
    condition     = aws_vpc_security_group_egress_rule.app_to_db.from_port == 5432 && aws_vpc_security_group_egress_rule.app_to_endpoint.from_port == 443 && aws_vpc_security_group_egress_rule.alb_to_app.from_port == 8080
    error_message = "Tier-to-tier and endpoint egress rules should stay restricted to the documented ports."
  }
}

run "nat_enabled_adds_https_egress_rule" {
  command = plan

  module {
    source = "./modules/security"
  }

  variables {
    enable_nat_gateway = true
  }

  assert {
    condition     = length(aws_vpc_security_group_egress_rule.app_https_via_optional_nat) == 1 && aws_vpc_security_group_egress_rule.app_https_via_optional_nat[0].cidr_ipv4 == "0.0.0.0/0"
    error_message = "Enabling NAT should add the explicit HTTPS egress rule."
  }
}
