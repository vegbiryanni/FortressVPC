# FortressVPC

**[Test evidence · 47 Terraform assertions, scanner reports and CI recovery](evidence/README.md)**

[![IaC static checks](https://github.com/vegbiryanni/FortressVPC/actions/workflows/iac-static.yml/badge.svg)](https://github.com/vegbiryanni/FortressVPC/actions/workflows/iac-static.yml)

**Three-tier AWS networking with Terraform**

FortressVPC puts a public Application Load Balancer in front of private EC2 instances and an isolated PostgreSQL database. Six subnets span two Availability Zones. Security group rules define which tiers can talk to each other, and VPC endpoints give the application instances access to Systems Manager with NAT disabled.

[Architecture](#architecture) · [Validation results](#validation-results) · [Run the checks](#run-the-checks) · [Deploy and destroy](#deploy-and-destroy) · [Modules](#modules)

## Architecture

```mermaid
flowchart TD
    Client["Internet client"] -->|"HTTPS 443"| ALB["Application Load Balancer"]
    ALB -->|"HTTP 8080"| App["Private EC2 Auto Scaling group"]
    App -.->|"PostgreSQL 5432 · TLS"| DB["Isolated RDS PostgreSQL 16"]
    App -->|"HTTPS 443"| SSM["Systems Manager endpoints"]
    App -->|"HTTPS 443"| S3["S3 gateway endpoint"]
    classDef edge fill:#dbeafe,stroke:#2563eb,color:#172554
    classDef compute fill:#ccfbf1,stroke:#0f766e,color:#134e4a
    classDef data fill:#ede9fe,stroke:#7c3aed,color:#3b0764
    class ALB edge
    class App compute
    class DB data
```

The dashed line shows the database connection allowed by the network policy. The included Python service serves a status page at `/` and answers `/health` directly. A successful health check confirms the web path through the load balancer. Database connectivity is a separate check.

| Tier | Availability Zone A | Availability Zone B | Access policy |
| --- | --- | --- | --- |
| Public | `10.40.0.0/24` | `10.40.1.0/24` | The load balancer terminates TLS on 443 and redirects HTTP on 80 to HTTPS. |
| Application | `10.40.10.0/24` | `10.40.11.0/24` | Only the load balancer security group can reach the application port. |
| Database | `10.40.20.0/24` | `10.40.21.0/24` | Only the application security group can reach PostgreSQL on 5432. |

The subnet ranges come from [the example configuration](terraform.tfvars.example). The [security group rules](modules/security/main.tf) reference the groups assigned to each tier, so replacing an instance does not require updating a list of IP addresses.

### Design decisions

- **Administration through private endpoints.** Session Manager uses the EC2 instance role and interface endpoints for SSM, SSM Messages and EC2 Messages. The S3 gateway endpoint policy limits access to Systems Manager content. Enabling `enable_nat_gateway` adds one NAT gateway per zone and permits outbound HTTPS from the application tier.
- **Instance replacement and scaling.** The Auto Scaling group starts with two instances and scales up to four to target 60% average CPU utilization. The launch template requires IMDSv2 and encrypts EBS volumes. A systemd service runs the health endpoint under a dynamic user.
- **Database resilience.** The Multi-AZ PostgreSQL 16 configuration enforces TLS, encrypts storage with a customer-managed KMS key and retains automated backups for seven days. IAM database authentication and Enhanced Monitoring are enabled.
- **Traffic visibility.** VPC Flow Logs go to a KMS-encrypted CloudWatch log group with 90-day retention. The load balancer writes access logs to a private, versioned S3 bucket. Seven CloudWatch alarms cover the load balancer, compute and database tiers.

## Validation results

**Terminal screenshots** · [Checkov](evidence/screenshots/checkov.png) · [TFLint](evidence/screenshots/tflint.png) · [Trivy](evidence/screenshots/trivy.png)

The scanner rows reflect the [December 30, 2026 rerun](evidence/README.md#scanner-terminal-results). The [December 25 validation report](docs/validation-report.md) describes each policy exception.

| Check | Recorded result |
| --- | --- |
| Terraform | Formatting and validation passed. All 16 configuration tests passed with 47 assertions across eight test files. |
| TFLint | 0 issues |
| Checkov | 285 passed, 0 failed, 15 documented skips across 81 resources and configuration blocks |
| Trivy | 0 HIGH or CRITICAL findings after [two documented exceptions](.trivyignore.yaml) for the public load balancer and SSE-S3 log encryption |
| Python service | `/health` returned HTTP 200 with `ok`, `/` served the status page and an unknown path returned HTTP 404. |

## Run the checks

From the repository root, use Terraform **1.16.5**, TFLint, Checkov and Trivy. The [GitHub Actions workflow](.github/workflows/iac-static.yml) runs the checks on pull requests and pushes to `main`.

```sh
terraform fmt -check -recursive
terraform init -backend=false -input=false -lockfile=readonly
terraform validate -no-color
terraform test -no-color
tflint --init
tflint --recursive
checkov -d . --framework terraform --config-file .checkov.yaml
trivy config --severity HIGH,CRITICAL --exit-code 1 --ignorefile .trivyignore.yaml --skip-dirs .terraform .
```

See the [test suite](tests/) for the certificate selection, routing, security group and resource configuration assertions. The [provider lock file](.terraform.lock.hcl) pins the AWS and TLS provider builds.

## Deploy and destroy

> [!WARNING]
> Applying this configuration creates billable AWS resources. The default cleanup settings allow deletion of the load balancer, database and access logs, and skip the final database snapshot. Review the plan, budget and retention settings before applying.

### Cost planning

The default configuration uses two `t3.micro` instances, a Multi-AZ `db.t4g.micro` database and three interface endpoints in each of two zones. The original `us-east-1` budget estimate was roughly **$105–120 per month** for the default setup at low traffic. The interface endpoints and Multi-AZ database account for much of that estimate. Include the load balancer, public IPv4 addresses, EBS, KMS, logs, backups and data transfer in your estimate. Optional NAT gateways add hourly and processing charges.

Use the [AWS Pricing Calculator](https://calculator.aws/) for your region and set a budget alert before provisioning.

### Prepare and review

Use a sandbox account with appropriate permissions, a POSIX shell, OpenSSL and curl. Copy the example once, then review the region, Availability Zones and certificate settings in `terraform.tfvars`.

```sh
cp -n terraform.tfvars.example terraform.tfvars
terraform init
```

Supply `TF_VAR_db_password` through your secret manager or generate a password for a disposable environment. Keep the same value for subsequent Terraform operations.

```sh
export TF_VAR_db_password="$(openssl rand -hex 24)"
terraform plan -out=fortressvpc.tfplan
terraform show fortressvpc.tfplan
```

Keep the password, plan and state files out of source control. State contains the database password and, when Terraform generates a self-signed certificate, its private key. Use encrypted remote state with access controls and locking for shared environments.

### Apply and check the service

Apply the reviewed plan and wait for the instances to pass the target group health checks.

```sh
terraform apply fortressvpc.tfplan
terraform output alb_url
terraform output certificate_source
```

With the default `certificate_arn = ""`, Terraform imports a self-signed certificate into ACM. For this isolated test only, use `--insecure` to skip certificate verification. Expect HTTP 200 and the body `ok`.

```sh
curl --fail --show-error --insecure "$(terraform output -raw alb_url)/health"
```

For a trusted certificate, supply its ACM ARN, point a matching DNS name at the load balancer and use that hostname with normal certificate verification.

### Clean up

To retain data and logs, set `enable_deletion_protection = true`, `skip_final_snapshot = false` and `alb_logs_force_destroy = false` before provisioning. For a protected environment, plan snapshot and log retention before disabling protection.

For a disposable environment, review the destroy plan and confirm removal when prompted.

```sh
terraform plan -destroy
terraform destroy
unset TF_VAR_db_password
```

KMS keys enter a 30-day pending-deletion window. An existing certificate supplied through `certificate_arn` remains under its owner's control.

## Modules

| Code | Responsibility |
| --- | --- |
| [Network](modules/network/) · [Security](modules/security/) | Subnets, routing, internet gateway, optional NAT and traffic rules |
| [Endpoints](modules/endpoints/) · [IAM](modules/iam/) | Private service access and the EC2 instance role |
| [Certificate](modules/certificate/) · [Compute](modules/compute/) | Certificate fallback, listeners, access logging, launch template and scaling |
| [Database](modules/database/) · [Observability](modules/observability/) | PostgreSQL, encryption, Flow Logs and alarms |

[Root configuration](main.tf) · [Inputs](variables.tf) · [Outputs](outputs.tf) · [MIT license](LICENSE)
