# Lab-only certificate fallback. The ALB listener needs an ACM certificate ARN; when the caller
# supplies no certificate_arn, this module generates a self-signed certificate and imports it
# into ACM. The private key is stored in Terraform state, so use a real ACM certificate for
# anything beyond a short-lived test account.
resource "tls_private_key" "self_signed" {
  algorithm = "RSA"
  rsa_bits  = 2048
}

resource "tls_self_signed_cert" "self_signed" {
  private_key_pem = tls_private_key.self_signed.private_key_pem

  subject {
    common_name  = "${var.name}.example.internal"
    organization = "FortressVPC Lab"
  }

  validity_period_hours = 2160 # 90 days
  early_renewal_hours   = 168  # re-issue a week before expiry
  allowed_uses          = ["key_encipherment", "digital_signature", "server_auth"]
}

resource "aws_acm_certificate" "self_signed" {
  certificate_body = tls_self_signed_cert.self_signed.cert_pem
  private_key      = tls_private_key.self_signed.private_key_pem
  tags             = merge(var.tags, { Name = "${var.name}-self-signed" })

  lifecycle {
    create_before_destroy = true
  }
}
