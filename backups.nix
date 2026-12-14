{ config
, pkgs
, ...
}:

let
  sopsFile = ./secrets/backups.yaml;
  rcloneStateDir = "/var/lib/restic-rclone";
  rcloneConf = "${rcloneStateDir}/rclone.conf";
in
{
  sops.secrets = {
    restic_password.sopsFile = sopsFile;
    rclone_gdrive_config.sopsFile = sopsFile;
  };

  services.btrfs.autoScrub = {
    enable = true;
    interval = "monthly";
    fileSystems = [ "/" ];
  };

  systemd.tmpfiles.rules = [
    "d /.snapshots 0700 root root -"
    "d ${rcloneStateDir} 0700 root root -"
  ];

  # Read-only Btrfs snapshots of / and /home before container and OS updates (keeps last 7)
  systemd.services.btrfs-pre-update-snapshot = {
    description = "Create read-only Btrfs snapshots before updates";
    serviceConfig.Type = "oneshot";
    path = with pkgs; [ btrfs-progs coreutils findutils ];
    script = ''
      set -euo pipefail
      ts="$(date -u +%Y%m%dT%H%M%SZ)"
      btrfs subvolume snapshot -r / "/.snapshots/root-$ts"
      btrfs subvolume snapshot -r /home "/.snapshots/home-$ts"

      for prefix in root home; do
        ls -1dt "/.snapshots/$prefix-"* 2>/dev/null | tail -n +8 | while read -r old; do
          btrfs subvolume delete "$old"
        done
      done
    '';
  };

  # Runs 5 minutes before quadlet-update.timer (00:00 UTC)
  systemd.timers.btrfs-pre-update-snapshot = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "*-*-* 23:55:00";
      Persistent = true;
    };
  };

  # Also trigger a fresh Btrfs snapshot right before NixOS system.autoUpgrade
  systemd.services.nixos-upgrade = {
    wants = [ "btrfs-pre-update-snapshot.service" ];
    after = [ "btrfs-pre-update-snapshot.service" ];
  };

  # Encrypted, zstd-compressed, deduplicated backups to Google Drive from a frozen Btrfs snapshot
  services.restic.backups.gdrive = {
    initialize = true;
    repository = "rclone:gdrive:nixvps-backups";
    passwordFile = config.sops.secrets.restic_password.path;
    rcloneConfigFile = rcloneConf;
    extraBackupArgs = [
      "--compression"
      "max"
      "--tag"
      "automated"
    ];
    pruneOpts = [
      "--keep-daily 7"
      "--keep-weekly 4"
      "--keep-monthly 6"
    ];
    timerConfig = {
      OnCalendar = "03:00";
      RandomizedDelaySec = "15min";
      Persistent = true;
    };
    backupPrepareCommand = ''
      set -euo pipefail
      secret_cfg="${config.sops.secrets.rclone_gdrive_config.path}"
      new_hash="$(${pkgs.coreutils}/bin/sha256sum "$secret_cfg" | ${pkgs.coreutils}/bin/cut -d' ' -f1)"
      old_hash="$(cat "${rcloneConf}.sha256" 2>/dev/null || true)"
      if [ ! -s "${rcloneConf}" ] || [ "$new_hash" != "$old_hash" ]; then
        ${pkgs.coreutils}/bin/install -m 0600 "$secret_cfg" "${rcloneConf}"
        printf '%s\n' "$new_hash" > "${rcloneConf}.sha256"
      fi

      if [ -e /.snapshots/restic-home ]; then
        ${pkgs.btrfs-progs}/bin/btrfs subvolume delete /.snapshots/restic-home
      fi
      ${pkgs.btrfs-progs}/bin/btrfs subvolume snapshot -r /home /.snapshots/restic-home
    '';
    dynamicFilesFrom = ''
      for p in \
        /.snapshots/restic-home/fumovps/.local/share/containers/storage/volumes \
        /.snapshots/restic-home/fumovps/.gemini
      do
        if [ -e "$p" ]; then
          echo "$p"
        fi
      done
    '';
    backupCleanupCommand = ''
      if [ -e /.snapshots/restic-home ]; then
        ${pkgs.btrfs-progs}/bin/btrfs subvolume delete /.snapshots/restic-home || true
      fi
    '';
  };

  systemd.services.restic-backups-gdrive = {
    path = with pkgs; [ rclone btrfs-progs coreutils ];
    # Skip cleanly until the [gdrive] rclone block is populated in secrets/backups.yaml
    unitConfig.ConditionFileNotEmpty = config.sops.secrets.rclone_gdrive_config.path;
  };
}
