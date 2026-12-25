data "aws_iam_policy_document" "assume_ec2" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}
resource "aws_iam_role" "instance" {
  name               = "${var.name}-instance-role"
  assume_role_policy = data.aws_iam_policy_document.assume_ec2.json
  tags               = var.tags
}
data "aws_partition" "current" {}
data "aws_region" "current" {}
data "aws_caller_identity" "current" {}
data "aws_iam_policy_document" "instance" {
  statement {
    sid       = "InstanceHeartbeat"
    actions   = ["ssm:UpdateInstanceInformation"]
    resources = ["arn:${data.aws_partition.current.partition}:ec2:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:instance/*"]
  }
  statement {
    sid       = "SessionManagerChannels"
    actions   = ["ssmmessages:CreateControlChannel", "ssmmessages:CreateDataChannel", "ssmmessages:OpenControlChannel", "ssmmessages:OpenDataChannel", "ec2messages:AcknowledgeMessage", "ec2messages:DeleteMessage", "ec2messages:FailMessage", "ec2messages:GetEndpoint", "ec2messages:GetMessages", "ec2messages:SendReply"]
    resources = ["*"]
  }
  statement {
    sid     = "ReadRegionalSystemsManagerContent"
    actions = ["s3:GetObject"]
    resources = [
      "arn:${data.aws_partition.current.partition}:s3:::amazon-ssm-${var.aws_region}/*",
      "arn:${data.aws_partition.current.partition}:s3:::aws-ssm-${var.aws_region}/*",
      "arn:${data.aws_partition.current.partition}:s3:::aws-patch-manager-${var.aws_region}-*/*",
      "arn:${data.aws_partition.current.partition}:s3:::patch-baseline-snapshot-${var.aws_region}*/*"
    ]
  }
}
resource "aws_iam_role_policy" "instance" {
  name   = "${var.name}-runtime-minimum"
  role   = aws_iam_role.instance.id
  policy = data.aws_iam_policy_document.instance.json
}
resource "aws_iam_instance_profile" "this" {
  name = "${var.name}-instance-profile"
  role = aws_iam_role.instance.name
  tags = var.tags
}
