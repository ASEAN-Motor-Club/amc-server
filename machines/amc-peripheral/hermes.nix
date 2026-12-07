{
  config,
  pkgs,
  ...
}: let
  # Pinned upstream git revision for reproducible builds.
  # Update this string and re-deploy to build a new Hermes image.
  # Use a branch name (e.g. "main") or a commit hash.
  hermesRev = "v0.23.6";

  # ── GitHub App (asean-coding-agent[bot]) ────────────────────────────
  # Reused from the opencode agent. Gives Hermes push access + `gh` (PRs,
  # Actions) with auto-refreshing 1h installation tokens. The App key is
  # mounted into the container at /opt/data/.github-app-key; the helpers
  # below generate JWTs signed with it and exchange them for tokens.
  githubAppId = "2922326";
  githubInstallationId = "111712229";

  git-credential-github-app = pkgs.writeShellScriptBin "git-credential-github-app" ''
    set -euo pipefail
    [[ "''${1:-}" == "get" ]] || exit 0
    while IFS='=' read -r key value; do
      case "$key" in host) HOST="$value" ;; esac
    done
    [[ "''${HOST:-}" == "github.com" ]] || exit 0
    b64url() { ${pkgs.openssl}/bin/openssl base64 -e -A | ${pkgs.coreutils}/bin/tr '+/' '-_' | ${pkgs.coreutils}/bin/tr -d '='; }
    NOW=$(${pkgs.coreutils}/bin/date +%s)
    IAT=$((NOW - 60))
    EXP=$((NOW + 600))
    HEADER=$(echo -n '{"alg":"RS256","typ":"JWT"}' | b64url)
    PAYLOAD=$(echo -n "{\"iat\":$IAT,\"exp\":$EXP,\"iss\":\"${githubAppId}\"}" | b64url)
    SIGNATURE=$(echo -n "$HEADER.$PAYLOAD" | ${pkgs.openssl}/bin/openssl dgst -sha256 -sign /opt/data/.github-app-key | b64url)
    JWT="$HEADER.$PAYLOAD.$SIGNATURE"
    RESPONSE=$(${pkgs.curl}/bin/curl -sf -X POST \
      -H "Authorization: Bearer $JWT" \
      -H "Accept: application/vnd.github+json" \
      "https://api.github.com/app/installations/${githubInstallationId}/access_tokens" 2>&1) || {
      echo "ERROR: GitHub API request failed: $RESPONSE" >&2
      exit 1
    }
    TOKEN=$(echo "$RESPONSE" | ${pkgs.jq}/bin/jq -r '.token')
    if [[ "$TOKEN" == "null" || -z "$TOKEN" ]]; then
      echo "ERROR: Failed to extract token from response: $RESPONSE" >&2
      exit 1
    fi
    echo "protocol=https"
    echo "host=github.com"
    echo "username=x-access-token"
    echo "password=$TOKEN"
  '';

  gh-token = pkgs.writeShellScriptBin "gh-token" ''
    set -euo pipefail
    b64url() { ${pkgs.openssl}/bin/openssl base64 -e -A | ${pkgs.coreutils}/bin/tr '+/' '-_' | ${pkgs.coreutils}/bin/tr -d '='; }
    NOW=$(${pkgs.coreutils}/bin/date +%s)
    IAT=$((NOW - 60))
    EXP=$((NOW + 600))
    HEADER=$(echo -n '{"alg":"RS256","typ":"JWT"}' | b64url)
    PAYLOAD=$(echo -n "{\"iat\":$IAT,\"exp\":$EXP,\"iss\":\"${githubAppId}\"}" | b64url)
    SIGNATURE=$(echo -n "$HEADER.$PAYLOAD" | ${pkgs.openssl}/bin/openssl dgst -sha256 -sign /opt/data/.github-app-key | b64url)
    JWT="$HEADER.$PAYLOAD.$SIGNATURE"
    RESPONSE=$(${pkgs.curl}/bin/curl -sf -X POST \
      -H "Authorization: Bearer $JWT" \
      -H "Accept: application/vnd.github+json" \
      "https://api.github.com/app/installations/${githubInstallationId}/access_tokens" 2>&1) || {
      echo "ERROR: GitHub API request failed: $RESPONSE" >&2
      exit 1
    }
    TOKEN=$(echo "$RESPONSE" | ${pkgs.jq}/bin/jq -r '.token')
    if [[ "$TOKEN" == "null" || -z "$TOKEN" ]]; then
      echo "ERROR: Failed to extract token from response: $RESPONSE" >&2
      exit 1
    fi
    echo "$TOKEN"
  '';
in {
  # ── Podman (OCI runtime) ─────────────────────────────────────────────
  virtualisation.podman = {
    enable = true;
    defaultNetwork.settings.dns_enabled = true;
  };
  virtualisation.oci-containers.backend = "podman";

  # ── Dedicated system user ────────────────────────────────────────────
  # UID/GID must match the container's hermes user (10000:10000) so the
  # volume-mounted /var/lib/hermes-agent is traversable by the process
  # inside the container.  Without this, the container (UID 10000) cannot
  # create or modify files in directories owned by the host user.
  users.groups.hermes = {gid = 10000;};
  users.users.hermes = {
    isSystemUser = true;
    uid = 10000;
    group = "hermes";
    home = "/var/lib/hermes-agent";
    createHome = false; # managed by tmpfiles below
    shell = pkgs.bash;
  };

  # ── Persistent state ─────────────────────────────────────────────────
  # Single catch-all volume: /var/lib/hermes-agent → /opt/data (= $HERMES_HOME).
  # This matches the upstream Dockerfile/docker-compose pattern:
  #   VOLUME [ "/opt/data" ]
  #   volumes: - ~/.hermes:/opt/data
  # Every file Hermes writes under $HERMES_HOME (state.db, discord_threads.json,
  # auth.json, kanban.db, sessions/, skills/, etc.) is persisted automatically.
  # No need to enumerate individual files — any new state file Hermes adds in
  # a future version just works.
  systemd.tmpfiles.rules = [
    # Host-side symlink for git alternates compatibility.
    "L /opt/data 0755 root root - /var/lib/hermes-agent"
    "d /var/lib/hermes-agent           0750 hermes hermes -"
    # .env must pre-exist for the individual bind mount to work
    "f /var/lib/hermes-agent/.env      0640 hermes hermes -"
    # Nanobot shared knowledge base (FAQ, platform docs)
    "d /opt/nanobot                     0755 hermes hermes -"
    "d /opt/nanobot/shared-skills       0755 hermes hermes -"
  ];

  # ── Ragenix secrets ──────────────────────────────────────────────────
  age.secrets.hermes-env = {
    file = ../../secrets/hermes-env.age;
    mode = "440";
    owner = "hermes";
    group = "hermes";
  };
  age.secrets.hermes-deploy-key = {
    file = ../../secrets/hermes-deploy-key.age;
    mode = "400";
    owner = "root"; # read by ExecStartPre (runs as root)
    group = "root";
  };
  # GitHub App private key (asean-coding-agent[bot]) — same .age as the
  # opencode agent's coding-agent-app-key, decrypted to a hermes-owned path.
  age.secrets.hermes-github-app-key = {
    file = ../../secrets/coding-agent-app-key.age;
    mode = "440";
    owner = "hermes";
    group = "hermes";
  };

  # ── Image build service ──────────────────────────────────────────────
  # One-shot service that builds the Hermes OCI image from a pinned upstream rev.
  # NOT in the boot chain — triggered on-demand by podman-hermes-agent's ExecStartPre.
  # Skips rebuild if the image already exists for the pinned rev.
  systemd.services.hermes-image-build = {
    description = "Build Hermes Agent container image from pinned upstream rev";
    path = with pkgs; [git podman coreutils bash python3];
    after = ["network-online.target"];
    wants = ["network-online.target"];

    serviceConfig = {
      Type = "oneshot";
      TimeoutStartSec = "60min";
      User = "root";
    };

    script = ''
            set -euo pipefail

            REV="${hermesRev}"
            REV_FILE="/var/lib/hermes-agent/.hermes-rev"
            IMAGE_TAG="hermes-agent:local"
            # Bump this when the Dockerfile.slim changes force a rebuild
            # even if the upstream rev hasn't changed.
            # (8 = v0.23.6 slim: build SQLite 3.53.4 + system python3 venv to fix WAL-reset bug)
            DOCKERFILE_VERSION="8"
            BUILD_KEY="$REV:$DOCKERFILE_VERSION"

            # Check if we already have an image built for this rev+dockerfile combo
            if [ -f "$REV_FILE" ] && [ "$(cat "$REV_FILE")" = "$BUILD_KEY" ]; then
              if podman images "$IMAGE_TAG" --format "{{.Repository}}:{{.Tag}}" | grep -q "$IMAGE_TAG"; then
                echo "[hermes-image-build] Image already up-to-date for $BUILD_KEY, skipping build."
                exit 0
              fi
            fi

            echo "[hermes-image-build] Building image for $BUILD_KEY..."

            WORK=$(mktemp -d)
            trap 'rm -rf "$WORK"' EXIT

            echo "[hermes-image-build] Cloning hermes-agent at rev $REV..."
            # Try shallow clone of branch/tag first; fall back to full clone for arbitrary commits
            if ! git clone --depth 1 --branch "$REV" \
                 https://github.com/NousResearch/hermes-agent.git \
                 "$WORK/hermes" 2>/dev/null; then
              echo "[hermes-image-build] Shallow clone failed; falling back to full clone..."
              rm -rf "$WORK/hermes"
              git clone https://github.com/NousResearch/hermes-agent.git "$WORK/hermes"
              git -C "$WORK/hermes" checkout "$REV"
            fi

            # .dockerignore excludes .git, so bake the provenance stamp into
            # the build context. COPY . puts it at /opt/hermes/install-stamp.json
            # for `hermes --version` / version_info (requires_hermes needs it).
            echo "[hermes-image-build] Writing install stamp..."
            (cd "$WORK/hermes" && python3 scripts/write_install_stamp.py \
              --output install-stamp.json \
              --base-version 0.23.6 --distance 0 \
              --source docker --distribution docker --update-mechanism external)

            # Cap journal size (journald itself enforces SystemMaxUse; this
            # just trims early to reclaim space at build time).
            journalctl --vacuum-size=2G 2>/dev/null || true

            # Use slim Dockerfile (skips Playwright/Chromium)
            cat > "$WORK/hermes/Dockerfile.slim" << 'SLIM'
      FROM debian:13.4 AS sqlite_build
      ARG SQLITE_AUTOCONF_VERSION=3530400
      ARG SQLITE_SHA256=0e9483900e92cd5de8fd48d16bf9200145a61f7fd5be542a5ac81d8a9516eb9c
      RUN apt-get update && \
          apt-get install -y --no-install-recommends build-essential ca-certificates curl && \
          rm -rf /var/lib/apt/lists/* && \
          (curl -fsSL --retry 3 --connect-timeout 15 --max-time 60 \
              -o /tmp/sqlite.tar.gz \
              "https://sqlite.org/2026/sqlite-autoconf-$SQLITE_AUTOCONF_VERSION.tar.gz" || \
           curl -fsSL --retry 3 --connect-timeout 15 --max-time 120 \
              -o /tmp/sqlite.tar.gz \
              "https://sources.buildroot.net/sqlite/sqlite-autoconf-$SQLITE_AUTOCONF_VERSION.tar.gz") && \
          printf '%s  %s\n' "$SQLITE_SHA256" /tmp/sqlite.tar.gz > /tmp/sqlite.sha256 && \
          sha256sum -c /tmp/sqlite.sha256 && \
          tar -xzf /tmp/sqlite.tar.gz -C /tmp && \
          cd "/tmp/sqlite-autoconf-$SQLITE_AUTOCONF_VERSION" && \
          CFLAGS="-O2 -DSQLITE_ENABLE_FTS3 -DSQLITE_ENABLE_FTS3_PARENTHESIS -DSQLITE_ENABLE_FTS4 -DSQLITE_ENABLE_FTS5 -DSQLITE_ENABLE_RTREE -DSQLITE_ENABLE_GEOPOLY -DSQLITE_ENABLE_COLUMN_METADATA -DSQLITE_ENABLE_UNLOCK_NOTIFY -DSQLITE_ENABLE_DBSTAT_VTAB -DSQLITE_ENABLE_DBPAGE_VTAB -DSQLITE_ENABLE_MATH_FUNCTIONS -DSQLITE_ENABLE_PREUPDATE_HOOK -DSQLITE_ENABLE_SESSION -DSQLITE_SECURE_DELETE -DSQLITE_THREADSAFE=1 -DSQLITE_MAX_VARIABLE_NUMBER=250000" \
              ./configure --prefix=/opt/sqlite-fixed --disable-static && \
          make -j"$(nproc)" && \
          make install

      FROM ghcr.io/astral-sh/uv:0.11.6-python3.13-trixie AS uv_source
      FROM tianon/gosu:1.19-trixie AS gosu_source
      # Node 26 source stage — Debian trixie's nodejs is 20.x (EOL Apr 2026)
      # and upstream v2026.9.7+ requires node ^22.22 || ^24.11 || >=26.
      # Copy node + npm from the upstream node image like upstream's Dockerfile.
      FROM node:26-bookworm-slim@sha256:9e6f9357d371591e32ab6f2d8a26d63bdd0d17c29eee3f4f3e7e454d9634bf73 AS node_source
      FROM debian:13.4
      ENV PYTHONUNBUFFERED=1
      ENV PLAYWRIGHT_BROWSERS_PATH=/opt/hermes/.playwright
      RUN apt-get update && \
          apt-get install -y --no-install-recommends \
              build-essential ca-certificates curl python3 python3-venv ripgrep ffmpeg gcc python3-dev libffi-dev procps git openssh-client tini \
              libnss3 libnspr4 libcups2 libatk1.0-0 libatk-bridge2.0-0 libatspi2.0-0 \
              libxcomposite1 libxdamage1 libxtst6 libxrandr2 libgbm1 libdrm2 libxkbcommon0 \
              libasound2t64 libpango-1.0-0 libcairo2 && \
          rm -rf /var/lib/apt/lists/*
      COPY --from=sqlite_build /opt/sqlite-fixed/lib/libsqlite3.so.3.53.4 /usr/local/lib/
      RUN ln -sf libsqlite3.so.3.53.4 /usr/local/lib/libsqlite3.so.0 && \
          ln -sf libsqlite3.so.3.53.4 /usr/local/lib/libsqlite3.so && \
          printf '/usr/local/lib\n' > /etc/ld.so.conf.d/000-sqlite-fixed.conf && \
          ldconfig
      RUN useradd -u 10000 -m -d /opt/data hermes
      COPY --chmod=0755 --from=gosu_source /gosu /usr/local/bin/
      COPY --chmod=0755 --from=uv_source /usr/local/bin/uv /usr/local/bin/uvx /usr/local/bin/
      # Node 26: copy the node binary + bundled npm, recreate npm/npx symlinks.
      COPY --chmod=0755 --from=node_source /usr/local/bin/node /usr/local/bin/
      COPY --from=node_source /usr/local/lib/node_modules/npm /usr/local/lib/node_modules/npm
      RUN ln -sf /usr/local/lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm && \
          ln -sf /usr/local/lib/node_modules/npm/bin/npx-cli.js /usr/local/bin/npx
      COPY . /opt/hermes
      WORKDIR /opt/hermes
      # Root package.json's preinstall hook rejects npm (pnpm ^12 required),
      # so only install the standalone whatsapp-bridge, which has its own
      # lockfile and no preinstall hook.
      RUN cd /opt/hermes/scripts/whatsapp-bridge && \
          npm ci --no-audit --fetch-retries=5 && \
          npm cache clean --force
      RUN chown -R hermes:hermes /opt/hermes
      USER hermes
      RUN uv venv --python /usr/bin/python3 && \
          uv pip install --no-cache-dir -e ".[all,messaging,exa,documents,otlp]" && \
          /opt/hermes/.venv/bin/python3 -c "import sqlite3, sys; v = sqlite3.sqlite_version_info; sys.exit(f'SQLite {sqlite3.sqlite_version} < 3.51.3') if v < (3, 51, 3) else print('SQLite OK:', sqlite3.sqlite_version)"
      ENV HERMES_HOME=/opt/data
      ENV PATH="/opt/hermes/.venv/bin:''${PATH}"
      ENV SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt
      ENV NIX_SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt
      ENV GIT_SSL_CAINFO=/etc/ssl/certs/ca-certificates.crt
      VOLUME [ "/opt/data" ]
      ENTRYPOINT [ "/usr/bin/tini", "-g", "--" ]
      SLIM

            echo "[hermes-image-build] Building slim image..."
            podman build \
              -f "$WORK/hermes/Dockerfile.slim" \
              --tag "$IMAGE_TAG" \
              --tag "hermes-agent:$(date +%Y%m%d)" \
              "$WORK/hermes"

            # Record the build key (rev + dockerfile version) we just built
            echo "$BUILD_KEY" > "$REV_FILE"
            chown hermes:hermes "$REV_FILE"

            # Prune dangling images AFTER successful build to reclaim space
            # without destroying the layer cache for next time.
            podman image prune -f || true

            echo "[hermes-image-build] Build complete."
    '';
  };

  # ── OCI container ────────────────────────────────────────────────────
  virtualisation.oci-containers.containers.hermes-agent = {
    image = "hermes-agent:local";
    autoStart = true;

    volumes = [
      "/var/lib/hermes-agent:/opt/data"
      # SSH + git config (written by ExecStartPre, read-only at runtime)
      "/var/lib/hermes-agent/.ssh:/opt/data/.ssh"
      "/var/lib/hermes-agent/.gitconfig:/opt/data/.gitconfig"
      # Environment (written by ExecStartPost ragenix sync, read by container)
      "/var/lib/hermes-agent/.env:/opt/data/.env"
      # System sockets (no host permission impact)
      "/run/podman/podman.sock:/run/podman.sock:ro"
      "/run/postgresql:/run/postgresql"
      "/var/run/tailscale/tailscaled.sock:/var/run/tailscale/tailscaled.sock:ro"
      "/nix:/nix:ro"
      "/opt/nanobot/shared-skills:/opt/nanobot/shared-skills:ro"
      # Nix state: nix.conf, tool wrappers,
      # and the dev-env symlink. Persisted on host so it survives
      # container recreation after nixos-rebuild.
      "/var/lib/hermes-agent/nix-state:/opt/data/nix-state"
    ];

    environment = {
      HERMES_HOME = "/opt/data";
      HOME = "/opt/data";
      TERMINAL_ENV = "local";
      # Restrict interaction to members of a specific Discord role.
      # The Hermes gateway has TWO auth gates, and only one is role-aware:
      #   - Adapter on_message gate -> _is_allowed_user: honors roles (OR with
      #     the user-ID list). Role members pass HERE.
      #   - Gateway _is_user_authorized gate: role-BLIND, only reads
      #     DISCORD_ALLOWED_USERS. A message must pass BOTH gates, so role
      #     members are let through by the adapter and then denied at the
      #     gateway's user-ID check ("Unauthorized user" in the logs).
      # DISCORD_ALLOW_ALL_USERS=true makes the gateway's per-platform allow-all
      # (gateway/run.py:7162) trust the adapter's role-aware gate. The adapter
      # then enforces roles + the operator user-ID below; everyone else is
      # dropped at ingest. GATEWAY_ALLOW_ALL_USERS stays false and is anyway
      # not reached (its branch only fires when NO env allowlists are set).
      # DISCORD_ALLOWED_ROLES auto-enables the Server Members Intent (must also
      # be toggled on in the Discord Developer Portal).
      GATEWAY_ALLOW_ALL_USERS = "false";
      DISCORD_ALLOW_ALL_USERS = "true";
      DISCORD_ALLOWED_ROLES = "1485586308901634079";
      # Operator user-ID allowlist (OR with the role at the adapter gate).
      # Role-based auth needs the member cache, which doesn't populate reliably
      # under host load; the user-ID check is deterministic and needs no cache.
      # Keep operator IDs here so they're never locked out by a stale/empty
      # member cache.
      DISCORD_ALLOWED_USERS = "1155069673512120341,461537532383985665,97909704864309248";
      # PostgreSQL: use IPv6 loopback. The container has --network=host so ::1
      # works, and the amc-backend pg_hba trusts ::1/128 (but not 127.0.0.1/32).
      # The /run/postgresql Unix socket is shadowed by Podman's tmpfs on /run,
      # so it is unreachable from inside the container.
      PGHOST = "::1";
      PGPORT = "5432";
      PGUSER = "amc";
      PGDATABASE = "amc";
      # Nix environment — /nix/store is read-only, writes go through the
      # host nix-daemon socket.
      NIX_REMOTE = "unix:///nix/var/nix/daemon-socket/socket";
      NIX_STORE_DIR = "/nix/store";
      NIX_STATE_DIR = "/opt/data/nix-state/var/nix";
      NIX_LOG_DIR = "/opt/data/nix-state/var/log/nix";
      NIX_CONF_DIR = "/opt/data/nix-state/etc/nix";
      PATH = "/opt/hermes/.venv/bin:/opt/data/nix-state/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin";
    };

    environmentFiles = [config.age.secrets.hermes-env.path];

    cmd = ["hermes" "gateway" "run"];

    extraOptions = [
      "--cgroup-parent=hermes.slice"
      "--memory=8g"
      "--memory-swap=8g"
      "--cpus=4"
      "--network=host"
      "--workdir=/opt/data"
      "--add-host=host.docker.internal:127.0.0.1"
    ];
  };

  # ── Host-pressure protection ────────────────────────────────────────
  # This host has 4 cores and runs two Motor Town game servers and CI/bot
  # workloads. Podman places the container payload in machine.slice/libpod-*.scope
  # rather than podman-hermes-agent.service's cgroup (which only holds conmon),
  # so setting resource limits on podman-hermes-agent.service doesn't protect
  # Hermes itself. Using --cgroup-parent=hermes.slice puts the container's scope
  # under hermes.slice so CPUWeight, IOWeight, MemoryMin (propagated via cgroup
  # v2 memory_recursiveprot), and MemorySwapMax=0 actually apply to Hermes.
  systemd.slices.hermes = {
    description = "Hermes Agent Container Slice";
    sliceConfig = {
      CPUWeight = 300;
      IOWeight = 200;
      MemoryMin = "1G";
      MemorySwapMax = 0;
    };
  };

  # ── Prevent deploys from restarting the container ───────────────────
  # The hermes container holds active sessions and worktrees. Restarting it
  # on every deploy kills sessions and loses uncommitted work.
  systemd.services.podman-hermes-agent.restartIfChanged = false;

  # ── Pre-start: ensure image, seed secrets + SSH + clone/update amc-server repo ──
  systemd.services.podman-hermes-agent.serviceConfig.ExecStartPre = [
    (pkgs.writeShellScript "hermes-ensure-image" ''
      set -euo pipefail
      IMAGE_TAG="hermes-agent:local"
      REV="${hermesRev}"
      REV_FILE="/var/lib/hermes-agent/.hermes-rev"
      DOCKERFILE_VERSION="8"
      BUILD_KEY="$REV:$DOCKERFILE_VERSION"

      # Check if we have an image built for the current build key
      if [ -f "$REV_FILE" ] && [ "$(cat "$REV_FILE")" = "$BUILD_KEY" ]; then
        if ${pkgs.podman}/bin/podman images "$IMAGE_TAG" --format '{{.Repository}}:{{.Tag}}' | grep -q "$IMAGE_TAG"; then
          echo "[hermes-ensure-image] Image $IMAGE_TAG up-to-date for $BUILD_KEY."
          exit 0
        fi
      fi

      echo "[hermes-ensure-image] Image missing or stale (need $BUILD_KEY) — starting hermes-image-build.service..."
      /run/current-system/sw/bin/systemctl start hermes-image-build.service
      if ! ${pkgs.podman}/bin/podman images "$IMAGE_TAG" --format '{{.Repository}}:{{.Tag}}' | grep -q "$IMAGE_TAG"; then
        echo "[hermes-ensure-image] ERROR: Build finished but image still not found." >&2
        exit 1
      fi
      echo "[hermes-ensure-image] Image ready."
    '')
    (pkgs.writeShellScript "hermes-git-setup" ''
            set -euo pipefail

            CONTAINER_UID=10000
            CONTAINER_GID=10000

            # ── SSH directory ────────────────────────────────────────────────────────
            SSH_DIR="/var/lib/hermes-agent/.ssh"
            mkdir -p "$SSH_DIR"
            chmod 700 "$SSH_DIR"

            # Copy deploy SSH private key with permissions the container user can use.
            install -m 600 -o "$CONTAINER_UID" -g "$CONTAINER_GID" \
              "${config.age.secrets.hermes-deploy-key.path}" \
              "$SSH_DIR/id_ed25519"

            # Seed known_hosts — always ensure both keys are present (the
            # file persists across restarts, so only add missing entries).
            ${pkgs.openssh}/bin/ssh-keyscan -H github.com >> "$SSH_DIR/known_hosts" 2>/dev/null
            ${pkgs.openssh}/bin/ssh-keyscan -H asean-mt-server >> "$SSH_DIR/known_hosts" 2>/dev/null
            sort -u -o "$SSH_DIR/known_hosts" "$SSH_DIR/known_hosts"
            chown "$CONTAINER_UID:$CONTAINER_GID" "$SSH_DIR/known_hosts"

            # SSH config
            cat > "$SSH_DIR/config" << 'EOF'
      Host github.com
        HostName github.com
        User git
        IdentityFile /opt/data/.ssh/id_ed25519
        StrictHostKeyChecking yes
        UserKnownHostsFile /opt/data/.ssh/known_hosts

      Host host.docker.internal
        HostName host.docker.internal
        User root
        IdentityFile /opt/data/.ssh/id_ed25519
        StrictHostKeyChecking accept-new
        UserKnownHostsFile /opt/data/.ssh/known_hosts

      Host asean-mt-server
        User root
        ProxyCommand /opt/data/nix-state/bin/tailscale nc %h %p
        StrictHostKeyChecking yes
        UserKnownHostsFile /opt/data/.ssh/known_hosts
      EOF
            chmod 600 "$SSH_DIR/config"
            chown -R "$CONTAINER_UID:$CONTAINER_GID" "$SSH_DIR"

            # ── gitconfig ────────────────────────────────────────────────────────────
            GITCONFIG="/var/lib/hermes-agent/.gitconfig"
            cat > "$GITCONFIG" << 'EOF'
      [safe]
        directory = /opt/data/workspace/amc-server
      [user]
        name = Hermes Agent
        email = hermes@aseanmotorclub.com
      EOF
            chown "$CONTAINER_UID:$CONTAINER_GID" "$GITCONFIG"
            chmod 644 "$GITCONFIG"

            # Root-owned copy for host-side ExecStartPre git operations
            cp "$GITCONFIG" "/var/lib/hermes-agent/.gitconfig_root"
            chmod 644 "/var/lib/hermes-agent/.gitconfig_root"
            chown root:root "/var/lib/hermes-agent/.gitconfig_root"

            # ── Clone / update amc-server monorepo ───────────────────────────────────
            AMC_DIR="/var/lib/hermes-agent/workspace/amc-server"
            mkdir -p "$AMC_DIR"
            if [ ! -d "$AMC_DIR/.git" ]; then
              echo "hermes-git-setup: cloning amc-server..."
              GIT_SSH_COMMAND="${pkgs.openssh}/bin/ssh -i $SSH_DIR/id_ed25519 -o UserKnownHostsFile=$SSH_DIR/known_hosts -o StrictHostKeyChecking=yes -o IdentitiesOnly=yes" \
              HOME="/var/lib/hermes-agent" \
                ${pkgs.git}/bin/git clone git@github.com:ASEAN-Motor-Club/amc-server.git "$AMC_DIR" || \
                echo "hermes-git-setup: WARNING: amc-server clone failed — container will start without it"
            else
              echo "hermes-git-setup: fetching amc-server updates..."
              GIT_SSH_COMMAND="${pkgs.openssh}/bin/ssh -i $SSH_DIR/id_ed25519 -o UserKnownHostsFile=$SSH_DIR/known_hosts -o StrictHostKeyChecking=yes -o IdentitiesOnly=yes" \
              HOME="/var/lib/hermes-agent" \
                ${pkgs.git}/bin/git -C "$AMC_DIR" fetch --quiet || true
            fi
            chown -R "$CONTAINER_UID:$CONTAINER_GID" "$AMC_DIR"

            # ── Seed config files on first boot ──────────────────────────────────────
            HERMES_DIR="${./hermes}"
            if [ -d "$HERMES_DIR" ]; then
              for file in config.yaml SOUL.md AGENTS.md; do
                src="$HERMES_DIR/$file"
                dst="/var/lib/hermes-agent/$file"
                if [ -f "$src" ] && [ ! -f "$dst" ]; then
                  echo "hermes-git-setup: seeding $file"
                  install -m 644 -o "$CONTAINER_UID" -g "$CONTAINER_GID" "$src" "$dst"
                fi
              done

              # Skills directory
              if [ -d "$HERMES_DIR/skills" ]; then
                mkdir -p "/var/lib/hermes-agent/skills"
                for skill in "$HERMES_DIR"/skills/*.md; do
                  [ -e "$skill" ] || continue
                  basename=$(basename "$skill")
                  dst="/var/lib/hermes-agent/skills/$basename"
                  if [ ! -f "$dst" ]; then
                    echo "hermes-git-setup: seeding skill $basename"
                    install -m 644 -o "$CONTAINER_UID" -g "$CONTAINER_GID" "$skill" "$dst"
                  fi
                done
              fi
            fi

            # ── Nix state directories ────────────────────────────────────────────
            NIX_STATE_BASE="/var/lib/hermes-agent/nix-state"
            mkdir -p "$NIX_STATE_BASE/var/nix" \
                     "$NIX_STATE_BASE/var/log/nix" \
                     "$NIX_STATE_BASE/etc/nix" \
                     "$NIX_STATE_BASE/bin"
            chown -R "$CONTAINER_UID:$CONTAINER_GID" "$NIX_STATE_BASE"

            cat > "$NIX_STATE_BASE/etc/nix/nix.conf" << 'NIXEOF'
      experimental-features = nix-command flakes
      warn-dirty = false
      sandbox = false
      NIXEOF
            chown "$CONTAINER_UID:$CONTAINER_GID" "$NIX_STATE_BASE/etc/nix/nix.conf"

            # Create stable symlinks to the nix binaries inside the store.
            NIX_BIN=$(readlink -f /run/current-system/sw/bin/nix 2>/dev/null || true)
            if [ -z "$NIX_BIN" ] || [ ! -x "$NIX_BIN" ]; then
              NIX_BIN=$(find /nix/store -maxdepth 2 -path '*/nix-*/bin/nix' -type f 2>/dev/null | sort -V | tail -1)
            fi
            if [ -n "$NIX_BIN" ] && [ -x "$NIX_BIN" ]; then
              NIX_BIN_DIR=$(dirname "$NIX_BIN")
              ln -sf "$NIX_BIN" "$NIX_STATE_BASE/bin/nix"
              for legacy in "$NIX_BIN_DIR"/nix-*; do
                [ -e "$legacy" ] || continue
                ln -sf "$legacy" "$NIX_STATE_BASE/bin/$(basename "$legacy")"
              done
              echo "hermes-git-setup: nix + legacy commands linked into $NIX_STATE_BASE/bin (nix → $NIX_BIN)"
            else
              echo "hermes-git-setup: WARNING: nix binary not found in /nix/store"
            fi
            chown -h "$CONTAINER_UID:$CONTAINER_GID" "$NIX_STATE_BASE"/bin/nix* 2>/dev/null || true

            # Tailscale CLI — needed for Tailscale SSH ProxyCommand to asean-mt-server.
            ln -sf ${pkgs.tailscale}/bin/tailscale "$NIX_STATE_BASE/bin/tailscale"
            chown -h "$CONTAINER_UID:$CONTAINER_GID" "$NIX_STATE_BASE/bin/tailscale"

            echo "hermes-git-setup: done"
    '')
    # ── GitHub App (asean-coding-agent[bot]) setup ───────────────────────
    # Runs after hermes-git-setup: exposes gh + the credential helper, mounts
    # the App key, and configures git to use HTTPS + the App token so Hermes
    # can push and use `gh` for PRs / Actions.
    (pkgs.writeShellScript "hermes-github-app-setup" ''
      set -euo pipefail
      CONTAINER_UID=10000
      CONTAINER_GID=10000
      NIX_STATE_BASE="/var/lib/hermes-agent/nix-state"

      # App private key → volume (container: /opt/data/.github-app-key)
      install -m 600 -o "$CONTAINER_UID" -g "$CONTAINER_GID" \
        "${config.age.secrets.hermes-github-app-key.path}" \
        "/var/lib/hermes-agent/.github-app-key"

      # Expose gh + credential helper + gh-token on the container PATH
      mkdir -p "$NIX_STATE_BASE/bin"
      ln -sf ${pkgs.gh}/bin/gh "$NIX_STATE_BASE/bin/gh"
      ln -sf ${git-credential-github-app}/bin/git-credential-github-app "$NIX_STATE_BASE/bin/git-credential-github-app"
      ln -sf ${gh-token}/bin/gh-token "$NIX_STATE_BASE/bin/gh-token"
      chown -h "$CONTAINER_UID:$CONTAINER_GID" "$NIX_STATE_BASE/bin/gh" "$NIX_STATE_BASE/bin/git-credential-github-app" "$NIX_STATE_BASE/bin/gh-token"

      # Configure git: HTTPS + App credential helper, bot commit identity.
      # url.*.insteadOf rewrites the existing SSH remote to HTTPS, so the App
      # token (not the deploy key) is used for all fetch/push going forward.
      GITCONFIG="/var/lib/hermes-agent/.gitconfig"
      ${pkgs.git}/bin/git config -f "$GITCONFIG" user.name "AMC Coding Agent[bot]"
      ${pkgs.git}/bin/git config -f "$GITCONFIG" user.email "2922326+amc-coding-agent[bot]@users.noreply.github.com"
      ${pkgs.git}/bin/git config -f "$GITCONFIG" credential.helper "/opt/data/nix-state/bin/git-credential-github-app"
      ${pkgs.git}/bin/git config -f "$GITCONFIG" "url.https://github.com/.insteadOf" "git@github.com:"
      chown "$CONTAINER_UID:$CONTAINER_GID" "$GITCONFIG"
      chmod 644 "$GITCONFIG"
      cp "$GITCONFIG" "/var/lib/hermes-agent/.gitconfig_root"
      chmod 644 "/var/lib/hermes-agent/.gitconfig_root"
      chown root:root "/var/lib/hermes-agent/.gitconfig_root"

      # Initialise submodules — runs AFTER the credential helper is configured
      # so submodule clones use HTTPS + App token (has access to all org repos,
      # unlike the deploy key which only has access to amc-server).
      AMC_DIR="/var/lib/hermes-agent/workspace/amc-server"
      if [ -d "$AMC_DIR/.git" ] && [ ! -f "$AMC_DIR/amc-backend/flake.nix" ]; then
        echo "hermes-github-app-setup: initialising submodules..."
        HOME="/var/lib/hermes-agent" \
          ${pkgs.git}/bin/git -C "$AMC_DIR" submodule update --init --recursive 2>&1 | tail -5 || \
          echo "hermes-github-app-setup: WARNING: submodule init failed"
        chown -R "$CONTAINER_UID:$CONTAINER_GID" "$AMC_DIR"
      fi

      echo "hermes-github-app-setup: done"
    '')
  ];

  # ── Post-start: merge Ragenix env vars into volume .env ──────────────
  systemd.services.podman-hermes-agent.serviceConfig.ExecStartPost = [
    # Install faster-whisper for STT (voice transcription) if not present
    (pkgs.writeShellScript "hermes-ensure-whisper" ''
      set -euo pipefail
      sleep 15
      if ${pkgs.podman}/bin/podman exec hermes-agent /opt/hermes/.venv/bin/python -c "import faster_whisper" 2>/dev/null; then
        echo "[hermes-ensure-whisper] faster-whisper already installed"
        exit 0
      fi
      echo "[hermes-ensure-whisper] Installing faster-whisper..."
      ${pkgs.podman}/bin/podman exec hermes-agent /usr/local/bin/uv pip install --python /opt/hermes/.venv/bin/python faster-whisper 2>&1 | tail -3
      echo "[hermes-ensure-whisper] faster-whisper installed"
    '')

    # croniter is required to compute next-run times for cron-syntax schedules
    # ("45 1 * * *", "*/10 * * * *"). It is not a dependency of the shipped
    # image, and without it every cron-syntax job silently goes to state=error
    # with next_run_at=null — the jobs stop firing with no visible failure.
    (pkgs.writeShellScript "hermes-ensure-croniter" ''
      set -euo pipefail
      sleep 5
      if ${pkgs.podman}/bin/podman exec hermes-agent /opt/hermes/.venv/bin/python -c "import croniter" 2>/dev/null; then
        echo "[hermes-ensure-croniter] croniter already installed"
        exit 0
      fi
      echo "[hermes-ensure-croniter] Installing croniter..."
      ${pkgs.podman}/bin/podman exec hermes-agent /usr/local/bin/uv pip install --python /opt/hermes/.venv/bin/python croniter 2>&1 | tail -3
      ${pkgs.podman}/bin/podman exec hermes-agent /opt/hermes/.venv/bin/python -c "import croniter; print('[hermes-ensure-croniter] OK')"
    '')

    (pkgs.writeShellScript "hermes-env-sync" ''
      set -euo pipefail
      ENV_FILE="/var/lib/hermes-agent/.env"
      SECRET_FILE="${config.age.secrets.hermes-env.path}"

      # Wait for the volume .env to be seeded by the entrypoint
      for i in $(seq 1 10); do
        [ -f "$ENV_FILE" ] && break
        sleep 1
      done

      if [ ! -f "$ENV_FILE" ]; then
        echo "hermes-env-sync: .env not found after 10s, skipping"
        exit 0
      fi

      # Append each line from the secret file to the volume .env,
      # replacing existing entries if present
      while IFS= read -r line || [ -n "$line" ]; do
        [[ "$line" =~ ^#.*$ ]] && continue
        [[ -z "$line" ]] && continue
        KEY="''${line%%=*}"
        sed -i "/^$KEY=/d" "$ENV_FILE"
        echo "$line" >> "$ENV_FILE"
      done < "$SECRET_FILE"

      echo "hermes-env-sync: .env updated from secret"
    '')
  ];
}
