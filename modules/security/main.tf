resource "aws_security_group" "alb" {
  #checkov:skip=CKV2_AWS_5:attached to the ALB in module.compute (cross-module reference invisible to graph check)
  name        = "${var.name}-alb-sg"
  description = "HTTPS ingress; target traffic only to app tier"
  vpc_id      = var.vpc_id
  egress      = []
  tags        = merge(var.tags, { Name = "${var.name}-alb-sg" })
}
resource "aws_vpc_security_group_ingress_rule" "alb_https" {
  security_group_id = aws_security_group.alb.id
  description       = "Public HTTPS listener"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "0.0.0.0/0"
}
resource "aws_vpc_security_group_ingress_rule" "alb_http_redirect" {
  #checkov:skip=CKV_AWS_260:Port 80 is open only on the ALB SG; the ALB listener returns an HTTP_301 redirect to HTTPS and never serves content over HTTP
  security_group_id = aws_security_group.alb.id
  description       = "Public HTTP listener that only redirects to HTTPS"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  cidr_ipv4         = "0.0.0.0/0"
}
resource "aws_security_group" "app" {
  #checkov:skip=CKV2_AWS_5:attached to the launch template in module.compute (cross-module reference invisible to graph check)
  name        = "${var.name}-app-sg"
  description = "App ingress from ALB only"
  vpc_id      = var.vpc_id
  egress      = []
  tags        = merge(var.tags, { Name = "${var.name}-app-sg" })
}
resource "aws_vpc_security_group_ingress_rule" "app_from_alb" {
  security_group_id            = aws_security_group.app.id
  description                  = "Application listener from ALB SG"
  ip_protocol                  = "tcp"
  from_port                    = var.app_port
  to_port                      = var.app_port
  referenced_security_group_id = aws_security_group.alb.id
}
resource "aws_security_group" "db" {
  #checkov:skip=CKV2_AWS_5:attached to the RDS instance in module.database (cross-module reference invisible to graph check)
  name        = "${var.name}-db-sg"
  description = "PostgreSQL ingress from app SG only"
  vpc_id      = var.vpc_id
  egress      = []
  tags        = merge(var.tags, { Name = "${var.name}-db-sg" })
}
resource "aws_vpc_security_group_ingress_rule" "db_from_app" {
  security_group_id            = aws_security_group.db.id
  description                  = "PostgreSQL from app SG"
  ip_protocol                  = "tcp"
  from_port                    = var.db_port
  to_port                      = var.db_port
  referenced_security_group_id = aws_security_group.app.id
}
resource "aws_vpc_security_group_egress_rule" "alb_to_app" {
  security_group_id            = aws_security_group.alb.id
  description                  = "ALB target traffic"
  ip_protocol                  = "tcp"
  from_port                    = var.app_port
  to_port                      = var.app_port
  referenced_security_group_id = aws_security_group.app.id
}
resource "aws_vpc_security_group_egress_rule" "app_to_db" {
  security_group_id            = aws_security_group.app.id
  description                  = "PostgreSQL to DB tier only"
  ip_protocol                  = "tcp"
  from_port                    = var.db_port
  to_port                      = var.db_port
  referenced_security_group_id = aws_security_group.db.id
}
resource "aws_vpc_security_group_egress_rule" "app_to_endpoint" {
  security_group_id            = aws_security_group.app.id
  description                  = "TLS to interface endpoint SG only"
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
  referenced_security_group_id = var.endpoint_sg_id
}
resource "aws_vpc_security_group_egress_rule" "app_to_s3_endpoint" {
  security_group_id = aws_security_group.app.id
  description       = "HTTPS to S3 managed prefix list through gateway endpoint"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  prefix_list_id    = var.s3_prefix_list_id
}
resource "aws_vpc_security_group_egress_rule" "app_https_via_optional_nat" {
  count             = var.enable_nat_gateway ? 1 : 0
  security_group_id = aws_security_group.app.id
  description       = "Optional TCP 443 internet egress, only when explicitly enabling billable per-AZ NAT"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "0.0.0.0/0"
}
