#!/bin/bash
set -euo pipefail

# Set source directory
SOURCE_DIR='/mnt/c/Users/Ufuoma_Ikporo/OneDrive - dynamicrisk.net/Scripts/Projects/kubernetes/manifests'
cd "$SOURCE_DIR"

# Add harshicorp repo to install vault
helm repo add hashicorp https://helm.releases.hashicorp.com
helm repo update

# Install Vault in dev mode (dev/test only, not for production)
helm upgrade --install vault-dev hashicorp/vault \
  -n vault-dev \
  --set server.dev.enabled=true \
  --set server.dev.devRootToken=root

# Wait for Vault pod to be ready
kubectl wait --for=condition=Ready pod --all -n vault-dev --timeout=120s

# Enable KV secrets engine at path kv-v2
kubectl exec -n vault-dev -it vault-dev-0 -- sh -c "\
if ! vault secrets list -format=json | grep -q 'kv/'; then \
  vault secrets enable -path=kv kv-v2; \
else \
  echo 'kv path already enabled'; \
fi"

#---------------------------- Prompt to login info ----------------------------------------------

# echo
# read -p "Set the PostgreSQL admin username: " DB_USER
# read -sp "Set the PostgreSQL admin user password: " DB_PASS
# echo
# read -p "Set the PostgreSQL metastore database name: " METASTORE_DB
# echo

# # Set the host
# DB_HOST="postgres-svc.data-platform-dev.svc.cluster.local"
# DEFAULT_DB="postgres"
# DB_PORT="5432"

# Write static admin credentials into Vault 
kubectl exec -n vault-dev -it vault-dev-0 -- vault kv put kv/data-platform-dev/postgres/admin \
  username="$DB_USER" \
  password="$DB_PASS" \
  host="$DB_HOST" \
  dbname="$DEFAULT_DB"

# Enable Kubernetes auth method in vault
kubectl exec -n vault-dev -it vault-dev-0 -- sh -c "\
if ! vault auth list | grep -q '^kubernetes/'; then \
  vault auth enable kubernetes; \
else \
  echo 'Kubernetes auth already enabled, skipping'; \
fi"

echo "Postgres admin credentials written to Vault successfully!"

# Configure Kubernetes authorization in vault. Allows secrets vault to communicate with kubernetes
kubectl exec -n vault-dev -it vault-dev-0 -- /bin/sh -c 'vault write auth/kubernetes/config \
    kubernetes_host="https://$KUBERNETES_SERVICE_HOST:$KUBERNETES_SERVICE_PORT" \
    kubernetes_ca_cert=@/var/run/secrets/kubernetes.io/serviceaccount/ca.crt \
    token_reviewer_jwt="$(cat /var/run/secrets/kubernetes.io/serviceaccount/token)" \
    disable_iss_validation=true \
    issuer="https://kubernetes.default.svc.cluster.local"'

# Copy the file containing the vault policy into the Vault pod. 
# Vault policies determines which secrets can be fetched and the permissions on said secrets
kubectl cp base/apps/spark/policies/metastore-admin-policy.hcl vault-dev-0:/tmp/metastore-admin-policy.hcl -n vault-dev
kubectl cp base/apps/postgres/policies/postgres-admin-policy.hcl vault-dev-0:/tmp/postgres-admin-policy.hcl -n vault-dev
kubectl cp base/apps/spark/policies/hive-init-policy.hcl vault-dev-0:/tmp/hive-init-policy.hcl -n vault-dev

# Write the vault policy into the Vault
kubectl exec -n vault-dev -it vault-dev-0 -- vault policy write metastore-admin-policy /tmp/metastore-admin-policy.hcl
kubectl exec -n vault-dev -it vault-dev-0 -- vault policy write postgres-admin-policy /tmp/postgres-admin-policy.hcl
kubectl exec -n vault-dev -it vault-dev-0 -- vault policy write hive-init-policy /tmp/hive-init-policy.hcl

# Create a vault role for Kubernetes authorization. vault policies are assigned to vault roles
# which tells the vault to trust the certain service accounts from specified namespaces 
# (bound_service_account_names and bound_service_account_namespaces). 

# Create a vault role for reading postgres admin secrets
kubectl exec -n vault-dev -it vault-dev-0 -- sh -c "\
if ! vault read -field=name auth/kubernetes/role/postgres-admin-role >/dev/null 2>&1; then \
  vault write auth/kubernetes/role/postgres-admin-role \
    bound_service_account_names=postgres-sa \
    bound_service_account_namespaces=data-platform-dev\
    policies="postgres-admin-policy" \
    audience=k3s \
    ttl=24h; \
else \
  echo 'Role already exists, skipping'; \
fi"

# Creates a vault role for reading spark metastore secrets
kubectl exec -n vault-dev -it vault-dev-0 -- sh -c "\
if ! vault read -field=name auth/kubernetes/role/spark-notebook-role >/dev/null 2>&1; then \
  vault write auth/kubernetes/role/spark-notebook-role \
    bound_service_account_names=spark-notebook-sa \
    bound_service_account_namespaces=data-platform-dev\
    policies="hive-init-policy,metastore-admin-policy" \
    audience=k3s \
    ttl=24h; \
else \
  echo 'Role already exists, skipping'; \
fi"

