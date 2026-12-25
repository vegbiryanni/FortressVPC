output "certificate_arn" {
  value       = aws_acm_certificate.self_signed.arn
  description = "ARN of the imported self-signed ACM certificate."
}
