#!/usr/bin/env bash
# Installs Docker, Compose and Buildx on Amazon Linux 2023 (x86_64).
# AL2023 does not package Compose, and its bundled Buildx is too old for "docker compose build".
set -euo pipefail

compose_url=https://github.com/docker/compose/releases/download/v5.8.1/docker-compose-linux-x86_64
compose_sha=cf2713394ca63900da5d00e0be12045634cea93a504e1ab2f2ae24eed7f2d359
buildx_url=https://github.com/docker/buildx/releases/download/v0.39.1/buildx-v0.39.1.linux-amd64
buildx_sha=903090816da68f8bc1a2ff5346dd163a5adacfce4548d003c75df42cd47a9bf4
plugins=/usr/local/lib/docker/cli-plugins

install_plugin() { # name url sha256
  local file
  file=$(mktemp)
  curl -fsSL --retry 3 -o "$file" "$2"
  echo "$3  $file" | sha256sum --check --quiet
  sudo install -D -m 755 "$file" "$plugins/$1"
  rm "$file"
}

sudo dnf install -y docker git
install_plugin docker-compose "$compose_url" "$compose_sha"
install_plugin docker-buildx "$buildx_url" "$buildx_sha"
sudo systemctl enable --now docker
sudo usermod -aG docker ec2-user

docker compose version
docker buildx version
echo "Listo. Cierra la sesión SSH y vuelve a entrar para usar Docker sin sudo."
