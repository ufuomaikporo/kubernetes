#!/bin/bash
set -euo pipefail

#-------------------------- Enable Dynamic Vault managed user --------------------------------------

# Enable vault database secrets engine for dynamic Spark user
kubectl exec -n vault-dev -it vault-dev-0 -- sh -c "\
if vault secrets list -format=json | grep -q '\"database/\"'; then \
  echo 'Database secrets engine already enabled, skipping'; \
else \
  vault secrets enable database; \
fi"

sleep 10

# Configure the Postgres database connection in vault. Tell Vault how to connect to your Postgres instance
# specify the dynamic database roles/users that can connect to the db 
kubectl exec -n vault-dev -it vault-dev-0 -- /bin/sh -c "vault write database/config/spark_metastore \
  plugin_name=postgresql-database-plugin \
  allowed_roles='metastore-admin-role' \
  connection_url='postgresql://{{username}}:{{password}}@${DB_HOST}:${DB_PORT}/${METASTORE_DB}?sslmode=disable' \
  username='${DB_USER}' \
  password='${DB_PASS}'"

# Create a vault role for generating dynamic database users
kubectl exec -n vault-dev -it vault-dev-0 -- vault write database/roles/metastore-admin-role \
  db_name=$METASTORE_DB \
  creation_statements="\
CREATE ROLE \"{{name}}\" WITH LOGIN PASSWORD '{{password}}' VALID UNTIL '{{expiration}}' INHERIT; \
GRANT metastore_admin_group TO \"{{name}}\"; \
ALTER ROLE \"{{name}}\" SET ROLE metastore_admin_group;" \
  revocation_statements="\
SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE usename = '{{name}}'; \
DROP ROLE \"{{name}}\";" \
  default_ttl="1h" \
  max_ttl="24h"


echo "Vault database role 'metastore-admin-role' configured for dynamic credentials."
