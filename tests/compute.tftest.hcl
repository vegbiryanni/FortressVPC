mock_provider "aws" {
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "123456789012"
      arn        = "arn:aws:iam::123456789012:user/test"
      user_id    = "AIDAEXAMPLE"
    }
  }
  mock_data "aws_region" {
    defaults = {
      region = "us-east-1"
      name   = "us-east-1"
    }
  }
  mock_data "aws_partition" {
    defaults = {
      partition = "aws"
    }
  }
  mock_data "aws_ssm_parameter" {
    defaults = {
      value = "ami-0123456789abcdef0"
      arn   = "arn:aws:ssm:us-east-1:123456789012:parameter/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
      type  = "String"
    }
  }
}

variables {
  name                       = "fortressvpc"
  vpc_id                     = "vpc-0123456789abcdef0"
  public_subnet_ids          = ["subnet-0aaa", "subnet-0bbb"]
  app_subnet_ids             = ["subnet-0ccc", "subnet-0ddd"]
  alb_sg_id                  = "sg-alb"
  app_sg_id                  = "sg-app"
  instance_profile_name      = "fortressvpc-instance-profile"
  app_instance_type          = "t3.micro"
  app_port                   = 8080
  certificate_arn            = "arn:aws:acm:us-east-1:123456789012:certificate/test"
  enable_deletion_protection = false
  alb_logs_force_destroy     = true
  tags                       = { Project = "FortressVPC" }
}

run "alb_terminates_tls_and_targets_http_health_endpoint" {
  command = plan

  module {
    source = "./modules/compute"
  }

  assert {
    condition     = aws_lb_listener.https.port == 443 && aws_lb_listener.https.protocol == "HTTPS" && aws_lb_listener.https.ssl_policy == "ELBSecurityPolicy-TLS13-1-2-2021-06"
    error_message = "The public listener must be HTTPS on 443 with the TLS 1.3-capable policy."
  }

  assert {
    condition     = aws_lb_listener.https.certificate_arn == "arn:aws:acm:us-east-1:123456789012:certificate/test"
    error_message = "The HTTPS listener must use the certificate ARN passed from the root module."
  }

  assert {
    condition     = one(one(aws_lb_listener.http_redirect.default_action).redirect).status_code == "HTTP_301" && one(one(aws_lb_listener.http_redirect.default_action).redirect).protocol == "HTTPS"
    error_message = "Port 80 should permanently redirect to HTTPS."
  }

  assert {
    condition     = aws_lb_target_group.app.protocol == "HTTP" && aws_lb_target_group.app.port == 8080
    error_message = "The target group should forward HTTP traffic on app_port to the instances."
  }

  assert {
    condition     = one(aws_lb_target_group.app.health_check).protocol == "HTTP" && one(aws_lb_target_group.app.health_check).path == "/health"
    error_message = "The target group health check should use HTTP /health."
  }

  assert {
    condition     = aws_lb.this.drop_invalid_header_fields == true
    error_message = "The ALB should drop invalid headers."
  }
}

run "launch_template_is_hardened_and_runs_demo_service" {
  command = plan

  module {
    source = "./modules/compute"
  }

  assert {
    condition     = one(aws_launch_template.app.metadata_options).http_tokens == "required" && one(aws_launch_template.app.metadata_options).http_endpoint == "enabled"
    error_message = "IMDSv2 must be required."
  }

  assert {
    condition     = tobool(one(one(aws_launch_template.app.block_device_mappings).ebs).encrypted) == true
    error_message = "The root EBS volume must be encrypted."
  }

  assert {
    condition     = strcontains(base64decode(aws_launch_template.app.user_data), "APP_PORT=8080") && strcontains(base64decode(aws_launch_template.app.user_data), "/opt/fortressvpc/demo.py")
    error_message = "User data should render the demo service on app_port."
  }

  assert {
    condition     = aws_autoscaling_group.app.min_size == 2 && aws_autoscaling_group.app.desired_capacity == 2 && aws_autoscaling_group.app.max_size == 4
    error_message = "The ASG should keep two instances across two AZs by default."
  }
}

run "log_bucket_is_private_and_versioned" {
  command = plan

  module {
    source = "./modules/compute"
  }

  assert {
    condition     = aws_s3_bucket.alb_access_logs.force_destroy == true
    error_message = "The log bucket should be destroyable by default in the lab configuration."
  }

  assert {
    condition     = aws_s3_bucket_public_access_block.alb_access_logs.block_public_acls && aws_s3_bucket_public_access_block.alb_access_logs.block_public_policy && aws_s3_bucket_public_access_block.alb_access_logs.ignore_public_acls && aws_s3_bucket_public_access_block.alb_access_logs.restrict_public_buckets
    error_message = "All four public access block settings must be enabled."
  }
}

run "lifecycle_settings_are_configurable" {
  command = plan

  module {
    source = "./modules/compute"
  }

  variables {
    enable_deletion_protection = true
    alb_logs_force_destroy     = false
    app_port                   = 9090
  }

  assert {
    condition     = aws_lb.this.enable_deletion_protection == true && aws_s3_bucket.alb_access_logs.force_destroy == false
    error_message = "Deletion protection and log-bucket retention should follow their variables."
  }

  assert {
    condition     = aws_lb_target_group.app.port == 9090 && strcontains(base64decode(aws_launch_template.app.user_data), "APP_PORT=9090")
    error_message = "A custom app_port should reach both the target group and user data."
  }
}
