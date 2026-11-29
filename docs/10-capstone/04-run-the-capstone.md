# Run the Capstone

This page runs the full capstone locally.

## What You Will Run

You will run:

```text
CPU capstone path
optional GPU capstone path
optional deploy-after-promotion path
```

Start with CPU. Add GPU only after the CPU path succeeds.

## Preflight

Run local checks:

```bash
uv sync
uv run ruff format --check .
uv run ruff check .
uv run ty check
uv run pytest
uv run mkdocs build --strict
```

## Check Cluster

```bash
kubectl --context=kubeflow-by-doing get nodes
kubectl --context=kubeflow-by-doing get pods -A
```

Check namespaces:

```bash
kubectl --context=kubeflow-by-doing get namespace kubeflow
kubectl --context=kubeflow-by-doing get namespace kubeflow-by-doing
```

Check KFP:

```bash
kubectl --context=kubeflow-by-doing -n kubeflow get pods
kubectl --context=kubeflow-by-doing -n kubeflow get svc
```

Check object storage secret:

```bash
kubectl --context=kubeflow-by-doing -n kubeflow-by-doing get secret artifact-store-credentials
```

The `artifact_bucket` run parameter must match the `KBD_ARTIFACT_BUCKET` value in that secret.

The pipeline uses `artifact_bucket` to construct object URIs, while the container code uses `KBD_ARTIFACT_BUCKET` when uploading files.

## Build Images in Minikube

Build the Chapter 3 training image and the Chapter 5 serving image directly in the node.

```bash
./build_docker.sh cpu
./build_docker.sh serve
```

For GPU training, also run `./build_docker.sh gpu`. Verify the required tags and disable caching in the KFP run settings before validating a rebuilt image.

```bash
minikube -p kubeflow-by-doing image ls | grep -F kubeflow-by-doing/
```

## Ensure Model Server Base Manifests Exist

The deploy step assumes the model server resources exist.

Apply Chapter 5 manifests:

```bash
kubectl --context=kubeflow-by-doing apply -f manifests/model-server/configmap.yaml
kubectl --context=kubeflow-by-doing apply -f manifests/model-server/deployment.yaml
kubectl --context=kubeflow-by-doing apply -f manifests/model-server/service.yaml
kubectl --context=kubeflow-by-doing apply -f manifests/model-server/rbac.yaml
```

If the ConfigMap points to an old model, that is fine. The capstone deploy step can update it after promotion.

## Compile the Capstone Pipeline

```bash
uv run python pipelines/capstone_pipeline.py
```

## Open KFP UI

```bash
kubectl --context=kubeflow-by-doing -n kubeflow port-forward svc/ml-pipeline-ui 8080:80
```

Open:

```text
http://localhost:8080
```

Upload:

```text
compiled/capstone_pipeline.yaml
```

## Run CPU Capstone

Use parameters:

```text
run_id: capstone-cpu-001
dataset_uri: synthetic://tiny-image-classification
accelerator: cpu
gpu_count: 0
cpu_image: kubeflow-by-doing/train:local
gpu_image: kubeflow-by-doing/train-gpu:local
serve_image: kubeflow-by-doing/serve:local
artifact_bucket: kubeflow-by-doing
min_accuracy: 0.5
deploy_after_promotion: false
git_sha: <git rev-parse --short HEAD>
n_train: 256
n_val: 64
image_size: 16
n_classes: 2
epochs: 2
learning_rate: 0.001
batch_size: 32
```

Expected graph:

```text
ingest_data
  ↓
validate_data
  ↓
train_model
  ↓
evaluate_model
  ↓
read_accuracy
  ↓
promote_model
  ↓
write_lineage
  ↓
record_or_register_model
```

Deployment is skipped because:

```text
deploy_after_promotion: false
```

## Run with Deployment Enabled

After CPU run succeeds, run:

```text
run_id: capstone-deploy-001
deploy_after_promotion: true
min_accuracy: 0.5
accelerator: cpu
gpu_count: 0
artifact_bucket: kubeflow-by-doing
```

Expected additional steps:

```text
deploy_model
  ↓
smoke_test_model
```

## Optional GPU Capstone

Only run this after Chapter 6 succeeds.

```text
run_id: capstone-gpu-001
accelerator: gpu
gpu_count: 1
gpu_image: kubeflow-by-doing/train-gpu:local
artifact_bucket: kubeflow-by-doing
min_accuracy: 0.5
deploy_after_promotion: false
```

## Common Problems

### Pipeline fails before training

Check ingest and validation logs.

### Training fails due to missing secrets

Check:

```bash
kubectl --context=kubeflow-by-doing -n kubeflow-by-doing get secret artifact-store-credentials
kubectl --context=kubeflow-by-doing describe pod -n <namespace> <training-pod>
```

### Deployment fails

Check RBAC:

```bash
kubectl --context=kubeflow-by-doing -n kubeflow-by-doing get serviceaccount pipeline-deployer
kubectl --context=kubeflow-by-doing -n kubeflow-by-doing get role model-server-deployer
kubectl --context=kubeflow-by-doing -n kubeflow-by-doing get rolebinding model-server-deployer
```

### Smoke test fails

Check the model server:

```bash
kubectl --context=kubeflow-by-doing -n kubeflow-by-doing get pods -l app.kubernetes.io/name=model-server
kubectl --context=kubeflow-by-doing -n kubeflow-by-doing logs deployment/model-server -c server
```

## Acceptance Criteria

You are done when:

- CPU capstone run succeeds
- promotion path executes when metrics pass
- deployment path can be enabled
- smoke test succeeds when deployment is enabled
- optional GPU capstone either succeeds or is explicitly deferred
- failures can be debugged at KFP and Kubernetes levels

## Next Step

Continue with [Verify End to End](05-verify-end-to-end.md).
