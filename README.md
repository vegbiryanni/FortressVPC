# FortressVPC

[![IaC static checks](https://github.com/vegbiryanni/FortressVPC/actions/workflows/iac-static.yml/badge.svg)](https://github.com/vegbiryanni/FortressVPC/actions/workflows/iac-static.yml)

A security-first, three-tier AWS network architecture expressed in Terraform. It includes a tiny demo health service, a self-signed ACM certificate fallback, destroy-friendly lab defaults, a mocked-provider `terraform test` suite, and CI static gates. **It creates billable AWS resources if applied and has not been deployed by the author**; read [Deploy and destroy](#deploy-and-destroy) and the cost table first.

## Architecture documents

- [Architecture Blueprint v1.1](docs/architecture-blueprint-v1.1.md) and [v1](docs/architecture-blueprint-v1.md) record the original design charter. The v1.1 amendment supersedes v1 where they differ; where either blueprint says "no application" or "HTTPS target group", the current implementation described in this README is authoritative.
- [Validation report](docs/validation-report.md): checks run, findings fixed, accepted exceptions, and runtime checks still pending.
- [AWS service architecture diagram](docs/architecture-diagram.svg) shows the subnet layout and traffic paths.

![FortressVPC AWS three-tier architecture diagram](docs/architecture-diagram.svg)

```text
Internet clients --HTTPS/443--> Public ALB (2 public subnets; HTTP/80 redirects to 443)
                                   |  ALB SG -> app SG, HTTP/8080 /health
                                   v
                               EC2 Auto Scaling (2 t3.micro, 2 private app subnets)
                                   |  demo health service (no DB client)
                                   |  app SG -> DB SG, TCP/5432
                                   v
                               Private RDS PostgreSQL 16 Multi-AZ (2 isolated DB subnets)

EC2 --TLS/443--> SSM, SSM Messages, EC2 Messages interface endpoints
EC2 --HTTPS----> S3 gateway endpoint (SSM managed content only)
No internet egress from app/DB by default. Optional NAT is off by default.
```

## Repository layout

- `versions.tf`, `.terraform-version`: Terraform `= 1.16.5`, AWS provider `= 6.74.0`, TLS provider `~> 4.0`. `.terraform.lock.hcl` is committed (`hashicorp/aws` 6.74.0, `hashicorp/tls` 4.4.2). Every module carries its own `versions.tf`.
- `provider.tf`, `main.tf`, `variables.tf`, `outputs.tf`: provider and module composition. Outputs include `alb_url`, `alb_dns_name`, `certificate_source`, `rds_endpoint`, and subnet IDs.
- `modules/network`: VPC, six subnets across two AZs, per-AZ app route tables, public/isolated route tables, IGW, locked default SG, and optional per-AZ NAT.
- `modules/endpoints`: S3 gateway endpoint and SSM / SSM Messages / EC2 Messages interface endpoints with policy and SG.
- `modules/security`: explicit ALB, app, endpoint, and database SG rules (HTTP/80 is redirect-only; app traffic only from the ALB SG; DB traffic only from the app SG).
- `modules/iam`: EC2 instance role with SSM channel and regional S3 permissions for Session Manager.
- `modules/certificate`: when `certificate_arn` is empty, generates an RSA 2048 self-signed certificate and imports it into ACM so the HTTPS listener can be created without owning a domain. Lab-only; the private key is stored in Terraform state.
- `modules/compute`: internet-facing ALB (HTTPS 443 with TLS 1.3-capable policy, HTTP 80 to HTTPS 301 redirect), protected S3 access-log bucket, HTTP target group with `/health`, encrypted IMDSv2-only launch template, and 2-AZ CPU target-tracking ASG. User data starts a small Python 3 systemd service (`/opt/fortressvpc/demo.py`, `GET /health` and `GET /`) using only Amazon Linux 2023's built-in runtime; no internet egress is needed.
- `modules/database`: Multi-AZ PostgreSQL 16 RDS in isolated subnets, customer-managed KMS key, TLS-enforcing parameter group, 7-day backups, KMS-encrypted Performance Insights, Enhanced Monitoring (60 s) via a scoped IAM role, IAM database authentication enabled, log exports, and configurable deletion protection/final snapshot.
- `modules/observability`: KMS-encrypted VPC Flow Logs (90-day retention) and seven CloudWatch alarms.
- `tests/`: 8 `*.tftest.hcl` files with 16 test runs and 47 assertions. Mocked `aws`/`tls` providers (`terraform test`, no AWS credentials) cover root composition, the certificate fallback, and every module's plan-time configuration.
- `.github/workflows/iac-static.yml`: CI runs `terraform fmt`, backendless `init`, `validate`, `test`, TFLint, Checkov, and a Trivy config scan. No AWS credentials, plan, or apply are used.
- `.trivyignore.yaml`: two documented Trivy config exceptions (intentional public ALB; SSE-S3 on the ALB access-log bucket) mirroring the inline Checkov skips. Every other exception is an inline `#checkov:skip=<id>:<reason>` comment on the resource.

## Deploy and destroy

Requirements: Terraform 1.16.5, AWS credentials for a sandbox account, an approved budget, and `curl` (or a browser). Only ALB, EC2/EBS, RDS, interface endpoints, KMS, CloudWatch, and S3 logs are created; **NAT is not created** with the default `enable_nat_gateway = false`.

```sh
cp terraform.tfvars.example terraform.tfvars
export TF_VAR_db_password="$(openssl rand -base64 24)"   # or use an untracked tfvars/env mechanism
terraform init
terraform plan -out=fortressvpc.tfplan
terraform apply fortressvpc.tfplan
terraform output alb_url
curl -k "$(terraform output -raw alb_url)/health"        # expect: ok
```

Notes for a first deployment:

- The first `terraform apply` takes several minutes (RDS Multi-AZ and the ALB are slow). Wait 2-3 minutes after apply for the ASG instances to boot and pass the `/health` target check before expecting `curl` or the ALB DNS name to answer.
- With `certificate_arn = ""` Terraform imports a self-signed certificate into ACM; browsers warn until you bypass the warning, and `curl -k` is expected. Supply a real ACM certificate ARN in `certificate_arn` to avoid this.
- A tiny demo page is served at `/` with the instance hostname; `/health` returns `200 ok`. The demo does not connect to RDS. PostgreSQL internals, Session Manager, alarm delivery, and AWS-side IAM behavior are only exercised by a real deployment.
- Default lab settings: `enable_deletion_protection = false`, `skip_final_snapshot = true`, `alb_logs_force_destroy = true`. That keeps `terraform destroy` working. For production, set deletion protection to `true`, `skip_final_snapshot = false`, and log-bucket force-destroy to `false`; if you do that, disable deletion protection and take care of logs/snapshots before destroying.
- `terraform destroy` removes the created resources. KMS keys enter a 30-day pending-deletion window; if you used a provided ACM certificate, the self-signed module is not created and nothing certificate-related is deleted. Always check the plan before applying or destroying.
- `db_password` and the generated TLS private key (when using the self-signed fallback) live in Terraform state. Use encrypted remote state and a secret mechanism for anything beyond a disposable test account.

### Approximate cost

Approximate us-east-1 on-demand list prices (December 2026, excluding tax and free-tier credits) for the default tfvars; verify current prices with the AWS Pricing Calculator and set an AWS Budgets alert before applying.

| Item | Approx. monthly |
| --- | --- |
| 3 SSM interface endpoints x 2 AZs (`$0.01` per AZ-hour each) | ~$44 |
| ALB (hourly + low-traffic LCU) | ~$17-19 |
| 2 x t3.micro + 24 GiB gp3 EBS | ~$17 |
| RDS db.t4g.micro Multi-AZ + 40 GiB gp3 (Multi-AZ storage billed twice) | ~$28-31 |
| 2 KMS customer-managed keys | $2 |
| CloudWatch alarms, Flow Logs, Enhanced Monitoring, S3 access logs | ~$2-3 |
| **Total if left running** | **~$105-120/month (~$3.50-4/day)** |

A 3-day test is roughly $11-15. The interface endpoints and RDS Multi-AZ dominate the bill. For a shorter/cheaper test, temporarily setting `multi_az = false` and removing the SSM interface endpoints (which sacrifices Session Manager access) reduces the estimate to roughly $50-55/month, but those are code changes and the committed configuration stays Multi-AZ. `enable_nat_gateway = true` adds two NAT Gateways and data processing (about $66/month before data) and is not recommended for a short test.

## Security and cost boundaries

- Public ingress is limited to the ALB: HTTPS/443 (and HTTP/80, which only returns a 301 redirect to HTTPS). App instances have no public IP; RDS is private and reachable only from the app SG on 5432.
- Default app egress is limited to the database, the interface-endpoint SG, and the S3 prefix list. `enable_nat_gateway` defaults to `false`.
- ALB access logs use a versioned SSE-S3 bucket with all public access blocked, 90-day expiration, and 7-day noncurrent-version expiry. Flow Logs use a KMS-encrypted CloudWatch group with 90-day retention.
- The demo service is intentionally minimal: it serves `/health` and `/` only, runs as a `DynamicUser` systemd service, and does not use RDS, KMS, or S3. It exists so the ALB target group becomes healthy and the deployed stack serves a page end to end.
- Interface endpoints have per-AZ hourly/data charges when deployed. The Logs and KMS endpoints are deliberately omitted because the design configures no in-instance log agent or KMS API client.
- `db_password` is sensitive in Terraform, but state contains it. The example tfvars omits the password; supply it at apply time via `TF_VAR_db_password` or an untracked tfvars file. No real secret belongs in source control.
- Self-signed certificate private keys live in Terraform state. Use a real ACM certificate (`certificate_arn`) for anything other than a disposable test account.
- CloudTrail, AWS Config, GuardDuty, Security Hub, WAF, custom NACLs, a central log archive, operator federation/MFA, alert destinations, and incident response are account-level or out-of-scope controls not implemented here. WAF and a CMK for the log bucket are documented exceptions (recurring cost).
- No AWS resource is free to run indefinitely by assumption. ALB, EC2/EBS, RDS/Multi-AZ, endpoint ENIs, NAT, KMS, CloudWatch, S3 logs, backups, and transfer may incur charges.

## Static validation and tests

Use Terraform 1.16.5 as pinned in `.terraform-version`.

```sh
terraform fmt -check -recursive
terraform init -backend=false -input=false -lockfile=readonly
terraform validate -no-color
terraform test -no-color
tflint --init && tflint --recursive
checkov -d . --framework terraform --config-file .checkov.yaml
trivy config --severity HIGH,CRITICAL --exit-code 1 --ignorefile .trivyignore.yaml --skip-dirs .terraform .
```

**Last local run (2026-12-25, Terraform 1.16.5, TFLint 0.66.0 + aws ruleset 0.50.0, Checkov 3.4.17, Trivy 0.77.0):**

- `terraform fmt -check -recursive`, `terraform init -backend=false -lockfile=readonly`, and `terraform validate` passed with no warnings.
- `terraform test` passed: **16 test runs, 47 assertions, 0 failed** using mocked providers (no AWS credentials).
- TFLint reported **0 issues**.
- Checkov reported **277 passed / 0 failed / 15 skipped** over **81 resources**, 0 parsing errors. All skips are inline, justified comments.
- Trivy config scan passed with **0 HIGH/CRITICAL** findings after the two documented exceptions in `.trivyignore.yaml`.

The hardened configuration also fixed issues found while making the plan runnable: `cidrcontains` is not a Terraform function (VPC/subnet validation now uses CIDR range arithmetic instead and is exercised by tests), an AWS provider 6.x conflict between `password` and `manage_master_user_password` was removed, and the target group/certificate/user-data gaps that previously prevented a healthy deployment were closed.

`terraform plan` against real AWS needs credentials and resolves live data sources; it was not run here because no AWS account was used. Static checks and mocked tests cannot prove runtime connectivity, AWS policy behavior, or actual cost. See [docs/validation-report.md](docs/validation-report.md) for details.

## License

MIT; see [LICENSE](LICENSE).
