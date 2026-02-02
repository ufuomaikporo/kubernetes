{{/*
Create a default fully qualified app name.
*/}}
{{- define "spark-notebook.fullname" -}}
{{- if .Values.fullnameOverride -}}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- $name := default .Chart.Name .Values.nameOverride -}}
{{- if contains $name .Release.Name -}}
{{- .Release.Name | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{/*
Common labels
*/}}
{{- define "spark-notebook.labels" -}}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{ include "spark-notebook.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: spark-platform
{{- end }}

{{/*
Selector labels
*/}}
{{- define "spark-notebook.selectorLabels" -}}
{{/* This allows you to group all spark resources under 'spark' while keeping this specific instance unique */}}
app.kubernetes.io/name: {{ default "spark" .Values.appNameOverride | trunc 63 | trimSuffix "-" }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/component: notebook
{{- end }}

{{/*
Load files from a directory into ConfigMap data
Usage: {{ include "spark-notebook.loadFiles" (dict "root" $ "path" "files/workfiles/**") }}
*/}}
{{- define "spark-notebook.loadFiles" -}}
{{- range $path, $_ := .root.Files.Glob .path }}
{{ base $path }}: |
{{ $.root.Files.Get $path | indent 2 }}
{{- end }}
{{- end }}
