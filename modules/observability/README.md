# Observability module

Creates VPC Flow Logs to a KMS-encrypted CloudWatch log group with 90-day retention, scoped IAM trust/write policy, and alarms for ALB errors/target health, RDS CPU/storage/connections, and ASG in-service capacity. EC2 detailed monitoring is enabled; CPU metrics are per-instance and no aggregate CPU alarm is claimed. Account-level CloudTrail, GuardDuty, Security Hub, Config, and alert destinations remain outside scope.
