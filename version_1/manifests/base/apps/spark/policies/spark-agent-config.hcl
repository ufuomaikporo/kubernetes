# 1. Standard Vault connection settings
vault {
  address = "http://vault-dev.vault-dev.svc.cluster.local:8200"
}

# 2. Authentication block
auto_auth {
  method "kubernetes" {
    mount_path = "auth/kubernetes"
    config = {
      # Ensure this role is authorized for both dynamic db and static KV paths
      role = "spark-notebook-role"
    }
  }

  sink "file" {
    config = {
      path = "/etc/secrets/postgres/token"
    }
  }
}

# Template for the Metastore Admin Role (Dynamic)
template {
  source      = "/etc/vault/templates/metastore-admin-creds.tpl"
  destination = "/etc/secrets/postgres/metastore-admin-creds.env"
}

