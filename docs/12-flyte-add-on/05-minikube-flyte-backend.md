# Run Flyte on Minikube

The earlier Flyte pages run the workflow locally. That is useful for comparing authoring style, but it does not prove the workflow is Kubernetes-compatible.

This optional build-along targets the following deployment. The Helm configuration can be rendered for Kubernetes v1.37.0. A live backend install and remote task run on this profile are unverified.

```text
repository checkout
  ->
Minikube
  ->
Flyte backend in Kubernetes
  ->
Flyte task pods
  ->
local image
  ->
MinIO-backed artifact storage
```

This is still optional. The core tutorial remains Kubeflow Pipelines. The point here is to make the Flyte comparison fair: KFP ran on Kubernetes, so the Flyte add-on should have a Kubernetes-backed run as well.

## What You Will Build

You will create target files while following this page:

```text
infra/flyte/
├── postgres.yaml
└── minikube-values.yaml

flyte/
├── Dockerfile
└── kbd_flyte_workflow.py
```

The `kbd_flyte_workflow.py` file already exists from the local Flyte page. This page adds the backend and image pieces needed for remote execution.

## Prerequisites

You should already have:

- the `kubeflow-by-doing` context from [Create a Local Kubernetes Cluster](../01-local-kubernetes/02-create-local-cluster.md)
- the tutorial MinIO service from [Install Local Object Storage](../04-artifacts-and-tracking/01-install-minio.md)
- the local Flyte workflow from [Local Flyte Workflow](02-local-flyte-workflow.md)
- `helm`, `kubectl`, `docker`, and `uv`

Verify the cluster:

```bash
kubectl config use-context kubeflow-by-doing
kubectl get nodes
kubectl get pods -n kube-system
kubectl get pods -n minio
kubectl get svc -n minio
```

If MinIO is not installed, complete [Install Local Object Storage](../04-artifacts-and-tracking/01-install-minio.md) first. Flyte needs durable object storage for remote task data.

## Create the Flyte Namespace

```bash
kubectl --context=kubeflow-by-doing create namespace flyte --dry-run=client -o yaml | kubectl --context=kubeflow-by-doing apply -f -
```

Keep Flyte separate from:

```text
kubeflow            -> standalone KFP
kubeflow-by-doing   -> tutorial workloads
minio               -> local object storage
flyte               -> optional Flyte backend
```

That separation makes cleanup and debugging easier.

## Create a Local Postgres Database

The Flyte 2 deployment guide calls for a supported Kubernetes version, PostgreSQL 12 or newer, and object storage. The chart does not declare an upper Kubernetes version. Check available node memory before running Flyte alongside KFP. [Flyte deployment requirements](https://www.union.ai/docs/v2/flyte/oss-deployment/overview/)

Create the directory for the database and chart configuration.

```bash
mkdir -p infra/flyte
```

Create `infra/flyte/postgres.yaml`:

```yaml
apiVersion: v1
kind: Secret
metadata:
  name: flyte-postgres
  namespace: flyte
type: Opaque
stringData:
  POSTGRES_PASSWORD: flyte
---
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: flyte-postgres
  namespace: flyte
spec:
  accessModes:
    - ReadWriteOnce
  resources:
    requests:
      storage: 5Gi
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: flyte-postgres
  namespace: flyte
  labels:
    app.kubernetes.io/name: flyte-postgres
spec:
  replicas: 1
  selector:
    matchLabels:
      app.kubernetes.io/name: flyte-postgres
  template:
    metadata:
      labels:
        app.kubernetes.io/name: flyte-postgres
    spec:
      containers:
        - name: postgres
          image: postgres:16-alpine
          env:
            - name: POSTGRES_DB
              value: flyte
            - name: POSTGRES_USER
              value: postgres
            - name: POSTGRES_PASSWORD
              valueFrom:
                secretKeyRef:
                  name: flyte-postgres
                  key: POSTGRES_PASSWORD
            - name: PGDATA
              value: /var/lib/postgresql/data/pgdata
          ports:
            - name: postgres
              containerPort: 5432
          volumeMounts:
            - name: data
              mountPath: /var/lib/postgresql/data
          resources:
            requests:
              cpu: "100m"
              memory: "256Mi"
            limits:
              cpu: "1"
              memory: "1Gi"
      volumes:
        - name: data
          persistentVolumeClaim:
            claimName: flyte-postgres
---
apiVersion: v1
kind: Service
metadata:
  name: flyte-postgres
  namespace: flyte
spec:
  selector:
    app.kubernetes.io/name: flyte-postgres
  ports:
    - name: postgres
      port: 5432
      targetPort: postgres
```

Apply it:

```bash
kubectl --context=kubeflow-by-doing apply -f infra/flyte/postgres.yaml
kubectl -n flyte rollout status deployment/flyte-postgres --timeout=120s
```

This is a local tutorial database, not a production database design.

## Configure Flyte for Minikube

Flyte's platform deployment documentation presents Helm charts as the Kubernetes deployment path. For this local tutorial, use the small `flyte-binary` chart and point it at:

- the local Postgres service in the `flyte` namespace
- the existing MinIO service in the `minio` namespace
- the tutorial bucket `kubeflow-by-doing`
- unauthenticated local access through port forwarding

Create `infra/flyte/minikube-values.yaml`:

```yaml
fullnameOverride: flyte
flyte-core-components:
  runs:
    storagePrefix: s3://kubeflow-by-doing/flyte-data
configuration:
  database:
    postgres:
      username: postgres
      password: flyte
      host: flyte-postgres.flyte.svc.cluster.local
      port: 5432
      dbname: flyte
      options: sslmode=disable
  storage:
    metadataContainer: kubeflow-by-doing
    provider: s3
    providerConfig:
      s3:
        region: us-east-1
        endpoint: http://minio.minio.svc.cluster.local:9000
        disableSSL: true
        v2Signing: false
        authType: accesskey
        accessKey: minioadmin
        secretKey: minioadmin123
  inline:
    plugins:
      k8s:
        gpu-resource-name: nvidia.com/gpu
service:
  type: ClusterIP
console:
  service:
    type: ClusterIP
deployment:
  resources:
    requests:
      cpu: "250m"
      memory: "512Mi"
    limits:
      cpu: "2"
      memory: "2Gi"
```

!!! warning

    These credentials match the local MinIO chapter and are intentionally disposable. Do not use them outside a local tutorial cluster.

The `gpu-resource-name` value matches the Kubernetes extended resource exposed by the NVIDIA device plugin. Flyte's GPU documentation describes the same `nvidia.com/gpu` resource path.

The metadata bucket and run storage prefix must point to the same Chapter 4 bucket. Both the backend and an uploading client must reach MinIO at the hostname used in presigned URLs. The submission commands below run the client in a pod so it can resolve the service DNS name.

## Install the Flyte Backend

Install with Helm:

```bash
helm repo add flyteorg https://flyteorg.github.io/flyte --force-update
helm repo update flyteorg
export FLYTE_CHART_VERSION=v2.0.57
helm template flyte flyteorg/flyte-binary --version "$FLYTE_CHART_VERSION" \
  --namespace flyte --kube-version 1.37.0 -f infra/flyte/minikube-values.yaml > /dev/null

helm upgrade --install flyte flyteorg/flyte-binary \
  --namespace flyte \
  --kube-context kubeflow-by-doing --version "$FLYTE_CHART_VERSION" \
  -f infra/flyte/minikube-values.yaml
```

Wait for the backend:

```bash
kubectl -n flyte get pods
kubectl -n flyte rollout status deployment/flyte --timeout=180s
```

If rollout fails, inspect the deployment, service and pod events:

```bash
kubectl -n flyte get deploy
kubectl -n flyte get svc
kubectl -n flyte describe pod <pod-name>
```

Chart names and labels can change. Keep the chapter pattern, but verify against the current Flyte chart when upgrading.

## Port-Forward the Flyte Backend

In one terminal, forward the backend API:

```bash
kubectl -n flyte port-forward svc/flyte-http 8090:8090
```

Keep that terminal open.

The CLI uses the HTTP endpoint directly. The optional web console also needs routing to the API at the same browser origin. For this port-forward exercise, use the CLI.

In another terminal, create a remote Flyte config:

```bash
mkdir -p .flyte/kubeflow-by-doing
uv run flyte create config \
  --endpoint localhost:8090 \
  --insecure \
  --project kubeflow-by-doing \
  --domain development \
  --output .flyte/kubeflow-by-doing/config.yaml \
  --force
```

The `.flyte/` directory remains machine-local and ignored by the repository.

Check connectivity:

```bash
uv run flyte --config .flyte/kubeflow-by-doing/config.yaml get project
```

If the `kubeflow-by-doing` project does not exist, create it:

```bash
uv run flyte --config .flyte/kubeflow-by-doing/config.yaml create project \
  --id kubeflow-by-doing \
  --name "Kubeflow by Doing" \
  --description "Local Minikube Flyte project for the optional add-on."
```

## Build a Flyte Task Image

Remote Flyte tasks run in containers. Create `flyte/Dockerfile`:

```dockerfile
FROM python:3.14-slim

ENV PYTHONDONTWRITEBYTECODE=1
ENV PYTHONUNBUFFERED=1
ENV PYTHONPATH=/app/src
ENV PATH=/app/.venv/bin:$PATH

WORKDIR /app

COPY pyproject.toml uv.lock README.md ./
COPY src ./src
COPY flyte ./flyte

RUN pip install --no-cache-dir uv \
    && uv sync --frozen --no-dev
```

Build inside the profile’s Docker daemon in Bash. The subshell keeps the host Docker environment available after the build.

```bash
export KBD_FLYTE_IMAGE=kubeflow-by-doing/flyte-cpu:local

(
  set -eu
  node_env=$(minikube -p kubeflow-by-doing docker-env --shell bash)
  eval "$node_env"
  test "${MINIKUBE_ACTIVE_DOCKERD:-}" = kubeflow-by-doing
  docker build -f flyte/Dockerfile -t "$KBD_FLYTE_IMAGE" .
)
minikube -p kubeflow-by-doing image ls | grep -F "$KBD_FLYTE_IMAGE"
```

Verify the tag can run without pulling from a registry:

```bash
kubectl --context=kubeflow-by-doing -n kubeflow-by-doing run flyte-image-smoke \
  --image="$KBD_FLYTE_IMAGE" \
  --restart=Never --image-pull-policy=Never \
  --command -- python -c "import kubeflow_by_doing; print('ok')"

kubectl -n kubeflow-by-doing wait --for=jsonpath='{.status.phase}'=Succeeded pod/flyte-image-smoke --timeout=120s
kubectl -n kubeflow-by-doing logs pod/flyte-image-smoke
kubectl --context=kubeflow-by-doing -n kubeflow-by-doing delete pod flyte-image-smoke --ignore-not-found
```

If the pod reports an unavailable image, compare its exact image name with the profile inventory and repeat the node build.

## Deploy the Flyte Environment

The local workflow page defined:

```python
env = flyte.TaskEnvironment(
    name="kubeflow-by-doing-flyte",
    image=flyte.Image.from_ref_name("kbd-flyte"),
    resources=flyte.Resources(cpu="1", memory="2Gi"),
)
```

Start a CLI pod using the same image. It contains the workflow under `/app/flyte`. Its config uses the in-cluster API address. The host config above continues to work for inspecting projects via port-forward.

```bash
export KBD_FLYTE_IMAGE=kubeflow-by-doing/flyte-cpu:local
kubectl --context=kubeflow-by-doing -n flyte run flyte-client \
  --image="$KBD_FLYTE_IMAGE" --image-pull-policy=Never --restart=Never \
  --command -- sleep infinity
kubectl --context=kubeflow-by-doing -n flyte wait --for=condition=Ready pod/flyte-client --timeout=120s
kubectl --context=kubeflow-by-doing -n flyte exec flyte-client -- \
  flyte create config --endpoint flyte-http.flyte.svc.cluster.local:8090 --insecure \
  --project kubeflow-by-doing --domain development --output /tmp/flyte-config.yaml --force

kubectl --context=kubeflow-by-doing -n flyte exec flyte-client -- \
  flyte --config /tmp/flyte-config.yaml deploy \
  --project kubeflow-by-doing \
  --domain development \
  --image kbd-flyte="$KBD_FLYTE_IMAGE" \
  flyte/kbd_flyte_workflow.py kubeflow-by-doing-flyte
```

The image mapping is the important part:

```text
kbd-flyte -> kubeflow-by-doing/flyte-cpu:local
```

That keeps the workflow source portable. Local execution can ignore the mapping; remote execution receives a concrete Kubernetes image.

## Run the Workflow Remotely

Submit a remote run:

```bash
kubectl --context=kubeflow-by-doing -n flyte exec flyte-client -- \
  flyte --config /tmp/flyte-config.yaml run \
  --project kubeflow-by-doing \
  --domain development \
  --image kbd-flyte="$KBD_FLYTE_IMAGE" \
  --follow \
  flyte/kbd_flyte_workflow.py flyte_image_classification_pipeline \
  --epochs 2 \
  --learning-rate 0.001 \
  --seed 42 \
  --n-train 256 \
  --n-val 64 \
  --batch-size 32 \
  --min-accuracy 0.5
```

Now the work should run as Kubernetes pods, not only inside your local Python process.

Inspect the cluster while the run is active:

```bash
kubectl get pods -A | grep -i flyte
kubectl get events -A --sort-by=.lastTimestamp | tail -n 30
```

The v2 chart defaults to running task pods in the `flyte` namespace. Inspect a task pod and its image pull policy. A local tag requires `IfNotPresent` or `Never`:

```bash
kubectl describe pod <task-pod-name> -n <task-namespace>
kubectl logs <task-pod-name> -n <task-namespace>
```

## Add a GPU Task Later

Do not make the first Minikube backend run require a GPU. First prove that:

- the backend starts
- the image pulls
- CPU tasks run
- MinIO credentials work
- logs are visible

After that, create a separate GPU task environment:

```python
gpu_env = flyte.TaskEnvironment(
    name="kubeflow-by-doing-flyte-gpu",
    image=flyte.Image.from_ref_name("kbd-flyte-gpu"),
    resources=flyte.Resources(cpu="1", memory="2Gi", gpu=1),
)
```

Then verify the cluster still advertises GPU capacity:

```bash
kubectl get nodes -o jsonpath='{range .items[*]}{.metadata.name}{" allocatable gpu="}{.status.allocatable.nvidia\.com/gpu}{"\n"}{end}'
```

If the allocatable value is missing or zero, fix the Chapter 1 Minikube GPU path before debugging Flyte task code.

## Debug Common Failures

### Flyte backend pods do not start

Check Postgres, MinIO, and chart values:

```bash
kubectl -n flyte get pods
kubectl -n flyte describe pod <pod-name>
kubectl -n flyte logs <pod-name>
kubectl -n minio get svc
```

Common causes:

- Postgres is not ready
- the MinIO service name is wrong
- the bucket does not exist
- chart values changed between Flyte releases
- the local cluster does not have enough memory

### The CLI cannot connect

Confirm the port-forward is still running:

```bash
kubectl -n flyte get deploy
```

Then recreate the config:

```bash
uv run flyte create config \
  --endpoint localhost:8090 \
  --insecure \
  --project kubeflow-by-doing \
  --domain development \
  --output .flyte/kubeflow-by-doing/config.yaml \
  --force
```

### Task pods cannot pull the image

Check the image name:

```bash
echo "$KBD_FLYTE_IMAGE"
```

It should be:

```text
kubeflow-by-doing/flyte-cpu:local
```

Repeat the node build in [Build a Flyte Task Image](#build-a-flyte-task-image) and verify the task pod’s image policy.

### Task pods cannot write artifacts

Check MinIO:

```bash
kubectl -n minio get pods
kubectl -n minio logs deployment/minio
```

Then verify the bucket from the Chapter 4 smoke test.

### GPU tasks stay pending

Describe the pod:

```bash
kubectl describe pod <task-pod-name> -n <task-namespace>
```

Look for:

- missing `nvidia.com/gpu`
- wrong GPU type
- insufficient GPU capacity
- taints without tolerations
- image CUDA/PyTorch mismatch

This is normal Kubernetes scheduling debugging. Flyte submits the work, but Kubernetes admits the pod.

## Cleanup

Deleting the Flyte namespace also deletes its Postgres claim and run metadata. To remove the optional backend:

```bash
helm uninstall flyte --kube-context kubeflow-by-doing -n flyte
kubectl --context=kubeflow-by-doing delete namespace flyte --ignore-not-found
```

Do not delete `minio` unless you intentionally want to lose local tutorial artifacts.

To remove the local image tag:

```bash
minikube -p kubeflow-by-doing image rm kubeflow-by-doing/flyte-cpu:local
```

## Acceptance Criteria

You are done when:

- `kubectl get pods -n flyte` shows the Flyte backend running
- `.flyte/kubeflow-by-doing/config.yaml` points at the local Flyte backend
- `uv run flyte --config .flyte/kubeflow-by-doing/config.yaml get project` works
- `minikube -p kubeflow-by-doing image ls` shows the local task image
- `flyte/kbd_flyte_workflow.py` deploys with the `kbd-flyte` image mapping
- the workflow can be submitted to the Minikube Flyte backend
- you can find the resulting Flyte task pods with `kubectl`
- you can explain how this differs from `uv run flyte run --local`

## References

- [Flyte binary chart deployment](https://www.union.ai/docs/v2/flyte/oss-deployment/aws-deployment/flyte-binary/)
- [Flyte GPU access configuration](https://www.union.ai/docs/v2/flyte/deployment/flyte-configuration/configuring-access-to-gpus/)
- [Flyte resources](https://www.union.ai/docs/v2/flyte/user-guide/configure-tasks/resources/)
- [Flyte secrets](https://www.union.ai/docs/v2/flyte/user-guide/configure-tasks/secrets/)
- [Minikube documentation](https://minikube.sigs.k8s.io/docs/)

## End of Add-On

You have reached the end of the optional Flyte track. Return to [Conclusion and Future Reading](../11-conclusion/00-overview.md) when you want the broader Kubeflow and MLOps reading list.
