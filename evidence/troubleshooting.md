# Diagnosing the CI failure

## Linux provider checksum mismatch

**Files** · [.terraform.lock.hcl](../.terraform.lock.hcl), [versions.tf](../versions.tf), [workflow](../.github/workflows/iac-static.yml).

1. Open [the failed run](https://github.com/vegbiryanni/FortressVPC/actions/runs/52569509900) at `6029c280aad553372f056e99854527086e1c2fc0`. Inspect **Validate configuration** and compare the [error excerpt](execution-logs/ci.txt).
2. Terraform reported cache checksum mismatches for AWS 6.74.0 and TLS 4.4.2. The lock file needed Linux package hashes in addition to the Windows entries.
3. Run the commands below in the initialized root. Review new hashes and confirm that the provider versions are unchanged.

```sh
terraform providers lock -platform=linux_amd64 -platform=windows_amd64
git diff -- .terraform.lock.hcl
terraform init -backend=false -input=false -lockfile=readonly
terraform validate -no-color
terraform test -no-color
```

[Commit a3d9553](https://github.com/vegbiryanni/FortressVPC/commit/a3d9553e31d52aeb16adb552c036baa0c5137bb4) added two package hashes. [Run 52570202326](https://github.com/vegbiryanni/FortressVPC/actions/runs/52570202326) passed both jobs with read-only initialization intact.

## Interpreting the expected rejection

The NAT check deliberately supplies a conflicting input in a throwaway test copy. Look for **1 passed, 1 failed** in the [negative control](execution-logs/nat-rejection.txt). If Terraform reports zero tests, check the filter path. On Windows use `-filter=tests\network.tftest.hcl`. The unmodified [full suite](execution-logs/terraform.txt) must pass all 16 runs.
