# GPU Smoke Test

Run these checks on a GPU-enabled profile. CPU-only readers can continue to [Kubeflow Pipelines](../02-kubeflow-pipelines/00-overview.md).

## What You Will Build

You will verify GPU access at the host, container, and Kubernetes layers, then run a small PyTorch CUDA calculation.

## Why This Matters

A visible GPU on the host does not by itself prove that a Kubernetes workload can request and use it. These checks follow the device through each layer and exercise an actual tensor operation.

## Verify the host and node

Run the first two commands in a normal host shell. Then check the plugin and node allocatable count from [Create a Local Kubernetes Cluster](02-create-local-cluster.md#verify-gpu-scheduling-capacity). Proceed when the container prints your GPU and Kubernetes reports a positive count.

```bash
nvidia-smi
docker run --rm --device=nvidia.com/gpu=all nvidia/cuda:12.6.0-base-ubuntu24.04 nvidia-smi
```

## Request a GPU from a pod

Save the following two manifests in the repository. Each requests a whole GPU through its resource limit. Kubernetes uses that limit as the request when the GPU request is omitted. Run the pods **one at a time** so this works with a single GPU.

```bash
mkdir -p infra/k8s
cat > infra/k8s/gpu-smoke-test.yaml <<'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: gpu-smoke-test
  namespace: kubeflow-by-doing
spec:
  restartPolicy: Never
  containers:
    - name: cuda
      image: nvidia/cuda:12.6.0-base-ubuntu24.04
      command: ["nvidia-smi"]
      resources:
        requests:
          cpu: "100m"
          memory: "128Mi"
        limits:
          cpu: "500m"
          memory: "256Mi"
          nvidia.com/gpu: 1
EOF
```

```bash
(
  set -eu
  ctx=kubeflow-by-doing
  kubectl --context="$ctx" apply -f infra/k8s/gpu-smoke-test.yaml
  kubectl --context="$ctx" -n "$ctx" wait --for=jsonpath='{.status.phase}'=Succeeded pod/gpu-smoke-test --timeout=600s
  kubectl --context="$ctx" -n "$ctx" logs pod/gpu-smoke-test
  kubectl --context="$ctx" -n "$ctx" delete pod/gpu-smoke-test
)
```

## Perform a CUDA calculation

This diagnostic uses its own published PyTorch image. Chapter 6 builds the application image with the repository's locked dependencies. The diagnostic requires CUDA, multiplies two matrices on the GPU, waits for completion, and checks the result before reporting the device.

```bash
cat > infra/k8s/pytorch-gpu-smoke-test.yaml <<'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: pytorch-gpu-smoke-test
  namespace: kubeflow-by-doing
spec:
  restartPolicy: Never
  containers:
    - name: torch
      image: pytorch/pytorch:2.7.1-cuda12.6-cudnn9-runtime
      command:
        - python
        - -c
        - |
          import torch

          if not torch.cuda.is_available():
              raise RuntimeError("CUDA unavailable")
          matrix = torch.ones((32, 32), device="cuda")
          product = matrix @ matrix
          torch.cuda.synchronize()
          if not (product == 32).all().item():
              raise RuntimeError("Unexpected CUDA matrix product")
          print(f"torch={torch.__version__} device={product.device} gpu={torch.cuda.get_device_name(0)}")
      resources:
        requests:
          cpu: "100m"
          memory: "512Mi"
        limits:
          cpu: "1"
          memory: "2Gi"
          nvidia.com/gpu: 1
EOF
```

```bash
(
  set -eu
  ctx=kubeflow-by-doing
  kubectl --context="$ctx" apply -f infra/k8s/pytorch-gpu-smoke-test.yaml
  kubectl --context="$ctx" -n "$ctx" wait --for=jsonpath='{.status.phase}'=Succeeded pod/pytorch-gpu-smoke-test --timeout=600s
  kubectl --context="$ctx" -n "$ctx" logs pod/pytorch-gpu-smoke-test
  kubectl --context="$ctx" -n "$ctx" delete pod/pytorch-gpu-smoke-test
)
```

The first pod prints the NVIDIA device table. The second should finish in phase `Succeeded` and log `device=cuda:0` and the GPU name.

## Diagnose a failed check

If a pod stays pending, inspect its events for insufficient GPU or memory, and check for other workloads holding the GPU. Image pulls can also take several minutes on the first run. A failed container leaves the pod available for log inspection. Substitute the name of the failing pod below.

```bash
kubectl --context=kubeflow-by-doing -n kubeflow-by-doing describe pod pytorch-gpu-smoke-test
kubectl --context=kubeflow-by-doing -n kubeflow-by-doing logs pod/pytorch-gpu-smoke-test
kubectl --context=kubeflow-by-doing -n kube-system logs daemonset/nvidia-device-plugin-daemonset --tail=80
```

After resolving a failure, delete the named diagnostic pod and rerun its block to start a fresh calculation.

## Common Problems

### Docker can see the GPU but Kubernetes cannot

Confirm the device plugin is running and inspect the node:

```bash
kubectl --context=kubeflow-by-doing -n kube-system get daemonset
kubectl --context=kubeflow-by-doing -n kube-system logs daemonset/nvidia-device-plugin-daemonset --tail=120
kubectl --context=kubeflow-by-doing describe node kubeflow-by-doing
```

If the node has no nvidia.com/gpu allocatable resource, inspect the plugin and Minikube startup configuration before retrying a pod.

### A GPU pod stays Pending

Describe the pod and inspect events:

```bash
kubectl --context=kubeflow-by-doing -n kubeflow-by-doing describe pod gpu-smoke-test
kubectl --context=kubeflow-by-doing -n kubeflow-by-doing get events --sort-by=.lastTimestamp
```

An Insufficient nvidia.com/gpu event means no device is available or another pod already holds the single GPU. The first image pull can take several minutes.

### PyTorch reports that CUDA is unavailable

The diagnostic pod fails closed when torch.cuda.is_available() is false. Check the image, GPU resource limit, node allocatable count, and pod events. A successful host nvidia-smi command does not prove the Kubernetes calculation passed.

## Acceptance Criteria

The GPU path is ready when the host CDI command succeeds, Kubernetes reports an allocatable GPU, and the PyTorch pod completes its calculation.

## What You Learned

You checked GPU visibility from the host Docker daemon through CDI, confirmed Kubernetes GPU allocation, and ran a CUDA tensor calculation in a pod.

This verifies the GPU path used by later GPU-enabled Kubeflow training components.

Continue with [Kubeflow Pipelines](../02-kubeflow-pipelines/00-overview.md).
