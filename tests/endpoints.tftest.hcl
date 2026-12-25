mock_provider "aws" {
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "123456789012"
      arn        = "arn:aws:iam::123456789012:user/test"
      user_id    = "AIDAEXAMPLE"
    }
  }
  mock_data "aws_region" {
    defaults = {
      region = "us-east-1"
      name   = "us-east-1"
    }
  }
  mock_data "aws_partition" {
    defaults = {
      partition = "aws"
    }
  }
}

variables {
  name                = "fortressvpc"
  vpc_id              = "vpc-0123456789abcdef0"
  app_subnet_ids      = ["subnet-0aaa", "subnet-0bbb"]
  app_cidrs           = ["10.40.10.0/24", "10.40.11.0/24"]
  app_route_table_ids = ["rtb-0aaa", "rtb-0bbb"]
  tags                = { Project = "FortressVPC" }
}

run "creates_three_interface_endpoints_and_one_s3_gateway_endpoint" {
  command = plan

  module {
    source = "./modules/endpoints"
  }

  assert {
    condition     = length(aws_vpc_endpoint.interface) == 3 && alltrue([for name in ["ssm", "ssmmessages", "ec2messages"] : contains(keys(aws_vpc_endpoint.interface), name)])
    error_message = "SSM, SSM Messages and EC2 Messages interface endpoints are required."
  }

  assert {
    condition     = alltrue([for endpoint in aws_vpc_endpoint.interface : endpoint.vpc_endpoint_type == "Interface" && endpoint.private_dns_enabled == true && length(endpoint.subnet_ids) == 2])
    error_message = "Interface endpoints should use private DNS in both app subnets."
  }

  assert {
    condition     = aws_vpc_endpoint.s3.vpc_endpoint_type == "Gateway" && length(aws_vpc_endpoint.s3.route_table_ids) == 2
    error_message = "The S3 endpoint should be a gateway endpoint associated with both app route tables."
  }
}
