#!/bin/bash
set -euo pipefail

IFS= read -r -n 80 request || exit 64
if [[ $# != 0 || ! $request =~ ^docs-deploy\ ([a-f0-9]{40})$ ]]; then
    echo 'Only the documentation deployment operation is allowed' >&2
    exit 64
fi
tag=${BASH_REMATCH[1]}
root=/var/www/kaderblick/docs-kaderblick
image=ghcr.io/mastercad/kaderblick-documentation:$tag

exec 9>/run/kaderblick-docs-deploy.lock
flock -w 30 9
docker=(/usr/bin/docker --config /etc/kaderblick/registry)
compose=("${docker[@]}" compose --env-file /dev/null -p kaderblick-docs -f /etc/kaderblick/docker-compose.docs.yaml)
previous=$("${docker[@]}" inspect --format '{{.Image}}' kaderblick-docs-app-1 2>/dev/null || true)
"${docker[@]}" pull "$image"
image=$("${docker[@]}" image inspect --format '{{.Id}}' "$image")
[[ "$image" =~ ^sha256:[a-f0-9]{64}$ ]]
/usr/local/libexec/kaderblick-check-release-image "$image"

if ! APP_IMAGE="$image" "${compose[@]}" up -d --no-deps --no-build --pull never --wait --wait-timeout 35 app ||
    ! /usr/bin/curl --fail --silent --show-error --retry 5 --retry-all-errors --retry-delay 2 --max-time 5 \
        --output /dev/null http://127.0.0.1:8082/; then
    if [[ $previous =~ ^sha256:[a-f0-9]{64}$ ]] &&
        /usr/local/libexec/kaderblick-check-release-image "$previous"; then
        APP_IMAGE="$previous" "${compose[@]}" up -d --no-deps --no-build --pull never app
    fi
    exit 1
fi

release=$(mktemp -d "$root/releases/$(date -u +%Y%m%d_%H%M%S).XXXXXX")
chmod 0755 "$release"
printf 'APP_IMAGE=%s\n' "$image" > "$release/.env"
pointer="$root/.current-$tag"
ln -s "$release" "$pointer"
mv -T "$pointer" "$root/current"

python3 - "$root/releases" "$release" <<'PY'
from pathlib import Path
import re
import shutil
import sys
parent, active = map(Path, sys.argv[1:])
releases = sorted(
    (path for path in parent.iterdir() if path.is_dir() and not path.is_symlink()
     and re.fullmatch(r"[0-9]{8}_[0-9]{6}(?:\.[A-Za-z0-9]{6})?", path.name)),
    key=lambda path: path.name, reverse=True,
)
for path in releases[3:]:
    if path != active:
        shutil.rmtree(path)
PY
