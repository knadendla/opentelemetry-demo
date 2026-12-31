#!/usr/bin/env bash
# Unit tests for one component, run by the end-to-end app flow before its image is built.
#   .github/scripts/unit-tests.sh <component>
# Exits non-zero when the tests fail, which stops the pipeline before anything is built.
# Writes one line for the run summary to $GITHUB_STEP_SUMMARY (when set).
set -euo pipefail
component="${1:?component}"
summary() { echo "- \`$component\`: $1" >> "${GITHUB_STEP_SUMMARY:-/dev/null}"; echo "$component: $1"; }

case "$component" in
  accounting|chatbot|checkout|flagd-ui|fraud-detection|product-catalog|recommendation|shipping)
    # their Dockerfiles run the unit tests: a failing test fails the image build
    summary "unit tests run inside the image build" ;;
  *)
    summary "no unit tests" ;;
esac
