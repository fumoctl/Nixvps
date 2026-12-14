{ config
, lib
, pkgs
, ...
}:

{
  imports = lib.filter (lib.hasSuffix ".nix") (lib.filesystem.listFilesRecursive ./quadlet);

  virtualisation = {
    docker = {
      enable = true;
      autoPrune.enable = true;
    };
    podman = {
      enable = true;

      # CRITICAL: Do NOT enable dockerCompat or dockerSocket.enable
      dockerCompat = false;             # Leaves the `docker` CLI pointing to dockerd
      dockerSocket.enable = false;      # Leaves /var/run/docker.sock to Docker

      # Enable Netavark/DNS support for Podman internal container resolution
      defaultNetwork.settings.dns_enabled = true;
    };
    quadlet = {
      enable = true;
      autoUpdate.enable = true;
      # Prunes unused images across rootful and rootless owners without deleting Quadlet networks
      autoPrune.enable = true;
    };
  };

  environment.systemPackages = with pkgs; [
    # --- Container Orchestration & CLI ---
    docker-compose      # Official Compose v2 plugin/binary for rootful Docker
    podman-compose      # Compose parser for Podman
    podman-desktop

    # --- Local Kubernetes & Workloads ---
    kind                # Kubernetes IN Docker/Podman
    kubectl             # K8s CLI
    helm                # K8s package manager
    k9s                 # Fast terminal UI for interacting with your K8s clusters

    # --- Image Inspection & Registries ---
    skopeo              # Inspect, copy, and sign container images without pulling/running them
    dive                # Inspect layer-by-layer contents and sizes of container images
  ];
}
