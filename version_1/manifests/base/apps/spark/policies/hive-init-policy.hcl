# Allow reading dynamic credentials for the hive-init-role
path "database/creds/hive-init-role" {
  capabilities = ["read"]
}