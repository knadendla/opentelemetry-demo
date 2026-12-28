# Torque blueprint and end-to-end flow

`blueprints/opentelemetry-demo.yaml` is a [Quali Torque](https://docs.qtorque.io)
blueprint that deploys the demo into its own Kubernetes namespace.
`.github/workflows/end-to-end-app-flow.yml` (which calls the shared `knadendla/my-release-workflows/.github/workflows/app-flow.yml`) uses it to test pull requests against a
real running environment.

## Blueprint flow

Each tier is a separate Helm release of the upstream `opentelemetry-demo` chart
(wrapped in `torque/charts/opentelemetry-demo`, where everything starts
disabled). Tiers without dependencies between them deploy in parallel:

```text
prepare --+-- observability --+
          +-- data -----------+-- backend --+-- agentic --------------------+
          +-- extras -----------------------+-- frontend --+-- loadgen -----+-- smoke
```

| Grain | Components |
| --- | --- |
| `prepare` | Namespace and GHCR pull secret |
| `observability` | Collector, Jaeger, Prometheus, Grafana, OpenSearch |
| `data` | Kafka, PostgreSQL, Valkey, flagd and flagd-ui |
| `extras` | telemetry-docs, opamp-server |
| `backend` | accounting, ad, cart, checkout, currency, email, fraud-detection, payment, product-catalog, quote, recommendation, shipping |
| `agentic` | agent, mcp, chatbot |
| `frontend` | frontend, frontend-proxy, image-provider; outputs `app_url` |
| `loadgen` | load-generator |
| `smoke` | In-cluster checks of the store, product API and Jaeger UI |

Every component has its own `<component>_tag` input holding a full image tag
(for example `b42-1a2b3c4-checkout`). An empty value falls back to
`<image_tag>-<component>`. Because each tier is its own grain, a Torque
environment update can change one component's tag and redeploy only its tier.

## The end-to-end app flow

`.github/workflows/end-to-end-app-flow.yml` (**End-to-end app flow** in the Actions tab) runs on every push to
`demo-baseline-v1` and every pull request. It holds only this app's settings and calls the shared
flow that every app repo uses,
[`my-release-workflows/.github/workflows/app-flow.yml`](https://github.com/knadendla/my-release-workflows/blob/main/.github/workflows/app-flow.yml).
**How the flow works** (stages, automatic merge or approval hold, CVE gate, Linear check, every
setting) **is in [`my-release-workflows/docs/app-flow.md`](https://github.com/knadendla/my-release-workflows/blob/main/docs/app-flow.md).**

## What is specific to this app

| Where | What |
| --- | --- |
| `.github/scripts/components.txt` | the compose services the flow builds, scans and deploys |
| `.github/scripts/unit-tests.sh` | unit tests per service (most run inside their image build) |
| `.github/scripts/build-image.sh` | builds and pushes one service with `docker compose` (`build_script`) |
| `.github/scripts/frontend-tests.sh` | the frontend Cypress image against the environment on full-scope runs (`extra_tests_command`) |
| `blueprints/opentelemetry-demo.yaml` | the Torque blueprint above; it loads `torque/charts/` and `torque/scripts/get-service-url.sh` |
| `env_prefix: otel-demo` | Torque environments are named `otel-demo-<build>-<variant>` |
| `image_template`, `tag_style: suffixed` | all images in `ghcr.io/knadendla/opentelemetry-demo`, tagged `<tag>-<service>` |
| `shared_paths: .env`, `shared_tag_from: flagd-ui` | a change to `.env` rebuilds everything; `flagd-ui` is deployed through the shared `image_tag` input |
| `torque_timeout: 45` | minutes to wait for the environment |

## One-time setup for Torque

- In Torque, connect this repository to a space under **Automation > Repositories** with the name
  `opentelemetry-demo`, and make sure a Kubernetes agent is attached to the space.
- In GitHub, set secret `TORQUE_TOKEN` and variables `TORQUE_SPACE` and `TORQUE_AGENT`. Until then
  Launch and Test are placeholders and pull requests wait for approval on `merge-approval`.
- Optional security gates: `CVE_FAIL_SEVERITY` (e.g. `CRITICAL,HIGH`) with `CVE_FAIL_MODE`, and
  `LINEAR_MAX_OPEN`; see the shared docs.
