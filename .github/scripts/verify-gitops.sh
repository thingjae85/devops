#!/usr/bin/env bash
set -euo pipefail

k() { kubectl -n guestbook "$@"; }
a() { kubectl -n argocd "$@"; }

a wait application/guestbook --for='jsonpath={.status.sync.status}=Synced' --timeout=300s
a wait application/guestbook --for='jsonpath={.status.health.status}=Healthy' --timeout=240s
k rollout status deployment/guestbook --timeout=90s
k get deployment/guestbook
k get service/guestbook
revision="$(a get application/guestbook -o jsonpath='{.status.sync.revision}')"
test "$revision" = "$GITHUB_SHA"

# Register a real entry through the service and read it back on all web replicas.
k port-forward svc/guestbook 18080:80 > "$RUNNER_TEMP/port-forward.log" 2>&1 &
forward_pid=$!
trap 'kill "$forward_pid" 2>/dev/null || true' EXIT
url=http://127.0.0.1:18080
curl --fail --silent --show-error --retry 15 --retry-connrefused --retry-delay 1 "$url/readyz"
curl --fail --silent --show-error "$url/" | grep -F 'thingjae85 방명록 CI/CD'
curl --fail --silent --show-error --data-urlencode 'name=GitOps 실습' \
  --data-urlencode 'message=Redis에 저장한 CI/CD 확인 글입니다.' "$url/add" >/dev/null
kill "$forward_pid"
trap - EXIT

# A live edit must converge back to Git's replica count.
k scale deployment/guestbook --replicas=1
k wait deployment/guestbook --for='jsonpath={.spec.replicas}=3' --timeout=120s
k rollout status deployment/guestbook --timeout=120s
mapfile -t web_pods < <(k get pods -l app=guestbook --field-selector=status.phase=Running \
  -o json | jq -r '.items[] | select(.metadata.deletionTimestamp == null) | .metadata.name')
test "${#web_pods[@]}" -eq 3
for pod in "${web_pods[@]}"; do
  k exec "$pod" -- python -c 'import json, urllib.request; data = json.load(urllib.request.urlopen("http://127.0.0.1:5000/api/entries", timeout=5)); assert any(e["name"] == "GitOps 실습" for e in data["entries"])'
done

# Observe a bad readiness path on the disposable cluster before allowing auto-sync to repair it.
a patch application/guestbook --type=merge -p '{"spec":{"syncPolicy":{"automated":{"enabled":false}}}}'
k patch deployment/guestbook --type=strategic -p '{
  "spec":{"template":{"metadata":{"labels":{"probe-test":"invalid"}},"spec":{"containers":[
    {"name":"web","readinessProbe":{"httpGet":{"path":"/readyz-typo"}}}
  ]}}}
}'
event_message=
for attempt in {1..30}; do
  event_message="$(k get events --field-selector reason=Unhealthy -o json | jq -r '
    [.items[] | select((.message // "") | contains("Readiness probe failed: HTTP probe failed with statuscode: 404")) | .message][0] // ""
  ')"
  if [[ -n "$event_message" ]]; then
    break
  fi
  sleep 3
done
test -n "$event_message"
printf '%s\n' "$event_message"
k get pods -l probe-test=invalid

a patch application/guestbook --type=merge -p '{"spec":{"syncPolicy":{"automated":{"enabled":true}}}}'
k wait deployment/guestbook --for='jsonpath={.spec.template.spec.containers[0].readinessProbe.httpGet.path}=/readyz' --timeout=120s
k rollout status deployment/guestbook --timeout=120s
a wait application/guestbook --for='jsonpath={.status.health.status}=Healthy' --timeout=120s

{
  echo '## 방명록 GitOps 검증'
  echo
  echo "- Argo CD: Synced / Healthy, Git revision `$revision`"
  echo '- 방명록 Pod 3개가 Redis에 등록한 같은 글을 조회함'
  echo '- 수동으로 줄인 replica 1개가 Git에 선언된 3개로 돌아옴'
  echo "- readiness 경로 오타로 `$event_message` 확인 후 Argo CD가 `/readyz` 복구"
  echo
  echo '~~~text'
  k get deployment,service,pvc
  echo '~~~'
} >> "$GITHUB_STEP_SUMMARY"
