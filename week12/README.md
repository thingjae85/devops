# 12주차 · GitHub Actions

[Build and Push Image 실행 기록](https://github.com/thingjae85/devops/actions/workflows/guestbook-ci.yml)

- `master` 대상 PR에서 Ruff 검사, Flask 단위 테스트, amd64·arm64 이미지 빌드가 실행된다.
- 앱 코드가 `master`에 반영되면 CI가 `ghcr.io/thingjae85/guestbook`에 짧은 커밋 해시와 `latest` 태그를 게시한다. 배포 매니페스트는 특정 커밋 태그를 사용한다.
- 테스트에서는 메모리 모드 글 등록과 Redis가 늦게 준비될 때 readiness가 복구되는 흐름을 확인한다.
