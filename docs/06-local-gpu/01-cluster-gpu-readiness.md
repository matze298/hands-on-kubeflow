# Cluster GPU Readiness

CPU-only readers can continue with the Chapter 3 CPU pipeline. For the GPU pipeline, first confirm that Kubernetes can allocate a device in the named profile.

```bash
(
  set -e
  gpu_count=$(kubectl --context=kubeflow-by-doing get node kubeflow-by-doing -o jsonpath='{.status.allocatable.nvidia\.com/gpu}')
  if ! test "${gpu_count:-0}" -gt 0; then
    echo "No allocatable GPU on kubeflow-by-doing" >&2
    exit 1
  fi
  echo "Allocatable GPUs: $gpu_count"
)
```

Inspect the automatically deployed NVIDIA device plugin and rerun the [PyTorch GPU smoke test](../01-local-kubernetes/05-gpu-smoke-test.md) before submitting training. A successful test completes a CUDA operation on the node.

```bash
kubectl --context=kubeflow-by-doing -n kube-system get daemonsets,pods
```

If the GPU is missing, revisit the [cluster start options](../01-local-kubernetes/02-create-local-cluster.md) and host CDI test. An `Insufficient nvidia.com/gpu` scheduling event can also mean that another pod has reserved the node's only device.

## Next Step

Continue with [GPU Training Image](02-gpu-training-image.md).
