# FortressVPC test evidence

[Passing workflow](https://github.com/vegbiryanni/FortressVPC/actions/runs/52570202326) · [Source at a3d9553](https://github.com/vegbiryanni/FortressVPC/tree/a3d9553e31d52aeb16adb552c036baa0c5137bb4) · [Failure analysis](troubleshooting.md)

**16 Terraform runs passed across 47 assertions.** A separate negative control enabled NAT in the default routing test. The assertion rejected that change.

[![GitHub Actions run 9 with both jobs passing](screenshots/actions.png)](https://github.com/vegbiryanni/FortressVPC/actions/runs/52570202326)

## Scanner terminal results

[Actions run 52693286875](https://github.com/vegbiryanni/FortressVPC/actions/runs/52693286875) · [Source 178198511f46](https://github.com/vegbiryanni/FortressVPC/tree/178198511f46d913491a69ee61f06e93459cbf42) · December 30, 2026 UTC

**Files** · [Workflow](../.github/workflows/scanner-terminal.yml), [capture script](terminal/scan.sh), [Checkov settings](../.checkov.yaml) and [TFLint rules](../.tflint.hcl). Checkov and Trivy read the [root configuration](../main.tf) and [modules](../modules/). Trivy applies the two [documented exceptions](../.trivyignore.yaml).

**Repeat the scans** · Open **Actions → Scanner terminal evidence → Run workflow** and choose the branch. The job runs Checkov 3.4.17, TFLint 0.66.0 with AWS ruleset 0.50.0 and Trivy 0.77.0 inside xterm. Download `scanner-results` from the completed run. Each PNG shows the command, revision, UTC time and terminal output. Trivy renders its table from the same scan that produced the JSON summary.

| Scan | Result | Evidence |
| --- | --- | --- |
| Checkov | 285 passed, 0 failed, 15 skipped | [Terminal](screenshots/checkov.png) · [JSON](scan-reports/terminal/checkov.json) |
| TFLint | 0 issues, 0 errors | [Terminal](screenshots/tflint.png) · [JSON](scan-reports/terminal/tflint.json) |
| Trivy | 0 HIGH or CRITICAL findings | [Terminal](screenshots/trivy.png) · [JSON](scan-reports/terminal/trivy.json) |

## Terraform and CI reproduction

The earlier CI run finished on December 29, 2026 UTC. The reports in sections 1–6 were collected on December 30, 2026 UTC. Run each block from a fresh checkout of `a3d9553e31d52aeb16adb552c036baa0c5137bb4`. Use a separate checkout for the negative control.

## 1. Reproduce the two CI jobs

**Files** · [Workflow](../.github/workflows/iac-static.yml), [provider lock](../.terraform.lock.hcl), [tool pin](../.terraform-version).

Open **Actions → IaC static checks → Run workflow** and select the branch under review. Compare the run's source SHA with the [recorded jobs and timestamps](test-results/actions.json). To inspect the captured run with GitHub CLI, use the following command.

```sh
gh run view 52570202326 --repo vegbiryanni/FortressVPC
```

Both `terraform` and `security-scan` succeeded on Ubuntu. The [log excerpts](execution-logs/ci.txt) include the earlier checksum error and the succeeding jobs.

## 2. Check configuration and count assertions

**Files** · [Root module](../main.tf), [eight modules](../modules/), [eight test files](../tests/), [lock file](../.terraform.lock.hcl).

Use Terraform 1.16.5, AWS provider 6.74.0 and TLS provider 4.4.2. Initialization accepts the pinned packages from a registry or a matching provider mirror.

```sh
terraform fmt -check -recursive
terraform init -backend=false -input=false -lockfile=readonly
terraform validate -json > validate.json
terraform test -no-color -junit-xml=terraform.xml
grep -hE '^[[:space:]]*assert[[:space:]]*\{' tests/*.tftest.hcl | wc -l
```

Validation produced zero errors and warnings. The [JUnit report](test-results/terraform.xml) records 16 passing runs. The [assertion inventory](test-results/assertions.json) counts the 47 assertion blocks in those runs by file and name. Cases cover routing, security groups, certificate choice, private endpoints, compute, RDS and monitoring.

[Validation JSON](test-results/validate.json) · [Terraform output](execution-logs/terraform.txt)

## 3. Confirm that the NAT guard fails on a regression

**Files** · [Network tests](../tests/network.tftest.hcl) and [network module](../modules/network/main.tf).

In a disposable checkout initialized as above, change the first `enable_nat_gateway = false` in the test variables to `true`. Keep the assertions unchanged. Use the platform's native path separator in the filter.

```sh
terraform test -no-color -filter=tests/network.tftest.hcl -junit-xml=negative.xml
```

Expected exit code **1**. The default-path test rejected the NAT gateways, elastic IPs and routes. The second test for explicitly enabled NAT passed. Discard the temporary input change before repeating the full suite.

[Expected-failure JUnit](test-results/nat-rejection.xml) · [Assertion message](execution-logs/nat-rejection.txt)

## 4. Check Terraform conventions

**Files** · [.tflint.hcl](../.tflint.hcl), root Terraform files and [module tree](../modules/).

Use TFLint 0.66.0 with AWS ruleset 0.50.0 and bundled Terraform ruleset 0.17.0.

```sh
tflint --init
tflint --recursive --format=json > tflint.json
```

[The report](scan-reports/tflint.json) contains zero issues and zero errors.

## 5. Inspect infrastructure policy

**Files** · [.checkov.yaml](../.checkov.yaml), [module policies](../modules/) and [exception register](../docs/validation-report.md).

Run Checkov 3.4.17. The first command uses the CI configuration. The second emits the detailed records for inspection from a directory outside the checkout.

```sh
checkov -d . --framework terraform --config-file .checkov.yaml --skip-download -o json
printf 'quiet: false\n' > ../checkov-detail.yaml
checkov -d . --framework terraform --config-file ../checkov-detail.yaml --skip-download -o json > ../checkov.json
```

[Checkov results](scan-reports/checkov.json) cover 81 resources and configuration blocks. **285 passed, 0 failed, 15 skipped** with zero parsing errors. The extract retains check IDs, resources, relative files, line ranges and outcomes.

## 6. Scan for high-severity misconfigurations

**Files** · [.trivyignore.yaml](../.trivyignore.yaml) and the Terraform root and modules. Review both exceptions before comparing counts.

```sh
trivy config --severity HIGH,CRITICAL --exit-code 1 --ignorefile .trivyignore.yaml --skip-dirs .terraform --format json --output trivy.json .
```

Trivy 0.77.0 returned exit code 0 with zero HIGH or CRITICAL failures. The [JSON report](scan-reports/trivy.json) uses the embedded checks. The [CI output](execution-logs/ci.txt) independently lists all three scan targets. Rule updates can change totals.
