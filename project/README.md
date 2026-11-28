# 방명록 DevOps 프로젝트

Flask 방명록에 글을 남기면 Redis에 저장된다. Kubernetes에서 여러 방명록 Pod가 같은 Redis를 사용한다. GitHub Actions는 앱을 검사하고 이미지를 GHCR에 게시하며, Argo CD는 Git에 기록된 Kubernetes 설정을 적용한다.

## 1. 아키텍처

```mermaid
flowchart LR
    PR["앱 코드 PR"] --> CI["GitHub Actions"]
    CI --> GHCR["GHCR 커밋 태그"]
    GHCR --> TAG["이미지 태그 변경 PR"]
    TAG --> ARGO["Argo CD"]
    ARGO --> WEB["Kubernetes 방명록 Pod 3개"]
    USER["브라우저"] --> SVC["NodePort Service"]
    SVC --> WEB
    CFG["ConfigMap"] --> WEB
    WEB --> RDS["Redis Service"]
    SECRET["Secret"] --> WEB
    SECRET --> REDIS["Redis"]
    RDS --> REDIS
    REDIS --> PVC["영속 볼륨"]
```

## 2. 기술 스택

Python 3.12, Flask, Redis, Docker Compose, GitHub Actions, GHCR, Kubernetes, Argo CD. 로컬 실습 환경은 Minikube이고, 저장소의 자동 배포 검증은 GitHub Actions 안의 임시 kind 클러스터에서 수행한다.

## 3. 실행 방법

### Ubuntu에서 Docker Compose로 실행

Ubuntu에 Docker Engine과 Docker Compose v2가 준비되어 있다면 저장소 루트에서 실행한다. 처음 받을 때는 `git clone https://github.com/thingjae85/devops.git` 후 `cd devops`로 이동한다.

```bash
bash project/demo-ubuntu.sh
```

스크립트가 Flask web 컨테이너 3개, Redis, nginx를 띄우고 `/readyz` 응답을 확인한다. 브라우저에서 [http://localhost:8080](http://localhost:8080)을 열어 글을 등록하면 목록에 추가되고 화면에 `저장소: Redis`가 표시된다. 로그와 종료 명령은 저장소 루트에서 실행한다.

```bash
docker compose -f guestbook/compose.yaml ps
docker compose -f guestbook/compose.yaml logs --tail=50 web redis
docker compose -f guestbook/compose.yaml down
```

`down`으로 종료하면 Redis 볼륨의 글은 유지된다. Ubuntu가 SSH로 접속한 별도 서버라면 브라우저를 쓰는 PC에서 `ssh -L 8080:127.0.0.1:8080 계정@우분투주소`를 실행한 뒤 [http://localhost:8080](http://localhost:8080)을 연다.

### Kubernetes와 Argo CD

저장소 루트에서 실행한다. Docker, Minikube, kubectl, OpenSSL이 필요하다. 예시는 새 실습 클러스터에서 한 번 실행하는 순서다.

```bash
minikube start -p devops-project --driver=docker
kubectl config current-context
kubectl create namespace guestbook
kubectl -n guestbook create secret generic guestbook-secret \
  --from-literal=REDIS_PASSWORD="$(openssl rand -hex 24)"
kubectl create namespace argocd
kubectl apply -n argocd --server-side --force-conflicts -f \
  https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
kubectl wait --for=condition=established crd/applications.argoproj.io --timeout=120s
kubectl apply -f argocd-application.yaml
kubectl -n argocd wait application/guestbook \
  --for='jsonpath={.status.sync.status}=Synced' --timeout=300s
kubectl -n guestbook rollout status deployment/guestbook --timeout=240s
kubectl -n argocd wait application/guestbook \
  --for='jsonpath={.status.health.status}=Healthy' --timeout=180s
kubectl -n guestbook get pods,svc,pvc
kubectl -n guestbook port-forward svc/guestbook 8081:80
```

[http://localhost:8081](http://localhost:8081)에서 방명록을 연다. 별도 터미널에서 `kubectl -n argocd get application guestbook`으로 동기화 상태를 확인한다. Argo CD UI는 `kubectl -n argocd port-forward svc/argocd-server 8443:443` 후 [https://localhost:8443](https://localhost:8443)에서 열 수 있다. 수업용 실습 클러스터라면 `minikube -p devops-project stop`으로 중지한다.

GHCR 패키지가 비공개라면 `kubectl apply -f argocd-application.yaml` 전에 이 절의 Secret과 ServiceAccount 설정을 추가한다. 패키지 접근 권한이 있는 GitHub 계정과 `read:packages` 권한의 classic 토큰이 필요하다.

```bash
read -rp 'GitHub 아이디: ' GHCR_USERNAME
read -rsp 'GHCR 읽기 토큰: ' GHCR_TOKEN
printf '\n'
kubectl -n guestbook create secret docker-registry ghcr-pull \
  --docker-server=ghcr.io --docker-username="$GHCR_USERNAME" \
  --docker-password="$GHCR_TOKEN"
unset GHCR_TOKEN
kubectl -n guestbook patch serviceaccount default \
  -p '{"imagePullSecrets":[{"name":"ghcr-pull"}]}'
```

## 4. 배포 절차

1. 앱 변경을 PR로 올리고 검사와 Docker 빌드가 통과하면 `master`에 머지한다.
2. [GitHub Actions의 이미지 게시 로그](https://github.com/thingjae85/devops/actions/runs/46152133897)에서 커밋 태그를 확인한다. 이번 배포 이미지 태그는 `6ddab33`이다.
3. 별도 PR에서 `guestbook/k8s/deployment.yaml`의 이미지 태그를 변경하고 `master`에 머지한다.
4. Argo CD가 Git을 읽어 롤링 업데이트한다. `kubectl -n argocd get application guestbook`과 `kubectl -n guestbook get pods`로 상태를 확인한다.

## 5. 설정과 상태 확인

| 항목 | 적용값 |
| --- | --- |
| ConfigMap | 제목 `thingjae85 방명록`, 색상 `#2563EB`, Redis 주소 `redis:6379` |
| Secret | `guestbook-secret`의 `REDIS_PASSWORD`. 클러스터에 생성 |
| 방명록 Deployment | `web` 컨테이너 3개 |
| 포트 | 방명록 Service NodePort `30081`, 컨테이너 `5000` |
| 상태 점검 | `/healthz`는 앱 생존, `/readyz`는 Redis 연결 포함 |
| Redis | 내부 ClusterIP Service와 영속 볼륨(PVC) |

## 6. 트러블슈팅 기록

GitHub Actions의 임시 kind 클러스터에서 readiness 경로에 오타를 넣어 장애를 재현했다. 실험 중에는 Argo CD 자동 동기화를 잠시 껐다.

1. **증상** — 새 방명록 Pod가 `Running`이어도 `READY 0/1`로 표시되었다.
2. **확인** — `kubectl -n guestbook get pods -l probe-test=invalid`로 새 Pod를 확인했다. `kubectl -n guestbook get events --field-selector reason=Unhealthy`에서 readiness 요청이 HTTP 404를 받았다는 메시지를 찾았다.
3. **원인** — Deployment의 readiness 경로를 `/readyz-typo`로 바꾸었는데, Flask에는 `/readyz`만 등록되어 있다.
4. **조치** — 자동 동기화를 다시 켜서 Argo CD가 Git에 기록된 `/readyz`를 적용하게 했다.
5. **결과** — Deployment의 rollout이 완료되고 Argo CD가 `Healthy`로 돌아왔다. 실행 기록에서 별도로 Pod 수를 1개로 줄였을 때 Git의 선언값인 3개로 복구되는 것과, 복구 후 세 Pod에서 같은 Redis 글을 조회하는 것도 확인했다.

이 실습에서는 Pod의 실행 상태와 요청을 받을 수 있는 상태를 각각 확인했다. 같은 증상을 보면 먼저 Pod의 `READY`와 이벤트에서 HTTP 상태 코드를 확인하고, 실제 앱 경로를 Deployment의 probe 설정과 대조할 수 있다.

## 7. 실행 증거

- [12주차 PR 검사](https://github.com/thingjae85/devops/actions/runs/46151964191)
- [커밋 태그 이미지 게시](https://github.com/thingjae85/devops/actions/runs/46152133897)
- [Argo CD 배포 검증과 방명록 화면](https://github.com/thingjae85/devops/actions/runs/46152659990)
