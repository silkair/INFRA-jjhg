#!/usr/bin/env bash
# 매니페스트 검사 (A2 ④)
#
# push 전에 로컬에서 돌리고, push 뒤에는 CI(manifest-check 워크플로)가 같은 스크립트를 돌린다.
#   1) kubeconform: YAML 문법, 필수 필드, 모르는 필드(-strict, 오타 포함), 값의 타입
#                   쿠버네티스 기본 리소스는 클러스터와 같은 1.37 스키마, CRD는 datreeio CRDs-catalog 스키마
#   2) promtool   : PrometheusRule 안의 알림·기록 규칙 식(PromQL) 문법
#
# 필요한 도구: kubeconform(필수). yq·promtool은 로컬에 없으면 2)를 건너뛰고, CI에서는 없으면 실패한다.
# 클러스터에 접속하지 않는다. 클러스터 기준 검사는 cp1에서 kubectl apply --dry-run=server로 따로 한다.
#
# 사용: bash scripts/check-manifests.sh   (저장소 어디에서 실행해도 된다)
set -euo pipefail
cd "$(dirname "$0")/.."

K8S_VERSION="1.37.0"   # 클러스터 버전(M1)과 맞춘다
CRD_SCHEMA='https://raw.githubusercontent.com/datreeio/CRDs-catalog/main/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json'

# 검사 대상. Helm 값 파일(*-values.yaml)은 매니페스트가 아니라서 뺀다
mapfile -t FILES < <(ls k8s/*.yaml k8s/infra/*.yaml k8s/test/*.yaml argocd/*.yaml | grep -v -- '-values\.yaml$')

echo "== 1) kubeconform: 파일 ${#FILES[@]}개, 쿠버네티스 ${K8S_VERSION}"
kubeconform -strict -summary \
  -kubernetes-version "$K8S_VERSION" \
  -schema-location default \
  -schema-location "$CRD_SCHEMA" \
  "${FILES[@]}"
# 스키마를 못 찾은 리소스도 실패로 본다(-ignore-missing-schemas를 쓰지 않음). 검사 없이 통과하는 일을 막기 위해서다

echo "== 2) promtool: 알림 규칙 식"
if command -v yq >/dev/null && command -v promtool >/dev/null; then
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  for f in $(grep -l '^kind: PrometheusRule' k8s/*.yaml); do
    # PrometheusRule의 spec(groups: ...)이 곧 Prometheus 규칙 파일 형식이다
    yq 'select(.kind == "PrometheusRule") | .spec' "$f" > "$tmp/$(basename "$f")"
    promtool check rules "$tmp/$(basename "$f")"
  done
elif [ -n "${CI:-}" ]; then
  echo "CI에서는 yq와 promtool이 있어야 한다"
  exit 1
else
  echo "yq 또는 promtool이 없어 건너뜀 (CI에서는 검사한다)"
fi

echo "매니페스트 검사 통과"
