# Local Kubernetes

Kubeflow runs on Kubernetes.

That does not mean you need to become a full-time Kubernetes administrator before using Kubeflow. It does mean that you need to understand the small set of Kubernetes concepts that show up again and again in ML workflows:

- a training run becomes a `Job`
- a running workload becomes a `Pod`
- a model server becomes a `Deployment` and `Service`
- credentials become `Secrets`
- configuration becomes `ConfigMaps`
- artifacts need persistent storage or object storage
- GPUs are requested as schedulable resources
- debugging usually starts with `kubectl logs`, `kubectl describe`, and Kubernetes events

## What You Will Build

You will run a Minikube profile named `kubeflow-by-doing` on native Docker, create the workload namespace, check DNS and persistent storage, then run and debug Kubernetes Jobs. If your machine has an NVIDIA GPU, the same profile can schedule GPU workloads.

## Prerequisites

Use a Linux development environment with systemd and room for container images. Ubuntu installation commands are provided, and WSL is supported for running the same Linux workflow. The toolchain chapter covers native Docker, kubectl, Minikube, and optional NVIDIA setup. CPU-only readers can complete the Kubernetes and Kubeflow exercises and skip GPU-specific checks.

## Why This Matters

A lot of ML tutorials hide the runtime.

That is fine for a notebook, but it is not enough for MLOps.

In Kubeflow, your training code does not run as a magical Python function. It runs as a container inside Kubernetes. When something fails, the failure is usually visible at the Kubernetes layer:

- the image cannot be pulled
- the pod is pending
- the container crashed
- the process was killed because it used too much memory
- the GPU was not available
- a secret or mounted file was missing

This chapter teaches the minimum Kubernetes operational loop needed to understand those failures.

## Mental Model

| ML concept              | Kubernetes concept                   |
| ----------------------- | ------------------------------------ |
| training run            | `Job`                                |
| running container       | `Pod`                                |
| model API               | `Deployment`                         |
| endpoint inside cluster | `Service`                            |
| credentials             | `Secret`                             |
| runtime settings        | `ConfigMap`                          |
| saved artifacts         | volume or object storage             |
| GPU request             | `resources.limits["nvidia.com/gpu"]` |
| failed run debugging    | logs, describe, events               |

## Files in This Chapter

```text
docs/01-local-kubernetes/
├── 00-overview.md
├── 01-install-toolchain.md
├── 02-create-local-cluster.md
├── 03-first-kubernetes-job.md
├── 04-debugging-basics.md
└── 05-gpu-smoke-test.md
```

## Acceptance Criteria

You are done with Chapter 1 when:

- `kubectl` can talk to your local cluster
- a namespace called `kubeflow-by-doing` exists
- a simple Kubernetes `Job` completes successfully
- you can inspect job logs
- you can debug a deliberately broken pod
- a pod resolves the Kubernetes service and a replacement pod reads data from the same PVC
- for GPU mode, the host CDI probe succeeds and a Kubernetes pod performs a CUDA tensor calculation

## Next Step

Start with [Install the Local Toolchain](01-install-toolchain.md).
