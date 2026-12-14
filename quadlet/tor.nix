{ config
, pkgs
, ...
}:

let
  inherit (config.users.users) fumovps;
  inherit (config.virtualisation) quadlet;
  orPort = 9001;

  torrc = pkgs.writeText "torrc" ''
    DataDirectory /var/lib/tor
    Log notice stdout

    # Non-exit middle relay only (zero exit traffic)
    ORPort ${toString orPort}
    ExitRelay 0
    ExitPolicy reject *:*
    SocksPort 0

    # Balanced cap (~15-16 TB bidirectional/month; Tor counts AccountingMax per direction)
    RelayBandwidthRate 5 MBytes
    RelayBandwidthBurst 10 MBytes
    AccountingStart month 1 00:00
    AccountingMax 8 TBytes
  '';

  torImage = pkgs.dockerTools.buildLayeredImage {
    name = "nix-tor-relay";
    tag = "latest";
    contents = [
      pkgs.tor
      pkgs.coreutils
      pkgs.bashInteractive
      pkgs.dockerTools.caCertificates
      (pkgs.dockerTools.fakeNss.override {
        extraPasswdLines = [ "tor:x:1000:1000:Tor Relay:/var/lib/tor:/bin/false" ];
        extraGroupLines = [ "tor:x:1000:" ];
      })
    ];
    extraCommands = ''
      mkdir -p tmp var/lib/tor
      chmod 1777 tmp
    '';
    config = {
      Entrypoint = [
        "${pkgs.bashInteractive}/bin/bash"
        "-c"
        "chmod 0700 /var/lib/tor && exec ${pkgs.tor}/bin/tor -f /etc/tor/torrc"
      ];
    };
  };
in
{
  networking.firewall.allowedTCPPorts = [ orPort ];

  virtualisation.quadlet = {
    volumes.tor-data.uid = fumovps.uid;

    containers.tor-relay = {
      uid = fumovps.uid;
      imagePackage = torImage;
      containerConfig = {
        ContainerName = "tor-relay";
        PublishPort = [ "${toString orPort}:${toString orPort}/tcp" ];
        Volume = [
          "${quadlet.volumes.tor-data.ref}:/var/lib/tor"
          "${torrc}:/etc/tor/torrc:ro"
        ];
      };
    };
  };
}
