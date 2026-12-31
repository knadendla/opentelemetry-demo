#!/usr/bin/env bash
# Copyright The OpenTelemetry Authors
# SPDX-License-Identifier: Apache-2.0
#
# Runs the frontend Cypress tests image against a deployed environment, for the shared end-to-end
# flow (extra_tests_command, full-scope runs only). The flow sets APP_URL, VARIANT,
# IMAGE_REPOSITORY and TAGS (JSON image -> tag this run deploys).
set -euo pipefail

if [ "${VARIANT:?}" = "baseline" ]; then
  tag="baseline-frontend-tests"
else
  tag=$(jq -r '."frontend-tests" // "baseline-frontend-tests"' <<< "${TAGS:-{\}}")
fi
# joins the kind network when the environment runs in kind (DOCKER_NETWORK is set by the gate)
docker run --rm --network "${DOCKER_NETWORK:-bridge}" -e NODE_ENV=production -e FRONTEND_ADDR="${APP_URL#http://}" "${IMAGE_REPOSITORY:?}:$tag"
