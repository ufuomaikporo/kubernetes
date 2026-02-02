{{ with secret "database/creds/hive-init-role" }}
export INIT_USER="{{ .Data.username }}"
export INIT_PASSWORD="{{ .Data.password }}"
{{ end }}
