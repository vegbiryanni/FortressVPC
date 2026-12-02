output "endpoint_security_group_id" { value = aws_security_group.interface.id }
output "interface_endpoint_ids" { value = { for key, endpoint in aws_vpc_endpoint.interface : key => endpoint.id } }
output "s3_endpoint_id" { value = aws_vpc_endpoint.s3.id }
output "s3_prefix_list_id" { value = aws_vpc_endpoint.s3.prefix_list_id }
