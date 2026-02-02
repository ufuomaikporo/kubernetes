#!/bin/bash
set -euo pipefail

# 1. Initialize Base64 variables
POSTGRES_USERNAME_B64=""
POSTGRES_PASSWORD_B64=""
POSTGRES_DBNAME_B64=""
METASTORE_DBNAME_B64=""
APP_NAMESPACE_B64=""
VAULT_NAMESPACE_B64=""
POSTGRES_SERVICE_B64=""
SKIP_INITIAL_SETUP_B64=""
SKIP_IMAGE_REBUILD_B64=""
BUILD_VERSION_B64=""

# 2. Parse named flags
while [[ $# -gt 0 ]]; do
    case "$1" in
        --postgres_username=*) POSTGRES_USERNAME_B64="${1#*=}"; shift ;;
        --postgres_password=*) POSTGRES_PASSWORD_B64="${1#*=}"; shift ;;
        --postgres_dbname=*)   POSTGRES_DBNAME_B64="${1#*=}"; shift ;;
        --metastore_dbname=*)  METASTORE_DBNAME_B64="${1#*=}"; shift ;;
        --app_namespace=*)     APP_NAMESPACE_B64="${1#*=}"; shift ;;
        --vault_namespace=*)   VAULT_NAMESPACE_B64="${1#*=}"; shift ;;
        --postgres_service=*)  POSTGRES_SERVICE_B64="${1#*=}"; shift ;;
        --skip_initial_setup=*) SKIP_INITIAL_SETUP_B64="${1#*=}"; shift ;;
        --skip_image_rebuild=*) SKIP_IMAGE_REBUILD_B64="${1#*=}"; shift ;;
        --build_version=*) BUILD_VERSION_B64="${1#*=}"; shift ;;
        *) echo "Unknown argument: $1" >&2; exit 1 ;;
    esac
done

# Cache sudo password at the beginning so it doesn't prompt again during script execution
echo
echo "Please enter the default Unix user password:"
echo
sudo -v

# 3. Helper: Decodes and returns the value, or empty if input is missing/invalid
decode_value() {
    local encoded="$1"
    if [ -n "$encoded" ]; then
        printf '%s' "$encoded" | base64 --decode 2>/dev/null || true
    fi
}

# 4. Mandatory Field: Postgres Password (No default)
POSTGRES_ADMIN_PASSWORD=$(decode_value "$POSTGRES_PASSWORD_B64")
if [ -z "$POSTGRES_ADMIN_PASSWORD" ]; then
    echo "Error: --postgres_password is required and cannot be empty." >&2
    exit 1
fi

# 5. Decode optional fields and apply defaults for 2026 standards
# Use parameter expansion ${VAR:-default} to assign defaults if decoded value is empty
POSTGRES_ADMIN_USERNAME=$(decode_value "$POSTGRES_USERNAME_B64")
POSTGRES_ADMIN_USERNAME="${POSTGRES_ADMIN_USERNAME:-postgres}"

POSTGRES_ADMIN_DBNAME=$(decode_value "$POSTGRES_DBNAME_B64")
POSTGRES_ADMIN_DBNAME="${POSTGRES_ADMIN_DBNAME:-postgres}"

METASTORE_DBNAME=$(decode_value "$METASTORE_DBNAME_B64")
METASTORE_DBNAME="${METASTORE_DBNAME:-metastore}"

APP_NAMESPACE=$(decode_value "$APP_NAMESPACE_B64")
APP_NAMESPACE="${APP_NAMESPACE:-data-platform-dev}"

# Add APP_NAMESPACE export to bashrc
echo "export APP_NAMESPACE=\"$APP_NAMESPACE\"" >> ~/.bashrc

VAULT_NAMESPACE=$(decode_value "$VAULT_NAMESPACE_B64")
VAULT_NAMESPACE="${VAULT_NAMESPACE:-vault-dev}"

POSTGRES_SERVICE_NAME=$(decode_value "$POSTGRES_SERVICE_B64")
POSTGRES_SERVICE_NAME="${POSTGRES_SERVICE_NAME:-postgres-svc}"

SKIP_INITIAL_SETUP=$(decode_value "$SKIP_INITIAL_SETUP_B64")
SKIP_INITIAL_SETUP="${SKIP_INITIAL_SETUP:-false}"

SKIP_IMAGE_REBUILD=$(decode_value "$SKIP_IMAGE_REBUILD_B64")
SKIP_IMAGE_REBUILD="${SKIP_IMAGE_REBUILD:-false}"

BUILD_VERSION=$(decode_value "$BUILD_VERSION_B64")
BUILD_VERSION="${BUILD_VERSION:-1.0}"


# 6. Construct derivative variables
POSTGRES_HOST="${POSTGRES_SERVICE_NAME}.${APP_NAMESPACE}.svc.cluster.local"

# Get current directory
SCRIPT_DIR=$( cd -- "$( dirname -- "${BASH_SOURCE[0]}" )" &> /dev/null && pwd )

echo
echo "Running from the script directory: \"$SCRIPT_DIR\""

# Run wsl initialization script (unless SkipInitialSetup is true AND k3s is already installed)
echo
echo "Executing WSL initialization script wsl-init.sh..."
echo

if [ "$SKIP_INITIAL_SETUP" = "true" ]; then
    # Check if k3s is already installed
    if command -v kubectl &> /dev/null; then
        echo "k3s is already installed. Skipping wsl-init.sh."
    else
        echo "k3s not found. Running wsl-init.sh anyway (SkipInitialSetup overridden)."
        source "$SCRIPT_DIR/wsl-init.sh"
    fi
else
    # SkipInitialSetup is false, so always run wsl-init.sh
    source "$SCRIPT_DIR/wsl-init.sh"
fi

# Build docker images (build-docker-images.sh handles skip logic internally)
source "$SCRIPT_DIR/build-docker-images.sh" "$BUILD_VERSION" "$SKIP_IMAGE_REBUILD"

#---------------------------------------- Deploy Helm Charts ----------------------------------------

# Deploy vault helm chart
# 2. Reference the charts folder at the same level as 'scripts'
# This moves up one level from scripts/ to the project root, then into charts/
CHART_PATH="${SCRIPT_DIR}/../charts"

# 2. Add required Helm repositories
echo
echo "Adding Helm repositories..."
echo
helm repo add hashicorp https://helm.releases.hashicorp.com
helm repo update

# 3. Build Helm dependencies (skip if already exists)
# Set Helm cache to a native Linux path to avoid WSL/Windows chmod permission issues
export HELM_CACHE_HOME="/tmp/helm-cache"
export HELM_CONFIG_HOME="/tmp/helm-config"
export HELM_DATA_HOME="/tmp/helm-data"
mkdir -p "$HELM_CACHE_HOME" "$HELM_CONFIG_HOME" "$HELM_DATA_HOME"

echo
echo "Checking Helm dependencies for Vault chart..."
echo

# Check if vault dependency already exists
if [ -f "$CHART_PATH/vault/charts/vault-0.27.0.tgz" ]; then
    echo "Vault Helm dependency already exists. Skipping download."
else
    echo "Building Helm dependencies for Vault chart..."
    helm dependency build "$CHART_PATH/vault"
fi


echo
echo "Deploying Vault Helm chart to $VAULT_NAMESPACE namespace..."
echo

# 3. Execute Helm upgrade
helm upgrade --install "$VAULT_NAMESPACE" "$CHART_PATH/vault" \
    -f "$CHART_PATH/vault/values.yaml" \
    --namespace "${VAULT_NAMESPACE}" \
    --create-namespace \
    --set dynamicDbRolesEnabled=false \
    --set appNamespace="${APP_NAMESPACE}" \
    --set-string postgres.username="${POSTGRES_ADMIN_USERNAME}" \
    --set-string postgres.password="${POSTGRES_ADMIN_PASSWORD}" \
    --set postgres.host="${POSTGRES_HOST}" \
    --set postgres.admin_dbname="${POSTGRES_ADMIN_DBNAME}" \
    --set postgres.metastore_dbname="${METASTORE_DBNAME}"

echo ""
sudo kubectl wait --for=condition=complete job/vault-init -n "$VAULT_NAMESPACE" --timeout=300s || {
    echo "Vault init job did not complete in time or failed."

    exit 1
}

echo
echo "Building Helm dependencies for Postgres chart..."
echo
helm dependency build "$CHART_PATH/postgres"

echo
echo "Deploying Postgres Helm chart to $APP_NAMESPACE namespace..."
echo
# 3. Execute Helm upgrade
helm upgrade --install postgres "$CHART_PATH/postgres" \
    -f "$CHART_PATH/postgres/values.yaml" \
    --namespace "${APP_NAMESPACE}" \
    --create-namespace \
    --set service.name="postgres-svc"

echo ""
sudo kubectl wait pod -n "$APP_NAMESPACE" -l app=postgres --for=condition=Ready --timeout=300s || {
    echo "Postgres pod did not become ready in time or failed."

    exit 1
}

# This enables the vault job that enables and creates dynamic database secrets 
echo
echo "Re-deploying Vault Helm chart to enable vault dynamic secrets..."
echo
helm upgrade --install "$VAULT_NAMESPACE" "$CHART_PATH/vault" \
    -f "$CHART_PATH/vault/values.yaml" \
    --namespace "${VAULT_NAMESPACE}" \
    --create-namespace \
    --set dynamicDbRolesEnabled=true \
    --set appNamespace="${APP_NAMESPACE}" \
    --set-string postgres.username="${POSTGRES_ADMIN_USERNAME}" \
    --set-string postgres.password="${POSTGRES_ADMIN_PASSWORD}" \
    --set postgres.host="${POSTGRES_HOST}" \
    --set postgres.admin_dbname="${POSTGRES_ADMIN_DBNAME}" \
    --set postgres.metastore_dbname="${METASTORE_DBNAME}"

echo ""
sudo kubectl wait --for=condition=complete job/vault-dynamic-roles -n "$VAULT_NAMESPACE" --timeout=300s || {
    echo "Vault init job did not complete in time or failed."

    exit 1
}

echo
echo "Building Helm dependencies for Spark chart..."
echo
helm dependency build "$CHART_PATH/spark"

echo
echo "Deploying Spark notebook Helm chart..."
echo
helm upgrade --install spark-notebook "$CHART_PATH/spark" \
    -f "$CHART_PATH/spark/values.yaml" \
    --namespace "${APP_NAMESPACE}" \
    --create-namespace \
    --set postgres.serviceName="${POSTGRES_SERVICE_NAME}" \
    --timeout 10m0s

#------------------------------------ Setup Kubernetes UI - Portainer ------------------------------------

# Add Portainer Helm repository
echo
echo "Adding Portainer Helm repository..."
echo
helm repo add portainer https://portainer.github.io/k8s/
helm repo update

# Deploy Portainer Community Edition
echo
echo "Deploying Portainer Community Edition..."
echo
helm upgrade --install portainer portainer/portainer \
    --namespace portainer \
    --create-namespace \
    --set service.type=NodePort \
    --set service.httpNodePort=30777 \
    --set service.httpsNodePort=30779

echo
sudo kubectl wait pod -n portainer -l app.kubernetes.io/name=portainer --for=condition=Ready --timeout=300s || {
    echo "Portainer pod did not become ready in time or failed."

    exit 1
}

echo
echo "The Kubernetes Portainer UI is accessible at http://localhost:30777 or https://localhost:30779"
echo