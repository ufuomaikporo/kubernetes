{{ with secret "database/creds/metastore-admin-role" }}
export HIVE_METASTORE_DB_USER="{{ .Data.username }}"
export HIVE_METASTORE_DB_PASSWORD="{{ .Data.password }}"
{{ end }}
