# FortressVPC validation report

The December 25, 2026 review used Terraform 1.16.5 on Windows. The tables below list configuration checks, service responses and accepted scanner exceptions.

## 1. Check results

| Check | Result | Evidence/notes |
|---|---|---|
| `terraform fmt -check -recursive` | Passed | Terraform v1.16.5. |
| `terraform init -backend=false -input=false -lockfile=readonly` | Passed | `.terraform.lock.hcl` is committed with `hashicorp/aws` 6.74.0 and `hashicorp/tls` 4.4.2. |
| `terraform validate -no-color` | Passed | "Success! The configuration is valid." Provider schema validation of every module and root. |
| `terraform test -no-color` | 16 runs passed, 47 assertions, 0 failed | Eight test files cover certificate selection, routing, traffic rules, compute, database settings, endpoints and observability. |
| `tflint --init` + `tflint --recursive` | Passed, 0 issues | TFLint v0.66.0 with `tflint-ruleset-aws` 0.50.0. |
| `checkov -d . --framework terraform --config-file .checkov.yaml` | Passed, 277 checks passed, 0 failed, 15 skipped | Checkov 3.4.17, 81 Terraform resources/blocks evaluated, 0 parsing errors. Every skip is an inline `#checkov:skip=<id>:<reason>` comment next to the resource (see section 2). |
| `trivy config --severity HIGH,CRITICAL --exit-code 1 --ignorefile .trivyignore.yaml --skip-dirs .terraform .` | Passed, 0 HIGH/CRITICAL | Trivy 0.77.0. Two documented exceptions in `.trivyignore.yaml` (`AVD-AWS-0053` public ALB, `AVD-AWS-0132` SSE-S3 log bucket); both are intentional design decisions also noted for Checkov. |
| Python HTTP service | Passed | Python 3.12 ran the HTTP service extracted from `user_data.sh.tpl`. `GET /health` returned `200 ok` with `X-Content-Type-Options: nosniff`, `GET /` served the status page and `GET /missing` returned 404. |
| Repository/doc review | Completed | Compared module wiring, route/SG rules, endpoint inventory, IAM policy documents, CI workflow, and docs to the current configuration. |

`tflint --init` downloaded the AWS ruleset plugin into the local `.tflint.d` cache; that cache, `.terraform/`, and `*.tfvars` are ignored and not part of the repository.

## 2. Findings remediated or explicitly accepted

### 2.1 Remediated in the 2026-12-25 deployability build

| Finding | Resolution |
|---|---|
| Target health endpoint | The launch template starts the Python service in `modules/compute/user_data.sh.tpl` under systemd. It handles `/health` and `/` on `app_port`. |
| Target group and health check used HTTPS before TLS termination moved to the ALB | Target group and health check now use HTTP on `app_port` (8080); TLS terminates at the ALB. The ALB SG → app SG rule was updated to 8080 to match. |
| Certificate selection for the HTTPS listener | Added `modules/certificate`: when `certificate_arn` is empty, a self-signed RSA 2048 certificate (90 days, early renewal) is generated and imported into ACM. Private key lives in Terraform state (documented lab-only caveat). |
| ALB only had an HTTPS listener; plain HTTP failed | Added ALB HTTP/80 listener returning an HTTP 301 redirect to HTTPS and a public port-80 ingress rule on the ALB SG only. |
| `terraform destroy` would be blocked by production-style safeguards | Added variables `enable_deletion_protection` (default `false`), `skip_final_snapshot` (default `true`), and `alb_logs_force_destroy` (default `true`), documented as lab defaults to flip for production. |
| Automated configuration coverage | The suite in `tests/` checks root module behavior and individual module settings. |
| CI coverage | The [workflow](../.github/workflows/iac-static.yml) runs Terraform tests, pins TFLint at v0.66.0 and scans the configuration with Trivy. |
| `cidrcontains` is not a Terraform function; VPC/subnet validation failed at plan time | Rewrote `vpc_cidr` validation using CIDR host arithmetic and RFC1918 prefix checks; rewrote network module subnet containment/overlap preconditions using inclusive IPv4 integer ranges. Covered by network tests. |
| AWS provider 6.x rejected `manage_master_user_password = false` alongside `password` | Removed the conflicting attribute from `aws_db_instance`. |
| Missing `versions.tf` in modules | Added to all 8 modules; root `versions.tf` adds `hashicorp/tls ~> 4.0`. |

### 2.2 Remediated in the earlier static-hardening pass

| Finding | Resolution |
|---|---|
| Deprecated `data.aws_region.current.name` (Terraform validate warnings) | Replaced with `data.aws_region.current.region` across 5 modules. |
| CKV_AWS_300: S3 lifecycle missing abort-incomplete-multipart-upload | Added `abort_incomplete_multipart_upload { days_after_initiation = 1 }` to the ALB access-log bucket lifecycle. |
| CKV_AWS_21: ALB access-log bucket unversioned | Enabled versioning with `noncurrent_version_expiration { noncurrent_days = 7 }` alongside the 90-day expiry. |
| CKV_AWS_118: RDS enhanced monitoring disabled | Added a scoped `monitoring.rds.amazonaws.com` assume-role (trust restricted by `aws:SourceAccount`) with the AWS-managed `AmazonRDSEnhancedMonitoringRole` policy and `monitoring_interval = 60`. |
| CKV_AWS_161: RDS IAM authentication disabled | `iam_database_authentication_enabled = true` (password login still works; this only makes IAM auth available). |
| CKV_AWS_354: Performance Insights not encrypted with a CMK | `performance_insights_kms_key_id = aws_kms_key.db.arn` (reuses the existing RDS CMK). |

### 2.3 Accepted exceptions

Checkov inline skips (15 total):

| Check | Resource | Reason |
|---|---|---|
| CKV_AWS_109, CKV_AWS_356 | `database` KMS key policy, `observability` KMS key policy | KMS key policies are evaluated against the key itself: `resources = ["*"]` means this key, and `kms:PutKeyPolicy` / account-root administration are required for a recoverable CMK. |
| CKV_AWS_338 | Flow Logs CloudWatch log group | 90-day retention is the documented cost decision; not a functional requirement. |
| CKV_AWS_260 | `security` ALB HTTP/80 ingress rule | Port 80 is open only on the ALB security group; the ALB listener returns an HTTP 301 redirect to HTTPS and never serves content over HTTP. |
| CKV2_AWS_28 | `compute` ALB | Evaluate WAF rules and recurring costs for each application. |
| CKV2_AWS_62, CKV_AWS_144, CKV_AWS_18, CKV_AWS_145 | ALB access-log S3 bucket | No consumers need S3 event notifications; the bucket is regional by design (no replication); logging the log bucket would require a second logging bucket; SSE-S3 is the documented default and a CMK adds monthly cost. |
| CKV2_AWS_5 | `security` ALB/app/db security groups | The SGs are attached cross-module (ALB in `compute`, launch template in `compute`, RDS in `database`); Checkov's graph check cannot see those references. |
| CKV2_AWS_11 | `network` VPC | VPC Flow Logs for this VPC are created in `observability` (cross-module graph reference). |

Trivy config exceptions (`.trivyignore.yaml`, 2 entries):

| Check | Resource | Reason |
|---|---|---|
| AVD-AWS-0053 | `modules/compute/main.tf` (`aws_lb.this`) | The ALB is intentionally internet-facing. Only HTTPS/443 serves content; HTTP/80 is a 301 redirect to HTTPS, and targets sit in private subnets. |
| AVD-AWS-0132 | `modules/compute/main.tf` (ALB access-log bucket) | The log bucket deliberately uses SSE-S3; a customer-managed KMS key adds a monthly CMK charge. Public access is blocked and logs expire after 90 days. |

Account-level monitoring, identity federation, WAF rules, custom NACLs, centralized log storage and alert destinations are separate operational decisions.

## 3. Operational checklist

- Self-signed certificate import into ACM and acceptance by the ALB HTTPS listener; browser/`curl` name mismatch and `-k` behavior.
- ALB HTTP/80 → HTTPS 301 redirect behavior.
- ALB access-log delivery and bucket policy acceptance.
- ALB target health through the user-data demo service (`GET /health` → 200) and systemd startup on Amazon Linux 2023.
- `curl -k https://<alb_dns_name>/health` and `/` end to end.
- Verify PostgreSQL connectivity and authentication from EC2 with a TLS-enabled database client.
- Session Manager connectivity, SSM Agent registration, and regional endpoint availability.
- S3 endpoint access to AWS-managed content and SSM Patch Manager behavior.
- Flow Log delivery status, CloudWatch alarm metrics, KMS service use, and log retention behavior.
- Enhanced Monitoring metrics delivery (requires the `rds-monitoring` role to be assumable by `monitoring.rds.amazonaws.com` in the target account).
- `terraform destroy` with the lab defaults (deletion protection off, final snapshot skipped, log bucket force-destroyed).
- Check outbound HTTPS routing in each application subnet when NAT is enabled.

## 4. Regional prerequisites

- The selected Region supports the configured AMI parameter and each selected interface endpoint; `ec2messages` is not supported in Regions launched in 2024 or later.
- S3 bucket names are globally available and the ALB logging bucket policy conforms to the selected partition/Region.
- AWS service authorization supports the endpoint/IAM action and condition combinations as written.
- The self-signed certificate's imported key/certificate are accepted by ACM and the ALB in the target Region/account; or a supplied `certificate_arn` exists in the same Region.
- RDS engine version/class, Multi-AZ availability, and all current pricing are available in the selected Region.
- Include NAT, interface endpoints, ALB, RDS, KMS, CloudWatch, S3 log storage, backups and transfer in the budget.

See the [deployment and cleanup guide](../README.md#deploy-and-destroy) for commands and a cost estimate.
