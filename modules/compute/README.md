# Compute module

Creates the internet-facing HTTPS ALB, S3 access log bucket and policy, HTTPS target group, encrypted IMDSv2-only launch template, and two-AZ CPU target-tracking ASG. The Amazon Linux x86_64 image is resolved from an AWS public SSM parameter at plan time; choose a compatible x86_64 EC2 type or change the AMI parameter for another architecture. No application listener is installed; target health is expected to fail, so this module is architecture code and must not be applied as a working service.

Access logs use SSE-S3, public access blocks, a constrained ELB delivery policy, and 90-day expiration. The S3 bucket name includes account and region to reduce collision risk; global bucket-name uniqueness still requires deployment-time confirmation.
