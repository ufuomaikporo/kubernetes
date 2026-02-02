#!/bin/bash
set -e

# ----------------------------- Deploy Data Platform on K3s -----------------------------

SCRIPT_DIR=$( cd -- "$( dirname -- "${BASH_SOURCE[0]}" )" &> /dev/null && pwd )

## wsl intial setup
"$SCRIPT_DIR"/wsl-init-setup.sh

# build docker images and push to the local registry
"$SCRIPT_DIR"/build-docker-images.sh

# Set the env
export KUBECONFIG=$HOME/.kube/config

# Set
export DB_HOST="postgres-svc.data-platform-dev.svc.cluster.local"
export DEFAULT_DB="postgres"
export DB_PORT="5432"
export METASTORE_DB="spark_metastore"

# Prompt for Postgres admin credentials
echo
read -p "Set the PostgreSQL admin username: " DB_USER
read -sp "Set the PostgreSQL admin user password: " DB_PASS
echo
echo

export DB_USER=$DB_USER
export DB_PASS=$DB_PASS

# Create Kubernetes namespaces
kubectl apply -k overlays/dev/namespaces

# Create service accounts and roles
kubectl apply -k base/platform

# configure hashicorp vault for storing secrets
"$SCRIPT_DIR"/vault.sh

# Apply postgres statefulset manifest
kubectl apply -k overlays/dev/apps/postgres

# Check that the postgres pods are in a ready state
kubectl wait --for=condition=ready pod -l app=postgres -n data-platform-dev --timeout=300s

sleep 50

# Create dynamic vault mananged database roles
"$SCRIPT_DIR"/dynamic-db-user.sh

# deploy all other apps in the dev environment
kubectl apply -k overlays/dev

kubectl wait --for=condition=ready pod -l app=spark-notebook -n data-platform-dev --timeout=300s

# #------------------------ Configure persistent port forwarding --------------------------------

# # Copy scripts that are to be run on wsl startup a local accessible to all users
# sudo mkdir -p /usr/local/bin/k3s-network
# sudo cp -r ./scripts/k3s/network/k3s-port-forwards.sh /usr/local/bin/k3s-network

# # Make the shell scripts executable
# sudo chmod +x /usr/local/bin/k3s-network/k3s-port-forwards.sh

# # Create a systemd service for automatic startup
# sudo cp -r ./scripts/k3s/network/k3s-port-forwards.service /etc/systemd/system/k3s-port-forwards.service

# # Enable and start systemd service for automatic startup of port-forwarding script 
# sudo systemctl daemon-reload
# sudo systemctl enable k3s-port-forwards.service
# sudo systemctl start k3s-port-forwards.service

# # Verify
# systemctl status k3s-port-forwards.service --no-pager -l
# ps aux | grep kubectl

# # Port forwarding logs are in the following directory in the wsl ----> /var/log/k3s-port-forwards/
# echo
# echo "Data platform deployed successfully on K3s!"

