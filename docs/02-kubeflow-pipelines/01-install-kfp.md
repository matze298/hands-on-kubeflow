# Install Kubeflow Pipelines

Install standalone KFP 2.16.1 in the `kubeflow` namespace of the Chapter 1 Minikube profile. CPU and GPU profiles use the same manifests. Keep this single-user installation local and access it through a loopback port-forward.

## Why This Matters

Kubernetes schedules the containers, while KFP stores pipeline definitions and run state and coordinates each step. This chapter installs the local orchestration service that later pipeline chapters use.

## Check the Cluster

```bash
kubectl config current-context
kubectl --context=kubeflow-by-doing get nodes
kubectl --context=kubeflow-by-doing get storageclass
kubectl --context=kubeflow-by-doing get pods -n kube-system
```

Continue when the current context is `kubeflow-by-doing`, the node is Ready, DNS is healthy and a default StorageClass is available. If needed, revisit [Create a Local Kubernetes Cluster](../01-local-kubernetes/02-create-local-cluster.md).

## Install the Release Manifests

The platform-agnostic overlay selects release-tagged API and UI images. Development manifests at the same Git ref can select moving `master` images. KFP uses MySQL for its database and SeaweedFS for internal object storage. Chapter 4 installs a separate MinIO service for the tutorial application. [Pinned release overlay](https://github.com/kubeflow/pipelines/tree/2.16.1/manifests/kustomize/env/platform-agnostic)

```bash
(
  set -euo pipefail
  export KFP_VERSION=2.16.1
  kubectl --context=kubeflow-by-doing create namespace kubeflow --dry-run=client -o yaml |
    kubectl --context=kubeflow-by-doing apply -f -
  kubectl --context=kubeflow-by-doing apply -k "github.com/kubeflow/pipelines/manifests/kustomize/cluster-scoped-resources?ref=${KFP_VERSION}"
  kubectl --context=kubeflow-by-doing wait --for=condition=Established --timeout=120s crd/applications.app.k8s.io
  kubectl --context=kubeflow-by-doing wait --for=condition=Established --timeout=120s crd/workflows.argoproj.io
  kubectl --context=kubeflow-by-doing apply -k "github.com/kubeflow/pipelines/manifests/kustomize/env/platform-agnostic?ref=${KFP_VERSION}"
)
```

## Verify the API, Storage and UI

```bash
kubectl --context=kubeflow-by-doing -n kubeflow rollout status deployment/ml-pipeline --timeout=300s
kubectl --context=kubeflow-by-doing -n kubeflow wait --for=condition=Available deployment --all --timeout=300s
kubectl --context=kubeflow-by-doing -n kubeflow get deployments,pvc
kubectl --context=kubeflow-by-doing -n kubeflow port-forward svc/ml-pipeline-ui 8080:80
```

Check that the MySQL and SeaweedFS claims are Bound. Keep the port-forward running, open <http://localhost:8080>, then use a second terminal to check API health and the project SDK.

```bash
curl --fail --silent --show-error http://localhost:8080/apis/v2beta1/healthz
uv run python -c "import kfp; print(kfp.__version__)"
```

If port 8080 is busy, use `18080:80` and change the browser and SDK URLs accordingly.

## Troubleshooting

If a deployment times out, inspect its events, container image and previous logs. A Pending pod can indicate a scheduling or PVC problem. A restarting pod needs its own logs to identify the failing health check or process.

```bash
kubectl --context=kubeflow-by-doing -n kubeflow get pods,pvc
kubectl --context=kubeflow-by-doing -n kubeflow get events --sort-by=.lastTimestamp
kubectl --context=kubeflow-by-doing -n kubeflow describe deployment ml-pipeline
kubectl --context=kubeflow-by-doing -n kubeflow logs deployment/ml-pipeline --previous
docker stats --no-stream kubeflow-by-doing
```

For run-creation errors mentioning `workflows.argoproj.io`, verify the two CRD waits succeeded. For image pull errors, inspect the pod events for the exact image and registry error. If the API or UI uses a `master` tag, check the applied overlay and release. Check Docker's node limits when investigating a resource problem. Keep cluster admission policies enabled.

## Optional Cleanup

Keep KFP installed to continue the course. If you are retiring this dedicated KFP installation, the following command removes resources in its release overlay, including storage claims. Save any runs and artifacts you need first. Retain the shared cluster-scoped definitions.

```bash
export KFP_VERSION=2.16.1
kubectl --context=kubeflow-by-doing delete -k "github.com/kubeflow/pipelines/manifests/kustomize/env/platform-agnostic?ref=${KFP_VERSION}" --ignore-not-found
```

## Acceptance Criteria

KFP is ready when the API deployment is available, MySQL and SeaweedFS claims are bound, the UI opens through port-forwarding, and the API health check succeeds.

## What You Learned

You installed standalone Kubeflow Pipelines in the `kubeflow` namespace and checked its API, storage claims, and UI.

Kubernetes runs workloads. Kubeflow Pipelines defines, tracks, and orchestrates ML workflows on top of Kubernetes. KFP's SeaweedFS stores KFP-managed data, while the tutorial's separate MinIO service stores application artifacts.

## Next Step

Run [First Pipeline](02-first-pipeline.md) to verify that KFP can create and finish a workflow.
