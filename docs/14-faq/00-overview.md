# FAQ

## How do I resume the local cluster?

Check the named Minikube profile and the active Kubernetes context.

```bash
minikube profile list
minikube -p kubeflow-by-doing status
kubectl config current-context
```

If the profile is stopped, start it with its saved configuration. Once the API is ready, select the tutorial context and namespace.

```bash
minikube -p kubeflow-by-doing start
kubectl config use-context kubeflow-by-doing
kubectl config set-context kubeflow-by-doing --namespace=kubeflow-by-doing
kubectl --context=kubeflow-by-doing get nodes,pods
```

For a missing profile, follow [Create a Local Kubernetes Cluster](../01-local-kubernetes/02-create-local-cluster.md) and choose CPU or GPU at creation. The [Local Platform Inventory](../reference/local-platform-inventory.md) lists the services each chapter needs.

## How should I choose a reset?

| Symptom | Start with |
|---|---|
| Port-forward stopped | Start the port-forward again |
| One deployment is unhealthy | Inspect its pod, events, and previous logs |
| Application namespace has stale resources | Reapply that chapter's manifests or reset only that namespace |
| KFP install failed | Follow the pinned KFP cleanup and reinstall steps |
| Kubernetes system pods are unhealthy | Inspect Minikube and Docker resources before considering profile recreation |
| GPU disappeared | Check host CDI, the device plugin, and allocatable GPU count |

Do not delete application storage to recover the KFP UI. Removing MinIO deletes tutorial artifacts. Recreating the profile removes its workloads, PVC data, and node-local images.

## Why is my pod pending?

```bash
kubectl --context=kubeflow-by-doing -n kubeflow-by-doing get events --sort-by=.lastTimestamp
kubectl --context=kubeflow-by-doing get sc,pvc -A
kubectl --context=kubeflow-by-doing describe node kubeflow-by-doing
docker stats --no-stream kubeflow-by-doing
```

An unbound claim points to storage provisioning. Repeat the Chapter 1 PVC test before installing more services. For insufficient memory or CPU, compare the pod requests, actual node container limits and available host memory. The node's advertised capacity can exceed the Docker limit. If image builds stop abruptly on WSL, check free space on the Windows volume holding the distro as well as inside Linux.

A GPU pod needs a positive allocatable `nvidia.com/gpu` count and a free device. Follow [GPU Smoke Test](../01-local-kubernetes/05-gpu-smoke-test.md) to check host CDI, the device plugin, and an actual CUDA calculation. CPU-only profiles can run the CPU pipeline.

## Why does a local image work in Docker but fail in a pod?

Host Docker and Minikube's Docker daemon have separate image stores. Compare the exact tag in the pod specification with the node inventory.

```bash
minikube -p kubeflow-by-doing image ls
```

Repeat the node build in [Containerize Training](../03-local-ml-workflow/05-containerize-training.md). Use a local pull policy and submit a new run with KFP caching disabled when validating a rebuilt tag.

## How do I recover the KFP UI?

```bash
kubectl --context=kubeflow-by-doing -n kubeflow get deploy,pods,pvc
kubectl --context=kubeflow-by-doing -n kubeflow get events --sort-by=.lastTimestamp
kubectl --context=kubeflow-by-doing -n kubeflow logs deployment/ml-pipeline --tail=80
```

Check for release-tagged API and UI images, bound MySQL and SeaweedFS volumes, and ready deployments. For a healthy deployment, restart the local forward.

```bash
kubectl --context=kubeflow-by-doing -n kubeflow port-forward svc/ml-pipeline-ui 8080:80
```

For an incomplete install, use the pinned installation and cleanup instructions in [Install Kubeflow Pipelines](../02-kubeflow-pipelines/01-install-kfp.md). Chapter 4's MinIO holds application artifacts separately.

## How do I stop or remove the tutorial profile?

To pause and keep the workloads and volumes:

```bash
minikube -p kubeflow-by-doing stop
```

Deleting the profile removes its workloads, PVC data and node-local images. If you intentionally want a fresh tutorial cluster, export any data you need and then delete only the named profile.

```bash
bash scripts/teardown-tutorial.sh
```

The script asks you to type `kubeflow-by-doing` before it deletes anything. It removes the entire named profile, including standalone Kubeflow Pipelines, tutorial workloads, MinIO, PVC data, and node-local images. It does not remove Minikube's global configuration or other profiles. Recreate the environment with the Chapter 1 instructions and reinstall the services needed for your chapter.
