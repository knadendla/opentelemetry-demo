#!/usr/bin/env bash
# Copyright The OpenTelemetry Authors
# SPDX-License-Identifier: Apache-2.0
#
# Builds and pushes one component's image with docker compose, for the shared end-to-end flow
# (build_script). Usage: build-image.sh <component> <image ref>
# The flow sets IMAGE_REPOSITORY and BUILD_TAG, and the image ref is the component's own package,
# ghcr.io/<owner>/opentelemetry-demo/<image>:<tag>. Compose (left as upstream has it) tags the image
# $IMAGE_NAME:$DEMO_VERSION-<image>; this script retags that to the image ref and pushes it.
set -euo pipefail

service="${1:?component}"
ref="${2:?image ref}"
export IMAGE_NAME="${IMAGE_REPOSITORY:?}" DEMO_VERSION="${BUILD_TAG:?}"
compose=(docker compose --env-file .env --env-file .env.override
  -f compose.yaml -f compose.full.yaml -f compose.observability.yaml
  -f compose.extras.yaml -f compose.agent.yaml -f compose.tests.yaml)

"${compose[@]}" build "$service"
built=$("${compose[@]}" config --format json | jq -r --arg s "$service" '.services[$s].image')
echo "Pushing $built as $ref"
docker tag "$built" "$ref"
docker push "$ref"
