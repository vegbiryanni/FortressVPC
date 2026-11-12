# FortressVPC: A Security-First AWS Three-Tier Network, Explained

*An interview deep dive into the design, Terraform structure, security rules, trade-offs, and limits of FortressVPC.*

> **Project status:** FortressVPC is a Terraform architecture portfolio project. It has not been deployed to AWS. No `terraform apply` was run, and no real AWS resources were created. There is no application. The intended spend is $0 because the project is reviewed as code and documentation only; that is not a claim that the design would be free to deploy.

## 1. The short explanation

FortressVPC describes a two-Availability-Zone AWS network for a conventional three-tier workload. Internet clients enter through an HTTPS Application Load Balancer (ALB) in public subnets. The ALB can reach EC2 application instances in private application subnets. Those instances can reach a private PostgreSQL RDS database in isolated database subnets. Security groups express the permitted tier-to-tier paths, and route tables independently determine where packets can travel.

The default design has no general internet egress from the application tier. PrivateLink interface endpoints provide selected Systems Manager (SSM) API paths; an S3 gateway endpoint provides narrowly scoped S3 access for selected SSM-managed content. NAT gateways are optional, disabled by default, and would permit application subnet HTTPS egress if deliberately enabled. Database subnets never receive an internet route.

The goal is to make the network and security decisions reviewable in Terraform, not to present a working application or a deployed AWS environment. The ALB listener needs a real ACM certificate and the EC2 instances do not host an application, so the target group health check is expected to fail in a hypothetical deployment until application behavior is separately supplied.

## 2. Goals, non-goals, and design principles

### Goals

- Show a clear public, application, and database trust boundary across two AZs.
- Make the intended network paths explicit in subnet route tables and security groups.
- Keep administrative access private and avoid inbound SSH.
- Limit the EC2 instance role to the selected SSM and S3 functions.
- Demonstrate encryption, logging, alarms, and resource safeguards in infrastructure code.
- Keep the repository suitable for static review without AWS credentials or an AWS bill.

### Non-goals

- No AWS deployment, live `terraform plan`, or claim of runtime connectivity.
- No web application, database schema, application secret delivery, or actual user workflow.
- No account-wide landing zone: CloudTrail, GuardDuty, Security Hub, AWS Config, identity federation, and centralized log archive are outside this VPC project.
- No promise that a future deployment costs $0. ALB, EC2/EBS, RDS, NAT, interface endpoints, KMS, logs, snapshots, and data transfer can cost money.

### Design principles

1. **Layered controls:** A route does not grant access through a security group, and a security group does not create a route. Both must permit the path.
2. **Reachability by exception:** Start with no security-group egress and add specific destinations and ports.
3. **No direct public workload access:** The ALB is the intended public entry point; EC2 and RDS are private.
4. **Two-AZ placement:** Public, application, and database subnet groups each have one subnet in each selected AZ.
5. **Document residual risk:** A static configuration can express intent, but only deployment and operational controls can prove runtime behavior.

## 3. Architecture at a glance

![FortressVPC AWS three-tier architecture](architecture-diagram.svg)

The diagram shows the intended request path: client → ALB → EC2 → RDS. It also shows private SSM endpoint traffic, S3 gateway-endpoint access, and optional NAT egress. The optional NAT path is disabled in the example configuration.

### CIDR and subnet plan

The VPC uses `10.40.0.0/16`, a private RFC1918 range with 65,536 IPv4 addresses. It leaves room to add subnets and related address space within the VPC. The initial design assigns six `/24` subnets. AWS reserves five IPv4 addresses in each subnet, leaving 251 usable addresses per subnet, or 1,506 across the six initial subnets.

| Tier | AZ A (`us-east-1a`) | AZ B (`us-east-1b`) | Purpose and boundary |
|---|---|---|---|
| Public | `10.40.0.0/24` | `10.40.1.0/24` | Internet-facing ALB and, only if enabled, NAT gateways. Public IP auto-assignment is off. |
| Application | `10.40.10.0/24` | `10.40.11.0/24` | EC2 Auto Scaling instances with no public IPs. No default internet route by default. |
| Database | `10.40.20.0/24` | `10.40.21.0/24` | RDS subnet group. Only the VPC-local route is present. |

The module checks that there are exactly two AZs and two CIDRs per tier; that the six subnet CIDRs are canonical IPv4 ranges, unique, inside the VPC, and non-overlapping. For another region, the AZ names and subnet input list need to be updated together; AZ names are account/region-specific.

## 4. Routing: what each tier can reach

Each subnet is associated with an explicit route table. VPC route tables also have an implicit `local` route for communication among VPC CIDRs; the tables below emphasize routes explicitly added by the project.

| Subnet tier | Route table association | Explicit routes | Meaning |
|---|---|---|---|
| Public | One public table shared by both public subnets | `0.0.0.0/0 → Internet Gateway` | Public ALB can have internet reachability. A public subnet route alone does not assign public IPs or open a security group. |
| App | One route table per AZ | Default: no internet default route; S3 prefix-list route added by the S3 gateway endpoint. Optional: `0.0.0.0/0 → same-AZ NAT Gateway`. | Private workload egress is limited to local paths and explicitly selected AWS endpoints unless NAT is opted in. |
| Database | One isolated table shared by both DB subnets | No internet route; VPC-local route only | RDS has no direct IGW or NAT path. Database ingress is separately restricted by its security group. |

### Internet ingress

The public ALB has an HTTPS listener on TCP 443. Its security group allows TCP 443 from `0.0.0.0/0`, so clients on the IPv4 internet can attempt HTTPS connections. The ALB is associated with the two public subnets, whose route table points to the Internet Gateway. This is the sole intended public ingress path in the design. IPv6 ingress is not configured.

The listener requires a certificate ARN in the selected AWS region. The example leaves this value unset because the project has no deployed certificate. Therefore, the code expresses the listener configuration but is not a ready-to-apply deployment as-is.

### Application egress and NAT trade-off

The application subnets do not need unrestricted internet access for this project: there is no application to fetch packages from public repositories or call external APIs. The SSM interface endpoints support selected management API traffic, while the S3 gateway endpoint supports selected SSM content paths. Operating-system package repositories and arbitrary APIs remain unreachable with NAT disabled. Patch Manager and inventory are discussed as future operational capabilities, but no patch association or inventory schedule is configured.

If `enable_nat_gateway` is set to `true`, Terraform creates one NAT Gateway and Elastic IP per AZ. Each app route table points to its same-AZ NAT. The app security group then also permits outbound TCP 443 to `0.0.0.0/0`. This is a deliberately broad destination rule, constrained to HTTPS and paired with the route being conditional. It does not restrict which public host is contacted. A strict allow-list for arbitrary public destinations would need an egress proxy, firewall, or another explicit destination-control design; ordinary security groups cannot represent DNS names as destinations.

Two NAT gateways cost more than one, but avoid making both AZs depend on one NAT and avoid cross-AZ routing for normal outbound traffic. A single shared NAT reduces fixed NAT gateway charges but creates an AZ dependency and can add cross-AZ transfer. The database tier has no NAT route in either design. NAT, EIPs, data processing, and transfer can all be billable; defaulting to off supports the no-deployment project boundary.

## 5. Traffic flow: packet path and rule path

| Initiator → destination | Protocol/port | Route path | Security rule that admits it | Reason |
|---|---|---|---|---|
| Internet client → ALB | TCP 443 | Internet → IGW → public subnet | ALB ingress from `0.0.0.0/0` on 443 | Public HTTPS front door. |
| ALB → EC2 target | TCP 8080 by default | VPC local route | ALB egress references app SG; app ingress references ALB SG | Only load balancer members should reach the application listener. |
| EC2 → PostgreSQL | TCP 5432 | VPC local route | App egress references DB SG; DB ingress references app SG | Only app-tier members may initiate database connections. |
| EC2 → SSM / SSM Messages / EC2 Messages endpoints | TCP 443 | VPC-local endpoint ENIs | App egress to endpoint SG; endpoint ingress from the two app CIDRs | Private Systems Manager management channels. EC2 Messages is legacy/region-dependent. |
| EC2 → selected S3 buckets | TCP 443 | App route table S3 managed prefix-list route → S3 gateway endpoint | App egress to S3 prefix list; endpoint policy restricts object reads | SSM agent/document content access, scoped to listed regional buckets. |
| EC2 → public internet (optional) | TCP 443 | App route table → same-AZ NAT → IGW | Conditional app egress to `0.0.0.0/0` on 443 | Only when an operator deliberately enables NAT; broad destination remains a residual risk. |
| RDS → internet | None | No route | No DB egress rules | Database subnet isolation. |

These are intended initiations. Security groups are stateful: when an allowed connection is established, response traffic is permitted without a separate reverse-direction rule. This does not mean the other tier can initiate a new connection; new initiation still needs a matching rule and route. The ALB health check is traffic from the ALB to the target and uses the target-group protocol/port and app ingress rule.

### Why reference a security group instead of an IP range?

For ALB-to-app and app-to-database rules, the source/destination is expressed as a security-group reference. This describes membership in a trusted role, not a temporary instance address. When EC2 instances scale or are replaced, the relationship remains tied to the relevant security group. The endpoint security group is different: its ingress is restricted to the known app subnet CIDRs. This avoids an SG dependency cycle and limits which VPC address ranges can connect to endpoint TCP 443.

### Security groups and network ACLs

Security groups are stateful, attached to network interfaces, and allow-only: traffic not matched by an allow rule is denied. This project explicitly empties default egress and adds separate ingress and egress rules. It also empties the VPC default security group so accidental attachment does not provide default allow behavior.

Network ACLs are stateless subnet-level filters. They can provide an additional coarse boundary, but need explicit rules in both directions, including ephemeral return ports for client connections. The project does not create custom NACLs; AWS default NACL behavior remains. In an interview, explain that adding restrictive NACLs without mapping return traffic can break otherwise valid stateful SG flows, so they should be designed from a complete packet/port matrix and validated after deployment.

## 6. Security-group rulebook

| Security group | Direction | Source/destination | Protocol and port | Purpose |
|---|---|---|---|---|
| ALB | Ingress | `0.0.0.0/0` | TCP 443 | Allow public HTTPS requests. HTTP/80 is not opened or redirected. |
| ALB | Egress | App SG | TCP 8080 by default | Forward requests and health checks to app targets. |
| App | Ingress | ALB SG | TCP 8080 by default | Reject direct client ingress to EC2; only the ALB security group is accepted. |
| App | Egress | DB SG | TCP 5432 | Permit PostgreSQL connections to the database tier. |
| DB | Ingress | App SG | TCP 5432 | Permit database sessions from application instances only. |
| App | Egress | Interface endpoint SG | TCP 443 | Reach SSM-family interface endpoints. |
| Interface endpoint | Ingress | `10.40.10.0/24`, `10.40.11.0/24` | TCP 443 | Accept TLS only from application subnet addresses. |
| App | Egress | S3 AWS-managed prefix list | TCP 443 | Reach S3 through the gateway endpoint; the prefix list is regional service infrastructure, not a bucket allow-list. |
| App | Egress (optional) | `0.0.0.0/0` | TCP 443 | Additional rule exists only when NAT is enabled. Any public HTTPS destination is possible. |
| ALB, App, DB, endpoint groups | Egress | None by default | None | Each SG starts with empty egress; only explicit paths are added. |

No SSH rule is configured. Administrative access is intended to use Session Manager and its private endpoints. No public IP is assigned to EC2. The public ALB rule is necessarily broad by source because the design accepts internet clients; an actual production service could further constrain it with AWS WAF, CloudFront, or approved client ranges depending on its use case. Those controls are not implemented here.

## 7. VPC endpoints: private AWS API access

| Endpoint | Type / placement | Private DNS / policy / security | What it supports and what it does not |
|---|---|---|---|
| S3 | Gateway; associated with both app route tables | No endpoint ENI or endpoint SG. Policy allows `s3:GetObject` only on selected regional SSM and patch content bucket paths, with the current account condition. App SG egress is limited to the regional S3 prefix list on TCP 443. | Private route to selected S3 object paths. It is not general S3 access and does not permit arbitrary buckets or write actions. |
| Systems Manager (`ssm`) | Interface; one endpoint ENI in each app AZ | Private DNS on. Endpoint SG accepts app subnet CIDRs on TCP 443. Policy limits calls to `ssm:UpdateInstanceInformation` and account/region instance ARNs. | Agent registration/management API traffic. Operator authorization for starting sessions is a separate human IAM concern. |
| Systems Manager Messages (`ssmmessages`) | Interface; one ENI per app AZ | Private DNS on; same endpoint SG boundary. Policy lists control/data channel actions for the account. | Session Manager control and data channels. Some actions require wildcard resource scope because resource-level authorization is unavailable for those actions. |
| EC2 Messages (`ec2messages`) | Interface; one ENI per app AZ | Private DNS on; same endpoint SG. Policy lists the legacy message actions. | Compatibility for older SSM agent/region combinations. It is not available in every newer region; confirm regional support before any future deployment. |
| CloudWatch Logs | Evaluated, not created | Would need endpoint, endpoint policy, SG, and scoped write permissions if instances publish logs through an agent. | Not needed for the current EC2 configuration: no CloudWatch Agent is installed/configured. AWS-managed Flow Logs/RDS log delivery is service-to-service. |
| KMS | Evaluated, not created | Would need an endpoint and key-scoped IAM/policy if an instance itself calls KMS APIs. | Not needed for current service-side EBS, RDS, or log-group encryption. Encryption at rest does not imply that EC2 calls KMS directly. |

Endpoint policies are an extra filter on requests traversing the endpoint. They do not grant permissions by themselves. IAM identity policies, endpoint policies, service/resource policies, and applicable organization controls can all affect the final authorization decision. Conversely, enabling a VPC endpoint does not automatically make an action possible if the instance role lacks permission.

The S3 endpoint policy has a wildcard principal but scopes the allowed action, resource paths, and principal account. This is a service endpoint policy pattern; the instance role also narrows its own S3 access. The S3 prefix-list security-group rule only constrains the network destination range, not the bucket, so the endpoint policy and IAM policy provide the resource-level restrictions.

The selected endpoint inventory is intentionally limited. Each interface endpoint creates network interfaces in AZs and can incur hourly and data-processing charges. More endpoints can improve private connectivity, but should be added for a real required API path rather than to make a diagram look more complete.

## 8. Compute and administrative access

### ALB

The ALB is internet-facing, spans the two public subnets, rejects invalid header fields, and has deletion protection enabled. It logs access records to a dedicated S3 bucket with public access blocked, bucket-owner-enforced ownership, SSE-S3 encryption, a 90-day expiration rule, and a constrained ELB log-delivery policy. The listener accepts HTTPS on 443 with a TLS 1.3/1.2 policy and forwards to the app target group. The target group uses HTTPS on port 8080 and checks `/health`.

Important precision for interviews: the Terraform does not create a certificate, and the default certificate input is blank. Also, the target group is HTTPS but this design does not configure an application certificate on EC2; ALB does not validate target certificates. The backend protocol indicates TLS to the target, but it does not establish authenticated target identity. A future real service should choose and document its backend TLS and certificate-validation model. This configuration alone does not demonstrate end-to-end application TLS or a healthy application.

### EC2 Launch Template and Auto Scaling Group

The Launch Template selects the current Amazon Linux 2023 x86_64 image through a public SSM parameter, uses an instance profile, requires IMDSv2 tokens, sets metadata hop limit to one, disables instance metadata tags, enables detailed monitoring, and encrypts a 12 GiB gp3 root EBS volume. Instances use the private app subnets and app security group. Subnet auto-public-IP assignment is disabled.

The Auto Scaling Group spans both app subnets, begins with two desired instances, allows a maximum of four, attaches instances to the ALB target group, uses ELB health checks, and defines target tracking around 60% average CPU. This is capacity configuration, not proof that an application can scale correctly. With no application installed, the `/health` target check is expected to fail and the ASG/ALB behavior would need review in any deployed implementation.

The user data only enables/starts the SSM agent. It does not install a web server or application. No SSH key is configured, and no SSH ingress rule exists.

### SSM, patching, and inventory

The intended admin path is Session Manager through private endpoints, avoiding inbound SSH and bastion exposure. The EC2 role is trusted by the EC2 service principal and attached through an instance profile. It contains selected SSM agent actions, SSM Messages channel actions, legacy EC2 Messages actions, and `s3:GetObject` for regional SSM/patch bucket paths. It contains no embedded AWS keys and no broad application permissions, database credentials, or KMS calls.

Patch Manager and Inventory are relevant operational capabilities, but this project does not configure associations, maintenance windows, or inventory schedules. The no-NAT posture also means public OS package repositories are unreachable. SSM control-plane connectivity and patch package/content delivery are distinct concerns: private endpoints cover selected SSM APIs, and the S3 endpoint policy covers selected managed S3 paths, but a complete patch strategy must validate actual document, bucket, repository, agent, and regional requirements. A future deployment may need explicitly reviewed egress or mirrored package sources.

### IAM permissions and wildcard answers

The EC2 role's `ssm:UpdateInstanceInformation` permission is scoped to EC2 instance ARNs in the configured account and region. SSM Messages channel actions and legacy EC2 Messages actions use `Resource = "*"` where the service authorization model does not offer usable resource-level scoping. The S3 permission is limited to `GetObject` on specific regional bucket object paths. This is a deliberate least-privilege compromise: wildcard resource scope is not equivalent to wildcard actions, and the action list remains narrow.

The Flow Logs delivery role is separate from the EC2 role and trusted by the VPC Flow Logs service with source conditions. Its log-write actions are scoped to the project log group streams where supported; `logs:DescribeLogGroups` uses wildcard resource because that describe action does not support resource-level restriction. RDS and CloudWatch Logs KMS key policies permit service-side encryption use under constrained service/account or encryption-context conditions. Human operators are not provisioned by this project; their federated identity, MFA, session permissions, and audit controls are account-level prerequisites.

## 9. Database design

RDS PostgreSQL uses a DB subnet group spanning the two isolated database subnets. `publicly_accessible = false` prevents a public address. Its security group accepts PostgreSQL TCP 5432 only from the app security group. It enables storage encryption with a customer-managed KMS key, key rotation, and a key policy for RDS service use. The parameter group sets `rds.force_ssl = 1`; clients still need to validate the RDS server certificate to authenticate the endpoint properly.

The database uses Multi-AZ DB instance deployment (`multi_az = true`), not a Multi-AZ DB cluster. In this mode AWS manages a standby for high availability/failover; it is not a second independently addressable read replica. The choice demonstrates two-AZ resilience at a higher cost than a single-AZ instance. For a $0 static portfolio, this is an architectural choice only and has not been deployed.

Additional controls include seven-day automated backup retention, copy-tags-to-snapshot, deletion protection, a 100 GiB maximum autoscaling storage limit, Performance Insights, PostgreSQL and upgrade log exports, and a final snapshot requirement. Minor version upgrades are enabled and changes are not applied immediately.

The master username/password are Terraform inputs. Marking a Terraform variable sensitive hides it from normal CLI output; it does not remove it from Terraform state. The example file does not include a password. A real environment should retrieve/manage credentials with an appropriate secret system and protect remote state. The current project explicitly documents this limitation rather than implying that a sensitive variable is a secrets manager.

Infrastructure code establishes intended network reachability, encryption, and RDS settings. It does not prove a client can authenticate, TLS negotiation succeeds, the database accepts queries, failover works, or backups restore. Those require a real environment and runtime checks, outside this project’s scope.

## 10. Logging, monitoring, and response visibility

- **VPC Flow Logs:** capture VPC network flow records to a CloudWatch log group encrypted with a KMS key and retained for 90 days. A dedicated delivery role grants the service the necessary write access.
- **ALB access logs:** delivered to the protected S3 bucket, encrypted at rest with SSE-S3 and expired after 90 days.
- **CloudWatch alarms:** cover ALB ELB 5xx responses, target 5xx responses, unhealthy target count, RDS CPU, free storage, database connections, and Auto Scaling in-service capacity.
- **EC2 detailed monitoring and ASG metrics:** configured for instance/ASG capacity visibility.
- **RDS log exports:** PostgreSQL and upgrade logs are selected.

Alarms without notification actions can detect/record a state but do not notify a human. The project does not configure an SNS topic, paging destination, incident automation, or centralized log archive. Flow Logs and access logs also need post-deployment delivery verification; static Terraform cannot prove that records arrive or are reviewed.

## 11. Threat model and residual risk

| Threat | Preventive controls in design | Detective control in design | Residual risk |
|---|---|---|---|
| Unauthorised public access to EC2/RDS | No EC2 public IP; ALB is the only intended ingress; RDS private; tier SG restrictions | Flow Logs, ALB logs, alarms | A bad future route/SG change or account-level exposure can still create risk; no AWS Config guardrail is deployed here. |
| Lateral movement between tiers | ALB→app on one port; app→DB on 5432; limited endpoint access | Flow Logs | A compromised app can use its explicitly allowed DB path and instance role. |
| Compromised EC2 instance | IMDSv2, dedicated role, no static keys, restricted routes/egress, no SSH | Flow Logs; CloudTrail/GuardDuty would be account controls | Any permission granted to the instance can be abused; selected SSM actions and wildcard resource scopes remain. |
| Unauthorised database access | Private DB, SG source is app SG, TLS enforced at parameter level, encryption at rest | RDS logs and metrics | App/database credentials and database authorization need operational management and audit controls. |
| Excessive IAM permissions | Custom role and narrow action list; endpoint policy adds a filter | IAM Access Analyzer/CloudTrail would be external account controls | A static policy review cannot prove actual effective permissions across all account policies. |
| Unrestricted outbound traffic/exfiltration | No NAT by default, explicit SG egress, endpoint policy | Flow Logs; GuardDuty would be external | Enabling NAT allows any HTTPS destination; approved endpoint paths could still be misused. |
| Misconfigured VPC endpoint | Dedicated endpoint SG, TLS port, endpoint policies, account conditions | CloudTrail and Flow Logs | Region/service support and policy evaluation require live validation. |
| Accidental public exposure | Private subnet placement, no public EC2 IP, RDS public false, static scanner workflow | AWS Config/Security Hub/CloudTrail would be external | Static scans do not detect deployed drift or account-side changes. |
| Logging gap | Encrypted Flow Logs group, ALB logs, scoped delivery policy, retention, alarms | Alarms and delivered logs | Delivery, retention behavior, review ownership, and alert routing cannot be proven offline. |

## 12. Terraform organization and review workflow

Root `main.tf` composes modules for network, endpoints, security groups, IAM, compute, database, and observability. Each module owns a coherent responsibility and exports only the identifiers needed by another module. Root variables centralize configurable CIDRs, AZ names, names, app and DB choices, certificate ARN, NAT toggle, and tags. Outputs expose useful resource identifiers. `terraform.tfvars.example` contains example values but no AWS credentials or database password.

Terraform and the AWS provider are pinned to exact versions. The repository includes formatting, TFLint, Checkov, and CI configuration. The CI workflow is intended for static checks without AWS credentials and does not run `plan` or `apply`. At the time of the validation report, provider registry access was unavailable, `.terraform.lock.hcl` still needed to be generated, and provider-backed `terraform validate`, TFLint, and Checkov had not all run locally. Treat those as outstanding validation work; do not describe the code as fully validated merely because it is documented.

Recommended static review sequence (run only when the tools and provider registry are available):

```sh
terraform fmt -check -recursive
terraform init -backend=false
terraform validate
tflint --init
tflint --recursive
checkov -d . --framework terraform --config-file .checkov.yaml
```

No command in this sequence deploys resources. `terraform plan` is not a deployment, but this project intentionally avoids it because data sources resolve live account/region/image information, require network access and possibly credentials, and are outside the no-account-access scope. `terraform apply` is prohibited by the project’s $0 boundary.

### What a successful static check would and would not prove

Formatting checks style. Initialization obtains provider modules/plugins and prepares schemas. Validation checks configuration structure against provider schemas. TFLint catches Terraform/AWS-specific patterns; Checkov evaluates policy rules. None proves that AWS will accept every policy, that the selected service exists in a chosen region, that the certificate and globally named bucket are valid, that endpoint traffic works, that RDS TLS succeeds, that alarms fire, or that costs match a target. Those are plan-time, deployment-time, or operational questions.

## 13. Interview questions you may get

### “A subnet has an IGW route. Does that make every instance public?”

No. The route provides a path to the Internet Gateway, but an instance also needs a public IPv4 address (or other supported public addressing) and permissive security controls. FortressVPC disables automatic public IPv4 assignment on all subnets and places EC2 in app subnets without an IGW route. The ALB is the intended public-facing resource.

### “If the app SG allows 5432 to the DB SG, is that enough?”

No. The route must exist, the DB subnet must be reachable within the VPC, and the database SG must allow inbound TCP 5432 from the app SG. The database must also listen on the port, the client must have valid credentials, and TLS/database authorization must succeed. The SG rule handles only one layer of network authorization.

### “Why no broad egress rule?”

Broad egress makes it easier for a compromised workload to contact arbitrary destinations. The default app rules allow only the database on 5432, endpoint SG on 443, and S3 prefix list on 443. NAT is off by default. When enabled, broad HTTPS egress is the documented compromise because destination IP allow-lists for internet services are brittle and security groups do not filter by DNS name. A production design needing domain-aware controls should consider an egress proxy or AWS Network Firewall and define its routing, policy, and costs.

### “Why not use only endpoint policies as your least-privilege control?”

They only filter traffic that uses that endpoint and do not grant identity permissions. IAM still determines what the role may call, while the endpoint policy constrains the path through that endpoint. Both should be narrow; service/resource policies and organization controls can further affect authorization.

### “Why put endpoints in app subnets?”

Those endpoints serve the private EC2 instances, and placing ENIs in both app AZs gives each AZ local endpoint capacity and avoids unnecessary cross-AZ endpoint dependency. Endpoint security group ingress is limited to the two app subnet CIDRs on TCP 443. The S3 gateway endpoint is different: it has no ENIs and is associated with the app route tables.

### “Could the database use NAT for patching?”

No, the DB subnets are intentionally isolated and RDS is a managed service. Database patching/maintenance is performed by AWS according to RDS configuration and maintenance windows, not by routing database ENIs to public repositories. Application EC2 patch workflows are a separate concern.

### “Why use two NAT Gateways?”

One per AZ makes each AZ’s app subnet use a same-AZ NAT, improving AZ independence and avoiding cross-AZ NAT traffic. It costs more in fixed hourly charges and processing. A single NAT reduces gateway count but concentrates dependency and can add cross-AZ transfer. This project chooses two when NAT is explicitly enabled, but disables NAT by default.

### “Is Multi-AZ the same as a read replica?”

No. This configuration selects Multi-AZ DB instance deployment. AWS maintains a standby for availability/failover; it is not intended as an independently readable endpoint. Read scaling/analytics would require a separately chosen read-replica or cluster design.

### “Does `sensitive = true` protect the DB password from state?”

No. It primarily redacts normal CLI output. Terraform state can still contain the value. A real deployment needs tightly protected, encrypted remote state and a reviewed secret-management approach. The sample tfvars intentionally has no password.

### “Why are there `Resource = "*"` permissions?”

Some SSM channel and legacy messaging operations do not support resource-level authorization. The design keeps the action list narrow and documents the wildcard-resource reason. For supported actions, such as instance information updates or S3 object reads, scope is narrowed to account/region instance ARNs and selected regional bucket paths. Wildcards should be action/resource-specific and re-reviewed as service authorization support changes.

### “Why configure HTTPS from ALB to EC2 if there is no app certificate?”

The target group expresses an HTTPS backend protocol, but the project does not create an application certificate or prove certificate validation. ALB does not validate target certificates. So this is an incomplete, design-only backend TLS assumption, not evidence of authenticated end-to-end TLS. A real deployment should supply a concrete backend TLS/certificate strategy or consciously choose HTTP within the VPC and document the risk.

### “Does SSM mean patching is solved?”

No. Private SSM endpoints permit selected agent control and session channels. Patch execution also needs the relevant SSM documents, content buckets, package repositories, agent version, IAM permissions, and scheduling/maintenance configuration. FortressVPC does not configure patch schedules or inventory associations, and no-NAT blocks public package repositories unless a private mirror or explicit egress path is designed.

### “How do you know the project works?”

We do not claim that it works in AWS. The project is static infrastructure design. Static checks can establish formatting, schema validity, and scanner findings when actually run. Live checks—ALB health, instance registration, SSM session, endpoint DNS/reachability, database TLS/auth/query, failover, log delivery, and cost—require deployment and are not part of this project. The validation report separates completed checks from blocked and deployment-only checks.

## 14. Honest status and next steps

FortressVPC is a detailed architecture and Terraform portfolio, not a production-ready service. Its strongest interview story is the reasoning chain: define trust zones, allocate non-overlapping space, route deliberately, permit a narrow set of flows in security groups, add endpoints for private AWS APIs, scope identity permissions, and document residual risks.

Before describing it as fully validated, generate and commit the provider lock file when registry access is available, run the configured local scanners, resolve their findings, and update the validation report with exact results. A real deployment would additionally require a certificate, secret/state design, regional endpoint review, a real application and its backend TLS model, cost review, and explicit authorization. The repository’s current scope intentionally stops before those deployment steps.

## 15. Project files to explore

- [Network and Security Blueprint v1.1](architecture-blueprint-v1.1.md) — topology, routes, traffic, endpoints, IAM, and threat matrix.
- [AWS service architecture diagram](architecture-diagram.svg) — visual subnet and request paths.
- [Validation report](validation-report.md) — checks run and offline/runtime limitations.
- [Repository README](../README.md) — project overview and commands.

