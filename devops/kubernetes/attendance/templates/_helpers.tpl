{{- define "attendance.name" -}}
attendance
{{- end -}}

{{- define "attendance.fullname" -}}
{{- default "attendance" .Values.fullnameOverride | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "attendance.backendName" -}}
{{- printf "%s-backend" (include "attendance.fullname" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "attendance.frontendName" -}}
{{- printf "%s-frontend" (include "attendance.fullname" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "attendance.configName" -}}
{{- printf "%s-config" (include "attendance.fullname" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "attendance.labels" -}}
app.kubernetes.io/name: {{ include "attendance.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
helm.sh/chart: {{ .Chart.Name }}-{{ .Chart.Version | replace "+" "_" }}
{{- end -}}

{{- define "attendance.selectorLabels" -}}
app.kubernetes.io/name: {{ include "attendance.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}

{{- define "attendance.imagePullSecrets" -}}
{{- if .Values.imagePullSecrets }}
imagePullSecrets:
{{- range .Values.imagePullSecrets }}
  - name: {{ .name | quote }}
{{- end }}
{{- end }}
{{- end -}}
