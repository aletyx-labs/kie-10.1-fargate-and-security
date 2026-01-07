output "instance_id" {
  description = "EC2 instance ID"
  value       = aws_instance.adfs.id
}

output "public_ip" {
  description = "Public IP address of the ADFS server"
  value       = aws_eip.adfs.public_ip
}

output "rdp_address" {
  description = "RDP connection address"
  value       = "${aws_eip.adfs.public_ip}:3389"
}

output "adfs_metadata_url" {
  description = "ADFS Federation Metadata URL"
  value       = "https://${aws_eip.adfs.public_ip}/FederationMetadata/2007-06/FederationMetadata.xml"
}

output "oidc_discovery_url" {
  description = "OIDC Discovery endpoint"
  value       = "https://${aws_eip.adfs.public_ip}/adfs/.well-known/openid-configuration"
}

output "oidc_authorize_url" {
  description = "OIDC Authorization endpoint"
  value       = "https://${aws_eip.adfs.public_ip}/adfs/oauth2/authorize"
}

output "oidc_token_url" {
  description = "OIDC Token endpoint"
  value       = "https://${aws_eip.adfs.public_ip}/adfs/oauth2/token"
}

output "oidc_userinfo_url" {
  description = "OIDC UserInfo endpoint"
  value       = "https://${aws_eip.adfs.public_ip}/adfs/userinfo"
}

output "oidc_jwks_url" {
  description = "OIDC JWKS endpoint"
  value       = "https://${aws_eip.adfs.public_ip}/adfs/discovery/keys"
}

output "oidc_client_id" {
  description = "OIDC Client ID"
  value       = var.oidc_client_id
}

output "oidc_resource_id" {
  description = "OIDC Resource/Audience ID"
  value       = var.oidc_resource_id
}

output "admin_password_ssm_path" {
  description = "SSM Parameter Store path for admin password"
  value       = aws_ssm_parameter.admin_password.name
}

output "test_user_password_ssm_path" {
  description = "SSM Parameter Store path for test user password"
  value       = aws_ssm_parameter.test_user_password.name
}

output "get_admin_password_command" {
  description = "AWS CLI command to retrieve admin password"
  value       = "aws ssm get-parameter --name '${aws_ssm_parameter.admin_password.name}' --with-decryption --query 'Parameter.Value' --output text --region ${var.aws_region}"
}

output "get_test_user_password_command" {
  description = "AWS CLI command to retrieve test user password"
  value       = "aws ssm get-parameter --name '${aws_ssm_parameter.test_user_password.name}' --with-decryption --query 'Parameter.Value' --output text --region ${var.aws_region}"
}

output "nip_io_hostname" {
  description = "nip.io hostname for easy DNS (add to /etc/hosts or use directly)"
  value       = "adfs.${replace(aws_eip.adfs.public_ip, ".", "-")}.nip.io"
}

output "hosts_file_entry" {
  description = "Entry to add to /etc/hosts for local resolution"
  value       = "${aws_eip.adfs.public_ip} adfs.poc.local"
}

output "destroy_command" {
  description = "Command to destroy all resources"
  value       = "terraform destroy -auto-approve"
}

output "client_secret_retrieval" {
  description = "How to get the OIDC client secret (generated during ADFS setup)"
  value       = "RDP to server, open PowerShell as Admin, run: Get-AdfsServerApplication -Identifier '${var.oidc_client_id}' | Select-Object -ExpandProperty ClientSecret"
}

output "setup_status_check" {
  description = "PowerShell command to check setup progress (run via RDP)"
  value       = "Get-Content C:\\setup-log.txt -Tail 50"
}
