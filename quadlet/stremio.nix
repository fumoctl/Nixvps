{ config, ... }:

let
  inherit (config.users.users) fumovps;
  inherit (config.virtualisation) quadlet;
  sopsFile = ../secrets/stremio.yaml;
in
{
  sops.secrets = {
    stremio_tunnel_token.sopsFile = sopsFile;
    aiostreams_base_url.sopsFile = sopsFile;
    aiostreams_secret_key.sopsFile = sopsFile;
    aiostreams_auth.sopsFile = sopsFile;
    aiometadata_host_name.sopsFile = sopsFile;
    aiometadata_admin_key.sopsFile = sopsFile;
    aiometadata_addon_password.sopsFile = sopsFile;
  };

  sops.templates."stremio-cloudflared.env" = {
    owner = fumovps.name;
    mode = "0400";
    content = ''
      TUNNEL_TOKEN=${config.sops.placeholder.stremio_tunnel_token}
    '';
  };

  sops.templates."aiostreams.env" = {
    owner = fumovps.name;
    mode = "0400";
    content = ''
      BASE_URL=${config.sops.placeholder.aiostreams_base_url}
      DATABASE_URI=sqlite://./data/db.sqlite
      SECRET_KEY=${config.sops.placeholder.aiostreams_secret_key}
      AIOSTREAMS_AUTH=${config.sops.placeholder.aiostreams_auth}
      AIOSTREAMS_AUTH_REQUIRED=true
    '';
  };

  sops.templates."aiometadata.env" = {
    owner = fumovps.name;
    mode = "0400";
    content = ''
      PORT=3232
      NODE_ENV=production
      HOST_NAME=${config.sops.placeholder.aiometadata_host_name}
      DATABASE_URI=sqlite://addon/data/db.sqlite
      REDIS_URL=redis://127.0.0.1:6379
      ADMIN_KEY=${config.sops.placeholder.aiometadata_admin_key}
      ADDON_PASSWORD=${config.sops.placeholder.aiometadata_addon_password}
    '';
  };

  virtualisation.quadlet = {
    pods.stremio = {
      uid = fumovps.uid;
      podConfig.PodName = "stremio";
    };

    volumes = {
      aiostreams-data.uid = fumovps.uid;
      aiometadata-data.uid = fumovps.uid;
      aiometadata-redis.uid = fumovps.uid;
    };

    containers = {
      stremio-cloudflared = {
        uid = fumovps.uid;
        unitConfig.StartLimitIntervalSec = 0;
        serviceConfig = {
          Restart = "on-failure";
          RestartSec = "10s";
        };
        containerConfig = {
          ContainerName = "stremio-cloudflared";
          Pod = quadlet.pods.stremio.ref;
          Image = "docker.io/cloudflare/cloudflared:latest";
          AutoUpdate = "registry";
          Exec = "tunnel --no-autoupdate run";
          EnvironmentFile = [ config.sops.templates."stremio-cloudflared.env".path ];
        };
      };

      aiostreams = {
        uid = fumovps.uid;
        containerConfig = {
          ContainerName = "aiostreams";
          Pod = quadlet.pods.stremio.ref;
          Image = "ghcr.io/viren070/aiostreams:latest";
          AutoUpdate = "registry";
          HealthCmd = "/nodejs/bin/node /app/scripts/healthcheck.js";
          HealthStartPeriod = "30s";
          Notify = "healthy";
          EnvironmentFile = [ config.sops.templates."aiostreams.env".path ];
          Volume = [ "${quadlet.volumes.aiostreams-data.ref}:/app/data" ];
        };
      };

      aiometadata-redis = {
        uid = fumovps.uid;
        containerConfig = {
          ContainerName = "aiometadata-redis";
          Pod = quadlet.pods.stremio.ref;
          Image = "docker.io/library/redis:8-alpine";
          AutoUpdate = "registry";
          HealthCmd = "redis-cli ping";
          Notify = "healthy";
          Exec = "redis-server --appendonly yes --save 3600 1 --maxmemory 256mb --maxmemory-policy allkeys-lru";
          Volume = [ "${quadlet.volumes.aiometadata-redis.ref}:/data" ];
        };
      };

      aiometadata = {
        uid = fumovps.uid;
        unitConfig = {
          After = [ "${quadlet.containers.aiometadata-redis.serviceName}.service" ];
          Requires = [ "${quadlet.containers.aiometadata-redis.serviceName}.service" ];
        };
        containerConfig = {
          ContainerName = "aiometadata";
          Pod = quadlet.pods.stremio.ref;
          Image = "ghcr.io/cedya77/aiometadata:latest";
          AutoUpdate = "registry";
          HealthCmd = "/usr/bin/wget -q -T 5 --tries=1 --spider http://127.0.0.1:3232/health/live";
          HealthStartPeriod = "40s";
          Notify = "healthy";
          RunInit = true;
          EnvironmentFile = [ config.sops.templates."aiometadata.env".path ];
          Volume = [ "${quadlet.volumes.aiometadata-data.ref}:/app/addon/data" ];
        };
      };
    };
  };
}
