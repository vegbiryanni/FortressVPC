provider "aws" {
  region                      = "us-east-1"
  access_key                  = "terraform-test"
  secret_key                  = "terraform-test"
  skip_credentials_validation = true
  skip_metadata_api_check     = true
  skip_requesting_account_id  = true
}

override_data {
  target = module.compute.data.aws_caller_identity.current
  values = { account_id = "123456789012" }
}

override_data {
  target = module.database.data.aws_caller_identity.current
  values = { account_id = "123456789012" }
}

override_data {
  target = module.endpoints.data.aws_caller_identity.current
  values = { account_id = "123456789012" }
}

override_data {
  target = module.iam.data.aws_caller_identity.current
  values = { account_id = "123456789012" }
}

override_data {
  target = module.observability.data.aws_caller_identity.current
  values = { account_id = "123456789012" }
}

override_data {
  target = module.compute.data.aws_ssm_parameter.al2023
  values = { value = "ami-0123456789abcdef0" }
}

variables {
  db_password = "terraform-test-password"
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
