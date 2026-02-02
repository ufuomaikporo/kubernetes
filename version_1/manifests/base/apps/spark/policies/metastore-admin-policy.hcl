# Allow fetching the dynamic admin credentials
path "database/creds/metastore-admin-role" {
  capabilities = ["read"]
}
