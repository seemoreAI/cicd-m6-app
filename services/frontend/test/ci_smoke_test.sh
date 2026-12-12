#!/bin/sh
# CI checks for the frontend image, run with only Docker available.
#   lint - build the image and validate the nginx configuration
#   test - start the container and check that the page is served
# The api and monitor hosts are mapped to 127.0.0.1, because nginx refuses
# to start when a proxy_pass host cannot be resolved.
set -eu

MODE="${1:-test}"
DIR="$(cd "$(dirname "$0")/.." && pwd)"
IMAGE="task-manager-frontend-ci:$$"
NAME="task-manager-frontend-ci-$$"
HOSTS="--add-host api:127.0.0.1 --add-host monitor:127.0.0.1"

cleanup() {
    docker rm -f "$NAME" >/dev/null 2>&1 || true
    docker rmi -f "$IMAGE" >/dev/null 2>&1 || true
}
trap cleanup EXIT

docker build -q -t "$IMAGE" "$DIR" >/dev/null

if [ "$MODE" = "lint" ]; then
    # shellcheck disable=SC2086
    docker run --rm $HOSTS "$IMAGE" nginx -t
    exit 0
fi

# shellcheck disable=SC2086
docker run -d --name "$NAME" $HOSTS "$IMAGE" >/dev/null

page=""
for _ in 1 2 3 4 5 6 7 8 9 10; do
    if page=$(docker exec "$NAME" wget -qO- http://localhost/ 2>/dev/null); then
        break
    fi
    sleep 1
done

if [ -z "$page" ]; then
    echo "[FAIL] Nginx is not serving the page."
    docker logs "$NAME" || true
    exit 1
fi
echo "[PASS] Nginx is up."

if echo "$page" | grep -q 'id="task-list"'; then
    echo "[PASS] Task List container found in DOM."
else
    echo "[FAIL] Missing #task-list element. UI will not render tasks."
    exit 1
fi
