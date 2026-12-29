# FortressVPC Architecture Blueprint v1

This blueprint describes the original network boundaries. [Blueprint v1.1](architecture-blueprint-v1.1.md) covers the revised endpoint inventory, routing and security groups.
The [README](../README.md) lists the current module defaults, validation commands and operating costs.

## 1. Goals and non-goals

### Goals

- Describe a security-first, two-AZ AWS VPC with public, application, and isolated database tiers.
- Make each intended network path explicit and enforce it with routes and security groups.
- Provide private AWS API connectivity for Systems Manager and instance bootstrap without NAT.
- Define encrypted, auditable building blocks and least-privilege instance permissions.
- Check the configuration and security policies on every pull request.

### Non-goals

- Public SSH, public EC2 addresses, NAT gateways, internet egress from app/database subnets, or database access from the internet.
- Compliance certification and organization-wide identity management.

## 2. Network and subnet plan

Default VPC: `10.40.0.0/16`, DNS support and hostnames enabled. Two AZs are selected from the configured region. Each AZ receives one subnet per tier:

| AZ slot | Public / ALB | Application / EC2 | Isolated / RDS |
|---|---|---|---|
| A | `10.40.0.0/24` | `10.40.10.0/24` | `10.40.20.0/24` |
| B | `10.40.1.0/24` | `10.40.11.0/24` | `10.40.21.0/24` |

Terraform checks that the six subnet CIDRs are unique, non-overlapping and inside the VPC. Instances receive private addresses. The ALB is the public entry point. The two RDS subnets share an isolated route table.

## 3. Routing and egress

- **Public route table:** VPC-local route plus `0.0.0.0/0` to the Internet Gateway. Associated only with ALB subnets.
- **Application route tables** use VPC-local routes and the S3 gateway endpoint. Enabling NAT adds a default route through a gateway in the same Availability Zone.
- **Database route table:** VPC-local routes only; no internet or NAT route. Associated only with RDS subnets.
- **AWS service access** uses interface endpoints for `ssm`, `ssmmessages` and `ec2messages`. The S3 endpoint policy limits reads to regional Systems Manager content.
- VPC DNS resolution/hostnames are enabled. No blanket application egress to `0.0.0.0/0`. If future app updates need arbitrary package repositories, that is an explicit design change with cost and threat-model review.

Interface endpoints incur hourly and data processing charges. Include both Availability Zones in the cost estimate.

## 4. Intended traffic and security groups

Security groups use dedicated ingress/egress rule resources, no inline rules, and no implicit unrestricted egress. Stateful return traffic is allowed by AWS security groups.

| Source | Destination | Protocol/port | Rule intent |
|---|---|---|---|
| Internet | ALB SG | TCP/443 and TCP/80 | HTTPS serves the application. HTTP redirects to HTTPS. |
| ALB SG | App SG | TCP/8080 | ALB target traffic only; app port configurable. |
| App SG | DB SG | TCP/5432 | PostgreSQL only; DB SG source is the app SG. |
| App SG | Endpoint SG | TCP/443 | TLS to private interface endpoint ENIs. |
| App SG | VPC resolver | UDP/TCP 53 | DNS resolver egress only where SG rules apply; AWS-provided resolver is link-local and not SG-addressable, so DNS is documented as platform behavior, not an SG destination rule. |
| ALB/App/DB SG | Internet | Any | Denied: no broad egress rule. |

ALB health checks use the same configured app port. RDS has `publicly_accessible=false`, encrypted storage, configurable deletion protection and backup retention. Cross-tier initiation is not allowed except the listed paths. Security groups enforce the workload boundary. The network ACLs retain their default rules.

## 5. VPC endpoint inventory and policy intent

| Service | Type | Subnets/route tables | Policy intent |
|---|---|---|---|
| S3 | Gateway | App route tables | Only approved bucket ARNs/prefixes and required read/list actions; deny unrelated buckets. |
| Systems Manager (`ssm`) | Interface | Both app subnets | Limit to required SSM managed-instance operations; use endpoint principal/account conditions when supported. |
| `ssmmessages` | Interface | Both app subnets | Permit Session Manager data/control channels needed for managed instances. |
| `ec2messages` | Interface | Both app subnets | Permit legacy/region-required SSM messaging actions; endpoint may not be required in every region. |

Endpoint policies are an additional filter, not a replacement for IAM, resource policies, or security groups. API action/resource support differs; policy documents must be reviewed against current service authorization behavior before deployment.

## 6. IAM and SSM

A dedicated instance profile grants the EC2 role Systems Manager channel operations and read access to regional Systems Manager content in S3. Use Session Manager with federated operator identities, MFA and audited sessions. See the [IAM matrix](architecture-blueprint-v1.1.md#iam-permissions-matrix) for permissions by role.

## 7. Encryption, logs, and monitoring

- The ALB terminates TLS and sends HTTP requests to the Python service on the private application port.
- RDS uses a customer-managed KMS key and automated backups. Set `enable_deletion_protection` for retained environments.
- EC2 EBS root volume encrypted with the selected KMS key; IMDSv2 required; metadata hop limit 1.
- VPC Flow Logs capture accepted and rejected traffic in an encrypted CloudWatch log group. Alarms cover ALB errors and target health, RDS CPU, storage and connections, and Auto Scaling capacity.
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
| Destructive Terraform changes | Review plans and configure deletion protection | Check snapshot and log retention settings before approving a change. |

## 9. Validation strategy

The [CI workflow](../.github/workflows/iac-static.yml) checks formatting, validates Terraform, runs configuration tests and scans the infrastructure with TFLint, Checkov and Trivy. Review subnet boundaries, security group references, encryption and private service access when changing the network.

## 10. Cost planning

Allow for the load balancer, public IPv4 addresses, interface endpoints, RDS, EC2, EBS, CloudWatch, KMS, data transfer and backups. Optional NAT gateways add hourly and processing charges. See [cost planning](../README.md#cost-planning) for the baseline estimate and [validation results](validation-report.md) for the checks and policy exceptions.
