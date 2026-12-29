provider "aws" {
  region                      = "us-east-1"
  access_key                  = "terraform-test"
  secret_key                  = "terraform-test"
  skip_credentials_validation = true
  skip_metadata_api_check     = true
  skip_requesting_account_id  = true
}

variables {
  name = "fortressvpc"
  tags = { Project = "FortressVPC" }
}

run "generates_rsa_self_signed_certificate_for_acm_import" {
  command = plan

  module {
    source = "./modules/certificate"
  }

  assert {
    condition     = tls_private_key.self_signed.algorithm == "RSA" && tls_private_key.self_signed.rsa_bits == 2048
    error_message = "The self-signed key should be RSA 2048 for broad ALB/browser compatibility."
  }

  assert {
    condition     = tls_self_signed_cert.self_signed.validity_period_hours == 2160 && contains(tls_self_signed_cert.self_signed.allowed_uses, "server_auth")
    error_message = "The certificate should be valid for 90 days and allowed for server authentication."
  }

  assert {
    condition     = one(tls_self_signed_cert.self_signed.subject).common_name == "fortressvpc.example.internal"
    error_message = "The certificate common name should use the project name."
  }

  assert {
    condition     = aws_acm_certificate.self_signed.tags["Name"] == "fortressvpc-self-signed"
    error_message = "The imported ACM certificate should be tagged."
  }
}
