# AGENTS.md — Repository Rules & Operations Guide

This repository is public-safe by design. Every agent and contributor working in this repository MUST follow these rules.

## 1. Strict Never-Commit Rules

Never commit any of the following in plaintext across `.nix`, `.md`, comments, or commit messages:

- **Real domain names, subdomains, or public URLs** (Cloudflare Universal SSL uses wildcard certificates, so keeping subdomains out of git prevents public discovery). Store `BASE_URL`, `HOST_NAME`, and domain values inside SOPS (`secrets/<stack>.yaml`) and use generic placeholders (`example.com`, `[IP_ADDRESS]`) in docs.
- **Server IPv4 / IPv6 addresses or gateways** (use `secrets.yaml` via `sops-nix`).
- **Passwords, password hashes (`$6$`, `$y$`, etc.), usernames, API keys, encryption keys, OAuth client IDs/secrets/tokens, Restic passwords, or Cloudflare Tunnel tokens**.
- **Plaintext secrets in Nix expressions** — anything interpolated outside `config.sops.placeholder.*` lands world-readable in `/nix/store`. Always render secrets at runtime into `/run/secrets/...` via `sops.templates` or `sops.secrets`.

### Mandatory Pre-Commit Check (Agents MUST Run Before Every Commit/Push)

Before running `git commit`, `git push`, or telling the user a change is safe to commit, every agent **MUST** check all modified, staged, and untracked files to verify that **nothing sensitive is being committed unencrypted**:

1. **Verify every SOPS file is encrypted and contains zero plaintext values:**
   ```bash
   for f in secrets.yaml secrets/*.yaml secrets/*.dat; do sops filestatus "$f"; done
   awk '/^sops:/{nextfile} /:/ {if ($0 !~ /ENC\[AES256_GCM,/) { print "UNENCRYPTED: " FILENAME ":" NR; exit 1 }}' secrets.yaml secrets/*.yaml
   ```
   Every SOPS file must report `{"encrypted":true}`, and every key value above `sops:` must be `ENC[AES256_GCM,...]`.
2. **Inspect `git status` and `git diff` (staged + unstaged)** for accidental plaintext leaks: real domain names/subdomains, IPv4/IPv6 addresses, private keys (`BEGIN ... PRIVATE KEY`, `AGE-SECRET-KEY`), OAuth tokens/client secrets, password hashes, or unencrypted `.env`/`.conf`/`.yaml` files.
3. **Hard stop on any finding:** If any sensitive value appears unencrypted anywhere in the working tree or staged diff, **do NOT commit or push** — encrypt it with SOPS or remove it first, then re-run the check.

---

## 2. Managing Secrets (`sops-nix`)

### File layout
- `.sops.yaml` — public `age` recipients (`*admin` derived from the admin `ssh-ed25519` key, plus `*vps` for the server's SSH host key). Covers `secrets.yaml`, `secrets/*.yaml`, and `secrets/*.dat`.
- `secrets.yaml` — host-level secrets (e.g., static IPv6 address and gateway).
- `secrets/<stack>.yaml` — per-stack application secrets, tunnel tokens, and public domain URLs.

### View or edit an existing secret file
Convert your SSH private key on the fly with `ssh-to-age` (use `-stdinpass` when `fumossh.key` is passphrase-protected):

```bash
printf 'SSH passphrase: ' && read -rs pass && echo && \
  SOPS_AGE_KEY="$(printf '%s\n' "$pass" | ssh-to-age -private-key -stdinpass -i ~/.ssh/fumossh.key)" \
  sops secrets/<stack>.yaml; unset pass
```

*(Or without a passphrase: `SOPS_AGE_KEY="$(ssh-to-age -private-key -i ~/.ssh/fumossh.key)" sops secrets/<stack>.yaml`. Never write `SOPS_AGE_KEY` to disk inside the repository.)*

### Create a brand-new secret file (no private key needed)
Encrypting a **new** `secrets/<stack>.yaml` only uses the public `age1...` recipients in `.sops.yaml`. Pipe directly from stdin so plaintext never touches disk:

```bash
sops --encrypt \
  --filename-override secrets/<stack>.yaml \
  --input-type yaml \
  --output-type yaml \
  /dev/stdin > secrets/<stack>.yaml <<'EOF'
stack_tunnel_token: "..."
app_base_url: "https://app.example.com"
app_secret_key: "..."
EOF
```

### Add or rotate the VPS host key (`&vps`)
For the VPS to decrypt secrets on boot (`sops-install-secrets`), its `/etc/ssh/ssh_host_ed25519_key.pub` must be registered in `.sops.yaml`:

1. Fetch the host's `age` public key:
   ```bash
   ssh-keyscan -t ed25519 [IP_ADDRESS] | ssh-to-age
   ```
2. Add/uncomment `- &vps age1...` and `- *vps` in `.sops.yaml`.
3. Re-encrypt all secret files for both `*admin` and `*vps`:
   ```bash
   (
     export SOPS_AGE_KEY="$(ssh-to-age -private-key -i ~/.ssh/fumossh.key)"
     for f in secrets.yaml secrets/*.yaml secrets/*.dat; do sops updatekeys -y "$f"; done
   )
   ```

---

## 3. Self-Hosted Quadlet + Cloudflare Tunnel Conventions

`containers.nix` automatically imports every `.nix` file under `quadlet/`. When adding a new self-hosted stack (`quadlet/<stack>.nix`):

1. **Rootless execution:** Run all pods, volumes, and containers under `fumovps` (`uid = config.users.users.fumovps.uid;`).
2. **One Quadlet Pod per stack (`pods.<stack>`):**
   - Put the app container(s), backing services (e.g., Redis/Postgres), and a dedicated `<stack>-cloudflared` container inside `virtualisation.quadlet.pods.<stack>`.
   - Containers in the pod share `127.0.0.1` loopback (`http://127.0.0.1:<port>`) and start/stop together via `systemctl --user start|stop|restart <stack>-pod.service`.
   - Do **not** publish host ports (`PublishPort`) unless explicitly requested.
3. **Runtime `EnvironmentFile` secrets:**
   - Render env files with `sops.templates."<service>.env"` (`owner = config.users.users.fumovps.name; mode = "0400";`) and pass `EnvironmentFile = [ config.sops.templates."<service>.env".path ];`.
   - Pass the tunnel token via `TUNNEL_TOKEN=...` in `<stack>-cloudflared.env` with `Exec = "tunnel --no-autoupdate run";` (never pass `--token` on `Exec` CLI args).
4. **Safe auto-updates:**
   - Set `AutoUpdate = "registry";` on registry-backed containers.
   - Pair stateful apps with `Notify = "healthy";` (adding `HealthCmd` if the image lacks an OCI `HEALTHCHECK`) so `podman auto-update` automatically rolls back broken image updates.
5. **Cloudflare MCP wiring:**
   - Create a dedicated remotely-managed Cloudflare Tunnel (`config_src: "cloudflare"`) named `<stack>`.
   - Point tunnel ingress rules at `http://127.0.0.1:<port>` with a trailing `{ "service": "http_status:404" }` catch-all.
   - Create proxied `CNAME` DNS records pointing to `<tunnel-id>.cfargotunnel.com`.
   - Store the resulting tunnel token and public hostname URLs exclusively in `secrets/<stack>.yaml`.

---

## 4. Verification Before Commit

Nix flakes ignore untracked files. Stage new files with intent-to-add (`git add -N`) and build `/etc` (which runs both Podman's `quadlet` unit generator and `sops-nix`'s build-time secret checks):

```bash
git add -N quadlet/<stack>.nix secrets/<stack>.yaml AGENTS.md
nix build --no-link .#nixosConfigurations.vps.config.system.build.etc
```
