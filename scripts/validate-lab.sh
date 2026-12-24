#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
for tool in docker kind kubectl; do command -v "$tool" >/dev/null || { echo "Missing $tool"; exit 1; }; done
docker info >/dev/null
cluster="runbook-${RANDOM}-$$"
namespace="runbook-lab"
existing="$(kind get clusters)"
if grep -Fxq "$cluster" <<< "$existing"; then
  echo 'Refusing to reuse an existing cluster' >&2
  exit 1
fi
workdir="$(mktemp -d)"
export KUBECONFIG="$workdir/kubeconfig"
context="kind-$cluster"
kub() { kubectl --context "$context" "$@"; }
cleanup() {
  status=$?
  trap - EXIT
  if (( status != 0 )); then
    kub -n "$namespace" get pods,svc,endpointslices -o wide || true
    kub -n "$namespace" get events --sort-by=.metadata.creationTimestamp || true
  fi
  if kind delete cluster --name "$cluster" && remaining="$(kind get clusters)" && ! grep -Fxq "$cluster" <<< "$remaining"; then
    echo 'PASS: disposable cluster removed'
  else
    echo "FAIL: unable to verify cleanup of disposable cluster $cluster" >&2
    status=1
  fi
  rm -rf -- "$workdir"
  exit "$status"
}
trap cleanup EXIT
kind create cluster --name "$cluster" --image 'kindest/node:v1.37.0@sha256:a1ed56cfb0e7b93589bdf97c8cd566405a265939e3620fc4f5de89adff580ae5' --wait 180s
test "$(kubectl config current-context)" = "$context"
kub wait --for=condition=Ready nodes --all --timeout=120s
echo 'PASS: disposable cluster and explicitly scoped context'
kub create namespace "$namespace"
kub -n kube-system rollout status deployment/coredns --timeout=180s
kub -n "$namespace" apply -f lab/manifest.yml
kub -n "$namespace" rollout status deployment/echo --timeout=180s
echo 'PASS: deployment available'
kub -n "$namespace" wait --for=condition=Ready pod/diagnostics --timeout=180s
pod="$(kub -n "$namespace" get pod -l app=runbook-echo -o jsonpath='{.items[0].metadata.name}')"
test -n "$pod"
for i in {1..30}; do
  ready="$(kub -n "$namespace" get endpointslices -l kubernetes.io/service-name=echo -o jsonpath='{.items[*].endpoints[?(@.conditions.ready==true)].targetRef.name}')"
  [[ "$ready" == "$pod" ]] && break
  sleep 2
done
test "$ready" = "$pod"
echo 'PASS: ready Service endpoint'
kub -n "$namespace" exec diagnostics -- nslookup "echo.$namespace.svc.cluster.local"
echo 'PASS: in-cluster DNS lookup'
response="$(kub -n "$namespace" exec diagnostics -- wget -qO- -T 10 "http://echo.$namespace.svc.cluster.local:8080/")"
test "$response" = "$pod"
echo 'PASS: in-cluster HTTP response'
kub -n "$namespace" logs "$pod" -c echo --tail=10
echo 'PASS: Pod logs accessible'
