# next-departure-api

A small FastAPI service that returns the next tube and Overground departures at a TfL stop.

It exists to demonstrate a production-style delivery pipeline: tests, image build, deploy, and a pre-traffic gate that stops a bad release before it gets any traffic.

## Stack

- **App:** Python 3.14, FastAPI, httpx, Pydantic
- **Hosting:** Azure Container Apps (Consumption plan, scales to zero)
- **Registry:** GitHub Container Registry (GHCR)
- **CI/CD:** GitHub Actions, with OIDC login to Azure
- **Infrastructure:** Terraform (azurerm 5.0), with state in an Azure Storage account
- **Secrets:** Azure Key Vault
- **Logs:** Log Analytics

## How a release works

```mermaid
flowchart TD
    A["Merge to main"] --> B["test: ruff + pytest"]
    A --> C["actionlint"]
    B --> D["Build image with the commit SHA"]
    C --> D
    D --> E{"Run image in CI: does /health report the SHA?"}
    E -- no --> Y["Run fails, nothing is pushed"]
    E -- yes --> F["Push image to GHCR"]
    F --> G["New revision at 0% traffic"]
    G --> H{"Healthy within 5 minutes?"}
    H -- no --> X["Deactivate the new revision, run fails"]
    H -- yes --> I{"Smoke test through the revision URL"}
    I -- fail --> X
    I -- pass --> J["Move 100% of traffic to the new revision"]
```

On a pull request, only the checks run: ruff, pytest and actionlint. Nothing is built or deployed.

On a merge to `main`:

1. **Checks:** ruff, pytest and actionlint. The build waits for all of them.
2. **Build:** the image is built with the commit SHA baked in. CI runs the container and checks that `/health` reports that SHA. Only then is the image pushed to GHCR, with an artifact attestation.
3. **Deploy at 0%:** the pipeline logs in to Azure with OIDC and creates a new revision called `r<short sha>-<run attempt>`. Traffic is pinned to the current revision by name, so the new one gets none.
4. **Wait:** the new revision must be `Healthy` within about 5 minutes.
5. **Smoke test:** through the revision's own URL, `/health` must report the commit SHA, and `/departures` must return 200.
6. **Promote or stop:** if everything passes, the new revision gets 100% of the traffic. If anything fails, the new revision is deactivated, traffic stays where it was, and the run goes red.

### Evidence

- **Good release:** [pipeline run](https://github.com/jmmn96/next-departure-api/actions/runs/47632677463). The gate passed and traffic moved to the new revision. See [docs/successful-release](docs/successful-release/).
- **Bad release:** [pipeline run](https://github.com/jmmn96/next-departure-api/actions/runs/47633340177). A typo in the TfL URL passed every test, because the tests use a fake TfL client. The gate caught it: `/departures` returned 502, the new revision was deactivated, and users stayed on the previous release. See [docs/demo-broken-release](docs/demo-broken-release/).

### Which stage catches what

| Problem | Caught by | Users affected |
|---|---|---|
| Broken workflow file | actionlint | No: nothing is built |
| Lint or format error | ruff | No: nothing is built |
| Logic bug covered by a test | pytest | No: nothing is built |
| Image doesn't start | image smoke test in CI | No: nothing is pushed |
| Revision runs the wrong code | gate: SHA check | No: 0% traffic |
| Integration bug with the real TfL API | gate: `/departures` check | No: 0% traffic ([demo](docs/demo-broken-release/)) |

## Design decisions

### Releases

- **Pre-traffic gate, not rollback:** a new revision starts at 0% and only gets traffic after it passes the gate. A bad release never serves a user, so there is nothing to roll back.
- **Terraform owns the platform; the pipeline owns releases:** Terraform manages the environment, the app, ingress and identity, and ignores the image and traffic weights. So a `terraform apply` never changes or undoes a release.
- **What the gate checks:** the revision is healthy; `/health` reports the commit SHA, which proves the test reached the new code and not an older revision; `/departures` returns 200, which proves the key, the stop config and the TfL call work together. Trade-off: while TfL is down, releases are blocked. That is accepted: it's safer than releasing code that couldn't be tested.
- **`/health` doesn't call TfL:** health means the app is up. If it depended on TfL, a TfL outage would make every replica unhealthy.
- **The commit SHA is baked into the image:** a Docker build arg becomes `IMAGE_SHA`, and `/health` returns it. A missing or empty value is `null`, never a placeholder string.
- **Revision names are `r<short sha>-<run attempt>`:** each revision maps back to a commit, and a re-run of the same commit gets a new name. The `r` prefix is there because a short SHA can start with a digit.
- **Traffic is pinned to named revisions:** with "latest revision" traffic, every new revision would take traffic straight away.
- **Multiple revision mode:** a revision can only exist at 0% traffic in this mode.
- **The previous revision stays active:** rolling back is one command, with no build. Up to 5 inactive revisions are kept, so a failed revision can still be inspected.
- **The image is smoke-tested before it's pushed:** CI runs the container with a dummy key and checks `/health`. An image that doesn't start never reaches the registry.
- **Deploys only from `main`:** pull requests run the checks but never deploy. The Azure login only trusts the `main` branch.
- **Concurrency:** a new push to a pull request cancels the older run. Runs on `main` queue, so a deploy is never cancelled halfway through.
- **Retries for cold starts:** the app scales to zero, so the first request to a new revision can be slow. The smoke test retries `/health` before it fails.
- **Workflow files are linted:** actionlint (with shellcheck) runs in CI, pinned to an exact version, and the build waits for it. There is no path filter: the check takes seconds, and a path filter breaks required checks. A pre-commit hook runs it locally too, but CI is the guarantee, because a hook can be skipped.

### Infrastructure

- **Terraform instead of Bicep:** more common in job ads, and not tied to Azure.
- **State in an Azure Storage account:** created once with the Azure CLI, because a backend can't create its own storage.
- **Container Apps on the Consumption plan:** no cluster to run, and it scales to zero, so it costs almost nothing when idle. Trade-off: cold starts.
- **Non-secret config as plain env vars:** the stop IDs and the timeout are set in Terraform. Only the TfL key is a secret.
- **Drift is fixed in code:** Azure added a default Consumption workload profile to the environment. Terraform now declares it, so `terraform plan` stays clean.
- **Resource providers are registered in the provider block:** azurerm 5.0 doesn't register them by default.
- **Provider versions are pinned, and the lock file is committed:** every machine, CI included, gets the same provider builds.
- **GHCR instead of ACR:** no fixed monthly registry cost. The package is public, so the app needs no registry credentials. Nothing secret is in the image.
- **Key Vault is set up for an easy teardown:** soft delete is 7 days, purge protection is off, and a destroy purges the vault. Production would keep purge protection on.

### Security and identity

- **OIDC from GitHub to Azure:** no long-lived client secret stored in GitHub. The federated credential trusts only the `main` branch of this repo.
- **Two user-assigned identities:** one for deploys, one for the app at runtime. A user-assigned identity exists before the app, so it can get its Key Vault role first. A system-assigned identity would only exist after the app, and the app needs the secret to start.
- **Least privilege for the pipeline:** the deploy identity is Contributor on the container app only. It has no Key Vault role.
- **The TfL key lives in Key Vault:** the app reads it at runtime through a Key Vault reference, with its own identity. That identity has Key Vault Secrets User on this one secret only, not on the whole vault. The key is never in the repo, CI, the image or Terraform state. `infra/bootstrap.sh` stores it once, from an environment variable on the operator's machine.
- **Versionless secret reference:** after a key rotation, new replicas pick up the new value. Running replicas keep the old one until they restart.
- **Key Vault public network access is on:** Container Apps on the Consumption plan without a VNet can't use a private endpoint, so access is limited by RBAC. In production, the environment would be in a VNet, and the vault would have a private endpoint.
- **Container hardening:** slim Debian base, a non-root user, and a `.dockerignore` allowlist, so `.env` can never be copied into the image. The exec-form `CMD` makes the app PID 1, so it receives SIGTERM and shuts down cleanly.
- **Tests need no secrets:** the TfL client is injected as a dependency, and tests use a fake one. CI never has the TfL key. The key only exists at runtime.

### Application

- **FastAPI with async httpx:** the tube and Overground calls run at the same time.
- **One mode failing doesn't fail the request:** the other mode's departures are returned, with a warning. Only when every mode fails does the API return 502.
- **No trains is not an error:** an empty list, for example late at night, is a valid answer. It is kept separate from "TfL failed".
- **One bad train is skipped and logged:** if every train in a response is invalid, that mode counts as failed.
- **Bugs aren't hidden as TfL errors:** TfL problems raise `TfLError`. Any other exception is re-raised and returns 500, not 502.
- **The API has its own field names:** Pydantic aliases map TfL's names (`lineName`, `timeToStation`) to the API's (`line`, `seconds_to_arrival`), so the API's shape doesn't depend on TfL's.
- **Seconds to arrival, not arrival time:** results and tests don't depend on the clock.
- **Dependency injection:** settings, the TfL client and the stop mapping come from FastAPI dependencies, so tests can swap in a fake client without patching.
- **Stops are mapped from setting names:** each `<mode>_station_id` setting becomes the stop for that mode. Trade-off: a naming convention instead of an explicit mapping.
- **Input is validated at the edge:** `mode` must be `tube` or `overground`, and `within_minutes` must be from 1 to 60. Bad input gets a 422 before any route code runs.
- **Settings are read once per process:** `get_settings` is cached. `TIMEOUT` is the time limit for each TfL call, in seconds.

## Known limitations and next steps

- **The gate is a smoke test:** a bug that only shows under real traffic can still get through. Next step: canary traffic with an error-rate check.
- **Rollback after a promotion is manual:** one command (see below), but nothing triggers it automatically.
- **Terraform can create revisions that skip the gate:** a change to the app template creates a new revision. It gets 0% traffic, but nothing tests it.
- **Old revisions are deactivated by hand.**
- **No caching:** under load, TfL's rate limit would be hit first. Next step: cache responses for 20 to 30 seconds, since arrivals barely change in that time.
- **Little observability:** container logs in Log Analytics only. No metrics, alerts or tracing.
- **Thin test coverage:** the tests cover sorting and `/health`. The partial-failure and 502 paths are only exercised by the gate in Azure.
- **Actions are pinned to major versions,** not commit SHAs.
- **The deploy identity uses the built-in Contributor role:** a custom role with only revision and traffic permissions would be tighter.
- **One region.**

## API

- `GET /health` returns `{"status": "ok", "image_sha": "<commit sha>"}`. `image_sha` is `null` when the image was built without it.
- `GET /departures` returns the next departures, sorted by seconds to arrival, plus any warnings.
  - `mode` (optional): `tube` or `overground`. Default: both.
  - `within_minutes` (optional): 1 to 60. Default: 15.
  - Returns 502 when every requested mode failed.
- `GET /docs` shows the OpenAPI page that FastAPI generates.

Example:

```json
{
  "departures": [
    {
      "line": "Victoria",
      "destination": "Brixton Underground Station",
      "seconds_to_arrival": 18,
      "mode": "tube",
      "platform": "Southbound - Platform 2"
    }
  ],
  "warnings": []
}
```

## Run locally

You need [uv](https://docs.astral.sh/uv/) and a TfL app key, which is free from the [TfL API portal](https://api-portal.tfl.gov.uk/).

```bash
cat > .env <<'EOF'
TFL_APP_KEY=<your key>
TUBE_STATION_ID=940GZZLUBLR
OVERGROUND_STATION_ID=910GBLCHSRD
TIMEOUT=10
EOF

uv sync
uv run fastapi dev
curl localhost:8000/departures
```

Checks and tests:

```bash
uv run ruff check
uv run ruff format --check
uv run pytest
actionlint
```

In Docker:

```bash
docker build --build-arg image_sha="$(git rev-parse HEAD)" -t nextdep:local .
docker run --rm -p 8000:8000 --env-file .env nextdep:local
curl localhost:8000/health
```

### Git hooks

After cloning, enable the git hooks once:

```bash
git config core.hooksPath .githooks
```

The pre-commit hook runs actionlint when a commit changes a workflow file.

## Deploy from scratch

1. Create the resource group, storage account and container for the Terraform state, with the names in `infra/backend.tf`.
2. Sign in: `az login` and `gh auth login`.
3. Initialise Terraform: `terraform -chdir=infra init`.
4. Run the bootstrap script:
   ```bash
   export TFL_APP_KEY=<your key>
   infra/bootstrap.sh
   ```
   It creates Key Vault and the role assignments first, stores the TfL key (and retries while the roles propagate), applies the rest, then sets the GitHub secrets and variables the workflow needs. Terraform creates the app with a placeholder image.
5. Merge to `main`. The first run pushes the image to GHCR. A new GHCR package is private, and the app has no registry credentials, so make the package public once, then re-run the deploy job.
6. Pin traffic to the current revision by name, once. After this, every new revision starts at 0%:
   ```bash
   az containerapp ingress traffic set -n ca-nextdep-uksouth -g rg-nextdep-uksouth \
     --revision-weight latest=0 <current-revision>=100
   ```

## Roll back

List the revisions, then send all traffic back to the previous one:

```bash
az containerapp revision list -n ca-nextdep-uksouth -g rg-nextdep-uksouth --all -o table
az containerapp ingress traffic set -n ca-nextdep-uksouth -g rg-nextdep-uksouth \
  --revision-weight <previous-revision>=100
```

The next merge to `main` deploys through the gate as normal.

## Repository layout

```
src/next_departures_api/
  main.py          routes and dependencies
  service.py       builds the board: concurrent calls, warnings, filtering, sorting
  tfl_client.py    calls TfL and validates each train
  models.py        Departure, Board, ModeName
  config.py        settings from environment variables
tests/             pytest, with a fake TfL client
infra/             Terraform and bootstrap.sh
.github/workflows/ci.yaml
.githooks/pre-commit
docs/              evidence from real pipeline runs
```
