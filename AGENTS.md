# helm-charts

Independent Helm charts in `charts/<chart>/`, most of them wrapping one upstream app or Prometheus exporter. Merging to `main` publishes changed charts to GitHub Pages and to an OCI registry. `bookstack` and `exportarr` also install other charts as subcharts.

## Commands

Tasks are in `Taskfile.yml` ([go-task](https://taskfile.dev)); run `task --list` for all of them.

- **Tools:** `mise.toml` pins the versions CI uses. Setup is in `CONTRIBUTING.md`.
- **Full check:** `task verify APP=<chart>` for each chart you changed, then `task docs-drift` and `task check-links` for the whole repo. Run them before pushing. CI also runs yamllint, a `Chart.yaml` schema check, a version bump check and a real install.
- **Subcharts:** in a fresh clone or worktree, run `task update-dep APP=<chart>` first for `bookstack` and `exportarr`, or `task verify` fails on missing dependencies.
- **Install test:** `task test APP=<chart>` installs to the current `kubectl` context. Create a kind cluster with its own kubeconfig first, as shown in `CONTRIBUTING.md`, and delete it afterwards.

**Don't run `task deploy-local` or `task clean-local` unless the user asks.** They act on the current `kubectl` context, which may be a real cluster. `task dryrun-local` and `task local-template` print credentials from `.local/values/`, so don't run those either.

## Changing a chart

- Bump `version` in `Chart.yaml`, or nothing is released.
- Edit `README.md.gotmpl` and the `# --` comments in `values.yaml`, then run `task docs APP=<chart>`. Don't edit the generated `README.md`. Only `nut-exporter` has a hand-written one.
- Read the Gotchas in `CONTRIBUTING.md` before adding a value, a CI scenario or a subchart version. Some mistakes there still pass the checks.

## Commits and pull requests

Read `CONTRIBUTING.md` before committing or opening a pull request.
