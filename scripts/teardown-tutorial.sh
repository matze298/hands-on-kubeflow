#!/usr/bin/env bash
set -euo pipefail

profile=kubeflow-by-doing

if ! command -v minikube >/dev/null 2>&1; then
  printf 'minikube is required to remove profile %s.\n' "$profile" >&2
  exit 127
fi

printf 'This removes Minikube profile %s and all tutorial state stored in it.\n' "$profile"
printf 'That includes Kubeflow Pipelines, workloads, PVC data, and node-local images.\n'
read -r -p "Type '$profile' to continue: " confirmation

if [[ $confirmation != "$profile" ]]; then
  printf 'Teardown cancelled.\n'
  exit 1
fi

minikube delete --profile "$profile"
