# Torque ephemeral environments

`blueprints/opentelemetry-demo.yaml` is a [Quali Torque](https://docs.qtorque.io)
blueprint that deploys the demo into its own Kubernetes namespace.
`.github/workflows/end-to-end-app-flow.yml` (which calls the shared `knadendla/demo-todo-items/.github/workflows/app-flow.yml`) uses it to test pull requests against a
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

## Pipeline on demo-baseline-v1

Every push to `demo-baseline-v1` (and a manual run with `rebuild_all`) runs the whole flow in
`end-to-end-app-flow`:

1. **Plan**: which components changed (all with `rebuild_all`).
2. **Unit tests** per component (`.github/scripts/unit-tests.sh`); a failure stops the build.
3. **Build** each component's image (tagged with the run, e.g. `b42-1a2b3c4`).
4. **CVE scan** with Trivy; findings and the repo's GitHub alerts go to its Linear project.
5. **Tag** the images with the release version, e.g. `v2026.12.26-42`.
6. **Environment**: Torque starts an environment with those images and runs the verification
   suite (`demo-verification-suite`). Skipped while Torque is not connected.
7. **Release**: when the tests pass, the images are promoted to `:baseline` and a GitHub
   Release `v2026.12.26-42` is created. While Torque is not connected this happens without step 6.

Pull requests run steps 1–6 (version `rc-<build>`) and get the ready-to-merge label when the
scan and the environment tests pass; they never promote or release.

## Workflow

1. the shared `plan-builds.sh` (demo-todo-items `scripts/flow/`) compares the branch with its base and
   builds only the components listed in `.github/scripts/components.txt` whose sources
   changed, plus any component that has no baseline image yet. A change to
   `.env` rebuilds everything.
2. Pushes to `demo-baseline-v1` also tag what they build as `baseline-<component>`.
   Pull requests deploy their own images for the components they changed and
   the baseline images for everything else.
3. The workflow starts the environment, then tests the running demo: the store,
   Jaeger, Grafana and flagd UI respond, traces arrive in Jaeger, and the
   frontend Cypress tests pass. The environment then ends, unless
   `keep_environment` is set on a manual run.
4. On a manual run, tick `compare_with_baseline` to also start a second
   environment that runs only baseline images. Both environments get the same
   tests, and the run summary lists each one's URL and result side by side.
5. Tests come from the shared suite in
   [`knadendla/demo-verification-suite/env-tests`](https://github.com/knadendla/demo-verification-suite/tree/main/env-tests):
   Playwright UI tests for the storefront and API tests per backend component,
   run for the components the branch changed. Manual runs can set
   `test_scope` (`changed` or `all`) and `test_types` (`both`, `ui` or `api`).
   A full-scope run also runs the repo's own e2e suite. Each environment's
   Playwright report is uploaded as an `env-tests-*` artifact.
6. If the `READY_TO_MERGE_LABEL` variable is set, pull requests that pass get
   that label and lose it when the tests fail.

## One-time setup

- In Torque, connect this repository to a space under
  **Automation > Repositories** with the name `opentelemetry-demo`, and make
  sure a Kubernetes agent is attached to the space.
- In GitHub, add these settings to the repository:

| Kind | Name | Value |
| --- | --- | --- |
| Secret | `TORQUE_TOKEN` | Torque long-term API token |
| Secret | `LINEAR_API_KEY` | Optional, Linear API key: security findings become Linear issues |
| Secret | `SECURITY_ALERTS_TOKEN` | Optional, token that reads Dependabot and secret scanning alerts |
| Variable | `TORQUE_SPACE` | Torque space name |
| Variable | `TORQUE_AGENT` | Torque Kubernetes agent name |
| Variable | `TORQUE_REPOSITORY` | Optional, repository name in Torque if not the default |
| Variable | `TORQUE_HOSTNAME` | Optional, Torque host if not `portal.qtorque.io` |
| Variable | `READY_TO_MERGE_LABEL` | Optional, label added to PRs that pass, e.g. `ready-to-merge` |
| Variable | `ENV_TESTS_REF` | Optional, branch or tag of the test suite (default `main`) |

The cluster pulls images with the deploy job's own `GITHUB_TOKEN`, which is
limited to this repository's packages and expires when the job ends, so no
long-lived registry token is stored anywhere. If the GHCR packages are public,
the pull secret is not needed at all.

Images are built and pushed even without Torque; deploying, testing and
ending the environment are skipped while `TORQUE_SPACE` is unset. Run it once on
`demo-baseline-v1` (push or manual run) to publish the baseline images.

The cluster must be able to provision `LoadBalancer` services so the runner
can reach the store. Prometheus is deployed without cluster RBAC so that
several environments can share a cluster; it still receives all demo metrics
over OTLP.
