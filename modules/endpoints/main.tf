data "aws_region" "current" {}
data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}

locals {
  interface_services = toset(["ssm", "ssmmessages", "ec2messages"])
  ssm_s3_objects = [
    "arn:${data.aws_partition.current.partition}:s3:::amazon-ssm-${data.aws_region.current.region}/*",
    "arn:${data.aws_partition.current.partition}:s3:::aws-ssm-${data.aws_region.current.region}/*",
    "arn:${data.aws_partition.current.partition}:s3:::aws-patch-manager-${data.aws_region.current.region}-*/*",
    "arn:${data.aws_partition.current.partition}:s3:::patch-baseline-snapshot-${data.aws_region.current.region}*/*"
  ]
}

resource "aws_vpc_endpoint" "s3" {
  vpc_id            = var.vpc_id
  service_name      = "com.amazonaws.${data.aws_region.current.region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = var.app_route_table_ids
  policy            = data.aws_iam_policy_document.s3_endpoint.json
  tags              = merge(var.tags, { Name = "${var.name}-s3-endpoint" })
}

data "aws_iam_policy_document" "s3_endpoint" {
  statement {
    sid       = "ReadRegionalSystemsManagerContent"
    effect    = "Allow"
    actions   = ["s3:GetObject"]
    resources = local.ssm_s3_objects
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:PrincipalAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}

resource "aws_security_group" "interface" {
  name        = "${var.name}-endpoint-sg"
  description = "HTTPS ingress from application subnets to interface endpoints"
  vpc_id      = var.vpc_id
  egress      = []
  tags        = merge(var.tags, { Name = "${var.name}-endpoint-sg" })
}

resource "aws_vpc_security_group_ingress_rule" "https_from_app" {
  count             = length(var.app_cidrs)
  security_group_id = aws_security_group.interface.id
  description       = "TLS from app subnet ${count.index + 1}"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = var.app_cidrs[count.index]
}

resource "aws_vpc_endpoint" "interface" {
  for_each            = local.interface_services
  vpc_id              = var.vpc_id
  service_name        = "com.amazonaws.${data.aws_region.current.region}.${each.key}"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = var.app_subnet_ids
  private_dns_enabled = true
  security_group_ids  = [aws_security_group.interface.id]
  policy              = data.aws_iam_policy_document.interface_endpoint[each.key].json
  tags                = merge(var.tags, { Name = "${var.name}-${each.key}-endpoint" })
}

data "aws_iam_policy_document" "interface_endpoint" {
  for_each = local.interface_services
  statement {
    sid       = "AllowRegionalManagedNodeCalls"
    effect    = "Allow"
    actions   = each.key == "ssm" ? ["ssm:UpdateInstanceInformation"] : each.key == "ssmmessages" ? ["ssmmessages:CreateControlChannel", "ssmmessages:CreateDataChannel", "ssmmessages:OpenControlChannel", "ssmmessages:OpenDataChannel"] : ["ec2messages:AcknowledgeMessage", "ec2messages:DeleteMessage", "ec2messages:FailMessage", "ec2messages:GetEndpoint", "ec2messages:GetMessages", "ec2messages:SendReply"]
    resources = each.key == "ssm" ? ["arn:${data.aws_partition.current.partition}:ec2:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:instance/*"] : ["*"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:PrincipalAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}
