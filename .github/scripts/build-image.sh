#!/usr/bin/env bash
# Copyright The OpenTelemetry Authors
# SPDX-License-Identifier: Apache-2.0
#
# Builds and pushes one component's image with docker compose, for the shared end-to-end flow
# (build_script). Usage: build-image.sh <component> <image ref>
# The flow sets IMAGE_REPOSITORY and BUILD_TAG; compose tags the image
# $IMAGE_NAME:$DEMO_VERSION-<component>, which is the <image ref> the flow expects.
set -euo pipefail

service="${1:?component}"
export IMAGE_NAME="${IMAGE_REPOSITORY:?}" DEMO_VERSION="${BUILD_TAG:?}"
compose_files=(-f compose.yaml -f compose.full.yaml -f compose.observability.yaml
  -f compose.extras.yaml -f compose.agent.yaml -f compose.tests.yaml)

docker compose --env-file .env --env-file .env.override "${compose_files[@]}" build "$service"
docker compose --env-file .env --env-file .env.override "${compose_files[@]}" push "$service"
