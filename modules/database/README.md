# Database module

Creates a private PostgreSQL 16 RDS instance in isolated subnets: two-AZ DB subnet group, app-only SG attachment, customer-managed KMS key, a parameter group that sets `rds.force_ssl=1`, seven-day backups, Multi-AZ standby, 20 GiB initial storage with a 100 GiB autoscaling cap, Performance Insights encrypted with the same CMK, Enhanced Monitoring at 60-second granularity through a scoped `rds-monitoring` role, IAM database authentication enabled alongside password login, and PostgreSQL/upgrade log exports.

Destroy behavior is configurable:

- `enable_deletion_protection` (lab default `false`, production `true`) applies to the RDS instance.
- `skip_final_snapshot` (lab default `true`, production `false`) controls whether a final snapshot named `<name>-final-snapshot` is taken on destroy.

The required database password is sensitive in Terraform, but state still contains it. A real deployment would need managed Secrets Manager credentials, encrypted remote state, and rotation. The demo workload does not connect to the database, so no database connectivity test is performed.
