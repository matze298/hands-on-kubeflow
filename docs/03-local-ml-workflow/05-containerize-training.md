# Containerize Training

This page turns the local training code into a container image.

The image will later be used by Kubeflow components.

## What You Will Build

Create a chapter-specific Dockerfile that can run:

```bash
kbd train-model ...
kbd evaluate-model ...
```

inside a container.

Build the image in the Minikube node for the Kubernetes smoke test.

## Why This Matters

Kubeflow does not run your local virtual environment.

Kubeflow runs containers.

```text
Python package
  ↓
dependencies
  ↓
entrypoint
  ↓
container image
  ↓
Kubernetes pod
  ↓
Kubeflow component
```

If the image is wrong, the pipeline step is wrong.

## Create the Dockerfile

Create `Dockerfile` in the repository root:

```dockerfile
# syntax=docker/dockerfile:1.7

FROM python:3.14-slim

WORKDIR /app

ENV UV_COMPILE_BYTECODE=1
ENV UV_LINK_MODE=copy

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

This keeps the image invocation model simple and keeps dependency downloads in a reusable layer:

- the first `uv sync` installs the locked dependencies without the local project
- the second `uv sync` installs the local project after the source files are copied
- BuildKit cache mounts let `uv` reuse downloaded packages across rebuilds
- `# syntax=docker/dockerfile:1.7` enables the Dockerfile features used below, including the `RUN --mount=type=cache` cache mount

- `docker run ... train-model ...` expands to `uv run --no-sync kbd train-model ...`
- `--no-sync` runs the installed environment without downloading packages or installing development dependencies at startup; KFP components explicitly use the same command

!!! note "Torch download size"

    PyTorch wheels can be large, especially on Linux where the locked package may include CUDA runtime dependencies such as cuDNN, cuBLAS, NCCL, and Triton. The Dockerfile above keeps the Python environment fully lockfile-driven, which is flexible when changing Python or PyTorch versions, but the first uncached build can spend a long time downloading Torch packages.

## Build for Host Docker

For the following bind-mounted training and evaluation tests, use host Docker. Run this in a fresh shell using the host's default Docker context.

```bash
docker build -f Dockerfile -t kubeflow-by-doing/train:local .
```

## Run Training in the Container

```bash
mkdir -p outputs/container-train

docker run --rm --network=none \
  -v "$PWD/outputs/container-train:/outputs" \
  kubeflow-by-doing/train:local \
  train-model \
  --output-dir /outputs \
  --epochs 2 \
  --learning-rate 0.001 \
  --seed 42 \
  --device auto
```

Verify:

```bash
ls -lh outputs/container-train
```

## Run Evaluation in the Container

```bash
docker run --rm --network=none \
  -v "$PWD/outputs/container-train:/outputs" \
  kubeflow-by-doing/train:local \
  evaluate-model \
  --model-dir /outputs \
  --metrics-path /outputs/metrics.json \
  --seed 42 \
  --device auto
```

Verify:

```bash
cat outputs/container-train/metrics.json
```

## Build for Minikube

Host Docker and the Minikube node have separate image stores. Build directly in the node to avoid transferring a large image archive. Readers doing both host and cluster tests need disk space for both builds.

Create `build_docker.sh` in the repository root. The Bash subshell scopes the Docker environment to the build. Capture the output of `docker-env` first so a failed profile lookup stops the script before Docker runs.

```bash
#!/usr/bin/env bash
set -euo pipefail

case "${1:-cpu}" in
  cpu) dockerfile=Dockerfile; image=train ;;
  gpu) dockerfile=Dockerfile.gpu; image=train-gpu ;;
  serve) dockerfile=Dockerfile.serve; image=serve ;;
  *) echo "Usage: $0 [cpu|gpu|serve]" >&2; exit 2 ;;
esac

(
  unset DOCKER_CONTEXT DOCKER_HOST MINIKUBE_ACTIVE_DOCKERD BUILDX_BUILDER
  node_env=$(minikube -p kubeflow-by-doing docker-env --shell bash)
  eval "$node_env"
  if [[ ${MINIKUBE_ACTIVE_DOCKERD:-} != kubeflow-by-doing || -z ${DOCKER_HOST:-} ]]; then
    echo 'Could not select the kubeflow-by-doing Docker daemon.' >&2
    exit 1
  fi
  tag="kubeflow-by-doing/$image:local"
  docker build -f "$dockerfile" -t "$tag" .
  docker image inspect "$tag" --format '{{.Id}}'
)
```

From the repository root:

```bash
chmod +x build_docker.sh
./build_docker.sh cpu
minikube -p kubeflow-by-doing image ls | grep -F 'kubeflow-by-doing/train:local'
```

Verify with a one-off pod:

```bash
kubectl --context=kubeflow-by-doing run train-image-smoke-test \
  --image=kubeflow-by-doing/train:local \
  --restart=Never \
  --image-pull-policy=Never \
  -- --help
```

Inspect logs:

```bash
kubectl --context=kubeflow-by-doing logs pod/train-image-smoke-test
```

Cleanup:

```bash
kubectl --context=kubeflow-by-doing delete pod train-image-smoke-test --ignore-not-found
```

## GPU Image

Chapter 6 builds a separately tagged image from the same Python base and locked dependencies. The GPU training component requests a GPU and selects CUDA explicitly.

## Common Problems

### `uv.lock` does not exist

Run:

```bash
uv sync
```

Then rebuild.

### `kbd` is not found inside the container

Check that:

- `[project.scripts]` exists in `pyproject.toml`
- the package is installed inside the image
- `src/` is copied into the image

### Container works locally but pod fails

Rebuild in the named Minikube node and verify the local tag. The smoke pod uses `Never` to surface a missing image immediately.

```bash
./build_docker.sh cpu
minikube -p kubeflow-by-doing image ls | grep -F 'kubeflow-by-doing/train:local'
```

Then inspect pod events:

```bash
kubectl --context=kubeflow-by-doing describe pod train-image-smoke-test
```

## Cleanup

```bash
rm -rf outputs/container-train
kubectl --context=kubeflow-by-doing delete pod train-image-smoke-test --ignore-not-found
```

Optionally:

```bash
docker rmi kubeflow-by-doing/train:local
```

## Acceptance Criteria

You are done when:

- `Dockerfile` exists
- `docker build -f Dockerfile -t kubeflow-by-doing/train:local .` succeeds
- containerized training writes `model.pt`
- containerized evaluation writes `metrics.json`
- the image is available to the local Minikube cluster
- a Kubernetes pod can run `kbd --help` from the image

## References

- [Dockerfile reference](https://docs.docker.com/reference/dockerfile/)
- [uv Docker integration guide](https://docs.astral.sh/uv/guides/integration/docker/)
- [PyTorch Docker images](https://hub.docker.com/r/pytorch/pytorch)

## Next Step

Continue with [Train in Kubeflow](06-train-in-kubeflow.md).
