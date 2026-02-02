# 1. Standard Vault connection settings
vault {
  address = "http://vault-dev.vault-dev.svc.cluster.local:8200"
}

# 2. Authentication block
auto_auth {
  method "kubernetes" {
    mount_path = "auth/kubernetes"
    config = {
      # FIXED: Must match exactly what you saw in 'vault read auth/kubernetes/role/postgres-admin-role'
      role = "postgres-admin-role"
    }
  }

  sink "file" {
    config {
      path = "/etc/secrets/postgres/token"
    }
  }
}

# 3. Template for the Postgres Admin (Static KV)
template {
  source      = "/etc/vault/templates/postgres-admin-creds.tpl"
  destination = "/etc/secrets/postgres/postgres-admin-creds.env"
}
