# FortressVPC Architecture Blueprint v1

**Status:** Baseline design, written before Terraform implementation  
**Scope:** Static Terraform project; no AWS account access or deployment  
**Cost objective:** $0 actual AWS spend (achieved by not creating resources)

**Supersession note:** The subsequent [Blueprint v1.1](architecture-blueprint-v1.1.md) records requirements added by the master project instructions and supersedes any conflicting implementation detail below. Read both in order.

**Implementation note (2026-12-25):** The blueprints are kept as the original design record. Where they say "no application", "HTTPS target group", "no HTTP listener", or "no ACM certificate", the current implementation differs: a tiny Python demo service is started by EC2 user data, the ALB target group and health check use HTTP on `app_port` (8080), HTTP/80 on the ALB only returns a 301 redirect to HTTPS, and an empty `certificate_arn` falls back to a self-signed certificate imported into ACM. The root [README](../README.md) describes the current configuration and is authoritative.

## 1. Goals and non-goals

### Goals

- Describe a security-first, two-AZ AWS VPC with public, application, and isolated database tiers.
- Make each intended network path explicit and enforce it with routes and security groups.
- Provide private AWS API connectivity for Systems Manager and instance bootstrap without NAT.
- Define encrypted, auditable building blocks and least-privilege instance permissions.
- Keep the repository reviewable and statically checkable without AWS credentials.

### Non-goals

- Deploying, planning against, or querying an AWS account; real spend must remain $0.
- Application code, container images, or a working web service. The EC2 launch template uses a minimal Amazon Linux image and does not claim an application target is healthy.
- Public SSH, public EC2 addresses, NAT gateways, internet egress from app/database subnets, or database access from the internet.
- Production readiness certification, compliance attestation, or a claim that static checks prove runtime security.

## 2. Network and subnet plan

Default VPC: `10.40.0.0/16`, DNS support and hostnames enabled. Two AZs are selected from the configured region. Each AZ receives one subnet per tier:

| AZ slot | Public / ALB | Application / EC2 | Isolated / RDS |
|---|---|---|---|
| A | `10.40.0.0/24` | `10.40.10.0/24` | `10.40.20.0/24` |
| B | `10.40.1.0/24` | `10.40.11.0/24` | `10.40.21.0/24` |

Subnets are explicitly mapped to two distinct AZ IDs/names. CIDRs are input variables and validated for six unique, non-overlapping IPv4 ranges inside the VPC. Public subnets alone set `map_public_ip_on_launch=false` too: only the ALB is internet-facing; compute instances receive no public IP. Database subnets are dedicated to RDS and share an isolated route table with no default route.

## 3. Routing and egress

- **Public route table:** VPC-local route plus `0.0.0.0/0` to the Internet Gateway. Associated only with ALB subnets.
- **Application route table:** VPC-local routes only. No IGW or NAT default route. Associated only with EC2 subnets.
- **Database route table:** VPC-local routes only; no internet or NAT route. Associated only with RDS subnets.
- **Controlled AWS API egress:** Interface endpoints in each application subnet for `ssm`, `ssmmessages`, `ec2messages`, `logs`, and `kms`; S3 gateway endpoint on the application route tables. Endpoint ENIs accept TLS/443 from application subnet CIDRs, while app egress is limited to the endpoint security group. Endpoint policies constrain supported services/actions and account/resource context where AWS supports those condition keys. S3 endpoint allows only the configured artifact bucket prefix and required AWS managed instance content buckets; avoid claiming an exact immutable AWS-owned bucket policy without regional verification.
- VPC DNS resolution/hostnames are enabled. No blanket application egress to `0.0.0.0/0`. If future app updates need arbitrary package repositories, that is an explicit design change with cost and threat-model review.

Endpoints are billed resources if deployed. This repository does not deploy them.

## 4. Intended traffic and security groups

Security groups use dedicated ingress/egress rule resources, no inline rules, and no implicit unrestricted egress. Stateful return traffic is allowed by AWS security groups.

| Source | Destination | Protocol/port | Rule intent |
|---|---|---|---|
| Internet | ALB SG | TCP/443 | Public HTTPS only; certificate ARN required for an actual deployment. |
| ALB SG | App SG | TCP/8080 | ALB target traffic only; app port configurable. |
| App SG | DB SG | TCP/5432 | PostgreSQL only; DB SG source is the app SG. |
| App SG | Endpoint SG | TCP/443 | TLS to private interface endpoint ENIs. |
| App SG | VPC resolver | UDP/TCP 53 | DNS resolver egress only where SG rules apply; AWS-provided resolver is link-local and not SG-addressable, so DNS is documented as platform behavior, not an SG destination rule. |
| ALB/App/DB SG | Internet | Any | Denied: no broad egress rule. |

ALB health checks use the same configured app port. RDS has `publicly_accessible=false`, encrypted storage, deletion protection and backup retention. Cross-tier initiation is not allowed except the listed paths. Network ACLs remain default/stateless in v1; security groups are the primary workload boundary and NACL hardening is not claimed.

## 5. VPC endpoint inventory and policy intent

| Service | Type | Subnets/route tables | Policy intent |
|---|---|---|---|
| S3 | Gateway | App route tables | Only approved bucket ARNs/prefixes and required read/list actions; deny unrelated buckets. |
| Systems Manager (`ssm`) | Interface | Both app subnets | Limit to required SSM managed-instance operations; use endpoint principal/account conditions when supported. |
| `ssmmessages` | Interface | Both app subnets | Permit Session Manager data/control channels needed for managed instances. |
| `ec2messages` | Interface | Both app subnets | Permit legacy/region-required SSM messaging actions; endpoint may not be required in every region. |
| CloudWatch Logs (`logs`) | Interface | Both app subnets | Permit log stream creation and event publishing to project log groups only. |
| KMS (`kms`) | Interface | Both app subnets | Permit only required decrypt/data-key operations on the designated key and encryption context. |

Endpoint policies are an additional filter, not a replacement for IAM, resource policies, or security groups. API action/resource support differs; policy documents must be reviewed against current service authorization behavior before deployment.

## 6. IAM and SSM

EC2 receives an instance profile with a dedicated role. The attached inline policy grants only SSM managed-instance channel operations, required CloudWatch log publishing, narrowly scoped KMS use, and S3 read access to an optional artifact prefix. No access keys, SSH key pair, wildcard administrator policy, or user data secret. Use AWS Systems Manager Session Manager for operator access, with IAM identity-center/federated human identities, MFA, auditable session preferences, and CloudTrail in the account. The project does not create human IAM users or an organization-wide identity plane.

## 7. Encryption, logs, and monitoring

- TLS listener on ALB; internal target group is HTTP in this no-application demonstration. Production should use backend TLS with certificate validation and app support.
- RDS storage encrypted with a customer-managed KMS key; automated backups enabled and deletion protection on.
- EC2 EBS root volume encrypted with the selected KMS key; IMDSv2 required; metadata hop limit 1.
- VPC Flow Logs capture accepted/rejected traffic to an encrypted, retained CloudWatch log group. CloudWatch alarms cover ALB unhealthy hosts/5xx, EC2 CPU, RDS CPU/storage/connections, and Flow Logs delivery failures where metrics are available.
- CloudTrail, AWS Config, GuardDuty, Security Hub, and centralized organization log archive are account-level prerequisites/out of scope; document them as recommended surrounding controls rather than resources this VPC module silently owns.
- CloudWatch log groups use explicit retention and KMS encryption. Logs can contain sensitive metadata; access is least privilege.

## 8. Threat model (v1)

**Protected assets:** data in RDS, instance role credentials, application compute, network telemetry, and operator sessions.  
**Trust boundaries:** public internet → ALB; ALB → application tier; application → database; application → AWS service endpoints; operator identity → SSM; VPC → account-level logging/security controls.

| Threat | Primary controls | Residual limitation |
|---|---|---|
| Direct internet access to compute/database | No public IP, no IGW/NAT route, SG source references, isolated DB routes | Account/network misconfiguration outside this module remains possible. |
| Lateral movement between tiers | SG allowlist and dedicated tier SGs | Shared VPC-local reachability exists; SGs are stateful and application flaws remain. |
| Credential theft/SSH exposure | Instance profile, IMDSv2, no SSH ingress/keys, SSM | Compromised instance can use its granted role permissions. |
| Exfiltration through arbitrary internet | No NAT/default app egress; endpoint policies | AWS APIs and approved endpoints can still be abused within permissions. |
| Data disclosure at rest/in transit | KMS encryption, TLS at ALB, private DB | Key policy, certificate lifecycle, and application TLS are deployment responsibilities. |
| Undetected network abuse | Flow Logs, CloudWatch alarms, surrounding account services | Logs/alarms do not prevent attacks; response procedures are out of scope. |
| Destructive Terraform changes | Static scans, review, deletion protection | No plan/apply guard can guarantee safety if an operator applies changes. |

## 9. Validation strategy

Static-only validation, when tools are available: `terraform fmt -check -recursive`, `terraform init -backend=false -lockfile=readonly`, `terraform validate`, TFLint with AWS rules, Checkov (or equivalent IaC scan), and `terraform validate`/`checkov` in CI. CI must never run `plan` or `apply`, and requires no AWS credentials. Review CIDR uniqueness, subnet AZ count, no public EC2, no public DB, no broad workload egress, encryption, endpoint coverage, and SG source references. No command in this project authorizes provisioning. If a static tool is unavailable, report that limitation rather than imply it ran.

## 10. Cost caveats

The only reliable way for this project to maintain $0 AWS spend is not to create infrastructure. A deployment, even briefly, can incur charges for ALB hours/LCUs, interface endpoints per AZ/hour and data, RDS, EC2/EBS, CloudWatch logs/metrics, KMS requests/key storage, public IPv4, data transfer, and backups. NAT gateways are deliberately omitted because of cost and broad egress. AWS Free Tier eligibility varies and must not be treated as a zero-cost guarantee. Do not run `terraform apply` under this project brief.

## 11. Acceptance criteria

- [x] Blueprint v1 documents all required design domains before Terraform is introduced.
- [x] Root module and focused modules express the blueprint without application code.
- [x] Provider version is pinned; variables, outputs, example tfvars, and GitHub-ready documentation exist.
- [x] CI/static scanner configuration does not use AWS credentials or apply infrastructure.
- [x] `terraform fmt -recursive` completed successfully.
- [ ] `terraform validate`, TFLint, and Checkov results remain unverified; run through CI or local tooling before treating the Terraform as validated.
- [x] No deployment, live AWS test, or spend is performed or claimed.
- [x] README explains intentional limitations, cost caveats, and exact opt-in validation commands.
