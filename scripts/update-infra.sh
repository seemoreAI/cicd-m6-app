#!/bin/sh
# Point one service of the infra repository at a new image tag and push it.
#
# Usage: scripts/update-infra.sh <service> <tag>
#   service  api, archiver, monitor or frontend
#   tag      image tag, normally the first 10 characters of the commit SHA
#
# Environment:
#   INFRA_REPO_URL  clone URL of the infra repository, credentials included
#   REGISTRY_URL    image registry, for example 192.168.56.12:5000
#   CI_NAME         who runs the update, used in the commit (default: CI)
#
# Gitea Actions and Jenkins both call this script. Both tag images with the
# commit SHA, so when both run for the same commit they write the same tag.
# Pushes are retried after a fresh fetch, so pipelines that run at the same
# time do not fail on a non-fast-forward push. A run that changes nothing
# exits successfully without a commit.
set -eu

SERVICE="${1:?usage: update-infra.sh <service> <tag>}"
TAG="${2:?usage: update-infra.sh <service> <tag>}"
: "${INFRA_REPO_URL:?INFRA_REPO_URL is not set}"
: "${REGISTRY_URL:?REGISTRY_URL is not set}"
CI_NAME="${CI_NAME:-CI}"

IMAGE_NAME="$REGISTRY_URL/task-manager-$SERVICE"
IMAGE="$IMAGE_NAME:$TAG"
MAX_ATTEMPTS=5

# mikefarah/yq keeps the quoting of existing values, so a tag such as
# 1234e56789 stays a string. Use it locally when present, otherwise in Docker.
if command -v yq >/dev/null 2>&1 && yq --version 2>&1 | grep -q mikefarah; then
    yq_edit() { yq -i "$1" "$2"; }
elif command -v docker >/dev/null 2>&1; then
    yq_edit() {
        docker run --rm -u "$(id -u):$(id -g)" -v "$PWD:/workdir" -w /workdir \
            mikefarah/yq:4 -i "$1" "$2"
    }
else
    echo "Neither mikefarah/yq nor docker is available." >&2
    exit 1
fi

update_files() {
    manifest="manifests/$SERVICE.yaml"
    yq_edit "(select(.kind == \"Deployment\") | .spec.template.spec.containers[] | select(.name == \"$SERVICE\") | .image) = \"$IMAGE\"" "$manifest"
    yq_edit "(select(.kind == \"Pod\") | .spec.containers[] | select(.name == \"$SERVICE\") | .image) = \"$IMAGE\"" "$manifest"
    yq_edit ".$SERVICE.tag = \"$TAG\" | .$SERVICE.tag style=\"single\"" charts/task-manager/values.yaml
    for overlay in prd stg; do
        yq_edit "(.images[] | select(.name == \"$IMAGE_NAME\")).newTag = \"$TAG\" | (.images[] | select(.name == \"$IMAGE_NAME\")).newTag style=\"single\"" "kustomize/overlays/$overlay/kustomization.yaml"
    done
}

WORKDIR="$(mktemp -d)"
trap 'rm -rf "$WORKDIR"' EXIT

git clone -q "$INFRA_REPO_URL" "$WORKDIR/infra"
cd "$WORKDIR/infra"
git config user.name "$CI_NAME CI"
git config user.email "ci@$(echo "$CI_NAME" | tr '[:upper:]' '[:lower:]').local"

attempt=1
while :; do
    update_files

    if git diff --quiet; then
        echo "The infra repository already uses $IMAGE. Nothing to commit."
        exit 0
    fi

    git commit -q -am "deploy: update $SERVICE to $TAG ($CI_NAME)"

    if git push -q origin HEAD:main; then
        echo "Pushed $IMAGE to the infra repository."
        exit 0
    fi

    if [ "$attempt" -ge "$MAX_ATTEMPTS" ]; then
        echo "Push failed after $MAX_ATTEMPTS attempts." >&2
        exit 1
    fi

    attempt=$((attempt + 1))
    echo "Push rejected, retrying with the latest infra repository (attempt $attempt)."
    sleep $((attempt * 2))
    git fetch -q origin main
    git reset -q --hard origin/main
done
