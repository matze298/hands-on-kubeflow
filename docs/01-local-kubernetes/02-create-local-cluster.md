# Create a Local Kubernetes Cluster

Use one Minikube profile named `kubeflow-by-doing` throughout the course. The profile runs a single Kubernetes node inside a host Docker container. Its kubeconfig context has the same name. The tutorial workload namespace is also `kubeflow-by-doing`. Chapter 2 installs the pipeline backend in a separate `kubeflow` namespace.

## What You Will Build

You will create one local Kubernetes cluster and a namespace for tutorial workloads. The same profile supports CPU workloads and, when available, optional GPU jobs.

## Why This Matters

A local cluster provides a safe place to learn Kubernetes workload behavior before moving the same concepts to a managed cloud cluster. Minikube keeps the cluster lifecycle explicit while the Docker driver makes the node image store available for local builds.

## Start the profile

Check existing profiles, contexts, and host resources before creating a cluster. Choose **one** start command. If you plan to use Chapter 6, complete the host CDI check in [Install the Local Toolchain](01-install-toolchain.md) first.

```bash
minikube profile list
kubectl config get-contexts
docker info --format '{{.Name}} {{.MemTotal}}'
free -h
df -h .
```

For NVIDIA GPU workloads:

```bash
minikube start --profile=kubeflow-by-doing --driver=docker --container-runtime=docker \
  --kubernetes-version=v1.37.0 --gpus=nvidia.com --cpus=4 --memory=6144mb
```

For CPU-only workloads:

```bash
minikube start --profile=kubeflow-by-doing --driver=docker --container-runtime=docker \
  --kubernetes-version=v1.37.0 --cpus=4 --memory=6144mb
```

The CPU and memory settings are example sizes. If scheduling or runtime memory is surprising, compare the host container's limits and consumption with the resources Kubernetes advertises. They can differ.

```bash
docker inspect kubeflow-by-doing --format 'memoryBytes={{.HostConfig.Memory}} nanoCPUs={{.HostConfig.NanoCpus}} cpuQuota={{.HostConfig.CpuQuota}}'
docker stats --no-stream kubeflow-by-doing
kubectl --context=kubeflow-by-doing describe node kubeflow-by-doing
```

## Select the tutorial namespace

```bash
kubectl config use-context kubeflow-by-doing
kubectl --context=kubeflow-by-doing wait --for=condition=Ready node/kubeflow-by-doing --timeout=240s
kubectl --context=kubeflow-by-doing create namespace kubeflow-by-doing --dry-run=client -o yaml |
  kubectl --context=kubeflow-by-doing apply -f -
kubectl config set-context kubeflow-by-doing --namespace=kubeflow-by-doing
kubectl config current-context
kubectl config view --minify -o jsonpath='{..namespace}{"\n"}'
kubectl --context=kubeflow-by-doing version
```

Both context and namespace should print `kubeflow-by-doing`. Check them whenever resuming the tutorial after using another cluster.

## Check DNS and persistent storage

Check CoreDNS and list the storage classes. Look for the class marked `(default)`. Save this manifest as `infra/k8s/storage-check.yaml`. Omitting `storageClassName` makes Kubernetes choose the default class.

```bash
kubectl --context=kubeflow-by-doing -n kube-system rollout status deployment/coredns --timeout=180s
kubectl --context=kubeflow-by-doing get storageclass
mkdir -p infra/k8s
cat > infra/k8s/storage-check.yaml <<'EOF'
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: storage-check
  namespace: kubeflow-by-doing
spec:
  accessModes: [ReadWriteOnce]
  resources:
    requests:
      storage: 64Mi
---
apiVersion: v1
kind: Pod
metadata:
  name: storage-check
  namespace: kubeflow-by-doing
spec:
  restartPolicy: Never
  containers:
    - name: check
      image: busybox:1.36
      command: ["sleep", "3600"]
      volumeMounts:
        - name: data
          mountPath: /data
  volumes:
    - name: data
      persistentVolumeClaim:
        claimName: storage-check
EOF
```

Resolve the Kubernetes service from inside the pod. Then write a timestamp to the volume, replace the pod, and check the same value in its replacement. Run the block together so the expected value stays in scope.

```bash
(
  set -eu
  ctx=kubeflow-by-doing
  kubectl --context="$ctx" apply -f infra/k8s/storage-check.yaml
  kubectl --context="$ctx" -n "$ctx" wait --for=condition=Ready pod/storage-check --timeout=180s
  kubectl --context="$ctx" -n "$ctx" get pvc/storage-check
  kubectl --context="$ctx" -n "$ctx" exec storage-check -- nslookup kubernetes.default.svc.cluster.local
  marker=$(date +%s)
  kubectl --context="$ctx" -n "$ctx" exec storage-check -- sh -c 'echo "$1" > /data/marker' sh "$marker"
  kubectl --context="$ctx" -n "$ctx" delete pod storage-check --timeout=120s
  kubectl --context="$ctx" apply -f infra/k8s/storage-check.yaml
  kubectl --context="$ctx" -n "$ctx" wait --for=condition=Ready pod/storage-check --timeout=180s
  test "$(kubectl --context="$ctx" -n "$ctx" exec storage-check -- cat /data/marker)" = "$marker"
  echo "The replacement pod read the saved marker."
  kubectl --context="$ctx" delete -f infra/k8s/storage-check.yaml --timeout=120s
)
```

## Verify GPU scheduling capacity

Skip this section for a CPU-only profile. GPU-enabled Minikube installs the NVIDIA device plugin during startup. Wait for its DaemonSet and check the **allocatable** count on the node. This check fails for a missing or zero count. If registration is still in progress, inspect the plugin logs and repeat the check before running GPU pods.

```bash
(
  set -eu
  ctx=kubeflow-by-doing
  kubectl --context="$ctx" -n kube-system rollout status daemonset/nvidia-device-plugin-daemonset --timeout=240s
  count=$(kubectl --context="$ctx" get node "$ctx" -o jsonpath='{.status.allocatable.nvidia\.com/gpu}')
  printf 'Allocatable NVIDIA GPUs: %s\n' "${count:-0}"
  test "${count:-0}" -gt 0
)
```

## Stop, resume, or remove the cluster

Use `minikube stop -p kubeflow-by-doing` between sessions. To resume, repeat the start command for your profile mode and verify the context. Keep the profile for the rest of the tutorial. **Deleting it removes its workloads, local images, and PVC data.** When finished with the environment, delete only the named profile with `minikube delete -p kubeflow-by-doing`.

## Acceptance Criteria

You are ready for the next chapter when:

- the `kubeflow-by-doing` node is Ready and its context is selected
- the tutorial namespace exists
- DNS resolves from a pod and a replacement pod can read the same PVC data
- in GPU mode, the node reports an allocatable NVIDIA device

## What You Learned

You started the `kubeflow-by-doing` Minikube profile, selected its Kubernetes context, and created the workload namespace. You verified DNS and persistent storage. GPU users also confirmed that the automatically installed device plugin advertises an allocatable device.

Treat this named profile as disposable local infrastructure. Deleting it removes its workloads, node-local images, and PVC data.

Continue with [First Kubernetes Job](03-first-kubernetes-job.md).
