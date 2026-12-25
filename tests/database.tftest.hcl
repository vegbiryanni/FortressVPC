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
  name                       = "fortressvpc"
  db_subnet_ids              = ["subnet-0aaa", "subnet-0bbb"]
  db_sg_id                   = "sg-db"
  db_name                    = "fortress"
  username                   = "fortressadmin"
  password                   = "not-a-real-password"
  instance_class             = "db.t4g.micro"
  allocated_storage          = 20
  enable_deletion_protection = false
  skip_final_snapshot        = true
  tags                       = { Project = "FortressVPC" }
}

run "rds_defaults_are_private_encrypted_and_multi_az" {
  command = plan

  module {
    source = "./modules/database"
  }

  assert {
    condition     = aws_db_instance.this.publicly_accessible == false && aws_db_instance.this.storage_encrypted == true && aws_db_instance.this.multi_az == true
    error_message = "RDS must be private, encrypted and Multi-AZ."
  }

  assert {
    condition     = aws_db_instance.this.backup_retention_period == 7 && aws_db_instance.this.performance_insights_enabled == true && aws_db_instance.this.monitoring_interval == 60
    error_message = "Backups, Performance Insights and 60-second Enhanced Monitoring should stay enabled."
  }

  assert {
    condition     = aws_db_instance.this.iam_database_authentication_enabled == true && contains(aws_db_instance.this.enabled_cloudwatch_logs_exports, "postgresql")
    error_message = "IAM authentication and PostgreSQL log export should stay enabled."
  }

  assert {
    condition     = aws_db_instance.this.deletion_protection == false && aws_db_instance.this.skip_final_snapshot == true && aws_db_instance.this.final_snapshot_identifier == null
    error_message = "Lab defaults should allow a clean destroy without a final snapshot."
  }

  assert {
    condition     = aws_kms_key.db.enable_key_rotation == true && aws_db_parameter_group.this.name == "fortressvpc-postgres16-tls"
    error_message = "The customer-managed key should rotate and the TLS parameter group should exist."
  }
}

run "production_style_destroy_protections" {
  command = plan

  module {
    source = "./modules/database"
  }

  variables {
    enable_deletion_protection = true
    skip_final_snapshot        = false
  }

  assert {
    condition     = aws_db_instance.this.deletion_protection == true && aws_db_instance.this.skip_final_snapshot == false && aws_db_instance.this.final_snapshot_identifier == "fortressvpc-final-snapshot"
    error_message = "Deletion protection and the final snapshot should follow their variables."
  }
}
