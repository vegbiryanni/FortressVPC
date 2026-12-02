resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = merge(var.tags, { Name = "${var.name}-vpc" })
  lifecycle {
    precondition {
      condition     = length(var.azs) == 2 && length(var.public_cidrs) == 2 && length(var.app_cidrs) == 2 && length(var.db_cidrs) == 2
      error_message = "Two AZs and two subnet CIDRs per tier are required."
    }
    precondition {
      condition     = try(length(distinct(local.all_subnet_cidrs)) == 6 && alltrue([for cidr in local.all_subnet_cidrs : !strcontains(cidr, ":") && cidrhost(cidr, 0) == split("/", cidr)[0] && cidrcontains(var.vpc_cidr, cidrhost(cidr, 0)) && cidrcontains(var.vpc_cidr, cidrhost(cidr, -1))]), false)
      error_message = "All six subnet CIDRs must be canonical IPv4 ranges inside the VPC and unique."
    }
    precondition {
      condition     = try(alltrue(flatten([for i, cidr in local.all_subnet_cidrs : [for j, other in local.all_subnet_cidrs : i == j || (!cidrcontains(cidr, cidrhost(other, 0)) && !cidrcontains(other, cidrhost(cidr, 0)))]])), false)
      error_message = "Subnet CIDRs must not overlap."
    }
  }
}
resource "aws_default_security_group" "locked" {
  vpc_id                 = aws_vpc.this.id
  ingress                = []
  egress                 = []
  revoke_rules_on_delete = true
  tags                   = merge(var.tags, { Name = "${var.name}-default-sg-locked" })
}
locals {
  all_subnet_cidrs = concat(var.public_cidrs, var.app_cidrs, var.db_cidrs)
}
resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
  tags   = merge(var.tags, { Name = "${var.name}-igw" })
}
resource "aws_eip" "nat" {
  count  = var.enable_nat_gateway ? 2 : 0
  domain = "vpc"
  tags   = merge(var.tags, { Name = "${var.name}-nat-eip-${count.index + 1}" })
}
resource "aws_nat_gateway" "this" {
  count         = var.enable_nat_gateway ? 2 : 0
  allocation_id = aws_eip.nat[count.index].id
  subnet_id     = aws_subnet.public[count.index].id
  depends_on    = [aws_internet_gateway.this, aws_route.public_default]
  tags          = merge(var.tags, { Name = "${var.name}-nat-${count.index + 1}" })
}
resource "aws_subnet" "public" {
  count                   = 2
  vpc_id                  = aws_vpc.this.id
  availability_zone       = var.azs[count.index]
  cidr_block              = var.public_cidrs[count.index]
  map_public_ip_on_launch = false
  tags                    = merge(var.tags, { Name = "${var.name}-public-${count.index + 1}", Tier = "public" })
}
resource "aws_subnet" "app" {
  count                   = 2
  vpc_id                  = aws_vpc.this.id
  availability_zone       = var.azs[count.index]
  cidr_block              = var.app_cidrs[count.index]
  map_public_ip_on_launch = false
  tags                    = merge(var.tags, { Name = "${var.name}-app-${count.index + 1}", Tier = "application" })
}
resource "aws_subnet" "db" {
  count                   = 2
  vpc_id                  = aws_vpc.this.id
  availability_zone       = var.azs[count.index]
  cidr_block              = var.db_cidrs[count.index]
  map_public_ip_on_launch = false
  tags                    = merge(var.tags, { Name = "${var.name}-db-${count.index + 1}", Tier = "database" })
}
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id
  tags   = merge(var.tags, { Name = "${var.name}-public-rt" })
}
resource "aws_route" "public_default" {
  route_table_id         = aws_route_table.public.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.this.id
}
resource "aws_route_table_association" "public" {
  count          = 2
  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}
resource "aws_route_table" "app" {
  count  = 2
  vpc_id = aws_vpc.this.id
  tags   = merge(var.tags, { Name = "${var.name}-app-${count.index + 1}-rt" })
}
resource "aws_route_table_association" "app" {
  count          = 2
  subnet_id      = aws_subnet.app[count.index].id
  route_table_id = aws_route_table.app[count.index].id
}
resource "aws_route" "app_nat" {
  count                  = var.enable_nat_gateway ? 2 : 0
  route_table_id         = aws_route_table.app[count.index].id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.this[count.index].id
}
resource "aws_route_table" "db" {
  vpc_id = aws_vpc.this.id
  tags   = merge(var.tags, { Name = "${var.name}-db-isolated-rt" })
}
resource "aws_route_table_association" "db" {
  count          = 2
  subnet_id      = aws_subnet.db[count.index].id
  route_table_id = aws_route_table.db.id
}
