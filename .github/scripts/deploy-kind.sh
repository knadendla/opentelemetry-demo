#!/usr/bin/env bash
# Copyright The OpenTelemetry Authors
# SPDX-License-Identifier: Apache-2.0
#
# Deploys the OpenTelemetry demo into the kind cluster of the current job, for the end-to-end app
# flow's test gates while Torque is not connected (kind_deploy_script in end-to-end-app-flow.yml).
#
# Same chart and per-component tags as the Torque blueprint (blueprints/opentelemetry-demo.yaml), in
# one release and trimmed to fit a GitHub runner: the store's services, Kafka, Postgres, Valkey, flagd
# and the collector. The agentic tier (agent, mcp, chatbot), telemetry docs, opamp, the load
# generator and the Jaeger/Prometheus/Grafana/OpenSearch backends are left out. The images are public
# in GHCR, so the cluster pulls them itself; frontend-proxy gets a NodePort.
#
# Environment (set by the flow):
#   VARIANT           branch (this run's versions, from TAGS) or baseline (every component at baseline)
#   IMAGE_REPOSITORY  ghcr.io/<owner>/<repo>; images are <repository>:<tag>-<component>
#   TAGS              JSON object, image -> full tag, e.g. {"frontend":"b42-1a2b3c4-frontend",...}
#   KIND_CLUSTER      kind cluster name (default kind)
#
# Logs go to stderr; the last line on stdout is the store's URL.

set -euo pipefail

: "${IMAGE_REPOSITORY:?}"
VARIANT="${VARIANT:-branch}"
[ -n "${TAGS:-}" ] || TAGS="{}"
cluster="${KIND_CLUSTER:-kind}"
root="$(cd "$(dirname "$0")/../.." && pwd)"
chart="$root/torque/charts/opentelemetry-demo"
node_port=30000

log() { echo "$@" >&2; }
tag_of() { # full tag of one image: this run's, or baseline-<image>
  if [ "$VARIANT" = baseline ]; then echo "baseline-$1"; else jq -r --arg i "$1" '.[$i] // ("baseline-" + $i)' <<< "$TAGS"; fi
}

# The store's own services, by their chart component name (= image name)
services=(accounting ad cart checkout currency email fraud-detection payment product-catalog quote
          recommendation shipping frontend frontend-proxy image-provider kafka)

# flagd's UI sidecar uses the shared tag: <shared>-flagd-ui
shared=$(tag_of flagd-ui); shared="${shared%-flagd-ui}"

p=opentelemetry-demo
args=(--set "$p.default.image.repository=$IMAGE_REPOSITORY" --set "$p.default.image.tag=$shared"
      --set "$p.opentelemetry-collector.enabled=true"
      --set "$p.components.astronomy-db.enabled=true" --set "$p.components.valkey-cart.enabled=true"
      --set "$p.components.flagd.enabled=true")
for s in "${services[@]}"; do
  t=$(tag_of "$s")
  log "$s: $IMAGE_REPOSITORY:$t"
  args+=(--set "$p.components.$s.enabled=true" --set "$p.components.$s.imageOverride.tag=$t")
done

log "Deploying torque/charts/opentelemetry-demo (shared tag $shared)"
helm dependency update "$chart" >&2
helm upgrade --install otel-demo "$chart" "${args[@]}" --wait --timeout 20m >&2

# frontend-proxy (the store's entry point, port 8080) on a fixed NodePort of the control-plane
# container, reachable from the runner and from containers on the kind network
kubectl expose deployment frontend-proxy --name frontend-proxy-kind --type NodePort --port 8080 \
  --target-port 8080 --dry-run=client -o json \
  | jq --argjson p "$node_port" '.spec.ports[0].nodePort = $p' | kubectl apply -f - >&2
ip=$(docker inspect -f '{{with index .NetworkSettings.Networks "kind"}}{{.IPAddress}}{{end}}' "${cluster}-control-plane")
url="http://$ip:$node_port"
for _ in $(seq 1 60); do
  curl -fsS -o /dev/null "$url/" && curl -fsS "$url/api/products" 2> /dev/null | grep -q '"id"' && break
  sleep 10
done
curl -fsS "$url/api/products" | grep -q '"id"' || { log "The store does not answer at $url"; exit 1; }
log "Store is up at $url"
echo "$url"
