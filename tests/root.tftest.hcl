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
  mock_data "aws_partition" {
    defaults = {
      partition = "aws"
    }
  }
  mock_data "aws_region" {
    defaults = {
      region = "us-east-1"
      name   = "us-east-1"
    }
  }
  mock_data "aws_ssm_parameter" {
    defaults = {
      value = "ami-0123456789abcdef0"
      arn   = "arn:aws:ssm:us-east-1:123456789012:parameter/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
      type  = "String"
    }
  }
}
mock_provider "tls" {}

variables {
  db_password = "not-a-real-password-for-plan-only"
}

run "default_lab_uses_self_signed_certificate" {
  command = plan

  assert {
    condition     = output.certificate_source == "self-signed-acm"
    error_message = "An empty certificate_arn should fall back to the self-signed ACM certificate."
  }
}

run "provided_certificate_skips_self_signed_module" {
  command = plan

  variables {
    certificate_arn = "arn:aws:acm:us-east-1:123456789012:certificate/11111111-2222-3333-4444-555555555555"
  }

  assert {
    condition     = output.certificate_source == "provided-acm"
    error_message = "A supplied certificate_arn should be used without creating a self-signed certificate."
  }
}
