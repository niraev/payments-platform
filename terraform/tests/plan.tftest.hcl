# Plans against a pretend AWS. No account, no cost, and it runs on every push.
mock_provider "aws" {
  mock_data "aws_availability_zones" {
    defaults = { names = ["eu-central-1a", "eu-central-1b", "eu-central-1c"] }
  }
}

# The cluster module asks AWS many questions. The rules below are about our
# own files, so it is replaced with fixed answers.
override_module {
  target  = module.eks
  outputs = { cluster_primary_security_group_id = "sg-cluster" }
}

variables {
  admin_cidrs = ["203.0.113.7/32"]
}

run "database_is_private" {
  command = plan

  assert {
    condition = alltrue([for db in aws_db_instance.service :
      !db.publicly_accessible && db.storage_encrypted && db.manage_master_user_password
    ])
    error_message = "Databases must be private, encrypted, and have a password that AWS manages"
  }
  assert {
    condition     = aws_vpc_security_group_ingress_rule.database.referenced_security_group_id == "sg-cluster"
    error_message = "Only the cluster may reach the databases"
  }
  assert {
    condition     = aws_vpc_security_group_ingress_rule.database.cidr_ipv4 == null
    error_message = "No address range may reach the databases"
  }
}

run "test_setup_is_small" {
  command = plan

  assert {
    condition     = alltrue([for db in aws_db_instance.service : db.instance_class == "db.t4g.micro" && !db.multi_az])
    error_message = "The test setup must stay cheap"
  }
}

run "production_is_protected" {
  command = plan
  variables {
    production = true
  }

  assert {
    condition = alltrue([for db in aws_db_instance.service :
      db.multi_az && db.deletion_protection && !db.skip_final_snapshot && db.backup_retention_period >= 30
    ])
    error_message = "Production data must survive an outage and a wrong command"
  }
}

run "kubernetes_api_is_never_open_to_everyone" {
  command = plan
  variables {
    admin_cidrs = ["203.0.113.7/32", "0.0.0.0/0"]
  }
  expect_failures = [var.admin_cidrs]
}

run "image_tags_cannot_be_moved" {
  command = plan

  assert {
    condition     = length(aws_ecr_repository.service) == 3 && alltrue([for r in aws_ecr_repository.service : r.image_tag_mutability == "IMMUTABLE"])
    error_message = "Each service needs a repository whose tags can't be changed"
  }
}
