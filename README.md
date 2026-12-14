# Nixvps

My NixOS config for my Netcup Root-Server

## SSH with port exposing

```bash
waypipe -c lz4 ssh -i ~/.ssh/fumossh.key -L 9090:localhost:9090 [user]@[IP_ADDRESS]
```

## Install / Deploy (`nixos-anywhere`)

Provision the Netcup Root-Server with Debian/Ubuntu (default VirtIO disk is `/dev/vda`; `/dev/sda` if SCSI is selected in Netcup SCP). Netcup IPv6 uses `<PREFIX>::1/64` with gateway `fe80::1` in `secrets.yaml`.

If `~/.ssh/fumossh.key` is passphrase-protected, load it into `ssh-agent` once first so `nixos-anywhere` / `nixos-rebuild` won't prompt repeatedly:

```bash
eval "$(ssh-agent -s)"   # only needed if ssh-agent isn't already running
ssh-add ~/.ssh/fumossh.key
```

### Option A: One-shot install (secrets + tunnels work on first boot)

Pre-generate the VPS SSH host key locally, rekey SOPS for it, and inject it with `--extra-files`:

```bash
tmp=$(mktemp -d)
chmod 755 "$tmp"
install -d -m755 "$tmp/etc" "$tmp/etc/ssh"
ssh-keygen -t ed25519 -N "" -f "$tmp/etc/ssh/ssh_host_ed25519_key"

# 1. Copy this age1... public key into .sops.yaml as `&vps` and uncomment `- *vps`:
ssh-to-age -i "$tmp/etc/ssh/ssh_host_ed25519_key.pub"

# 2. Rekey all SOPS files for both *admin and *vps:
(
  export SOPS_AGE_KEY="$(ssh-to-age -private-key -i ~/.ssh/fumossh.key)"
  for f in secrets.yaml secrets/*.yaml secrets/*.dat; do sops updatekeys -y "$f"; done
)

# 3. Install NixOS with the pre-authorized host key, then wipe the temp dir:
nix run github:nix-community/nixos-anywhere -- \
  --extra-files "$tmp" \
  --flake .#vps \
  --ssh-option "IdentityFile=~/.ssh/fumossh.key" \
  [user]@[IP_ADDRESS]
rm -rf "$tmp"
```

### Option B: Install first, rekey SOPS after first boot

```bash
nix run github:nix-community/nixos-anywhere -- \
  --flake .#vps \
  --ssh-option "IdentityFile=~/.ssh/fumossh.key" \
  [user]@[IP_ADDRESS]
```

Then scan the newly generated VPS host key, add `&vps` / `*vps` to `.sops.yaml`, rekey, and switch:

```bash
ssh-keyscan -t ed25519 [IP_ADDRESS] | ssh-to-age
(
  export SOPS_AGE_KEY="$(ssh-to-age -private-key -i ~/.ssh/fumossh.key)"
  for f in secrets.yaml secrets/*.yaml secrets/*.dat; do sops updatekeys -y "$f"; done
)
NIX_SSHOPTS="-i ~/.ssh/fumossh.key" nixos-rebuild switch --flake .#vps --target-host root@[IP_ADDRESS]
```

## Edit Secrets (`sops-nix`)

If `~/.ssh/fumossh.key` is passphrase-protected (`ssh-to-age` requires `-stdinpass`):

```bash
printf 'SSH passphrase: ' && read -rs pass && echo && \
  SOPS_AGE_KEY="$(printf '%s\n' "$pass" | ssh-to-age -private-key -stdinpass -i ~/.ssh/fumossh.key)" \
  sops secrets/stremio.yaml; unset pass
```

If `~/.ssh/fumossh.key` has no passphrase:

```bash
SOPS_AGE_KEY="$(ssh-to-age -private-key -i ~/.ssh/fumossh.key)" sops secrets.yaml
SOPS_AGE_KEY="$(ssh-to-age -private-key -i ~/.ssh/fumossh.key)" sops secrets/stremio.yaml
SOPS_AGE_KEY="$(ssh-to-age -private-key -i ~/.ssh/fumossh.key)" sops secrets/backups.yaml
```

## Backups (`restic` + Google Drive) & Btrfs Snapshots

- **Local Btrfs snapshots (`/.snapshots`):** Taken automatically before every container auto-update (`23:55` UTC) and NixOS auto-upgrade (`04:00` UTC), keeping the 7 newest `root-*` and `home-*` read-only snapshots.
- **Google Drive off-site backups (`03:00` UTC):** `zstd`-compressed, deduplicated, AES-256-encrypted Restic snapshots of a frozen Btrfs `/home` snapshot (`restic_password` is pre-generated in `secrets/backups.yaml`; make sure to save `restic_password` in your password manager too!).

### One-time Google Drive authorization
1. On your local machine (with a browser), run `rclone config`, create a new remote named **`gdrive`**, pick **`drive`** (Google Drive), and choose scope `drive.file` (access only files created by rclone).
2. Copy the `[gdrive]` block from `~/.config/rclone/rclone.conf` and paste it under `rclone_gdrive_config: |` in `secrets/backups.yaml`:
   ```yaml
   restic_password: "..."
   rclone_gdrive_config: |
     [gdrive]
     type = drive
     scope = drive.file
     token = {"access_token":...}
   ```
3. Push/apply the config, then test or inspect backups anytime on the VPS:
   ```bash
   sudo systemctl start restic-backups-gdrive.service
   sudo restic-gdrive snapshots
   sudo ls -la /.snapshots
   ```

## Update

```bash
nix flake update
```

```bash
NIX_SSHOPTS="-i ~/.ssh/fumossh.key" nixos-rebuild switch \
  --flake .#vps \
  --target-host root@[IP_ADDRESS]
```

If you want to build remotely you can also use:
```bash
ssh -i ~/.ssh/fumossh.key root@[IP_ADDRESS] "
  nixos-rebuild switch --flake github:fumoctl/nixvps#vps
"
```

## sshuttle
```bash
sshuttle -r [user]@[IP_ADDRESS] 0/0 --ssh-cmd 'ssh -i ~/.ssh/fumossh.key' --python python3
```
