{
  config,
  lib,
  pkgs,
  ...
}: let
  credentials = "/var/lib/aseancity-discord/bridge.env";
  keys = "aseancity-discord-keys.service";
  releases = "/var/lib/aseancity-releases";
  entry = "${releases}/current/server/play.mjs";
  port = "8089";
  # The host injects multiplayer metadata and handles private-server login.
  # Serving dist/release directly would silently start the game offline.
  proxy = {
    proxyPass = "http://127.0.0.1:${port}";
    recommendedProxySettings = true;
    extraConfig = ''
      proxy_set_header Authorization "";
    '';
  };
in {
  users.groups.aseancity = {};
  users.users.aseancity = {
    isSystemUser = true;
    group = "aseancity";
  };

  # The private ZIP never enters Git, the Nix store or amc-web's rsync tree.
  # Setgid lets the service read staged releases without granting write access.
  systemd.tmpfiles.rules = ["d ${releases} 2750 root aseancity -"];
  environment.systemPackages = [
    (pkgs.writeShellApplication {
      name = "aseancity-install";
      runtimeInputs = [pkgs.systemd];
      text = ''
        exec ${pkgs.python3}/bin/python3 -I ${./install.py} ${releases} ${port} "$@"
      '';
    })
  ];

  # Both services run on this machine. Generate independent local credentials
  # once, outside the Nix store, without changing the shared bot secrets.
  systemd.services.aseancity-discord-keys = {
    description = "Prepare private ASEAN City relay credentials";
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      StateDirectory = "aseancity-discord";
      StateDirectoryMode = "0700";
      UMask = "0077";
    };
    script = ''
      if ! test -s ${credentials}; then
        token=$(${pkgs.openssl}/bin/openssl rand -hex 32)
        secret=$(${pkgs.openssl}/bin/openssl rand -hex 32)
        printf 'ASEANCITY_BRIDGE_TOKEN=%s\nASEANCITY_WEBHOOK_SECRET=%s\n' "$token" "$secret" > ${credentials}.new
        mv ${credentials}.new ${credentials}
      fi
    '';
  };

  systemd.services.amc-bot = {
    requires = [keys];
    after = [keys];
    environment = {
      ASEANCITY_API_URL = "http://127.0.0.1:7013";
      ASEANCITY_PUBLIC_URL = "https://game.aseanmotorclub.com/";
      ASEANCITY_STATUS_CHANNEL_ID = "1347246236234678423";
      ASEANCITY_GAME_CHAT_CHANNEL_ID = "1587381518152503359";
    };
    serviceConfig.EnvironmentFile = lib.mkForce [
      config.services.amc-peripheral.environmentFile
      credentials
    ];
  };

  systemd.services.aseancity = {
    description = "ASEAN City browser game and dedicated multiplayer server";
    wantedBy = ["multi-user.target"];
    requires = [keys];
    after = ["network.target" keys];
    # The first infrastructure deploy precedes the private release upload.
    unitConfig.ConditionPathExists = entry;
    serviceConfig = {
      User = "aseancity";
      Group = "aseancity";
      StateDirectory = "aseancity";
      StateDirectoryMode = "0700";
      WorkingDirectory = "/var/lib/aseancity";
      EnvironmentFile = ["-/etc/aseancity.env" credentials];
      # Keep the listener private even if the environment file contains HOST.
      ExecStart = "${pkgs.coreutils}/bin/env HOST=127.0.0.1 PORT=${port} SERVE_GAME=1 MAX_PLAYERS=100 ${pkgs.nodejs_22}/bin/node --experimental-strip-types ${./discord.mjs} ${entry}";
      Restart = "on-failure";
      RestartSec = 5;
      TimeoutStopSec = 15;
      UMask = "0077";
      NoNewPrivileges = true;
      PrivateTmp = true;
      PrivateDevices = true;
      ProtectSystem = "strict";
      ProtectHome = true;
      ProtectKernelTunables = true;
      ProtectKernelModules = true;
      ProtectControlGroups = true;
      RestrictSUIDSGID = true;
      CapabilityBoundingSet = "";
    };
  };

  services.nginx.appendHttpConfig = ''
    limit_req_zone $binary_remote_addr zone=aseancity_login:1m rate=2r/s;
  '';
  services.nginx.virtualHosts."game.aseanmotorclub.com" = {
    enableACME = true;
    forceSSL = true;
    extraConfig = ''
      add_header Strict-Transport-Security "max-age=31536000" always;
      add_header X-Content-Type-Options "nosniff" always;
      add_header Referrer-Policy "same-origin" always;
      client_max_body_size 16k;
      error_page 502 504 = @offline;
    '';
    locations = {
      "@offline".extraConfig = ''
        default_type text/plain;
        return 503 "ASEAN City is offline. Please try again later.";
      '';
      "/" = proxy;
      "= /login" =
        proxy
        // {
          extraConfig =
            proxy.extraConfig
            + ''
              limit_req zone=aseancity_login burst=15 nodelay;
              limit_req_status 429;
            '';
        };
      "= /multiplayer" =
        proxy
        // {
          proxyWebsockets = true;
          extraConfig =
            proxy.extraConfig
            + ''
              proxy_buffering off;
              proxy_read_timeout 90s;
              proxy_send_timeout 90s;
            '';
        };
      # Operators reach management routes via loopback over SSH.
      "= /api/v1/status" = proxy;
      "= /api/v1/openapi.json" = proxy;
      "/api/".return = "404";
    };
  };
}
