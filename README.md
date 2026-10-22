# FortressVPC

A security-first, three-tier AWS network architecture expressed in Terraform. This repository is for static review and security study. It has **not** been deployed. The project budget is ₹0, so do not run `terraform apply` or create AWS resources.

## Architecture documents

1. Read [Architecture Blueprint v1](docs/architecture-blueprint-v1.md) for the initial project charter.
2. Read [Network and Security Blueprint v1.1](docs/architecture-blueprint-v1.1.md) for the detailed topology, CIDRs, route matrix, SG matrix, endpoint decisions, IAM permissions, threat-to-control matrix, and NAT trade-off. The v1.1 amendment supersedes earlier implementation details where they differ.
3. See [Validation report](docs/validation-report.md) for checks run, remaining findings, runtime-only checks, and offline assumptions.
4. Open the [AWS service architecture diagram](docs/architecture-diagram.svg) for the subnet layout and traffic paths. It uses the [AWS Architecture Icons](https://aws.amazon.com/architecture/icons/) and marks optional NAT as disabled by default.

![FortressVPC AWS three-tier architecture diagram](docs/architecture-diagram.svg)

Solid arrows show client and application traffic. Dashed arrows show private service, management, and logging paths. The amber dotted route shows optional NAT egress, which is disabled by default.

```text
 Internet clients ──HTTPS/443──> Public ALB (2 public subnets; IGW route)
                                      │ ALB SG → app SG, TCP/8080
                                      ▼
                                  EC2 Auto Scaling
                               2 private app subnets
                                 │ app SG → DB SG
                                 │ TCP/5432
                                 ▼
                              Private RDS PostgreSQL
                               2 isolated DB subnets

 EC2 ──TLS/443──> SSM and SSM Messages interface endpoints
 EC2 ───────────> S3 gateway endpoint (SSM managed content only)
 App/DB routes: no internet by default. Optional NAT is disabled by default.
```

## Repository layout

- `versions.tf`, `.terraform-version`: exact Terraform/AWS provider version pins. `.terraform.lock.hcl` still needs to be generated and committed after registry access is available; see the validation report.
- `provider.tf`, root `main.tf`, `variables.tf`, `outputs.tf`: provider and module composition.
- `modules/network`: VPC, six subnets, per-AZ app route tables, public/isolated route tables, IGW, and optional per-AZ NAT.
- `modules/endpoints`: S3 gateway endpoint and SSM/SSM Messages/legacy EC2 Messages PrivateLink endpoints with policy and SG.
- `modules/security`: explicit ALB, application, endpoint egress, and database SG rules.
- `modules/iam`: EC2 instance role with SSM channel and regional S3 permissions; Flow Logs role is in observability.
- `modules/compute`: ALB, protected S3 access-log bucket, launch template, and ASG.
- `modules/database`: Multi-AZ PostgreSQL RDS, isolated subnet group, encryption key, backup and deletion controls.
- `modules/observability`: encrypted VPC Flow Logs and CloudWatch alarms.
- Every module has a `README.md` explaining purpose and assumptions.
- `.github/workflows/iac-static.yml`, `.tflint.hcl`, `.checkov.yaml`: no-credential static checks; CI never plans or applies.

## Security and cost boundaries

- Only ALB HTTPS is public. Instances have no public IP. RDS is private and reachable only from the app SG on PostgreSQL/TCP 5432.
- Default app egress is limited to the database and approved service endpoints. `enable_nat_gateway` defaults to `false`. Enabling it creates two chargeable NAT Gateways and permits app TCP/443 egress to the internet; database routing remains isolated.
- Interface endpoints have per-AZ hourly/data charges if deployed. The Logs and KMS endpoints are deliberately omitted because this design configures no in-instance log agent or KMS API client. Their role in optional Session Manager features is documented in the blueprint.
- ALB access logs use an SSE-S3 bucket with public access blocked and 90-day expiration. Flow Logs use a KMS-encrypted CloudWatch group with 90-day retention.
- The ALB target group uses HTTPS and `/health`, but no application or target certificate is included. Targets are expected to be unhealthy. ALB does not validate backend certificates; AWS documents in-VPC packet-level authentication. This is infrastructure architecture code, not a functioning website.
- The HTTPS listener requires an ACM certificate in the chosen Region. The example has no certificate ARN.
- RDS `db_password` is required and sensitive, but Terraform state would still contain it. The example tfvars omits the password. A future deployment would need managed credentials and encrypted remote state; no real secret belongs in source control.
- CloudTrail, AWS Config, GuardDuty, Security Hub, central log archive, operator federation/MFA, alert destinations, and incident response are account-level controls outside this VPC module.
- No AWS resource is free to run indefinitely by assumption. ALB, EC2/EBS, RDS/Multi-AZ, endpoint ENIs, NAT, KMS, CloudWatch, S3 logs, backups, and transfer may incur charges. AWS Free Tier is not a $0 guarantee.

## Static validation

Use the exact Terraform version shown in `.terraform-version`. For local static checks:

```sh
terraform fmt -check -recursive
terraform init -backend=false
terraform validate
tflint --init
tflint --recursive
checkov -d . --framework terraform --config-file .checkov.yaml
```

`terraform plan` is read-only with respect to resource creation, but it resolves AWS data sources (including account/region and the public Amazon Linux image parameter), needs credentials/network access, and can expose account context. It is intentionally not run as part of this no-account-access, ₹0 project. The CI workflow validates syntax/schema and scans source only; it does not run plan/apply. When registry access is available, generate cross-platform checksums with `terraform providers lock -platform=windows_amd64 -platform=linux_amd64`, review and commit `.terraform.lock.hcl`; CI then uses it in read-only mode. Static tools do not prove runtime connectivity, actual AWS policy behavior, or cost.

## Hypothetical future deployment and cleanup

Only if the project scope and budget are independently changed: confirm account, Region/AZ mapping, certificate, SSM endpoint availability, global S3 bucket name, RDS secret/state handling, endpoint policy behavior, and a cost estimate. Then initialize with a secured backend, review a plan, and deploy only under explicit authorization. Afterward, take required backups/export logs, disable deletion protection through a reviewed change, and destroy resources. S3 access logs and RDS final snapshots may remain and incur storage costs; remove them only after verifying retention/legal needs. These steps are documentation, not an authorization or claim of deployment.

## License

MIT; see [LICENSE](LICENSE).
