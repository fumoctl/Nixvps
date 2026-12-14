{ config, ... }:

{
  virtualisation.quadlet.containers.almalinux = {
    uid = config.users.users.fumovps.uid;
    containerConfig = {
      Image = "docker.io/library/almalinux:latest";
      Exec = "sleep infinity";
    };
  };
}
