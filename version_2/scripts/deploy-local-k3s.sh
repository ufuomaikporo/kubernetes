#!/bin/bash
set -e

# ----------------------------- Deploy Data Platform on K3s -----------------------------

## wsl intial setup
./wsl-init.sh

# build docker images and push to the local registry
./build-docker-images.sh

# Set the env
export KUBECONFIG=$HOME/.kube/config

echo "Current directory: $(pwd)"

# # Prompt for Postgres admin credentials
# echo
# read -p "Set the PostgreSQL admin username: " DB_USER
# read -sp "Set the PostgreSQL admin user password: " DB_PASS
# echo
# echo

# Set
export PG_HOST="postgres-svc.data-platform-dev.svc.cluster.local"
export PG_DBNAME="postgres"
export PORT="5432"
export METASTORE_DB="spark_metastore"
export PG_USERNAME=$DB_USER
export PG_PASSWORD=$DB_PASS

echo "Running: helm dependency build"
helm dependency build

echo "Deploying HashiCorp Vault via Helm..."
# Deploy HashiCorp Vault using Helm
helm upgrade --install vault-dev vault \
    -f vault/values.yaml \
    --set postgres.username="$PG_USERNAME" \
    --set postgres.password="$PG_PASSWORD" \
    --set postgres.host="$PG_HOST" \
    --set postgres.dbname="$PG_DBNAME" \
    --namespace vault-dev \
    --create-namespace

exit 0
# --- Deploy Postgres (needs static secret) ---
echo
echo "Deploying PostgreSQL via Helm..."

echo "Current directory: $(pwd)"

helm upgrade --install postgres postgres \
  --namespace data-platform-dev \
  --create-namespace \
  --wait \
  --timeout 10m
  
  
  
  # Create service accounts and roles
kubectl apply -k base/platform

# configure hashicorp vault for storing secrets
./scripts/k3s/vault.sh

# Apply postgres statefulset manifest
kubectl apply -k overlays/dev/apps/postgres

# Check that the postgres pods are in a ready state
kubectl wait --for=condition=ready pod -l app=postgres -n data-platform-dev --timeout=300s

# Create dynamic vault mananged database roles
./scripts/k3s/dynamic-db-user.sh

# deploy all other apps in the dev environment
kubectl apply -k overlays/dev

kubectl wait --for=condition=ready pod -l app=spark-notebook -n data-platform-dev --timeout=300s

# #------------------------ Configure persistent port forwarding --------------------------------

# Copy scripts that are to be run on wsl startup a local accessible to all users
sudo mkdir -p /usr/local/bin/k3s-network
sudo cp -rf ./scripts/k3s-port-forwards.sh /usr/local/bin/k3s-network

# Make the shell scripts executable
sudo chmod +x /usr/local/bin/k3s-network/k3s-port-forwards.sh

# Create a systemd service for automatic startup
sudo cp -rf ./scripts/k3s-port-forwards.service /etc/systemd/system/k3s-port-forwards.service

# Enable and start systemd service for automatic startup of port-forwarding script 
sudo systemctl daemon-reload
sudo systemctl enable k3s-port-forwards.service
sudo systemctl start k3s-port-forwards.service

# Verify
systemctl status k3s-port-forwards.service --no-pager -l | tail -20
ps aux | grep kubectl

# Port forwarding logs are in the following directory in the wsl ----> /var/log/k3s-port-forwards/
echo
echo "Data platform deployed successfully on K3s!"

