# FortressVPC validation report

**Report status:** Static validation incomplete because provider initialization could not reach the Terraform Registry in the local environment.  
**AWS status:** No AWS credentials were used; no plan, apply, deployment, or runtime test was run.

## 1. Checks passed locally

| Check | Result | Evidence/notes |
|---|---|---|
| `terraform fmt -check -recursive` | Passed | Run with installed Terraform v1.16.5 after the current Terraform edits. |
| Repository/doc review | Completed | Compared module wiring, route/SG rules, endpoint inventory, IAM policy documents, and docs to the master project instructions. This is a manual source review, not provider schema validation. |

## 2. Findings requiring remediation or completion

| Finding | Status | Required next step |
|---|---|---|
| Provider dependency lock file is absent | Open | Run `terraform init -backend=false` with registry access, review generated `.terraform.lock.hcl`, commit it, then use `-lockfile=readonly` in CI. Exact provider version is pinned in `versions.tf` meanwhile. |
| Provider initialization | Blocked locally | `terraform init -backend=false -input=false` failed resolving `registry.terraform.io` because DNS/network access was unavailable. The environment rejected permission escalation. |
| `terraform validate -no-color` | Blocked before configuration validation | Current run reports `Missing required provider` for `registry.terraform.io/hashicorp/aws`. It requires successful provider initialization; run again after `terraform init` succeeds. |
| TFLint | Not installed locally | `.tflint.hcl` and CI steps are configured. Run `tflint --init` and `tflint --recursive` in an environment with network access. |
| Checkov | Not installed locally | `.checkov.yaml` and CI step are configured. Run the scan and remediate findings or document each justified exception. |
| Terraform plan | Not run by design | Plan can query AWS data sources (account identity, region, public AMI parameter) and requires account/network access. It is outside the no-account-access validation scope. |

The CI workflow initializes with `-backend=false`, validates, runs TFLint, and scans with Checkov. It does not contain AWS credentials and never runs `plan` or `apply`. Until the generated dependency lock file is committed, CI creates an ephemeral lock file; after a lock file exists, CI initializes in read-only lock mode.

## 3. Checks requiring AWS deployment/runtime

- ALB certificate/listener creation, access-log delivery and bucket policy acceptance.
- ALB target health (expected to fail because no application is supplied).
- EC2-to-RDS connectivity and PostgreSQL authentication.
- Session Manager connectivity, SSM Agent registration, and regional endpoint availability.
- S3 endpoint access to AWS-managed content and SSM Patch Manager behavior.
- Flow Log delivery status, CloudWatch alarm metrics, KMS service use, and log retention behavior.
- NAT egress, if explicitly enabled in a separately authorized deployment.

## 4. Offline assumptions

- The selected Region supports the configured AMI parameter and each selected interface endpoint; `ec2messages` is not supported in Regions launched in 2024 or later.
- S3 bucket names are globally available and the ALB logging bucket policy conforms to the selected partition/Region.
- AWS service authorization supports the endpoint/IAM action and condition combinations as written.
- A matching ACM certificate exists for a future deployment.
- RDS engine version/class, Multi-AZ availability, and all current pricing are available in the selected Region.
- NAT, interface endpoints, ALB, RDS, KMS, CloudWatch, S3 log storage, backups, and transfer have nonzero costs if deployed. No free-tier or $0 deployment is assumed.

Static source checks cannot establish runtime security, account guardrails, regional service availability, or actual cost. No `terraform apply` is permitted under this project scope.
