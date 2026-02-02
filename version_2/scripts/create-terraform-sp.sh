#!/usr/bin/env bash
# Creates an Azure service principal for Terraform and exports ARM_* environment variables.

set -euo pipefail

usage() {
  cat <<'EOF'
Usage: create-terraform-sp.sh -s <subscription-id> [-t <tenant-id>] [-n <name>] [-r <role>] [--persistent-env]
  -s, --subscription-id   Azure subscription GUID (required)
  -t, --tenant-id         Azure AD tenant GUID (optional; prompts if omitted)
  -n, --name              Service principal name (default: data-platform-tf-sp)
  -r, --role              RBAC role (default: Contributor)
  -p, --persistent-env    Append environment exports to ~/.bashrc
  -h, --help              Show this help
EOF
  exit "${1:-0}"
}

# Default argument values
subscription_id=""
tenant_id=""
sp_name="data-platform-tf-sp"
role="Contributor"
persistent_env=false

# --- Parse CLI arguments ------------------------------------------------------
while [[ $# -gt 0 ]]; do
  case "$1" in
    -s|--subscription-id)
      subscription_id="$2"
      shift 2
      ;;
    -t|--tenant-id)
      tenant_id="$2"
      shift 2
      ;;
    -n|--name)
      sp_name="$2"
      shift 2
      ;;
    -r|--role)
      role="$2"
      shift 2
      ;;
    -p|--persistent-env)
      persistent_env=true
      shift
      ;;
    -h|--help)
      usage 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage 1
      ;;
  esac
done

# --- Prompt for required values if missing -----------------------------------
if [[ -z "$subscription_id" ]]; then
  read -rp "Enter Azure subscription ID: " subscription_id
fi

if [[ -z "$tenant_id" ]]; then
  read -rp "Enter Azure tenant ID (leave blank to use current tenant): " tenant_id
fi

# --- Validate required inputs -------------------------------------------------
if [[ -z "$subscription_id" ]]; then
  echo "Subscription ID is required." >&2
  usage 1
fi

# --- Ensure Azure CLI context is ready ---------------------------------------
if ! command -v az >/dev/null 2>&1; then
  echo "Azure CLI is not installed inside WSL. Install it before running this script." >&2
  exit 1
fi

if ! az account show >/dev/null 2>&1; then
  echo "Azure CLI session not authenticated. Launching az login via device code..."
  if [[ -n "$tenant_id" ]]; then
    az login --tenant "$tenant_id" --use-device-code
  else
    az login --use-device-code
  fi
else
  echo "Azure CLI already authenticated inside WSL."
fi

# --- Create or update the service principal ----------------------------------
echo "Setting target subscription: $subscription_id"
az account set --subscription "$subscription_id" >/dev/null

echo "Creating or updating service principal '$sp_name' with role '$role' ..."
sp_values=$(az ad sp create-for-rbac \
  --name "$sp_name" \
  --role "$role" \
  --scopes "/subscriptions/$subscription_id" \
  --only-show-errors \
  --query '{clientId:appId, clientSecret:password, tenantId:tenant}' \
  --output tsv)

if [[ -z "$sp_values" ]]; then
  echo "Failed to create service principal." >&2
  exit 1
fi

read -r client_id client_secret created_tenant_id <<<"$sp_values"

if [[ -z "$tenant_id" ]]; then
  tenant_id="$created_tenant_id"
fi

export ARM_CLIENT_ID="$client_id"
export ARM_CLIENT_SECRET="$client_secret"
export ARM_TENANT_ID="$tenant_id"
export ARM_SUBSCRIPTION_ID="$subscription_id"

echo "Environment variables exported for current session."

# --- Optionally persist credentials to ~/.bashrc -----------------------------
if $persistent_env; then
  {
    echo ""
    echo "# Terraform Azure credentials (added $(date -Is))"
    printf 'export ARM_CLIENT_ID=%q\n' "$client_id"
    printf 'export ARM_CLIENT_SECRET=%q\n' "$client_secret"
    printf 'export ARM_TENANT_ID=%q\n' "$tenant_id"
    printf 'export ARM_SUBSCRIPTION_ID=%q\n' "$subscription_id"
  } >> "$HOME/.bashrc"
  echo "Environment variables appended to ~/.bashrc"
fi

# --- Final status message ----------------------------------------------------
cat <<EOF

Service principal ready:
  App Id  : $client_id
  Tenant  : $tenant_id
  Scope   : /subscriptions/$subscription_id

Terraform can now authenticate using the current shell exports.
EOF
