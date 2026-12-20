# One Postgres server per service that stores data. A slow query or a wrong
# migration in one service then can't hurt the other.
locals {
  databases = toset(["installments", "ledger"])
}

resource "aws_db_instance" "service" {
  for_each = local.databases

  identifier     = "${var.name}-${each.key}"
  engine         = "postgres"
  engine_version = "16"
  instance_class = var.production ? "db.m7g.large" : "db.t4g.micro"
  db_name        = each.key
  username       = each.key

  # AWS creates the password, keeps it in Secrets Manager and changes it.
  # It never appears in the Terraform state.
  manage_master_user_password = true

  allocated_storage     = 20
  max_allocated_storage = 200 # grows by itself instead of filling up
  storage_type          = "gp3"
  storage_encrypted     = true

  db_subnet_group_name   = module.vpc.database_subnet_group_name
  vpc_security_group_ids = [aws_security_group.database.id]
  publicly_accessible    = false
  multi_az               = var.production

  # Restore to any second of the last days.
  backup_retention_period   = var.production ? 30 : 7
  deletion_protection       = var.production
  skip_final_snapshot       = !var.production
  final_snapshot_identifier = "${var.name}-${each.key}-final"

  auto_minor_version_upgrade   = true
  performance_insights_enabled = var.production
  parameter_group_name         = aws_db_parameter_group.postgres.name
}

resource "aws_db_parameter_group" "postgres" {
  name_prefix = "${var.name}-"
  family      = "postgres16"

  parameter {
    name  = "rds.force_ssl"
    value = "1"
  }
  parameter {
    name  = "log_min_duration_statement"
    value = "500" # log queries slower than half a second
  }
  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_security_group" "database" {
  name_prefix = "${var.name}-database-"
  description = "Postgres, reachable only from the cluster"
  vpc_id      = module.vpc.vpc_id
  lifecycle {
    create_before_destroy = true
  }
}

# The only way in. It names the cluster's security group, not an address range.
resource "aws_vpc_security_group_ingress_rule" "database" {
  security_group_id            = aws_security_group.database.id
  referenced_security_group_id = module.eks.cluster_primary_security_group_id
  from_port                    = 5432
  to_port                      = 5432
  ip_protocol                  = "tcp"
  description                  = "Postgres from the cluster"
}
