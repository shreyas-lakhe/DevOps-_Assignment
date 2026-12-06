{{- define "app.image" -}}
{{ required "image.repository is required" .Values.image.repository }}@{{ required "image.digest is required (deploy by digest only)" .Values.image.digest }}
{{- end }}

{{- define "app.labels" -}}
app.kubernetes.io/name: app
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{- define "app.selector" -}}
app.kubernetes.io/name: app
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/component: {{ .component }}
{{- end }}
