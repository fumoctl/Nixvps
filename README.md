# Nixvps

My NixOS config for my OVHcloud VPS

## SSH with port exposing

```bash
waypipe -c lz4 ssh -i ~/.ssh/fumossh.key -L 9090:localhost:9090 [user]@[IP_ADDRESS]
```

## Install / Deploy (`nixos-anywhere`)

Provision the OVHcloud VPS with Debian/Ubuntu (disk is `/dev/sda`; in OVH Rescue Mode `/dev/sda` is the rescue image and the VPS disk shifts to `/dev/sdb`).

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
  for f in secrets.yaml secrets/*.yaml; do sops updatekeys -y "$f"; done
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
  for f in secrets.yaml secrets/*.yaml; do sops updatekeys -y "$f"; done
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
