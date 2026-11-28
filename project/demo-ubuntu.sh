#!/usr/bin/env bash
set -euo pipefail

repo_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_dir/guestbook"

if [[ ! -e .env ]]; then
  password="$(openssl rand -hex 24)"
  (umask 077; set -o noclobber; printf 'REDIS_PASSWORD=%s\n' "$password" > .env)
fi

docker compose up -d --build --scale web=3 --wait --wait-timeout 150
docker compose ps
curl --fail --silent --show-error --max-time 8 --retry 6 --retry-connrefused \
  --retry-delay 1 http://127.0.0.1:8080/readyz
printf '\n방명록 접속 주소 http://localhost:8080\n'
