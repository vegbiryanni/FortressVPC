# Compute module

Creates the internet-facing ALB, the ALB access-log bucket, the launch template, and the two-AZ Auto Scaling group.

- **ALB:** HTTPS listener on 443 (`ELBSecurityPolicy-TLS13-1-2-2021-06`) using the certificate ARN passed from the root module; HTTP listener on 80 returns an HTTP 301 redirect to HTTPS; `drop_invalid_header_fields = true`; deletion protection follows `enable_deletion_protection` (default `false` for the lab).
- **Target group:** HTTP on `app_port` (default 8080) with `GET /health` health checks. TLS terminates at the ALB; traffic from the ALB to the instances is plain HTTP inside the private app subnets.
- **Access-log bucket:** private (all four public access blocks), versioned, SSE-S3, 90-day object expiry, 7-day noncurrent-version expiry, 1-day abort-incomplete-multipart-upload. `force_destroy` follows `alb_logs_force_destroy` (default `true` so the lab can be destroyed).
- **Launch template:** IMDSv2 required, encrypted gp3 root volume, user data rendered from `user_data.sh.tpl`.
- **Auto Scaling group:** `min_size = 2`, `desired_capacity = 2`, `max_size = 4` across the two private app subnets, ELB health checks, CPU target tracking.

## Demo workload

`user_data.sh.tpl` is rendered into the launch template user data. On first boot each instance:

1. writes `/opt/fortressvpc/demo.py`, a small Python 3 HTTP service using only the standard library;
2. installs and starts a hardened systemd unit (`fortressvpc-demo.service`, `DynamicUser=yes`) on `APP_PORT`;
3. enables the preinstalled Amazon Linux 2023 SSM agent so Session Manager can be used if IAM/SSM access is granted.

`GET /health` returns `200 ok` and `GET /` returns a small status page with the instance hostname. The demo does **not** connect to RDS; it exists so the ALB target group becomes healthy and the stack serves a page end to end. It needs no internet egress, so it works with NAT disabled and the default SSM/S3 endpoints.
