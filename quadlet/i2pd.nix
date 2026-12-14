{ config
, pkgs
, ...
}:

let
  inherit (config.users.users) fumovps;
  inherit (config.virtualisation) quadlet;
  routerPort = 24567;

  i2pdConf = pkgs.writeText "i2pd.conf" ''
    log = stdout
    loglevel = warn

    ipv4 = true
    ipv6 = true
    port = ${toString routerPort}
    bandwidth = X

    [ntcp2]
    enabled = true
    published = true
    port = ${toString routerPort}

    [ssu2]
    enabled = true
    published = true
    port = ${toString routerPort}

    [http]
    enabled = true
    address = 0.0.0.0
    port = 7070
    strictheaders = false

    [httpproxy]
    enabled = true
    address = 0.0.0.0
    port = 4444

    [socksproxy]
    enabled = true
    address = 0.0.0.0
    port = 4447

    [sam]
    enabled = false

    [upnp]
    enabled = false

    [reseed]
    verify = true
  '';
in
{
  sops.secrets = {
    i2pd_tunnel_name.sopsFile = ../secrets/i2pd.yaml;
    i2pd_site_key = {
      sopsFile = ../secrets/i2pd-site.dat;
      format = "binary";
      owner = fumovps.name;
      mode = "0400";
    };
  };

  sops.templates."i2pd-tunnels.conf" = {
    owner = fumovps.name;
    mode = "0400";
    content = ''
      [${config.sops.placeholder.i2pd_tunnel_name}]
      type = http
      host = 127.0.0.1
      port = 8080
      inport = 80
      keys = eepsite.dat
    '';
  };

  networking.firewall = {
    allowedTCPPorts = [ routerPort ];
    allowedUDPPorts = [ routerPort ];
  };

  virtualisation.quadlet = {
    pods.i2pd = {
      uid = fumovps.uid;
      podConfig = {
        PodName = "i2pd";
        PublishPort = [
          "${toString routerPort}:${toString routerPort}/tcp"
          "${toString routerPort}:${toString routerPort}/udp"
          "127.0.0.1:7070:7070/tcp"
          "127.0.0.1:4444:4444/tcp"
          "127.0.0.1:4447:4447/tcp"
        ];
      };
    };

    volumes = {
      i2pd-data.uid = fumovps.uid;
      i2pd-site.uid = fumovps.uid;
    };

    containers = {
      i2pd-router = {
        uid = fumovps.uid;
        containerConfig = {
          ContainerName = "i2pd-router";
          Pod = quadlet.pods.i2pd.ref;
          Image = "docker.io/purplei2p/i2pd:latest";
          AutoUpdate = "registry";
          # Container UID 0 maps to rootless host fumovps (1000), allowing read of the 0400 SOPS key
          User = "0:0";
          HealthCmd = "wget -q -T 5 -O /dev/null http://127.0.0.1:7070/";
          HealthStartPeriod = "30s";
          Notify = "healthy";
          Volume = [
            "${quadlet.volumes.i2pd-data.ref}:/home/i2pd/data"
            "${i2pdConf}:/home/i2pd/data/i2pd.conf:ro"
            "${config.sops.templates."i2pd-tunnels.conf".path}:/home/i2pd/data/tunnels.conf:ro"
            "${config.sops.secrets.i2pd_site_key.path}:/home/i2pd/data/eepsite.dat:ro"
          ];
        };
      };

      i2pd-site = {
        uid = fumovps.uid;
        containerConfig = {
          ContainerName = "i2pd-site";
          Pod = quadlet.pods.i2pd.ref;
          Image = "docker.io/library/caddy:2-alpine";
          AutoUpdate = "registry";
          Entrypoint = "/bin/sh";
          Exec = ''-c "[ -f /srv/index.html ] || printf '<!doctype html><html><body><h1>It works on I2P</h1></body></html>\n' > /srv/index.html; exec caddy file-server --root /srv --listen 127.0.0.1:8080"'';
          HealthCmd = "wget -q -T 5 --tries=1 --spider http://127.0.0.1:8080/";
          HealthStartPeriod = "15s";
          Notify = "healthy";
          Volume = [
            "${quadlet.volumes.i2pd-site.ref}:/srv"
          ];
        };
      };
    };
  };
}
