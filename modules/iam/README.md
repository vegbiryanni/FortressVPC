# IAM module

Creates the EC2 trust role and instance profile. Its inline permissions are limited to Systems Manager control/data channels and regional SSM-managed S3 object downloads. Some SSM channel actions require `Resource = "*"`; account boundaries and endpoint policies provide additional constraints. Human operator identity and MFA remain external account prerequisites.
