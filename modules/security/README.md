# Security groups module

Creates independent ALB, EC2 app, and RDS SGs with standalone ingress/egress rule resources. Tier initiation uses SG references. Optional NAT mode adds only TCP/443 app egress to `0.0.0.0/0`; it is disabled by default. The endpoint SG is owned by the endpoints module to keep module responsibilities clear.
