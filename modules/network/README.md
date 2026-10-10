# Network module

Creates the VPC, locks down the default security group, two public/app/database subnets per AZ, dedicated route tables, IGW, and optional per-AZ NAT Gateways. App route tables are per-AZ so optional NAT routes remain AZ-local. Database routes are VPC-local only. The module enforces exactly six valid, unique, non-overlapping IPv4 subnet CIDRs inside the VPC.

NAT defaults off. Turning it on creates two NAT Gateways and two Elastic IPs, which are billable. Inputs and outputs are declared in the adjacent Terraform files.
