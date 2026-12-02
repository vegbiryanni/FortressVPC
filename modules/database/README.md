# Database module

Creates a private PostgreSQL 16 RDS instance, two-AZ DB subnet group, app-only SG attachment, customer-managed KMS key, a parameter group that sets `rds.force_ssl=1`, seven-day backups, Multi-AZ standby, deletion protection, 20 GiB initial storage with 100 GiB autoscaling cap, Performance Insights, and PostgreSQL/upgrade log exports. TLS client connectivity still requires a client that validates the RDS certificate; no application client exists here.

The required database password is sensitive in Terraform, but state still contains it. A real deployment would need managed Secrets Manager credentials, encrypted remote state, and rotation. No database connectivity test is performed.
