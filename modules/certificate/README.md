# Certificate module

Lab-only fallback for the ALB HTTPS listener. The root module calls this module only when `certificate_arn` is empty.

- Generates an RSA 2048 private key (`tls_private_key`) and a self-signed certificate valid for 90 days (2160 hours), with early renewal one week before expiry and allowed uses `key_encipherment`, `digital_signature`, and `server_auth`.
- The subject common name is `<name>.example.internal`; the certificate is not issued for the ALB DNS name, so browsers and `curl` will report a name mismatch unless `-k` is used.
- Imports the certificate and key into ACM (`aws_acm_certificate`) so the ALB HTTPS listener can reference a normal ACM ARN.

**Caveat:** the private key is stored in Terraform state. Use a real ACM certificate via `certificate_arn` for anything other than a disposable test account, and keep state encrypted and access-controlled.

Output: `certificate_arn` (the imported ACM certificate ARN).
