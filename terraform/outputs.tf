output "connect" {
  description = "Run this to use kubectl with the cluster"
  value       = "aws eks update-kubeconfig --region ${var.region} --name ${var.name}"
}

output "image_repositories" {
  value = { for name, repo in aws_ecr_repository.service : name => repo.repository_url }
}

output "databases" {
  description = "Address of each database, and the secret that holds its password"
  value = {
    for name, db in aws_db_instance.service : name => {
      address = db.address
      secret  = one(db.master_user_secret[*].secret_arn)
    }
  }
}
