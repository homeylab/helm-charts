#!/usr/bin/env bash
# Create, delete and use the local k3d test cluster, and never any other cluster.
# Usage: scripts/local/cluster.sh create | delete | run <command...>
#
# `run` replaces the caller's cluster settings before it runs the command. This can't be done with
# `env:` in Taskfile.yml: a variable already set in the shell wins over it, so an exported
# KUBECONFIG would still be used. https://taskfile.dev/docs/guide/environment
set -euo pipefail

unset CDPATH # it can make `cd` print, which would end up in root
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
name=homeylab-helm-charts # same as in k3d.yaml
state="$root/.local/k3d"

# k3d needs this too: `k3d cluster delete` rewrites the file KUBECONFIG points to.
export KUBECONFIG="$state/kubeconfig"
# kubectl and helm otherwise cache what they learn about the cluster in ~/.kube.
export KUBECACHEDIR="$state/cache"
# A personal kuberc file can change kubectl's default flags.
export KUBERC=off
# Helm reads the cluster address, context and token from these as well, and both tools fall back to
# KUBERNETES_MASTER.
unset "${!HELM_KUBE@}" KUBERNETES_MASTER

# Read the kubeconfig from k3d each time, so it can't be stale or belong to another cluster, and so
# every checkout can use the one cluster.
write_kubeconfig() {
  if ! k3d cluster get "$name" >/dev/null 2>&1; then
    echo "ERROR: no local cluster, or Docker isn't running. Create it with: task cluster-create" >&2
    exit 1
  fi
  mkdir -p "$state"
  # A unique temporary file and a rename, so runs at the same time never read a partial one.
  local tmp
  tmp="$(mktemp "$state/kubeconfig.XXXXXX")"
  k3d kubeconfig get "$name" >"$tmp"
  mv -f "$tmp" "$KUBECONFIG"
}

case "${1:-}" in
  create)
    k3d cluster create --config "$root/scripts/local/k3d.yaml"
    write_kubeconfig
    # k3s installs traefik after the cluster is up, and ingress doesn't work until then.
    echo "Waiting for the ingress controller..."
    kubectl -n kube-system wait --for=create deployment/traefik --timeout=180s
    kubectl -n kube-system rollout status deployment/traefik --timeout=180s
    echo "Ready. To use kubectl or helm on it directly:"
    echo "  export KUBECONFIG='$KUBECONFIG'"
    ;;
  delete)
    k3d cluster delete "$name"
    rm -rf "$state"
    ;;
  run)
    shift
    write_kubeconfig
    exec "$@"
    ;;
  *)
    echo "usage: cluster.sh create | delete | run <command...>" >&2
    exit 2
    ;;
esac
