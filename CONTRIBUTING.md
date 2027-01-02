# Contributing

A monorepo of independent Helm charts under `charts/<chart>/`, each wrapping one upstream app or Prometheus exporter. This guide covers the toolchain, the layout of a chart, and the path from edit to release.

## Table of Contents

- [Prerequisites](#prerequisites)
- [Tasks](#tasks)
- [Anatomy of a chart](#anatomy-of-a-chart)
- [Testing layers](#testing-layers)
- [Contribution workflow](#contribution-workflow)
- [Commit and PR conventions](#commit-and-pr-conventions)
- [Using AI tools](#using-ai-tools)
- [Continuous integration](#continuous-integration)
- [Versioning and release](#versioning-and-release)
- [Gotchas](#gotchas)

## Prerequisites

[`mise.toml`](mise.toml) pins the version of every tool below, and CI installs from it. The easiest setup is [mise](https://mise.jdx.dev/getting-started.html), which installs the same versions:

```bash
mise trust                # allow this repo's mise.toml
mise install --locked     # install the tools and check them against mise.lock
mise run helm-unittest    # install the helm-unittest plugin, replacing any other version
```

You don't need every tool. These are enough for the [checks to run before a pull request](#contribution-workflow), along with Python 3 for `task check-links`:

```bash
mise install --locked helm task kubeconform helm-docs github:lycheeverse/lychee
MISE_TASK_RUN_AUTO_INSTALL=false mise run helm-unittest    # otherwise mise installs the rest first
```

yamllint, yamale and pipx are only there for `ct lint`.

Using mise is optional. You can install the tools yourself, but other versions can give different results from CI.

| Tool | Purpose | Without mise |
| --- | --- | --- |
| [Helm](https://helm.sh/docs/intro/install/) 4 | render/lint/package charts | |
| [go-task](https://taskfile.dev/installation/) | task runner (all commands below) | |
| [helm-unittest](https://github.com/helm-unittest/helm-unittest) | template unit tests | use the `helm plugin install` command in `mise.toml`, with the version from there; Helm 4 can't verify a plugin installed from git |
| [helm-docs](https://github.com/norwoodj/helm-docs) | generate `README.md` from templates | use a [release binary](https://github.com/norwoodj/helm-docs/releases); `go install` builds render version-dependent template helpers differently |
| [kubeconform](https://github.com/yannh/kubeconform) | validate rendered manifests | |
| [lychee](https://github.com/lycheeverse/lychee) | resolve markdown links and anchors | use a [release binary](https://github.com/lycheeverse/lychee/releases); take the `musl` build if your glibc is older than 2.38 |
| [chart-testing](https://github.com/helm/chart-testing) (`ct`) | lint charts and install them on a real cluster | `ct lint` also needs `yamllint` and `yamale` |
| [k3d](https://k3d.io/) + `kubectl` | the local cluster that `test`, `deploy`, `dryrun` and `clean` use | also needs Docker |
| [kind](https://kind.sigs.k8s.io/) | the cluster CI installs charts on | not needed locally |
| [actionlint](https://github.com/rhysd/actionlint) (+ [shellcheck](https://www.shellcheck.net/)) | lint the GitHub Actions workflows and shell scripts | |

To change a version, edit `mise.toml`, run `mise lock` and commit both files. Renovate does the same for new releases. It puts them in one pull request, except kubectl, Python and lychee.

kubectl must stay [within one minor version](https://kubernetes.io/releases/version-skew-policy/#kubectl) of both the local k3d cluster and CI's kind cluster. Its minor updates wait on the [dependency dashboard](https://github.com/homeylab/helm-charts/issues/98) until a maintainer approves them. Python's minor updates wait there too, because a new one can break yamllint and yamale.

Every task takes the target chart as `APP=<chart>`, e.g. `task verify APP=bookstack`. Run `task --list` to see all targets.

## Tasks

[`Taskfile.yml`](Taskfile.yml) wraps every tool above behind one `APP=`-scoped interface, so you never memorize raw flags.

### Validate — cluster-free, run before every commit

| Task | Runs |
| --- | --- |
| `task lint APP=<chart>` | `helm lint` |
| `task kubeconform APP=<chart>` | `scripts/ci/kubeconform.sh` — rendered manifests against k8s + CRD schemas (k8s `1.37.0`, override with `K8S_VERSION=`) |
| `task unittest APP=<chart>` | `helm unittest --strict`, which fails on a misspelled field in a test |
| **`task verify APP=<chart>`** | **`lint` + `kubeconform` + `unittest`** — run before every commit. CI [checks more](#continuous-integration). |
| `task template APP=<chart>` | `helm template … --debug` with the chart's defaults; add `VALUES=<file>` to use your own values |
| `task docs` | regenerate every `README.md` via helm-docs — repo-wide, no `APP=`; `.helmdocsignore` protects hand-written ones |
| `task check-links` | markdown anchors and cross-file links — repo-wide, no `APP=` |
| `task actionlint` | `actionlint` over `.github/workflows/` and `shellcheck` over `scripts/` — repo-wide, no `APP=` |

`bookstack` and `exportarr` have subcharts, which are gitignored. Run `task update-dep APP=<chart>` once in a fresh clone or worktree, or `task verify` fails on missing dependencies.

### Local cluster

| Task | Runs |
| --- | --- |
| `task cluster-create` | create the local k3d cluster, no `APP=` |
| `task cluster-delete` | delete it, with its network, volume and this checkout's kubeconfig, no `APP=` |
| `task test APP=<chart>` | `ct install` against `ci/*-values.yaml`, then an upgrade from `main`'s version |
| `task dryrun APP=<chart>` | `helm upgrade --install --dry-run=client` with local values |
| `task deploy APP=<chart>` | install/upgrade with local values into namespace `local-<chart>` |
| `task clean APP=<chart>` | delete the local release and its namespace |

These tasks only ever use the local cluster, even if your shell points at another one. [`scripts/local/cluster.sh`](scripts/local/cluster.sh) makes sure of that, so a new task that talks to a cluster must go through it too. `deploy` and `dryrun` read your credentialed, gitignored `.local/values/<chart>.yaml`.

Docker must be running:

```bash
task cluster-create
task test APP=<chart>
task cluster-delete      # also deletes everything installed on it
```

The cluster's settings are in [`scripts/local/k3d.yaml`](scripts/local/k3d.yaml). All checkouts and worktrees on a computer share the one cluster, so check that nothing else is using it before you delete it. Your own `kubectl` and `helm` commands still use your current context. To point them at the local cluster, run this in a separate terminal, in a checkout where you have run one of these tasks since the cluster was created:

```bash
export KUBECONFIG="$PWD/.local/k3d/kubeconfig"
```

#### Open a chart in a browser

The cluster includes the traefik ingress controller, on port 18081 of your computer only. Use a host that ends in `.localhost`, which Chrome, Edge and Firefox send to your own computer without any DNS setup. If your browser can't find it, as in some versions of Safari, add `127.0.0.1 wiki.localhost` to `/etc/hosts`. For example, in `.local/values/bookstack.yaml`:

```yaml
config:
  appUrl: http://wiki.localhost:18081    # must include the port
ingress:
  enabled: true
  className: traefik
  hosts:
    - host: wiki.localhost
      paths:
        - path: /
          pathType: Prefix
mariadb:
  auth:
    rootPassword: local-root
    password: local-pass
```

Run `task update-dep APP=bookstack` and `task deploy APP=bookstack`, wait a minute or two for it to start, then open <http://wiki.localhost:18081>. On WSL, a browser on Windows works too.

Heavy charts (`bookstack`, `v-rising`) need a few minutes to reach Ready. `ct.yaml` sets a 600s Helm timeout for local runs and CI.

### Package / release — mostly CI, available locally

| Task | Runs |
| --- | --- |
| `task update-dep APP=<chart>` | `helm dependency update` |
| `task pkg APP=<chart>` / `pkg-with-dep APP=<chart>` | `helm package` (with `-u` to bundle deps) |
| `task oci-push FILE=<chart>.tgz` | `helm push` to the OCI registry |

## Anatomy of a chart

```
charts/<chart>/
├── Chart.yaml              # version = CHART version (SemVer, gates releases);
│                           # appVersion = upstream image tag. A `# renovate:` comment
│                           # above appVersion binds it to a Docker datasource.
├── values.yaml             # defaults; the `# --` comments become the README value table
├── values.schema.json      # (optional) values validation
├── README.md.gotmpl        # helm-docs source → generated README.md (never edit README.md)
├── README.md               # GENERATED — do not hand-edit
├── docs/upgrade.md         # per-version upgrade notes; helmignored, README links it by URL
├── templates/
│   ├── *.yaml              # manifests
│   ├── _helpers.tpl        # named templates (labels, names, …)
│   ├── NOTES.txt           # post-install notes
│   └── tests/              # `helm test` connection probes (live-cluster smoke check,
│                           #  distinct from the unit tests below)
├── tests/*_test.yaml       # helm-unittest suites (+ tests/__snapshot__/)
└── ci/*-values.yaml        # one file per `ct install` scenario (must be self-contained)
```

Most charts wrap a single upstream image. The exceptions are the two umbrellas: `bookstack` (`mariadb` + `bookstack-file-exporter`) and `exportarr` (`qbittorrent-exporter` + `tdarr-exporter`).

## Testing layers

Four independent layers, cheapest first. Lower layers for logic, upper layers to prove it runs.

| Layer | Tool / command | Cluster? | What it proves |
| --- | --- | --- | --- |
| **Unit** | `task unittest APP=<chart>` (`tests/*_test.yaml`) | No | Templates render the right output for given values — Secret keys, env wiring, conditionals, which manifests appear. Best place for `existingSecret` and edge-case paths. |
| **Static** | `task lint` + `task kubeconform APP=<chart>` | No | Chart is well-formed and rendered manifests are schema-valid, CRD kinds included. Catches what unittest can't: wrong field names and wrong types. |
| **Integration** | `task test APP=<chart>` (`ct install`) | Yes (local k3d; kind in CI) | Chart installs, upgrades from `main`'s version and becomes Ready for each `ci/*-values.yaml` scenario, and runs the `helm test` hooks at the end. |
| **Live behavior** | `task deploy APP=<chart>` → inspect → `task clean` | Yes (local k3d) | Real backend connectivity, env-var semantics, probes under load — using your credentialed local values. |

**`task verify`** bundles the two cluster-free layers and is the pre-commit gate.

### `helm test` (connection probes)

Most charts ship `templates/tests/test-connection.yaml` — a Pod annotated `helm.sh/hook: test` that curls the service and expects a 200. It runs against a live release, so `ct install` exercises it automatically; you rarely invoke `helm test <release> -n <namespace>` by hand outside a `deploy` debug session. (`bookstack-file-exporter` and `v-rising` ship no probe — neither serves HTTP.)

**Exception: probes that can't pass without a live backend.** Some exporters serve an error until they can scrape upstream, so the probe can never go green in an empty `ct install` namespace. Those charts gate the hook behind `tests.enabled` (default `true`) and set it `false` in `ci/*-values.yaml`, leaving `ct install` to verify readiness only. `qbittorrent-exporter` is the current case: it serves 503 on `/metrics` until it reaches a live qBittorrent, and redirects other paths there. Prefer a backend-independent probe where upstream offers one (`tdarr-exporter` keeps its probe because `/healthz` is independent of `config.url`); reach for the gate only when it doesn't.

## Contribution workflow

1. **Branch** off `main`, with an issue/ticket number if there is one.
2. **Change** `charts/<chart>/`; update the `# --` comments if you touched `values.yaml`.
3. **Regenerate docs** if `values.yaml`, `Chart.yaml` or `README.md.gotmpl` changed: `task docs`.
4. **Bump the chart `version`** in `Chart.yaml` — without it the release is silently skipped.
5. **Run the checks**: `task verify APP=<chart>`, then `task check-links`.
6. **Optionally** `task test APP=<chart>` and/or `task deploy APP=<chart>` on the [local cluster](#local-cluster) for behavior the static gate can't prove. Run `task cluster-delete` after.
7. **Open a PR** against `main`. CI blocks merge until it passes.

## Commit and PR conventions

- **Commits** follow [Conventional Commits](https://www.conventionalcommits.org/): `feat` (MINOR), `fix` (PATCH), plus `refactor`, `chore`, `ci`, `docs`, `test`. Append `!` for breaking changes (`feat(pihole-exporter)!: …`). Scope to a single chart where possible.
- **PR descriptions** state what changed (facts), why, and a test plan — the `task verify` result, any live-test output. Call out breaking changes explicitly.

## Using AI tools

AI-assisted contributions are welcome, but human review is still required. Please read, understand and test your changes before opening a pull request, and be ready to explain them. A maintainer reviews every pull request before it is merged.

Guidance for coding agents is in `AGENTS.md`.

## Continuous integration

Three workflows run on a PR to `main`.

**[`ci.yml`](.github/workflows/ci.yml)** — `ct` over each chart changed vs `main`, so the gate scales with your diff. [`.github/ct/ct.yaml`](.github/ct/ct.yaml) is the source of truth. `task verify` covers only part of it: `helm lint`, `helm unittest` and `kubeconform`.

1. **`ct lint`** — `helm lint` + yamllint + yamale schema + **`--check-version-increment`**, which fails unless `Chart.yaml` `version` exceeds `main`'s.
2. **`helm unittest` + `kubeconform`** via `additional-commands`.
3. **`ct install`** on kind, waiting for Ready (`nut-exporter` excluded, deprecated) — catches what render checks miss: probes, image pull, PVC provisioning. It then upgrades from `main`'s version, unless the major version changed, which catches changes to immutable fields.

If no chart changed but `ci.yml`, `.github/ct/**`, `mise.toml` or `mise.lock` did, all three run on `tdarr-exporter` without the version check, so a tool update gets a real test.

Its **`Lint and unit-test changed charts`** check is required by the repository's rulesets.

**[`ci-tooling.yml`](.github/workflows/ci-tooling.yml)** — `helm unittest` + `scripts/ci/kubeconform.sh` against **every** chart, plus the README check (it runs the same command as `task docs` and fails if a README changes) and the link checks (`task check-links`); no `ct`, no kind, a handful of seconds. It exists because `ct` only looks under `chart-dirs: [charts]`: a PR that edits only `scripts/ci/**` changes no chart, so every step above skips. The same blind spot covers the helmignored chart-side inputs `charts/*/ci/kubeconform-overlay.yaml` and `charts/*/tests/**`.

**[`actionlint.yml`](.github/workflows/actionlint.yml)** — type-checks the workflows, so a typo'd `uses:`, undefined context property or bad `if:` fails here instead of during a release. Mirrored by `task actionlint`; install `shellcheck` alongside actionlint, since it is picked up automatically to lint `run:` blocks. The same job runs `shellcheck` on `scripts/`.

### Why every PR runs all three

All three are required contexts on `main` — `Lint and unit-test changed charts`, `Validate the static tier against every chart`, `Lint workflow files` — and none carries a `paths:` filter, deliberately. A path-filtered check never reports on PRs that miss the filter, so the rulesets would wait on it forever. The cost of that is a docs-only PR running the lot: `ci.yml` finds no changed chart or CI setup, skips its lint/install steps and reports green in under a minute, while the other two do their (cheap, cluster-free) work in full.

One consequence to know about: **retargeting a PR's base branch does not start a run.** A stacked PR whose base is auto-retargeted to `main` when the parent merges reports no checks at all, and stays unmergeable until you push to it — rebase onto `main` and force-push.

### What counts as "changed" (`use-helmignore`)

`ct.yaml` sets `use-helmignore: true` and every `.helmignore` excludes `/ci/` and `/tests/` — test scaffolding that runs from the repo and is never shipped to consumers. Two consequences:

- **A test-only edit is not a chart change.** Touch only `ci/*-values.yaml` or `tests/*_test.yaml` and the chart drops out of `ct list-changed`: no version bump demanded, no release for scaffolding consumers never receive.
- **That edit gets no `ct` run.** `tests/**` and `ci/kubeconform-overlay.yaml` still get `helm unittest` + `kubeconform` fleet-wide via `ci-tooling.yml`. `ci/*-values.yaml` is in no filter and no cluster-free job, so a broken `ct install` scenario sits unnoticed — run `task test APP=<chart>` locally.

Both patterns are anchored (`/tests/`, not `tests/`) on purpose: unanchored, `tests/` also matches `templates/tests/` and would strip the `helm test` hooks out of the published package.

## Versioning and release

- **`appVersion`** — the upstream image tag (e.g. `v1.7.0`), not SemVer-bound. A `# renovate: datasource=docker depName=<image>` comment above it lets Renovate track upstream.
- **`version`** — the chart SemVer. This is what gates a release.

Pipeline:

1. **Renovate** bumps `appVersion` on an upstream release, then the chart `version` (upstream patch → chart patch; minor/major → chart minor), scoped so only the changed chart bumps. The `helm-values` manager is disabled — image versions live in `appVersion`, never `values.yaml`. The one exception is the `mariadb` image in `bookstack`, which replaces the subchart's default to stay on a long-term MariaDB release. Its minor and major updates wait on the [dependency dashboard](https://github.com/homeylab/helm-charts/issues/98). Updates wait three days after a release, except our own images and charts, and images on ghcr.io, which gives no release dates. Renovate doesn't rebuild a pull request just because `main` moved, only for conflicts or a newer release. If one is behind `main`, tick the rebase box in its description and wait for CI before merging, unless you [pushed to its branch](#upgrade-notes).
2. On **merge to `main`**, the `release` job in [`release.yml`](.github/workflows/release.yml):
   - **`chart-releaser`** publishes any chart whose `version` changed to the GitHub Pages repo (`CR_SKIP_EXISTING`), leaving the packaged `.tgz` (deps vendored) in `.cr-release-packages/`. It *packages* more than it publishes: the set is a file diff against `git describe --tags --abbrev=0 HEAD~`, which with per-chart tags can resolve to a tag from an older release.
   - a later step `helm push`es those packages to the `homeylabcharts` OCI registry on Docker Hub, **skipping any version already published there**. Pages is immutable by construction; the skip makes OCI match. Without it an unrelated edit republishes an unchanged chart under its existing tag with a new digest — `helm package` is not reproducible across checkouts (file mtimes land in the tarball).

**A templates-only change with an unchanged `version` ships nothing.** Always bump `version` when you want a release.

**If the OCI push fails after Pages published** (auth/network blip), **re-run that workflow run**. Same commit → same packaged set → the guard skips what landed and pushes only what didn't. Don't wait for the next merge: once its own tags move the diff base, a chart it doesn't touch is no longer packaged. Fallback if the run is gone: `task pkg-with-dep APP=<chart>` then `task oci-push FILE=<chart>-<version>.tgz`.

**A published version cannot be corrected in place** on either channel. Supersede it with a new patch version, or delete the tag from *both* (the GitHub Release and its asset, the `gh-pages` `index.yaml` entry, the Docker Hub tag) and let the next merge republish.

### Umbrella charts: release the subchart first

`release.yml` packages a parent by pulling its first-party subcharts *from OCI*, but pushes subcharts to OCI later in the same job. Bumping a subchart **and** the parent's dependency on it in one merge therefore fails — the parent can't find the unpublished version, and the **whole release aborts**, not just that chart.

**Rule:** ship the subchart bump in its own PR, then bump the parent's `dependencies[].version` in a follow-up. Renovate opens the follow-up, and bumps the parent's `version`, within about four hours of the subchart being published. To get it sooner, tick the last box on the [dependency dashboard](https://github.com/homeylab/helm-charts/issues/98) to run Renovate again. If Renovate still doesn't offer the new version, try again later, because it can reuse a saved version list for up to an hour. Add [upgrade notes](#upgrade-notes) if they're needed. `mariadb` is third-party and already published, so it needs no ordering.

### Upgrade notes

Add a note to the chart's `docs/upgrade.md` only if an update is breaking, or changes behavior in a way that could cause problems.

- **The app or a subchart changed:** write one to three sentences on what changed and who is affected, and link to its release notes.
- **The chart itself changed:** explain it in full.

If the upgrade is breaking or destructive, also add a row to the Breaking Changes table in `README.md.gotmpl` and run `task docs`.

If Renovate opened the pull request, push these changes to its branch before merging, because the README ships in the chart. Renovate then stops updating that pull request. If it falls behind `main`, use GitHub's **Update branch** button, not Renovate's rebase box, which discards your commit.

### Artifact Hub annotations

`artifacthub.io/*` in `Chart.yaml` is catalog metadata for [artifacthub.io](https://artifacthub.io), **ignored by Helm and the release pipeline**.

Don't add `artifacthub.io/changes`, or chart, app or subchart versions in a README. Our Renovate setup doesn't update them, so they would go stale. Put anything users must act on in the chart's `docs/upgrade.md`.

## Gotchas

- **`README.md` is generated — never hand-edit it.** Edit `README.md.gotmpl`, run `task docs`. Value-table rows come from the `# --` comments in `values.yaml`. CI regenerates and diffs, so a forgotten run fails the build.
- **Every link in a chart README must be absolute or an in-page anchor.** ArtifactHub renders only the packaged `README.md` and drops relative links silently - the text stays, the href does not, and a relative image renders as nothing. Cross-file links use the full `https://github.com/homeylab/helm-charts/blob/main/…` URL; `task check-links` enforces it, along with in-page anchors, which break the moment a heading moves to another file.
- **Chart `version` must bump or the release is silently skipped.**
- **After changing a subchart version in `Chart.yaml`, run `task update-dep APP=<chart>` before `task verify`.** Otherwise it tests the old copy in `charts/` and still passes.
- **Breaking-change table covers the current major only.** The README's `### Breaking Changes` table lists the upgrade into the current major plus breaking or destructive upgrades within it, one sentence and a link each, newest version first; the full notes live in `docs/upgrade.md`. Drop the older rows when a new major lands — the notes keep them.
- **`ci/*-values.yaml` must be self-contained.** `ct install` runs in a fresh namespace, so values referencing pre-existing cluster objects (`existingSecret`, an external PVC/secret) fail with `CreateContainerConfigError` — cover those paths with helm-unittest instead. Keep memory limits generous for JVM/heavy images or `ct install` OOMs before Ready.
- **Adding an off-by-default feature or a passthrough? Add it to the kubeconform overlay.** Anything behind an `enabled`/`create` flag — CRD kinds, but also `serviceAccount.create`, `ingress.enabled` — renders in no default pass. Give it a **real payload** (a `prometheusRule` with an empty `rules` list renders `spec: null` and fails) and **at least two entries** in every list and map (an empty passthrough takes the `{{- else }}` branch and never exercises the `toYaml | nindent` path, which is where indent bugs live).
- **Chart-specific overlay values go in `charts/<chart>/ci/kubeconform-overlay.yaml`**, layered on the fleet-wide file — use it when a key's *shape* differs (v-rising nests `persistence` under `steamServer`/`world`, exportarr nests everything under `exportarr:`). The name must not end in `-values.yaml` or `ct install` picks it up.
- **A green coverage guard is not full coverage.** `kubeconform.sh` fails when a chart declares a passthrough (default `{}`, `[]`, or bare) that neither overlay *populates* — `key: {}` doesn't count. It walks one level only, so nested passthroughs (`metrics.serviceMonitor.relabelings`, `exportarr.apps.<app>[].volumes`) and `""` defaults are on you.
- **`kubeconform` runs *without* `-ignore-missing-schemas`.** A missing schema is a hard failure. Schemas come from the network (kubeconform's default location plus the [datree CRDs-catalog](https://github.com/datreeio/CRDs-catalog)), so upstream breakage can red the gate with no local change. Cached under `.cache/` with no expiry — `rm -rf .cache/` if local disagrees with CI.
- **Clean up local resources** — `task clean APP=<chart>` removes the `local-<chart>` release and namespace, and `task cluster-delete` removes the whole cluster.
