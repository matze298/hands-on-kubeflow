# Install the Local Toolchain

Use a Linux development machine with a systemd-enabled distribution, Docker Engine, and enough disk space for Python packages, container images, and pipeline artifacts. The commands below give a complete, tested installation path for Ubuntu. On another Linux distribution, install the same tools from its official package sources and follow the linked upstream instructions. The cluster, workload, and GPU chapters use the same commands on Linux and WSL.

WSL is a supported way to run this Linux workflow. The validated WSL setup used a WSL 2 distribution, systemd, and native Docker Engine. For WSL, check the distribution mode and Windows drive space in PowerShell. GPU users also need a WSL-compatible Windows NVIDIA driver.

```powershell
wsl --version
wsl --list --verbose
Get-PSDrive -PSProvider FileSystem
```

On Linux or inside WSL, confirm PID 1 is `systemd` and check available space and memory.

```bash
ps -p 1 -o comm=
df -h .
free -h
```

## What You Will Install

The required tools are Docker Engine, Minikube, kubectl, uv, Helm, and Kustomize. NVIDIA Container Toolkit is optional and is only needed for GPU workloads. The Python tools (Ruff, ty, pytest, MkDocs Material, and prek) are installed into the repository environment by `./setup.py`.

## Why This Matters

Kubeflow workloads are containers running on Kubernetes. The development loop builds an image, makes it available to the cluster, runs a workload, and inspects its logs, events, and artifacts. Reliable host tooling makes each step repeatable.

## Install Docker Engine

On Ubuntu, add Docker's official apt repository and install Docker Engine. On another distribution, follow Docker's official instructions for that distribution. If Docker Engine is already installed, continue to the service and container checks.

```bash
sudo apt-get update
sudo apt-get install -y ca-certificates curl gnupg git
sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
sudo chmod a+r /etc/apt/keyrings/docker.asc
. /etc/os-release
sudo tee /etc/apt/sources.list.d/docker.sources >/dev/null <<EOF
Types: deb
URIs: https://download.docker.com/linux/ubuntu
Suites: ${UBUNTU_CODENAME:-$VERSION_CODENAME}
Components: stable
Architectures: $(dpkg --print-architecture)
Signed-By: /etc/apt/keyrings/docker.asc
EOF
sudo apt-get update
sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
systemctl is-active docker
```

The Docker group grants root-equivalent access. To run the tutorial's Docker and Minikube commands as your normal user, add your account and start a new login session.

```bash
sudo usermod -aG docker "$USER"
```

In the new session, confirm the host daemon is reachable. The tested engine was 29.10.1 with the default `runc` runtime.

```bash
docker context show
docker info --format '{{.ServerVersion}} {{.DefaultRuntime}}'
docker run --rm hello-world
```

## Optional NVIDIA support

CPU-only readers can continue to the Kubernetes tools. On Linux, install the NVIDIA driver supported by the distribution and check `nvidia-smi`. On WSL, install a WSL-compatible NVIDIA driver on **Windows** and check `nvidia-smi` inside the distribution. The Windows driver exposes the GPU to WSL. This workflow needs neither a Linux NVIDIA kernel driver nor the CUDA SDK inside WSL. [NVIDIA CUDA on WSL guide](https://docs.nvidia.com/cuda/wsl-user-guide/index.html)

Install NVIDIA Container Toolkit from the production apt repository. With the tested toolkit (1.20.2), the systemd refresh service generates the Container Device Interface (CDI) specification automatically. [NVIDIA installation guide](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/install-guide.html) · [Automatic CDI refresh](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/cdi-support.html)

```bash
nvidia-smi
curl -fsSL https://nvidia.github.io/libnvidia-container/gpgkey |
  sudo gpg --dearmor -o /usr/share/keyrings/nvidia-container-toolkit-keyring.gpg
curl -fsSL https://nvidia.github.io/libnvidia-container/stable/deb/nvidia-container-toolkit.list |
  sed 's#deb https://#deb [signed-by=/usr/share/keyrings/nvidia-container-toolkit-keyring.gpg] https://#g' |
  sudo tee /etc/apt/sources.list.d/nvidia-container-toolkit.list >/dev/null
sudo apt-get update
sudo apt-get install -y nvidia-container-toolkit
systemctl is-active nvidia-cdi-refresh.path
nvidia-ctk cdi list
docker run --rm --device=nvidia.com/gpu=all nvidia/cuda:12.6.0-base-ubuntu24.04 nvidia-smi
```

Continue with the GPU profile once the list includes `nvidia.com/gpu=all` and the container prints your GPU. If either check fails, inspect `journalctl -u nvidia-cdi-refresh.service -b`. These commands use **host Docker**. The Minikube node later runs its own Docker daemon and keeps its own image store.

## Install Minikube and kubectl

The examples target Minikube v1.39.0 and Kubernetes v1.37.0. Install the matching standalone kubectl client for the standard commands throughout the tutorial. The commands below support Ubuntu amd64 and arm64. On other Linux distributions, download the matching official binaries and install them on your PATH. [Minikube releases](https://github.com/kubernetes/minikube/releases/tag/v1.39.0) · [kubectl binaries and checksums](https://kubernetes.io/docs/tasks/tools/install-kubectl-linux/)

```bash
(
  set -eu
  cd "$(mktemp -d)"
  arch=$(dpkg --print-architecture)
  curl -fLO "https://github.com/kubernetes/minikube/releases/download/v1.39.0/minikube-linux-$arch"
  sudo install -m 0755 "minikube-linux-$arch" /usr/local/bin/minikube
  base="https://dl.k8s.io/release/v1.37.0/bin/linux/$arch"
  curl -fLO "$base/kubectl"
  curl -fLO "$base/kubectl.sha256"
  echo "$(cat kubectl.sha256)  kubectl" | sha256sum -c -
  sudo install -m 0755 kubectl /usr/local/bin/kubectl
)
minikube version
kubectl version --client
```

## Install the repository tools

Install uv, then run the project bootstrap to sync Python dependencies and install the Git hooks. [uv installation](https://docs.astral.sh/uv/getting-started/installation/)

```bash
curl -LsSf https://astral.sh/uv/install.sh | sh
export PATH="$HOME/.local/bin:$PATH"
./setup.py
uv run python --version
uv run ruff --version
uv run ty --version
uv run pytest --version
uv run mkdocs --version
uv run prek --version
```

Later chapters use Helm 3 for charts and Kustomize for manifests. Install the CLIs and check their versions. [Helm installer](https://github.com/helm/helm/blob/main/scripts/get-helm-3) · [Kustomize v5.8.1 release](https://github.com/kubernetes-sigs/kustomize/releases/tag/kustomize%2Fv5.8.1)

```bash
(
  set -eu
  cd "$(mktemp -d)"
  curl -fsSLo get-helm-3 https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3
  bash get-helm-3
  arch=$(dpkg --print-architecture)
  curl -fsSLo kustomize.tar.gz "https://github.com/kubernetes-sigs/kustomize/releases/download/kustomize/v5.8.1/kustomize_v5.8.1_linux_${arch}.tar.gz"
  tar -xzf kustomize.tar.gz kustomize
  sudo install -m 0755 kustomize /usr/local/bin/kustomize
)
helm version
kustomize version
```

## Common Problems

### Docker does not start

Check systemd and the Docker service before troubleshooting Minikube:

```bash
ps -p 1 -o comm=
systemctl status docker --no-pager
journalctl -u docker -n 80 --no-pager
```

If the account was just added to the docker group, start a new login session, then verify the daemon with docker context show and docker run --rm hello-world. Membership in the Docker group grants root-equivalent privileges.

### GPU is visible in Linux but the CDI check fails

Check the NVIDIA Container Toolkit service and CDI listing:

```bash
systemctl status nvidia-cdi-refresh.path --no-pager
journalctl -u nvidia-cdi-refresh.service -b --no-pager
nvidia-ctk cdi list
```

The device list should include nvidia.com/gpu=all. On WSL, confirm nvidia-smi works inside the distribution and review the [NVIDIA WSL guide](https://docs.nvidia.com/cuda/wsl-user-guide/index.html).

### Python tools are missing

If uv run mkdocs, uv run ty, or uv run prek is unavailable, sync the project environment:

```bash
./setup.py
uv run mkdocs --version
uv run ty --version
uv run prek --version
```

The bootstrap uses the checked-in uv.lock and project dependency groups.

## What You Learned

You installed and verified the local tools needed to build a Kubernetes-native ML workflow. The Docker daemon on the host builds the Minikube node. The node has a separate Docker daemon and image store, which the later image-build chapter uses.

## Acceptance Criteria

You are ready to continue when:

- Docker Engine is active and `docker run --rm hello-world` succeeds
- `minikube version` and `kubectl version --client` report the expected versions
- `uv` is available and the repository bootstrap completed
- Helm and Kustomize are available
- for GPU mode, `nvidia-smi`, the CDI listing, and the CUDA container check succeed

CPU-only readers can continue without NVIDIA Container Toolkit.

## References

- [Docker Engine installation](https://docs.docker.com/engine/install/)
- [Minikube documentation](https://minikube.sigs.k8s.io/docs/)
- [Kubernetes kubectl installation](https://kubernetes.io/docs/tasks/tools/install-kubectl-linux/)
- [uv documentation](https://docs.astral.sh/uv/)
- [Helm installation](https://helm.sh/docs/intro/install/)
- [Kustomize installation](https://kubectl.docs.kubernetes.io/installation/kustomize/)

## Next Step

Continue with [Create a Local Kubernetes Cluster](02-create-local-cluster.md).
