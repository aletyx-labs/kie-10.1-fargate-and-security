#!/bin/bash
# ADFS POC Helper Script
# Usage: ./adfs-poc.sh [command]

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TF_DIR="$SCRIPT_DIR/terraform"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

log_info() { echo -e "${GREEN}[INFO]${NC} $1"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; }

check_terraform() {
    if ! command -v terraform &> /dev/null; then
        log_error "Terraform not found. Install from https://terraform.io"
        exit 1
    fi
}

check_aws() {
    if ! command -v aws &> /dev/null; then
        log_error "AWS CLI not found. Install from https://aws.amazon.com/cli/"
        exit 1
    fi
    
    if ! aws sts get-caller-identity &> /dev/null; then
        log_error "AWS credentials not configured. Run 'aws configure'"
        exit 1
    fi
}

cmd_init() {
    log_info "Initializing Terraform..."
    cd "$TF_DIR"
    terraform init
}

cmd_plan() {
    check_terraform
    check_aws
    log_info "Planning infrastructure..."
    cd "$TF_DIR"
    terraform plan
}

cmd_apply() {
    check_terraform
    check_aws
    
    if [ ! -f "$TF_DIR/terraform.tfvars" ]; then
        log_warn "terraform.tfvars not found. Creating from example..."
        cp "$TF_DIR/terraform.tfvars.example" "$TF_DIR/terraform.tfvars"
        log_warn "Edit terraform/terraform.tfvars with your settings, then run again."
        exit 1
    fi
    
    log_info "Creating ADFS POC infrastructure..."
    cd "$TF_DIR"
    terraform apply
    
    echo ""
    log_info "Infrastructure created. Setup will take 15-20 minutes."
    log_info "Use './adfs-poc.sh status' to check progress."
}

cmd_destroy() {
    check_terraform
    check_aws
    log_warn "This will destroy ALL ADFS POC resources!"
    read -p "Are you sure? (yes/no): " confirm
    
    if [ "$confirm" = "yes" ]; then
        cd "$TF_DIR"
        terraform destroy -auto-approve
        log_info "All resources destroyed."
    else
        log_info "Cancelled."
    fi
}

cmd_status() {
    check_terraform
    cd "$TF_DIR"
    
    if ! terraform state list &> /dev/null; then
        log_warn "No infrastructure deployed."
        exit 0
    fi
    
    PUBLIC_IP=$(terraform output -raw public_ip 2>/dev/null || echo "")
    
    if [ -z "$PUBLIC_IP" ]; then
        log_warn "Infrastructure not yet deployed or no public IP."
        exit 0
    fi
    
    echo ""
    echo "========================================"
    echo "ADFS POC Status"
    echo "========================================"
    echo ""
    echo "Public IP: $PUBLIC_IP"
    echo "RDP: $PUBLIC_IP:3389"
    echo ""
    echo "OIDC Discovery: https://$PUBLIC_IP/adfs/.well-known/openid-configuration"
    echo ""
    
    log_info "Checking if ADFS is responding..."
    if curl -sk --connect-timeout 5 "https://$PUBLIC_IP/adfs/.well-known/openid-configuration" > /dev/null 2>&1; then
        log_info "ADFS is UP and responding!"
        echo ""
        echo "Client ID: $(terraform output -raw oidc_client_id)"
        echo "Resource ID: $(terraform output -raw oidc_resource_id)"
    else
        log_warn "ADFS not yet responding. Setup may still be in progress."
        echo ""
        echo "RDP to server and check: Get-Content C:\\setup-log.txt -Tail 50"
    fi
    echo ""
}

cmd_passwords() {
    check_terraform
    check_aws
    cd "$TF_DIR"
    
    echo ""
    echo "========================================"
    echo "Retrieving Passwords from SSM"
    echo "========================================"
    echo ""
    
    ADMIN_CMD=$(terraform output -raw get_admin_password_command)
    TEST_USER_CMD=$(terraform output -raw get_test_user_password_command)
    
    echo "Administrator Password:"
    eval "$ADMIN_CMD"
    echo ""
    
    echo "Test User Password:"
    eval "$TEST_USER_CMD"
    echo ""
}

cmd_outputs() {
    check_terraform
    cd "$TF_DIR"
    terraform output
}

cmd_rdp() {
    check_terraform
    cd "$TF_DIR"
    
    PUBLIC_IP=$(terraform output -raw public_ip 2>/dev/null || echo "")
    
    if [ -z "$PUBLIC_IP" ]; then
        log_error "No public IP found. Is infrastructure deployed?"
        exit 1
    fi
    
    log_info "RDP Connection Info:"
    echo ""
    echo "  Address:  $PUBLIC_IP"
    echo "  Username: POC\\Administrator"
    echo "  Password: (run './adfs-poc.sh passwords' to retrieve)"
    echo ""
    
    # Try to open RDP client on Mac
    if [[ "$OSTYPE" == "darwin"* ]]; then
        log_info "Opening Microsoft Remote Desktop..."
        open "rdp://full%20address=s:$PUBLIC_IP:3389&username=s:POC\\Administrator"
    fi
}

cmd_help() {
    echo "ADFS POC Helper Script"
    echo ""
    echo "Usage: ./adfs-poc.sh [command]"
    echo ""
    echo "Commands:"
    echo "  init       Initialize Terraform"
    echo "  plan       Preview infrastructure changes"
    echo "  apply      Create/update infrastructure"
    echo "  destroy    Destroy all resources"
    echo "  status     Check ADFS status and endpoints"
    echo "  passwords  Retrieve passwords from SSM"
    echo "  outputs    Show all Terraform outputs"
    echo "  rdp        Show RDP connection info (opens client on Mac)"
    echo "  help       Show this help message"
    echo ""
}

# Main
case "${1:-help}" in
    init)      cmd_init ;;
    plan)      cmd_plan ;;
    apply)     cmd_apply ;;
    destroy)   cmd_destroy ;;
    status)    cmd_status ;;
    passwords) cmd_passwords ;;
    outputs)   cmd_outputs ;;
    rdp)       cmd_rdp ;;
    help)      cmd_help ;;
    *)
        log_error "Unknown command: $1"
        cmd_help
        exit 1
        ;;
esac
