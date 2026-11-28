# 13주차 · GitOps

Argo CD는 `master`의 `guestbook/k8s/`를 감시한다. 이미지 태그를 바꾸는 PR을 반영하면 Argo CD가 새 Deployment를 적용한다.

- `selfHeal: true`는 클러스터에서 직접 수정한 값을 Git의 선언으로 되돌린다.
- `prune: true`는 Git에서 제거한 관리 리소스를 클러스터에서도 제거한다.
- `Synced`는 선언이 적용된 상태이고, `Healthy`는 애플리케이션의 상태 검사까지 정상인 상태다.

[Argo CD 설정](../argocd-application.yaml) · [GitOps 검증 실행 기록](https://github.com/thingjae85/devops/actions/workflows/guestbook-gitops.yml)
