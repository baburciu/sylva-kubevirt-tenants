{{/* labels of the resources of a tenant: tuple $ $tenant */}}
{{- define "kubevirt-tenants.labels" -}}
app.kubernetes.io/managed-by: {{ (index . 0).Release.Service }}
app.kubernetes.io/name: {{ (index . 0).Chart.Name }}
sylva.org/kubevirt-tenant: {{ index . 1 }}
{{- end -}}

{{/* a list of IPv4 CIDRs, normalized. Each entry is rendered as a template (e.g. '{{ .Values.api_server_address }}'), a
single IP becomes a /32, IPv6 and empty results are dropped, duplicates too.
Passed as JSON (include only returns a string), so use it as: tuple $ $list | include "kubevirt-tenants.ipv4-cidrs" | fromJsonArray */}}
{{- define "kubevirt-tenants.ipv4-cidrs" -}}
{{- $cidrs := list -}}
{{- range index . 1 -}}
  {{- $cidr := tpl (toString .) (index $ 0) | trim -}}
  {{- if and $cidr (not (contains ":" $cidr)) -}}
    {{- $cidrs = append $cidrs (contains "/" $cidr | ternary $cidr (printf "%s/32" $cidr)) -}}
  {{- end -}}
{{- end -}}
{{- $cidrs | uniq | toJson -}}
{{- end -}}
