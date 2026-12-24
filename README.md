# Kubernetes troubleshooting with kubectl

A practical, read-only-first troubleshooting runbook and reproducible local lab for DevOps/SRE engineers. The lab tests Kubernetes scheduling, readiness, Services, EndpointSlices, DNS and in-cluster HTTP connectivity. It does not require AWS, a production cluster, or paid tooling.

## 1. Identify the context and scope

Before running a command, list the available contexts, choose the intended one, and confirm the namespace. Replace the placeholder values below with independently verified values. Do not paste kubeconfig, tokens, or secret values into tickets or logs.

```bash
kubectl config get-contexts
kubectl config current-context
CONTEXT='<verified-context>'
NAMESPACE='<verified-namespace>'
kubectl --context "$CONTEXT" get namespace "$NAMESPACE"
kubectl --context "$CONTEXT" auth can-i get pods -n "$NAMESPACE"
```

## 2. Narrow down the symptom

These commands query data only. They require the appropriate RBAC permissions. Some logs and descriptions could contain sensitive values; redact before sharing.

| Symptom | Where to look |
| --- | --- |
| Pending Pod | Events, node capacity, requests, taints, PVC |
| CrashLoopBackOff | Current and previous container logs, probes, exit code |
| ImagePullBackOff | Events, image reference, registry connectivity; never print credentials |
| Service unavailable | Service selectors, EndpointSlices, readiness and ports |
| DNS lookup failure | Service name, namespace, DNS configuration and CoreDNS |
| Slow requests | Application latency/traffic/error metrics, CPU throttling and memory pressure |

```bash
kubectl --context "$CONTEXT" -n "$NAMESPACE" get deployments,pods,svc -o wide
kubectl --context "$CONTEXT" -n "$NAMESPACE" get events --sort-by=.metadata.creationTimestamp
kubectl --context "$CONTEXT" -n "$NAMESPACE" get endpointslices
```

After identifying the resource (replace placeholders):

```bash
POD='<pod-name>'
CONTAINER='<container-name>'
SERVICE='<service-name>'
kubectl --context "$CONTEXT" -n "$NAMESPACE" describe pod "$POD"
kubectl --context "$CONTEXT" -n "$NAMESPACE" logs "$POD" -c "$CONTAINER" --tail=100
# Only if a previous terminated instance exists:
kubectl --context "$CONTEXT" -n "$NAMESPACE" logs "$POD" -c "$CONTAINER" --previous --tail=100
kubectl --context "$CONTEXT" -n "$NAMESPACE" describe svc "$SERVICE"
kubectl --context "$CONTEXT" -n "$NAMESPACE" get endpointslices -l "kubernetes.io/service-name=$SERVICE"
```

A Service with no ready endpoints generally warrants inspecting Pod labels, readiness probes and the Service selector before changing anything. A listening container does not prove Service routing works. If Metrics Server is installed and permitted, `kubectl --context "$CONTEXT" -n "$NAMESPACE" top pods` adds current resource usage; otherwise use existing monitoring.

## 3. Practice safely on a disposable cluster

Prerequisites: Linux, Bash, Docker, [kind](https://kind.sigs.k8s.io/docs/user/quick-start/) v0.33.0 and [kubectl](https://kubernetes.io/docs/tasks/tools/) v1.37.0. The GitHub Actions job downloads versioned binaries and verifies integrity; container images are pinned to digests.

Run from this repository root:

```bash
bash scripts/validate-lab.sh
```

The script uses a separate temporary kubeconfig, creates a uniquely named kind cluster, deploys only the example fixtures, checks readiness and endpoint routing, resolves DNS from a test Pod, checks an HTTP response against the deployed Pod name, and removes its own temporary cluster on exit. It refuses to reuse an existing cluster name. No external Service, cloud load balancer, volume, cloud credentials, or production changes are involved.

Expected successful checks:

- PASS: disposable cluster and explicitly scoped context
- PASS: deployment available
- PASS: ready Service endpoint
- PASS: in-cluster DNS lookup
- PASS: in-cluster HTTP response
- PASS: Pod logs accessible
- PASS: disposable cluster removed

These demonstrate a local lab only, not a production SLO, availability guarantee or multi-node failover test. The workflow runs on pull requests using a standard GitHub-hosted public-repository runner. Results belong to the specific commit and run shown in the repository's Actions tab.

## 4. Production recovery checklist

1. Identify the impact and record timestamps. Check logs and monitoring, preserving only permitted evidence.
2. Compare against the last known-good deployment and confirm the actual dependency that is failing.
3. Get the required change approval before performing a restart, rollback, scaling change or any mutation in a real environment. Prefer your established GitOps and incident procedures; avoid forced deletion, force pushes, or blind changes.
4. Verify readiness and application-level requests before and after recovery. Record what was measured, the actual recovery outcome, and outstanding risk.

## Official references

- [Kubernetes application troubleshooting](https://kubernetes.io/docs/tasks/debug/debug-application/)
- [Debugging Services](https://kubernetes.io/docs/tasks/debug/debug-application/debug-service/)
- [Kubernetes DNS troubleshooting](https://kubernetes.io/docs/tasks/administer-cluster/dns-debugging-resolution/)
- [kind v0.33.0 release and pinned node images](https://github.com/kubernetes-sigs/kind/releases/tag/v0.33.0)
- [Kubernetes test image promotion manifest](https://github.com/kubernetes/k8s.io/blob/main/registry.k8s.io/images/k8s-staging-e2e-test-images/images.yaml)
