# ============================================================================
# KIE App Outputs
# ============================================================================
output "kie_app_alb_dns" {
  description = "DNS name of the KIE App ALB"
  value       = aws_lb.kie_app.dns_name
}

output "kie_app_url" {
  description = "URL to access the KIE application"
  value       = local.kie_app_url
}

output "swagger_ui_url" {
  description = "URL to access Swagger UI"
  value       = "${local.kie_app_url}/q/swagger-ui"
}

output "graphql_ui_url" {
  description = "URL to access GraphQL UI"
  value       = "${local.kie_app_url}/q/graphql-ui/"
}

output "graphql_endpoint" {
  description = "GraphQL API endpoint"
  value       = "${local.kie_app_url}/q/graphql"
}

output "health_check_url" {
  description = "URL for health check"
  value       = "${local.kie_app_url}/q/health"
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

# ============================================================================
# Keycloak Outputs
# ============================================================================
output "keycloak_alb_dns" {
  description = "DNS name of the Keycloak ALB"
  value       = var.deploy_keycloak ? aws_lb.keycloak[0].dns_name : "N/A"
}

output "keycloak_url" {
  description = "URL for Keycloak admin console"
  value       = var.deploy_keycloak ? "${local.keycloak_url}/admin" : "N/A - Using external IdP"
}

output "keycloak_realm_url" {
  description = "Keycloak realm URL for OIDC"
  value       = local.keycloak_realm_url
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

# ============================================================================
# Management Console Outputs
# ============================================================================
output "management_console_alb_dns" {
  description = "DNS name of the Management Console ALB"
  value       = aws_lb.management_console.dns_name
}

output "management_console_url" {
  description = "URL for Kogito Management Console"
  value       = local.management_console_url
}

output "management_console_service_name" {
  description = "Name of the Management Console ECS service"
  value       = aws_ecs_service.management_console.name
}

output "management_console_log_group" {
  description = "CloudWatch log group for Management Console"
  value       = aws_cloudwatch_log_group.management_console.name
}
