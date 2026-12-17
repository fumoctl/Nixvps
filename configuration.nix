{ config
, lib
, pkgs
, modulesPath
, ...
}:

let
  sshKeys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOHca54EkXUDDTTyQAPUMrPcj/ZktrEc6JTFBn6wHoOf"
  ];
in
{
  imports = [
    (modulesPath + "/profiles/qemu-guest.nix")
  ];

  networking.hostName = "nixvps";
  networking.useDHCP = false;
  networking.useNetworkd = true;
  networking.enableIPv6 = true;

  systemd.network = {
    enable = true;
    networks."10-wan" = {
      matchConfig = {
        Name = "en* eth*";
        Type = "ether";
      };
      networkConfig = {
        DHCP = "ipv4";
        IPv6AcceptRA = false;
      };
      linkConfig = {
        RequiredForOnline = "routable";
        RequiredFamilyForOnline = "both";
      };
    };
  };

  sops = {
    defaultSopsFile = ./secrets.yaml;
    secrets = {
      ipv6_address = { };
      ipv6_gateway = { };
      fumovps_password_hash = {
        sopsFile = ./secrets/user.yaml;
        neededForUsers = true;
      };
    };
    templates."10-wan-ipv6.conf" = {
      path = "/run/systemd/network/10-wan.network.d/ipv6.conf";
      owner = "systemd-network";
      reloadUnits = [ "systemd-networkd.service" ];
      content = ''
        [Network]
        Address=${config.sops.placeholder.ipv6_address}

        [Route]
        Gateway=${config.sops.placeholder.ipv6_gateway}
        GatewayOnLink=yes
      '';
    };
  };
  time.timeZone = "UTC";

  boot.initrd.availableKernelModules = [
    "ahci"
    "ata_piix"
    "uhci_hcd"
    "xhci_pci"
    "virtio_blk"
    "virtio_pci"
    "virtio_scsi"
    "sd_mod"
    "sr_mod"
  ];
  boot.kernelModules = [ "tun" "wireguard" ];
  boot.kernelParams = [
    "console=tty0"
    "console=ttyS0,115200n8"
  ];

  boot.loader.grub = {
    enable = true;
    efiSupport = true;
    efiInstallAsRemovable = true;
  };

  hardware.graphics = {
    enable = true;
  };

  fonts.enableDefaultPackages = true;
  programs.xwayland.enable = true;

  # Declarative LibreWolf locked to local i2pd proxy (127.0.0.1:4444) with leak protections
  programs.firefox = {
    enable = true;
    package = pkgs.librewolf.override {
      extraPolicies = {
        # Override LibreWolf's bundled distribution/policies.json ("HttpsOnlyMode": "enabled")
        HttpsOnlyMode = "disallowed";
      };
    };
    autoConfig = ''
      lockPref("network.proxy.type", 1);
      lockPref("network.proxy.http", "127.0.0.1");
      lockPref("network.proxy.http_port", 4444);
      lockPref("network.proxy.ssl", "127.0.0.1");
      lockPref("network.proxy.ssl_port", 4444);
      lockPref("network.proxy.socks", "127.0.0.1");
      lockPref("network.proxy.socks_port", 4447);
      lockPref("network.proxy.socks_remote_dns", true);
      lockPref("network.proxy.no_proxies_on", "127.0.0.1");
      lockPref("network.proxy.share_proxy_settings", true);

      lockPref("media.peerconnection.enabled", false);
      lockPref("network.trr.mode", 5);
      lockPref("network.dns.disablePrefetch", true);
      lockPref("network.dns.disablePrefetchFromHTTPS", true);
      lockPref("network.predictor.enabled", false);
      lockPref("network.prefetch-next", false);
      lockPref("network.http.speculative-parallel-limit", 0);
      lockPref("captivedetect.canonicalURL", "");
      lockPref("network.captive-portal-service.enabled", false);
      lockPref("network.connectivity-service.enabled", false);

      lockPref("browser.fixup.domainsuffixwhitelist.i2p", true);
      lockPref("keyword.enabled", false);
      lockPref("browser.startup.homepage", "http://127.0.0.1:7070/");

      lockPref("dom.security.https_only_mode", false);
      lockPref("dom.security.https_only_mode_pbm", false);
      lockPref("dom.security.https_only_mode.upgrade_local", false);
      lockPref("dom.security.https_only_mode.upgrade_onion", false);
      lockPref("dom.security.https_only_mode_ever_enabled", false);
      lockPref("dom.security.https_only_mode_ever_enabled_pbm", false);
      lockPref("dom.security.https_first", false);
      lockPref("dom.security.https_first_pbm", false);
      lockPref("dom.security.https_first_schemeless", false);
      lockPref("dom.security.https_first_for_unknown_suffixes", false);
      lockPref("dom.security.https_first_for_local_addresses", false);
      lockPref("dom.security.https_first_for_custom_ports", false);
      lockPref("security.insecure_connection_text.enabled", false);
      lockPref("security.insecure_connection_text.pbmode.enabled", false);
      lockPref("security.insecure_field_warning.ignore_local_ip_address", true);
      lockPref("security.warn_submit_secure_to_insecure", false);
      lockPref("security.mixed_content.upgrade_display_content", false);
    '';
  };

  services.qemuGuest.enable = true;

  networking.firewall = {
    enable = true;
    allowedTCPPorts = [
      22
      80
      443
    ];
  };

  services.fail2ban.enable = true;

  boot.kernel.sysctl = {
    "net.ipv4.tcp_syncookies" = 1;
    "net.ipv4.conf.all.rp_filter" = 2;
    "net.ipv4.conf.default.rp_filter" = 2;
    "net.ipv4.conf.all.accept_redirects" = 0;
    "net.ipv4.conf.default.accept_redirects" = 0;
    "net.ipv6.conf.all.accept_redirects" = 0;
    "net.ipv6.conf.default.accept_redirects" = 0;
    "net.ipv4.conf.all.send_redirects" = 0;
    "net.ipv4.icmp_echo_ignore_broadcasts" = 1;
    "net.ipv4.icmp_ignore_bogus_error_responses" = 1;

    "net.ipv4.ip_forward" = 1;
    "net.ipv6.conf.all.forwarding" = 1;
    "fs.inotify.max_user_watches" = 524288;
    "fs.inotify.max_user_instances" = 8192;
  };

  systemd.services."user@".serviceConfig.Delegate = "cpu cpuset io memory pids";

  systemd.user.services.antigravity-cli-daemon = {
    description = "Antigravity CLI remote-control daemon";
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    wantedBy = [ "default.target" ];
    path = [ "/run/wrappers" "/run/current-system/sw" ];
    unitConfig = {
      ConditionUser = config.users.users.fumovps.name;
      StartLimitIntervalSec = 0;
    };
    serviceConfig = {
      Type = "simple";
      WorkingDirectory = "%h";
      ExecStart = "${lib.getExe pkgs.antigravity-cli} remote-control serve";
      Restart = "on-failure";
      RestartSec = "10s";
      RestartPreventExitStatus = 3;
      TimeoutStopSec = "30s";
    };
  };

  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "prohibit-password";
      StreamLocalBindUnlink = "yes";
    };
  };

  users.mutableUsers = false;

  users.users.fumovps = {
    isNormalUser = true;
    uid = 1000;
    hashedPasswordFile = config.sops.secrets.fumovps_password_hash.path;
    shell = pkgs.zsh;
    linger = true;
    autoSubUidGidRange = true;
    extraGroups = [
      "wheel"
      "podman"
      "docker"
    ];
    openssh.authorizedKeys.keys = sshKeys;
    packages = with pkgs; [ ];
  };

  users.groups.fumovps = { };

  users.users.root.openssh.authorizedKeys.keys = sshKeys;

  programs.zsh = {
    enable = true;
    interactiveShellInit = "zsh-newuser-install() { :; }";
    autosuggestions.enable = true;
    syntaxHighlighting.enable = true;
    ohMyZsh = {
      enable = true;
      theme = "robbyrussell";
      plugins = [
        "git"
        "sudo"
        "docker"
        "kubectl"
      ];
    };
  };

  

  nix.settings = {
    experimental-features = [
      "nix-command"
      "flakes"
    ];
    trusted-users = [
      "root"
      "@wheel"
    ];
    auto-optimise-store = true;
  };

  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 14d";
  };

  system.autoUpgrade = {
    enable = true;
    flake = "github:fumoctl/nixvps#vps";
    upgrade = false;
    dates = "04:00";
    randomizedDelaySec = "30min";
    allowReboot = true;
    rebootWindow = {
      lower = "03:55";
      upper = "05:30";
    };
  };

  environment.sessionVariables = {
    NIXOS_OZONE_WL = "1";
    MOZ_ENABLE_WAYLAND = "1";
  };

  nixpkgs.config.allowUnfree = true;

  environment.systemPackages = with pkgs; [
    antigravity-cli
    fastfetch
    htop
    ncdu
    ptyxis
    neovim
    micro-full
    nano
    git
    curl
    tmux
    rclone
    python3
    waypipe
    cage
    xwayland-satellite
    mullvad-browser
  ];

  programs.nix-ld = {
    enable = true;
    libraries = with pkgs; [ ];
  };
  
  documentation.man.cache.enable = true;

  system.stateVersion = "26.11";
}
