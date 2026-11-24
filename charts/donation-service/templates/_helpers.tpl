{{- define "svc.labels" -}}
app: {{ .Chart.Name }}
app.kubernetes.io/name: {{ .Chart.Name }}
app.kubernetes.io/part-of: solidarytech
Project: SolidaryTech
CostCenter: NGO-Core
{{- end }}
