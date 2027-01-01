# helm-charts

Independent Helm charts in `charts/<chart>/`, most of them wrapping one upstream app or Prometheus exporter. Merging to `main` publishes changed charts to GitHub Pages and to an OCI registry. `bookstack` and `exportarr` also install other charts as subcharts.

## Commands

Tasks are in `Taskfile.yml` ([go-task](https://taskfile.dev)); run `task --list` for all of them.

- **Tools:** `mise.toml` pins the versions CI uses. Setup is in `CONTRIBUTING.md`.
- **Full check:** `task verify APP=<chart>` for each chart you changed, then `task docs` and `task check-links` for the whole repo. Run them before pushing, and commit any README that `task docs` changes. CI also runs yamllint, a `Chart.yaml` schema check, a version bump check and a real install.
- **Subcharts:** in a fresh clone or worktree, run `task update-dep APP=<chart>` first for `bookstack` and `exportarr`, or `task verify` fails on missing dependencies.
- **Install test:** run `task cluster-create`, then `task test APP=<chart>`, then `task cluster-delete`. Every checkout shares this k3d cluster, so if it already exists, ask before using or deleting it.

`task test`, `deploy`, `dryrun` and `clean` can only reach that local cluster. Plain `kubectl` and `helm` commands use the current context, which may be a real cluster, so run them as `bash scripts/local/cluster.sh run kubectl ...`.

**Don't run `task deploy` or `task clean` unless the user asks.** They use the user's own values and release. `task dryrun` prints credentials from `.local/values/`, so don't run it either, and don't pass those files to `task template`.

## Changing a chart

- Bump `version` in `Chart.yaml`, or nothing is released.
- Edit `README.md.gotmpl` and the `# --` comments in `values.yaml`, then run `task docs`. Don't edit the generated `README.md`. Only `nut-exporter` has a hand-written one.
- Read the Gotchas in `CONTRIBUTING.md` before adding a value, a CI scenario or a subchart version. Some mistakes there still pass the checks.

## Commits and pull requests

Read `CONTRIBUTING.md` before committing or opening a pull request.
