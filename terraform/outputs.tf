output "alb_dns_name" {
  description = "DNS name of the Application Load Balancer"
  value       = aws_lb.main.dns_name
}

output "alb_url" {
  description = "URL to access the application"
  value       = "http://${aws_lb.main.dns_name}"
}

output "swagger_ui_url" {
  description = "URL to access Swagger UI"
  value       = "http://${aws_lb.main.dns_name}/q/swagger-ui"
}

output "graphql_ui_url" {
  description = "URL to access GraphQL UI"
  value       = "http://${aws_lb.main.dns_name}/q/graphql-ui"
}

output "health_check_url" {
  description = "URL for health check"
  value       = "http://${aws_lb.main.dns_name}/q/health"
}

output "ecr_repository_url" {
  description = "URL of the ECR repository"
  value       = aws_ecr_repository.app.repository_url
}

output "ecs_cluster_name" {
  description = "Name of the ECS cluster"
  value       = aws_ecs_cluster.main.name
}

output "ecs_service_name" {
  description = "Name of the ECS service"
  value       = aws_ecs_service.app.name
}

output "rds_endpoint" {
  description = "RDS instance endpoint"
  value       = aws_db_instance.postgres.endpoint
}

output "cloudwatch_log_group" {
  description = "CloudWatch log group name"
  value       = aws_cloudwatch_log_group.app.name
}

output "aws_region" {
  description = "AWS region"
  value       = var.aws_region
}

# Keycloak outputs (only when deployed)
output "keycloak_url" {
  description = "URL for Keycloak"
  value       = var.deploy_keycloak ? "http://${aws_lb.main.dns_name}/admin" : "N/A - Using external IdP"
}

output "keycloak_realm_url" {
  description = "Keycloak realm URL for OIDC"
  value       = var.deploy_keycloak ? "http://${aws_lb.main.dns_name}/realms/kie" : var.external_oidc_url
}

output "keycloak_ecr_repository_url" {
  description = "URL of the Keycloak ECR repository"
  value       = var.deploy_keycloak ? aws_ecr_repository.keycloak[0].repository_url : "N/A"
}

output "keycloak_service_name" {
  description = "Name of the Keycloak ECS service"
  value       = var.deploy_keycloak ? aws_ecs_service.keycloak[0].name : "N/A"
}

output "keycloak_log_group" {
  description = "CloudWatch log group for Keycloak"
  value       = var.deploy_keycloak ? aws_cloudwatch_log_group.keycloak[0].name : "N/A"
}

output "deploy_keycloak" {
  description = "Whether Keycloak is deployed as part of this stack"
  value       = var.deploy_keycloak
}
