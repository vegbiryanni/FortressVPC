# Endpoints module

Creates an S3 gateway endpoint for the two app route tables and SSM, SSM Messages, and legacy EC2 Messages interface endpoints in the app subnets. Interface private DNS is enabled. Endpoint SG ingress is restricted to app subnet CIDRs on TCP/443; application SG egress references the endpoint SG. Endpoint policies and the instance role jointly restrict S3/SSM use.

CloudWatch Logs and KMS endpoints are deliberately omitted because the current AMI has no configured log agent and instances make no KMS API calls. See [Blueprint v1.1](../../docs/architecture-blueprint-v1.1.md) for cost and regional behavior. Interface endpoints cost per AZ/hour and for data; the S3 gateway endpoint has no hourly charge.
