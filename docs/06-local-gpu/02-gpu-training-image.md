# GPU Training Image

This page adds a GPU-capable training image.

The CPU image from Chapter 3 remains useful. The GPU image exists so the KFP training component can run with CUDA when the cluster schedules it onto a GPU-capable node.

## What You Will Build

You will create:

```text
Dockerfile.gpu
src/kubeflow_by_doing/gpu.py
```

and build:

```text
kubeflow-by-doing/train-gpu:local
```

## Create `Dockerfile.gpu`

Create `Dockerfile.gpu`:

```dockerfile
# syntax=docker/dockerfile:1.7

FROM python:3.14-slim

WORKDIR /app

ENV UV_COMPILE_BYTECODE=1
ENV UV_LINK_MODE=copy
ENV UV_PYTHON=3.14

COPY pyproject.toml uv.lock ./

RUN --mount=type=cache,target=/root/.cache/uv \
    pip install --no-cache-dir uv \
    && uv sync --frozen --no-dev --no-install-project

COPY README.md ./
COPY src/ ./src/

RUN --mount=type=cache,target=/root/.cache/uv \
    uv sync --frozen --no-dev

ENTRYPOINT ["uv", "run", "--no-sync", "kbd"]
```

!!! note "CUDA dependencies"

    The Python base image does not include a separate PyTorch or CUDA installation. `uv sync --frozen` installs the locked PyTorch wheel and its CUDA user-space dependencies on Linux. GPU access still requires a compatible NVIDIA host driver and container GPU injection. Verify CUDA availability and actual GPU training after dependency or driver changes.

`# syntax=docker/dockerfile:1.7` enables the Dockerfile features used below, including the `RUN --mount=type=cache` cache mount.

The runtime entrypoint uses `--no-sync` so the environment installed at build time is reused without dependency synchronization at startup.

## Add a CUDA Check Command

Create `src/kubeflow_by_doing/gpu.py`:

```python
"""GPU runtime helpers."""

import torch


def cuda_summary() -> dict[str, str | int | bool]:
    """Return a compact CUDA availability summary."""
    available = torch.cuda.is_available()
    summary: dict[str, str | int | bool] = {
        "cuda_available": available,
        "device_count": torch.cuda.device_count(),
        "torch_version": torch.__version__,
    }

    if available:
        summary["device_name"] = torch.cuda.get_device_name(0)

    return summary
```

Update `src/kubeflow_by_doing/cli.py`:

```python
from kubeflow_by_doing.gpu import cuda_summary


@app.command()
def cuda_check() -> None:
    rprint(cuda_summary())
```

## Build the GPU Image on Host Docker

```bash
docker build -f Dockerfile.gpu -t kubeflow-by-doing/train-gpu:local .
```

## Test with Docker

```bash
docker run --rm --network=none --device=nvidia.com/gpu=all kubeflow-by-doing/train-gpu:local cuda-check
```

Expected shape:

```text
{
  "cuda_available": true,
  "device_count": 1,
  "device_name": "..."
}
```

Run a tiny training smoke test:

```bash
docker run --rm --network=none --device=nvidia.com/gpu=all kubeflow-by-doing/train-gpu:local \
  train-model \
  --output-dir /tmp/kbd-gpu-test \
  --epochs 1 \
  --learning-rate 0.001 \
  --seed 42 \
  --device cuda \
  --n-train 32 \
  --n-val 16 \
  --batch-size 8
```

## Make the Image Available to the Cluster

Build directly in the node for KFP. The host tests above use a separate copy of the image.

```bash
./build_docker.sh gpu
minikube -p kubeflow-by-doing image ls | grep -F 'kubeflow-by-doing/train-gpu:local'
```

## Kubernetes GPU Image Smoke Test

Create the manifest directory, then write `infra/gpu/gpu-training-image-smoke.yaml`.

```bash
mkdir -p infra/gpu
```

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: gpu-training-image-smoke
  namespace: kubeflow-by-doing
spec:
  restartPolicy: Never
  containers:
    - name: train
      image: kubeflow-by-doing/train-gpu:local
      imagePullPolicy: IfNotPresent
      args:
        - train-model
        - --output-dir=/tmp/kbd-gpu-test
        - --device=cuda
        - --epochs=1
        - --n-train=32
        - --n-val=16
        - --batch-size=8
      resources:
        limits:
          nvidia.com/gpu: 1
```

Apply:

```bash
kubectl --context=kubeflow-by-doing apply -f infra/gpu/gpu-training-image-smoke.yaml
kubectl --context=kubeflow-by-doing -n kubeflow-by-doing wait --for=jsonpath='{.status.phase}'=Succeeded pod/gpu-training-image-smoke --timeout=180s
kubectl --context=kubeflow-by-doing -n kubeflow-by-doing logs pod/gpu-training-image-smoke
kubectl --context=kubeflow-by-doing -n kubeflow-by-doing delete pod gpu-training-image-smoke --ignore-not-found
```

## Keep the CPU Image

Do not replace the CPU image.

Keep both:

```text
kubeflow-by-doing/train:local      # CPU/default
kubeflow-by-doing/train-gpu:local  # GPU
```

This lets the CPU and GPU pipelines keep separate runtime contracts:

```text
CPU image: Python base image, device=cpu
GPU image: Python base image with locked CUDA-enabled PyTorch, device=cuda
```

## Acceptance Criteria

You are done when:

- `Dockerfile.gpu` exists
- `kubeflow-by-doing/train-gpu:local` builds
- `docker run --device=nvidia.com/gpu=all ... cuda-check` reports CUDA available
- the image is visible in the Minikube node
- a Kubernetes pod completes one epoch with `--device=cuda` and `nvidia.com/gpu: 1`
- the CPU image still exists and still works

## References

- [PyTorch installation](https://pytorch.org/get-started/locally/)
- [NVIDIA CUDA container images](https://hub.docker.com/r/nvidia/cuda)
- [Minikube docker-env](https://minikube.sigs.k8s.io/docs/commands/docker-env/)

## Next Step

Continue with [GPU-Aware KFP Component](03-gpu-aware-kfp-component.md).
