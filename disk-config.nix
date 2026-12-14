{ lib
, ...
}:

{
  disko.devices = {
    disk.main = {
      # Netcup Root-Server primary VirtIO disk (/dev/vda; use /dev/sda if SCP disk driver is set to SCSI)
      device = lib.mkDefault "/dev/vda";
      type = "disk";

      content = {
        type = "gpt";

        partitions = {
          boot = {
            priority = 1;
            size = "1M";
            type = "EF02";
          };

          ESP = {
            size = "512M";
            type = "EF00";
            content = {
              type = "filesystem";
              format = "vfat";
              mountpoint = "/boot";
              mountOptions = [ "umask=0077" ];
            };
          };

          root = {
            size = "100%";
            content = {
              type = "btrfs";
              extraArgs = [ "-f" ];
              subvolumes = {
                "/@" = {
                  mountpoint = "/";
                  mountOptions = [ "compress=zstd" "noatime" ];
                };
                "/@home" = {
                  mountpoint = "/home";
                  mountOptions = [ "compress=zstd" "noatime" ];
                };
                "/@snapshots" = {
                  mountpoint = "/.snapshots";
                  mountOptions = [ "compress=zstd" "noatime" ];
                };
                "/@nix" = {
                  mountpoint = "/nix";
                  mountOptions = [ "compress=zstd" "noatime" ];
                };
                "/@swap" = {
                  mountpoint = "/.swapvol";
                  swap.swapfile.size = "2048M";
                };
              };
            };
          };
        };
      };
    };
  };
}
