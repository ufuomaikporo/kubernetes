{{- with secret "kv/data/data-platform-dev/postgres/admin" -}}
export POSTGRES_USER="{{ .Data.data.username }}"
export POSTGRES_PASSWORD="{{ .Data.data.password }}"
export POSTGRES_DB="{{ .Data.data.db_name }}"
{{- end -}}
