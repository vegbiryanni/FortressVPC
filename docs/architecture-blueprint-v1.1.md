# FortressVPC Network and Security Blueprint v1.1

**Design amendment, approved before the corresponding Terraform changes.** See [Blueprint v1](architecture-blueprint-v1.md) for project goals and the full threat model. No resources are deployed.

**Implementation note (2026-12-25):** This blueprint is kept as the original design record. The current implementation adds a tiny Python demo service started by EC2 user data, uses an HTTP target group and `/health` health check on `app_port` (8080), redirects ALB HTTP/80 to HTTPS/443, falls back to a self-signed ACM-imported certificate when `certificate_arn` is empty, and defaults deletion protection/final snapshot/log-bucket force-destroy to destroy-friendly lab values. The root [README](../README.md) describes the current configuration and is authoritative where this document differs.

## Design decision: cost and controlled egress

App subnets have no internet route in the default configuration. SSM administration uses private endpoints; S3 access is restricted to SSM managed buckets and the optional artifact bucket. NAT is an opt-in design option (`enable_nat_gateway = false` by default). When enabled, v1 uses one NAT Gateway per AZ and each app subnet routes through its same-AZ NAT. This avoids cross-AZ NAT dependency and transfer charges, at the cost of two NAT Gateways. A single shared NAT would reduce hourly NAT cost but create an AZ dependency and possible cross-AZ transfer. Neither design guarantees $0 if deployed; disabling NAT is the default and is required for the project’s no-spend posture. Database subnets never receive a NAT or IGW route.

Applications would need NAT only for arbitrary public repositories or external APIs. This repository has no application and does not need those. SSM control traffic uses interface endpoints. SSM agent updates and managed patch baselines require S3 paths; the gateway endpoint policy and instance role enumerate AWS-managed SSM buckets for the selected region. OS package repositories and arbitrary internet remain unavailable. Patch execution and package source behavior require deployment validation and are not claimed as tested.

## VPC and addressing

Private RFC1918 VPC `10.40.0.0/16` provides 65,536 IPv4 addresses and leaves address space for future subnets. AWS reserves five addresses per subnet. Six `/24`s provide 251 usable addresses per subnet, or 1,506 across the initial topology. CIDRs must parse as canonical IPv4, be unique/non-overlapping, lie within the VPC, and have exactly two subnets per tier. The module preconditions enforce these properties.

| Tier | AZ A (`us-east-1a`) | AZ B (`us-east-1b`) | Purpose |
|---|---|---|---|
| Public | `10.40.0.0/24` | `10.40.1.0/24` | Internet-facing ALB only; no auto-assigned public IPs. |
| App | `10.40.10.0/24` | `10.40.11.0/24` | Private EC2/ASG; no public IPs; private AWS API access. |
| Database | `10.40.20.0/24` | `10.40.21.0/24` | RDS subnet group; VPC-local routes only. |

For other regions, operators must choose exactly two AZ names that exist there and adjust all subnet inputs consistently. Default AZ names are illustrative and may map to different physical AZ IDs between accounts.

## Route table matrix

| Table | Associated subnets | Routes | Rationale |
|---|---|---|---|
| Public | Both public | VPC local; `0.0.0.0/0 → IGW` | ALB receives internet client traffic and returns it. ALB has no public IP of its own; AWS manages addresses. |
| App, default | Both app | VPC local; S3 prefix list via S3 gateway endpoint | No general internet route. PrivateLink handles SSM; endpoint route handles S3. |
| App, NAT opt-in | Both app | Above plus each subnet’s AZ-local `0.0.0.0/0 → NAT Gateway` | Explicit internet egress option for OS repos/external calls; billable. |
| Database | Both DB | VPC local only | No direct internet or NAT route. Replies to app-initiated flows are handled by stateful SGs. |

The S3 gateway endpoint adds routes to the app route table only. No NAT Gateway is created by default. The public route table is not associated with app or database subnets.

## Network topology

```text
                                Internet clients
                                      │ HTTPS 443
                                      ▼
            ┌──────────────────────── public tier ─────────────────────────┐
            │ AZ A public subnet 10.40.0.0/24   AZ B public 10.40.1.0/24   │
            │ ALB SG; public route table: VPC local + default → IGW         │
            └─────────────────────────────┬─────────────────────────────────┘
                                          │ ALB SG → App SG, TCP app_port
             ┌────────────────────────────┴───────────────────────────────┐
             │ AZ A app 10.40.10.0/24       AZ B app 10.40.11.0/24        │
             │ EC2 Auto Scaling, no public IP; app route table             │
             │ SSM/ssmmessages/(legacy ec2messages) PrivateLink; S3 GW      │
             └────────────────────────────┬───────────────────────────────┘
                                          │ App SG → DB SG, TCP 5432
             ┌────────────────────────────┴───────────────────────────────┐
             │ AZ A DB 10.40.20.0/24       AZ B DB 10.40.21.0/24          │
             │ Multi-AZ RDS; isolated route table: VPC local only           │
             └────────────────────────────────────────────────────────────┘

Optional (disabled): app subnet default route → same-AZ NAT → public RT → IGW.
```

## Traffic and boundary matrix

| Initiator | Destination | Protocol/port | Network control | Purpose |
|---|---|---|---|---|
| Internet | ALB | TCP/443 | ALB SG allows public HTTPS; ACM certificate required | User-facing TLS. No HTTP listener in v1. |
| ALB | EC2 targets | HTTPS/TCP app_port (8080 default) | ALB SG egress to App SG; App SG ingress references ALB SG | Encrypted backend request and health check. No target TLS service/certificate or application is included, so targets remain unhealthy. |
| EC2 | RDS | TCP/5432 | App SG egress to DB SG; DB SG ingress references App SG | PostgreSQL only. |
| EC2 | SSM APIs | TCP/443 | App SG to endpoint SG; endpoint SG ingress from app subnet CIDRs | Session Manager/Run Command control channels. No inbound admin/SSH. |
| EC2 | S3 | TCP/443 | S3 managed prefix list route; endpoint policy; IAM object permissions | Agent updates and approved SSM-managed content. |
| EC2 | arbitrary internet | TCP/443, etc. | Denied by default; NAT option adds general egress | No app currently requires this. Enable NAT only after review. |
| Database | internet | Any | Denied by isolated route table and SG | No outbound internet requirement. |

Security groups are stateful: permitted inbound connections allow response traffic without a reverse rule. New outbound connections need an explicit egress rule. Network ACLs remain AWS defaults in v1; the default NACL allows all traffic and is not a blocking security control. Custom NACLs are stateless subnet-level filters and would require explicit ephemeral-port return rules. They add operational complexity without replacing SGs. NACL hardening is a documented future decision, not a claim of a second active boundary.

## Security group rule inventory

| SG | Direction | Peer | Port/protocol | Justification |
|---|---|---|---|---|
| ALB | In | `0.0.0.0/0` | TCP/443 | Intentional public HTTPS entry point; only broad ingress rule. |
| ALB | Out | App SG | HTTPS/TCP 8080 | Only encrypted target traffic. |
| App | In | ALB SG | HTTPS/TCP 8080 | Rejects direct/public and lateral ingress. |
| App | Out | DB SG | TCP/5432 | Required database client path. |
| App | Out | Endpoint SG | TCP/443 | Required private AWS API TLS path. |
| App | Out | Regional S3 prefix list | TCP/443 | Required for SSM-managed S3 content through the gateway endpoint. |
| App, NAT mode only | Out | `0.0.0.0/0` | TCP/443 | Optional general HTTPS egress; explicitly broad, disabled by default, and requires two paid NAT Gateways. |
| DB | In | App SG | TCP/5432 | Only app instances initiate database sessions. |
| DB | Out | None | None | RDS does not need initiated network traffic for this design. |
| Endpoint | In | App subnet CIDRs | TCP/443 | Endpoint ENIs accept only app-tier source ranges. App egress additionally names endpoint SG. CIDR ingress is used to avoid a module dependency cycle. |
| Endpoint | Out | None | None | Interface endpoints do not initiate connections. |

No SG has broad egress. The only broad CIDR rule is public HTTPS to the internet-facing ALB, required for public service. The ALB target group uses HTTPS. ALB does not validate target certificates; AWS documents packet-level authentication for ALB-to-target traffic inside the VPC. A future application would still need a target TLS listener. See AWS [ALB target group guidance](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-target-groups.html) and [ALB access log configuration](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/enable-access-logging.html). This source configuration is not runtime validated.

## VPC endpoint decision register

| Endpoint | Type/service | Association and DNS | Policy/IAM intent | Decision and cost |
|---|---|---|---|---|
| S3 | Gateway / `com.amazonaws.<region>.s3` | App route tables; no private DNS toggle or SG | Allow read-only regional SSM managed buckets; instance role also needs object access | Included for SSM agent/patch content without NAT; no hourly endpoint fee, data processing/transfer rules still apply. |
| SSM | Interface / `ssm` | One endpoint ENI per app subnet; private DNS | Restrict account and SSM agent actions; instance role grants managed-node actions | Included for private administration; hourly/AZ and data charges. |
| SSM Messages | Interface / `ssmmessages` | App subnets; private DNS | Restrict secure control/data channel actions and account | Required for current Session Manager channels; hourly/AZ and data charges. |
| EC2 Messages | Interface / `ec2messages` | App subnets; private DNS | Legacy message actions; account condition | Included for compatibility in older Regions; not supported in Regions launched 2024 onward. Consider removing there. Hourly/AZ and data charges. |
| CloudWatch Logs | Interface / `logs` | Not created; no app/agent log publishing is configured | Would need log-write IAM and group-scoped endpoint policy | Evaluated, omitted because current workload does not publish through this endpoint. Add for SSM/Run Command/session logs or an agent. Hourly/AZ cost. |
| KMS | Interface / `kms` | Not created; instances do not call KMS API | Would need key-scoped KMS IAM and endpoint policy | Evaluated, omitted; EBS/RDS/CloudWatch encryption is service-side. Add only for in-instance KMS calls or SSM session encryption. Hourly/AZ cost. |

Private DNS is enabled for supported interface endpoints so standard regional service names resolve to private ENI addresses. Endpoint policies are additional filters, not substitutes for IAM. EC2 IAM permissions and endpoint policies must both permit an operation. SSM service endpoint behavior varies by Region and agent version; do not assume `ec2messages` availability everywhere.

AWS documents `ssm` and `ssmmessages` as required for Session Manager/agent channels, with `ec2messages` legacy/region-dependent. S3 access is required for SSM Agent updates and selected SSM documents; the policy names only regional managed buckets. Logs and KMS endpoints are optional for the Session Manager features this repository does not configure. Sources: [AWS private SSM endpoint guidance](https://docs.aws.amazon.com/systems-manager/latest/userguide/setup-create-vpc.html), [SSM Agent managed S3 bucket permissions](https://docs.aws.amazon.com/systems-manager/latest/userguide/ssm-agent-technical-details.html).

The endpoint and role action/resource selections also follow the current [Systems Manager service authorization reference](https://docs.aws.amazon.com/service-authorization/latest/reference/list_ssm.html), [SSM Messages authorization reference](https://docs.aws.amazon.com/service-authorization/latest/reference/list_ssmmessages.html), and [EC2 Messages authorization reference](https://docs.aws.amazon.com/service-authorization/latest/reference/list_ec2messages.html). Actions with no supported resource type retain `Resource = "*"` and are documented in the IAM matrix.

## Implementation and operational boundaries

- ALB logs use a dedicated private S3 bucket with SSE-S3, bucket-owner-enforced ownership, lifecycle expiration, and a constrained ELB log-delivery bucket policy. The log bucket is an additional billable storage resource.
- RDS uses PostgreSQL in Multi-AZ deployment mode (synchronous standby for availability), not the newer Multi-AZ DB cluster configuration. This simpler engine mode meets the two-AZ goal; costs if deployed are materially higher than a single-AZ instance.
- RDS is private, encrypted with a customer-managed key, and uses a parameter group setting `rds.force_ssl=1`; clients must still validate the RDS certificate. It has seven-day backups, storage autoscaling cap, deletion protection, Performance Insights, and PostgreSQL log exports. Master credentials remain a sensitive Terraform input/state value in this educational design; a future deployment must replace it with managed Secrets Manager credentials and secure remote state.
- EC2 is private, IMDSv2-only, EBS-encrypted with the AWS-managed EBS key by default, assigned a dedicated role, and has no SSH. SSM Agent is expected in the selected Amazon Linux image. Patch Manager/Inventory are evaluated but no association/schedule is created; completing those features requires additional SSM actions and a reviewed package-source egress policy. The local no-egress defaults and changing regional S3 patch buckets require explicit deployment review.
- The ASG uses target tracking on average CPU (60% target). CloudWatch metric alarms cover ALB errors/target 5xx/health, RDS CPU/storage/connections, and ASG in-service capacity. VPC Flow Logs are encrypted with a scoped KMS key and retained 90 days.

## IAM permissions matrix

| Principal | Permission | Resource scope | Why it exists / limitation |
|---|---|---|---|
| EC2 instance role | `ssm:UpdateInstanceInformation` | EC2 instance ARNs in this account and Region | Agent registration/heartbeat, scoped to instances in this VPC account/Region. |
| EC2 instance role | `ssmmessages:Create*Channel`, `Open*Channel` | `*` | Session Manager secure control/data channels; several channel actions do not support resource-level permissions. |
| EC2 instance role | `ec2messages:AcknowledgeMessage`, `DeleteMessage`, `FailMessage`, `GetEndpoint`, `GetMessages`, `SendReply` | `*` | Legacy Regions only; omit this endpoint and these actions in Regions launched 2024 onward. |
| EC2 instance role | `s3:GetObject` | Explicit regional `amazon-ssm`, `aws-ssm`, `aws-patch-manager`, and patch-baseline bucket object ARNs | Agent update/SSM document content over the S3 gateway endpoint. AWS unique-suffix patterns are wildcarded only within the configured Region. Windows-only buckets are excluded because the selected AMI is Linux. |
| Flow Logs role | `logs:CreateLogStream`, `PutLogEvents`, `DescribeLogStreams` | The project Flow Logs log group streams | Required for VPC Flow Logs delivery. Trust is limited to VPC Flow Logs service with source-account and source-ARN conditions. |
| Flow Logs role | `logs:DescribeLogGroups` | `*` | CloudWatch Logs does not support resource scoping for this describe action; it does not grant log read/write access. |
| RDS KMS key policy | Encrypt/decrypt/data-key/grant operations | Key; RDS service principal and caller account constrained | Enables the RDS service to use the designated CMK. |
| CloudWatch Logs KMS key policy | Encrypt/decrypt/data-key operations | Key plus exact log-group encryption-context ARN | Enables only the CloudWatch Logs service to encrypt the Flow Logs group. |
| Human operators | No Terraform-created IAM users/roles | External identity federation and MFA required | Human identity, SSM session permissions, CloudTrail, and session preferences are account prerequisites, not part of this VPC module. |

The EC2 role intentionally does not grant application logging, database credentials, KMS data-key calls, or broad S3 access because no application, CloudWatch agent, or in-instance encryption client exists. Session Manager access can be restricted further by operator IAM policies and account-level session preferences.

## Threat-to-control matrix

| Threat and scenario | Impact | Preventive control | Detective control | Residual risk |
|---|---|---|---|---|
| Unauthorised public access: attacker probes EC2/RDS directly | Host or data compromise | No public IP; only ALB public HTTPS; isolated DB routes; tier SGs | VPC Flow Logs, ALB access logs, Security Hub/GuardDuty account controls | Misapplied account policies, ALB/application flaws, and unreviewed changes remain possible. |
| Lateral movement: compromised ALB or app pivots tiers | App/data compromise | ALB→app port only; app→DB port only; endpoint SG and explicit app egress | VPC Flow Logs; CloudTrail for control-plane actions | App compromise can use permitted database and SSM role actions. |
| Compromised EC2: stolen instance credentials | AWS resource abuse | IMDSv2 required, hop limit 1, scoped role, no keys, no public IP | CloudTrail, GuardDuty, Flow Logs, SSM inventory if separately enabled | IAM/endpoint wildcard-resource API actions remain usable for allowed calls. |
| Unauthorised DB access: credential misuse or network reachability | Data disclosure or modification | Private RDS, CMK storage, SG source restricted to app SG, backups/deletion protection | RDS PostgreSQL exports, CloudWatch CPU/connections/storage metrics, CloudTrail | App role/user credential handling and DB auditing need deployment-specific controls. |
| Excessive IAM permissions: privilege escalation or unintended API calls | Account compromise | Custom EC2 role, no access keys, service-specific actions, endpoint policy filters | IAM Access Analyzer, CloudTrail, Security Hub (account-level) | `*` resource scopes are necessary for some SSM channel actions. |
| Unrestricted outbound traffic: malware exfiltrates through internet | Data loss | No NAT route by default; no broad SG egress; service endpoints filtered | VPC Flow Logs, GuardDuty | Enabling optional NAT adds HTTPS egress; approved AWS APIs/S3 can still be abused. |
| Misconfigured endpoint: endpoint policy/SG permits unintended AWS calls | Data or control-plane misuse | Separate endpoint SG, TLS 443 from app ranges, account/action scoped endpoint policies | CloudTrail, Flow Logs, endpoint policy review in CI | Service authorization behavior and regional endpoint availability require live validation. |
| Accidental public exposure: route/SG/public flag changed | Direct attack surface | No public IP launch; only public tier route table; RDS public false; Checkov/TFLint review | AWS Config, Security Hub, CloudTrail (external account controls) | Local static checks do not inspect account drift or applied state. |
| Logging gap: delivery fails or logs are inaccessible | Delayed detection/forensics | Encrypted Flow Logs group, ALB access logging, scoped writer roles, retention | ALB/ASG/RDS alarms; log-delivery health must be checked in AWS | Delivery and alert routing cannot be proven without deployment; no incident-response automation here. |

## Validation report policy

Report four categories separately: (1) checks actually passed locally, (2) static findings still needing remediation, (3) checks that require AWS deployment/runtime (database connectivity, ALB health, SSM session, Flow Log delivery, endpoint reachability), and (4) offline assumptions (AMI/region service availability, ACM certificate, bucket global uniqueness, IAM/service authorization, costs). Terraform `plan` is read-only but may call AWS data sources and needs credentials/network access; with the $0/no-account-access rule, this repo must not claim a successful plan. No apply is permitted.

## Acceptance status

- [x] Topology, CIDR/subnet allocation, per-tier routing, NAT trade-off, traffic paths, security boundaries, endpoints, IAM, database, logging, and threat controls are documented before corresponding implementation updates.
- [x] Terraform modules are separated by network, endpoints, security groups, IAM, compute, database, and observability; no application code is included.
- [x] Terraform and AWS provider versions are pinned exactly; example tfvars has no password or AWS credential.
- [ ] `.terraform.lock.hcl` must still be generated and committed; local registry access was blocked.
- [x] CI is configured for backendless init, validation, TFLint, and Checkov without AWS credentials and without plan/apply.
- [ ] Provider validation, TFLint, and Checkov have not run locally; see the validation report.
- [x] No AWS resources were created and no deployment is claimed.
