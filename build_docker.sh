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
