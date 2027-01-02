# bookstack-file-exporter — upgrade notes

Every version's upgrade and migration notes for the `bookstack-file-exporter` chart, newest first. The [chart README](https://github.com/homeylab/helm-charts/blob/main/charts/bookstack-file-exporter/README.md)
flags the breaking ones in the **current** major; earlier majors are covered only here.

## From 1.2.X to 1.3.0
Exporter upgraded to `4.0.0`. No chart settings change, but image and attachment file names in the archive now start with their BookStack ID (breaking). Read the [v4.0.0 release notes](https://github.com/homeylab/bookstack-file-exporter/releases/tag/v4.0.0) if a script relies on the old paths, or if you export attachments, which has a security fix.

## From 1.2.0 to 1.2.1
**Only if `config.assets.export_images` is `true` and BookStack serves images from another host, such as S3 or a CDN.**

Earlier exporter versions sent the BookStack API token and any `config.http_config.additional_headers` to that host. After upgrading, replace the token and any secrets in those headers. See the [security advisory](https://github.com/homeylab/bookstack-file-exporter/security/advisories/GHSA-p7r2-cjmm-48m3).

## From 1.0.2 to 1.0.3
**Only if you set `persistence.existingClaim`.**

Earlier versions provisioned a redundant chart-managed PVC alongside your existing claim. `1.0.3` correctly stops rendering it, so `helm upgrade` **deletes that PVC** — and its PersistentVolume and any data on it, under the default `Delete` reclaim policy.

Nothing ever mounted that PVC, so this is normally the cleanup you want. It only costs you data if you once ran *without* `existingClaim`, accumulated exports on the chart-managed PVC, and later switched to `existingClaim`. In that case, back the data up before upgrading, or retain the volume:

```bash
kubectl patch pv <pv> -p '{"spec":{"persistentVolumeReclaimPolicy":"Retain"}}'
```

## From 0.X.X to 1.0.0
This version graduates the chart to `1.0.0`, bumps the image to the current upstream `v3.0.0` (a breaking config rewrite), and standardizes the chart's schema to match the other homeylab charts.

- **`appVersion` bumped `2.1.0` -> `3.0.0` (BREAKING).** Upstream rewrote its config schema in `v3.0.0`: unrecognized keys and explicit `null` values are now rejected at startup. This chart's `config.yml` rendering was rebuilt to match (see below); review the [upstream `v3.0.0` release notes](https://github.com/homeylab/bookstack-file-exporter/releases/tag/v3.0.0) for the full upstream changelog.
- **`config.minio` replaced by `config.object_storage` (BREAKING).** The old single `minio` object is gone; remote storage is now a list of S3/S3-compatible targets. Map old fields to a list entry: `host` -> `endpoint`, `region` -> `region`, `bucket` -> `bucket`, `path` -> `prefix`, `accessKey`/`secretKey` -> `access_key`/`secret_key` (or, preferably, `access_key_env`/`secret_key_env`), `keepLast` -> `keep_last`. See [Remote Storage](https://github.com/homeylab/helm-charts/blob/main/charts/bookstack-file-exporter/README.md#remote-storage).
- **`config:` keys are now snake_case, matching upstream `config.yml` 1:1 (BREAKING).** Previously camelCase chart keys (e.g. `credentials.tokenId`, `assets.modifyLinks`, `httpConfig.verifySSL`) are now their snake_case upstream equivalents (`credentials.token_id`, `assets.modify_links`, `http_config.verify_ssl`). This removes a translation layer that could silently mismap fields; every other `config` value is renamed the same way (camelCase -> snake_case, verbatim upstream names). Chart *scaffolding* outside `config:` (`image`, `persistence`, `securityContext`, etc.) is unchanged and stays camelCase.
- **API credentials moved out of `config` to top-level `auth` / `existingSecret` (BREAKING).** Previously `config.credentials.token_id` / `token_secret` were rendered into the `config.yml` `ConfigMap` **in cleartext** (and were then silently overridden by the `BOOKSTACK_TOKEN_*` env vars anyway). They now live in top-level `auth.tokenId` / `auth.tokenSecret`, which the chart puts in a managed `Secret` and injects as `BOOKSTACK_TOKEN_ID` / `BOOKSTACK_TOKEN_SECRET` env vars - the tokens never touch the ConfigMap. Migrate `config.credentials.token_id` -> `auth.tokenId` and `config.credentials.token_secret` -> `auth.tokenSecret`. (A raw `config.credentials:` block still passes through to `config.yml` verbatim if you insist, but the env vars override it, so this is discouraged.)
- **`existingSecret` is now an object and token-only (BREAKING).** It changed from a string (blind `envFrom` that dumped *every* key in the Secret into the pod env) to `existingSecret.name` + `existingSecret.tokenIdKey` / `tokenSecretKey`, referenced per-key via `secretKeyRef`. Replace `existingSecret: my-secret` with `existingSecret: {name: my-secret}`. If that Secret also carried **object-storage** keys, move those to a Secret injected via the new `extraEnvFrom` (see [Remote Storage](https://github.com/homeylab/helm-charts/blob/main/charts/bookstack-file-exporter/README.md#remote-storage)) - `existingSecret` no longer bulk-injects them.
- **Image schema standardized (BREAKING).** `image.repository` (previously the registry host) + `image.name` (previously the image path) are replaced by `image.registry` + `image.repository`. No image change - still `docker.io/homeylab/bookstack-file-exporter`.
- **Unset/optional config keys are now pruned instead of always emitted.** Empty credentials, an empty `object_storage` list, an unset `output_path`/`ca_bundle`, etc. are all omitted from the rendered `config.yml` rather than rendered as `""`. This is required for compatibility with the `v3.0.0` image (which rejects unknown/null keys) and should not change behavior for existing non-empty values.
- **`cron.timeZone` bug fixed.** The CronJob's `timeZone` field previously read a nonexistent values path and silently never rendered. If you had set `cron.timeZone`, it will now actually take effect - double check it's still the value you want.
- **New `config.existingConfigMap` escape hatch** for GitOps-managed config or upstream keys not yet modeled - see [Advanced Configuration](https://github.com/homeylab/helm-charts/blob/main/charts/bookstack-file-exporter/README.md#advanced-configuration).
- **Hardened `securityContext` defaults.** `podSecurityContext` now also sets `runAsUser`/`runAsGroup: 33333` and `runAsNonRoot: true` (previously only `fsGroup`); the container `securityContext` now sets `capabilities.drop: [ALL]` and `allowPrivilegeEscalation: false`. These match the image's non-root `exporter` user (UID/GID `33333`) and should be a no-op for the stock image.
