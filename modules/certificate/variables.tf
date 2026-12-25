variable "name" {
  type        = string
  description = "Short name used for the certificate subject and tags."
}

variable "tags" {
  type        = map(string)
  description = "Tags applied to the imported ACM certificate."
}
