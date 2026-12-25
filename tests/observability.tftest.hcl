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
}

variables {
  name                    = "fortressvpc"
  vpc_id                  = "vpc-0123456789abcdef0"
  alb_arn_suffix          = "app/fortressvpc-alb/0123456789abcdef"
  target_group_arn_suffix = "targetgroup/fortressvpc-app-tg/0123456789abcdef"
  db_instance_id          = "fortressvpc-postgres"
  autoscaling_group_name  = "fortressvpc-app-asg"
  tags                    = { Project = "FortressVPC" }
}

run "flow_logs_are_encrypted_and_retained_for_90_days" {
  command = plan

  module {
    source = "./modules/observability"
  }

  assert {
    condition     = aws_cloudwatch_log_group.flow.retention_in_days == 90
    error_message = "The flow log group should retain logs for 90 days."
  }

  assert {
    condition     = aws_flow_log.this.traffic_type == "ALL" && aws_flow_log.this.log_destination_type == "cloud-watch-logs" && aws_flow_log.this.max_aggregation_interval == 60
    error_message = "VPC Flow Logs should capture all traffic to CloudWatch Logs at 60-second aggregation."
  }

  assert {
    condition     = aws_kms_key.logs.enable_key_rotation == true
    error_message = "The CloudWatch Logs KMS key should rotate."
  }
}

run "alarms_cover_alb_rds_and_asg" {
  command = plan

  module {
    source = "./modules/observability"
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.alb_5xx.threshold == 5 && aws_cloudwatch_metric_alarm.db_cpu.threshold == 80 && aws_cloudwatch_metric_alarm.asg_capacity.threshold == 2
    error_message = "Expected alarm thresholds should be configured."
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.unhealthy_hosts.threshold == 1 && aws_cloudwatch_metric_alarm.db_free_storage.threshold == 5000000000 && aws_cloudwatch_metric_alarm.db_connections.threshold == 80 && aws_cloudwatch_metric_alarm.target_5xx.threshold == 5
    error_message = "All seven CloudWatch alarms should be configured."
  }
}
