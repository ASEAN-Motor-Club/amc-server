{
  description = "AMC Game Server";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-25.05";
    flake-parts.url = "github:hercules-ci/flake-parts";
    motortown-server = {
      url = "git+https://github.com/ASEAN-Motor-Club/motortown-server-flake.git?lfs=1&allRefs=1&rev=ce819d44e7875fabebecd08df158f2950da52968";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    necesse-server = {
      url = "github:ASEAN-Motor-Club/necesse-server";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    eco-server = {
      url = "github:ASEAN-Motor-Club/eco-server";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    zomboid-server = {
      url = "github:ASEAN-Motor-Club/zomboid-server";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    beammp-server = {
      url = "git+https://github.com/ASEAN-Motor-Club/beammp-server-flake.git?allRefs=1";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    assetto-server = {
      url = "github:ASEAN-Motor-Club/assetto-server-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    amc-backend = {
      url = "github:ASEAN-Motor-Club/amc-backend";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.ragenix.follows = "ragenix";
    };
    amc-peripheral = {
      url = "github:ASEAN-Motor-Club/amc-peripheral";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    ragenix.url = "github:yaxitech/ragenix";
    ragenix.inputs.nixpkgs.follows = "nixpkgs";
    quadlet-nix.url = "github:SEIAROTg/quadlet-nix";
    # Keep the deploy runner current independently of the YouTrack pin.
    runner-pkgs.url = "github:NixOS/nixpkgs/08188e72276848880a783b2a36619fe3766f3173";
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";
    opencode.url = "github:anomalyco/opencode";
    mt-pak-extract = {
      url = "github:ASEAN-Motor-Club/mt-pak-extract";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = inputs @ {
    self,
    nixpkgs,
    nixpkgs-unstable,
    flake-parts,
    opencode,
    amc-backend,
    amc-peripheral,
    motortown-server,
    necesse-server,
    eco-server,
    zomboid-server,
    beammp-server,
    assetto-server,
    ragenix,
    quadlet-nix,
    mt-pak-extract,
    ...
  }:
    flake-parts.lib.mkFlake {inherit inputs;} {
      systems = [
        "x86_64-linux"
        "x86_64-darwin"
        "aarch64-darwin"
      ];
      flake = {
        nixosModules.gameSyslog = {
          lib,
          config,
          ...
        }: {
          options.services.gameSyslog.relpPort = lib.mkOption {
            type = lib.types.int;
            default = 2514;
            description = "RELP port for log forwarding";
          };
          config.services.rsyslogd = {
            enable = true;
            # We use mkBefore to ensure modules and templates are defined
            # before the individual services try to use them.
            extraConfig = lib.mkBefore ''
              # 1. Load Modules (Only once)
              module(load="imfile")
              module(load="omrelp")

              template(name="with_filename" type="list") {
                property(name="timestamp" dateFormat="rfc3339")
                constant(value=" ")
                property(name="hostname")
                constant(value=" ")
                property(name="syslogtag")
                constant(value=" ")
                property(name="$!metadata!filename")
                property(name="msg" spifno1stsp="on" )
                property(name="msg" droplastlf="on" )
                constant(value="\n")
              }

              Ruleset(name="mt-out") {
                action(type="omrelp"
                  target="127.0.0.1"
                  port="${toString config.services.gameSyslog.relpPort}"
                  template="with_filename"
                  queue.type="LinkedList"
                  queue.filename="omrelp-mt"
                  queue.saveOnShutdown="on"
                  queue.maxDiskSpace="256m"
                  action.resumeRetryCount="-1"
                  action.resumeInterval="5"
                )
              }
            '';
          };
        };
        nixosModules.motortown-server-containers = {
          config,
          pkgs,
          lib,
          ...
        }: {
          imports = [motortown-server.nixosModules.containers];
          services.motortown-server-containers-env = {
            programs.bash.promptInit = ''
              # Set a custom prompt color
              PS1='\[\e[38;5;40m\]\u\[\e[38;5;40m\]@\h\[\e[0m\]:\W '
            '';
          };
          services.motortown-server-containers = {
            event = {
              imports = [
                self.nixosModules.gameSyslog
              ];
              motortown-server = {
                enable = false;
                enableMods = true;
                modVersion = "v12";
                enableExternalMods = {
                };
                engineIni = ''
                  mh.eventRacingMoneyPerKm=1
                  mh.eventRacingXPPerKm=20
                  mh.rentalCostRatio=0.000001
                  mh.rentalRemoveTimeSeconds=604800
                  mh.parkingTicketTimeSeconds=604800
                  mh.roadsideTowingBaseCost=10000
                  mh.aICharacterCountScale=0.0
                  mh.allowBuilding=1
                  mh.dealerVehicleRespawnTimeSeconds=10.0
                  mh.worldVehicleAbandonedParkingTicketTimeSeconds=604800.0
                  mh.worldVehicleAbandonedRespawnTimeSeconds=604800.0
                  mh.companyVehicleSlotCostBase=1
                  mh.companyEditorAsDediForCorporation=1
                '';
                enableLogStreaming = true;
                logsTag = "amc-event";
                openFirewall = true;
                port = 7779;
                queryPort = 27017;
                user = "steam";
                restartSchedule = "3000-01-01 00:00:00";
                relpServerHost = "localhost";
                environment = {
                  MOD_SERVER_PORT = "5011";
                  MOD_MANAGEMENT_PORT = "5010";
                  MOD_WEBHOOK_ENABLE_EVENTS = "none";
                };
                credentialsFile = config.age.secrets.steam.path;
                dedicatedServerConfig = {
                  ServerName = "■□■□ ASEAN Event Server ■□■□";
                  ServerMessage = ''
                    <Title>Welcome to the ASEAN Event Server</>

                    <Highlight>This server is only used for events.</>
                    If you are looking for the main server, search for the <Focus>ASEAN Motor Club</> on the server list.

                    Use <Event>/events</> to check the event schedule.

                    <Bold>Join the Discord</>
                    Visit aseanmotorclub.com to join the discord server.
                  '';
                  Password = "asean";
                  MaxPlayers = 50;
                  MaxVehiclePerPlayer = 1;
                  bAllowPlayerToJoinWithCompanyVehicles = false;
                  bAllowCompanyAIDriver = false;
                  MaxHousingPlotRentalPerPlayer = 20;
                  MaxHousingPlotRentalDays = 180;
                  HousingPlotRentalPriceRatio = 0.00001;
                  bAllowModdedVehicle = false;
                  NPCVehicleDensity = 0.0;
                  NPCPoliceDensity = 0.0;
                  bEnableHostWebAPIServer = true;
                  HostWebAPIServerPassword = "hackme";
                  HostWebAPIServerPort = 8082;
                  Admins = [
                    {
                      UniqueNetId = "76561198378447512";
                      Nickname = "freeman";
                    }
                    {
                      UniqueNetId = "76561199496159494";
                      Nickname = "ARID";
                    }
                    {
                      UniqueNetId = "76561199174259800";
                      Nickname = "Yuuka";
                    }
                    {
                      UniqueNetId = "76561199109285302";
                      Nickname = "Nunauu";
                    }
                    {
                      UniqueNetId = "76561198093833834";
                      Nickname = "VicSay";
                    }
                    {
                      UniqueNetId = "76561198062644260";
                      Nickname = "Meehoi";
                    }
                    {
                      UniqueNetId = "76561198006148466";
                      Nickname = "dvdurL";
                    }
                    {
                      UniqueNetId = "76561198039953945";
                      Nickname = "Youyu";
                    }
                    {
                      UniqueNetId = "76561198127159716";
                      Nickname = "MeadowVick";
                    }
                    {
                      UniqueNetId = "76561198412768677";
                      Nickname = "BattleSpec";
                    }
                  ];
                };
              };
            };
          };
        };

        # Main Server
        nixosModules.motortown-server = {
          config,
          pkgs,
          lib,
          ...
        }: {
          imports = [
            motortown-server.nixosModules.default
            necesse-server.nixosModules.default
            eco-server.nixosModules.amc
            zomboid-server.nixosModules.default
            self.nixosModules.gameSyslog
          ];

          services.necesse-server = {
            enable = false;
            openFirewall = true;
            enableLogStreaming = true;
            ownerName = "freeman";
          };
          services.eco-server = {
            enable = false;
            openFirewall = true;
            enableLogStreaming = false;
            credentialsFile = config.age.secrets.ecoUserToken.path;
            discordlinkSecretFile = config.age.secrets.discordlinkBotToken.path;
          };
          services.zomboid-server = {
            enable = true;
            openFirewall = true;
            enableLogStreaming = true;
            serverName = "amc";
            adminPasswordFile = config.age.secrets.pzAdminPassword.path;
            # Native PZ Discord integration. Channels match the live config;
            # the bot token is a secret from agenix (never committed).
            # PZ restart bursts were throttling the MT server. MT is pinned to
            # cores 0-3 (motortown-server-flake), so keep PZ on everything else
            # -- a PZ map-load/restart burst can't steal MT's physical cores.
            cpuAffinity = "4 5 6 7 8 9 10 11";
            discord = {
              enable = true;
              # Channel names must match Discord EXACTLY (PZ's native filter is
              # name-string based). The real channels carry emoji prefixes, so
              # the names below include them; a bare "pz-logs" never resolves.
              chatChannel = "🎮pz-game-chat";
              logChannel = "📝pz-logs";
              commandChannel = "pz-commands";
            };
            discordTokenFile = config.age.secrets.pzDiscordToken.path;
            # Host-side SAFE workshop-update watcher (replaces the removed
            # auto-restart mod 3659447892 / ServerWorkshopModAutoRestartB42,
            # whose getCore():quit() never saved the world first -> silent
            # rollback every bounce; incident Aug 26-27). On a Steam revision
            # change it announces (Discord pzUpdateWebhook + in-game
            # servermsg), waits out the grace period, then runs fifo SAVE
            # FIRST and only then quit, so Restart=always bounces onto the
            # refreshed mods with zero world rollback.
            workshopWatcher = {
              enable = true;
              webhookFile = config.age.secrets.pzUpdateWebhook.path;
              interval = "*:0/5";
              gracePeriodMinutes = 5;
            };
            statusNotifier = {
              enable = true;
              webhookFile = config.age.secrets.pzStatusWebhook.path;
            };
            # Mod/config changelog → Discord. Posts readable entries for mod
            # additions/removals and config changes (vanilla + mod sandbox).
            # Event-driven: the deploy script fires this immediately after a
            # deploy ships a mod/config change, so it reports the moment the
            # change lands. The timer below is only a SLOW fallback safety net
            # (catches changes merged to zomboid-server master but not shipped
            # through our deploy flow, e.g. a direct push) — kept slow to stay
            # well under the unauthenticated GitHub API limit (60 req/hr).
            changelogNotifier = {
              enable = true;
              webhookFile = config.age.secrets.pzChangelogWebhook.path;
              interval = "*:0"; # hourly fallback only; deploy is the primary trigger
            };
          };
          # Memory backstop (added after the 2026-12-05 incident: a staging
          # instance of this same unit ran up to 28.5 GB anon RSS and triggered
          # a HOST-WIDE OOM that killed the game server and took amc-bot + the
          # wiki down with it). Steady state on this server is 8-10 GB, so
          # MemoryHigh sits well above normal (soft limit: reclaim + throttle)
          # and MemoryMax kills THIS cgroup alone if it ever runs away, instead
          # of letting the kernel pick victims across the whole host.
          systemd.services.motortown-server.serviceConfig = {
            MemoryHigh = "12G";
            MemoryMax = "18G";
          };

          services.motortown-server = {
            enable = true;
            enableMods = true;
            enableLogStreaming = true;
            # 0.7.20 Build 1167 hotfix ("Raised the Steam server data send limit")
            # lives on Steam app 2223650 branch "test" (buildid 26936495).
            betaBranch = "test";
            # Vanilla server sim rate (60 FPS); 120 FPS multiplied replication load.
            maxFps = 60;
            # Restart only Mondays and Thursdays, 08:30 Asia/Bangkok (server
            # local). Other days the server keeps running; new mod paks still
            # only take effect on the next restart, so a mod ship lands on the
            # next Mon/Thu.
            restartSchedule = "Mon,Thu *-*-* 08:30:00";
            restartAnnouncementSchedule = "Mon,Thu *-*-* 08:15,25,29";
            #modVersion = "server-v0.40.0-rc8";
            modVersion = (import ./mod-versions.nix).main;
            enableExternalMods = {
              # 0.7.21 external set (2026-12-24): the 7 paks boot-tested on
              # staging Jeju (PR #849) with a functional client check. Staged
              # in .mod-cache/paks (steam:modders 644) and sha256-verified;
              # they activate at the next Mon/Thu restart. Every other 0.7.20
              # pak below stays OFF: a version-mismatched pak crash-loops a
              # 0.7.21 boot (status=3/NOTIMPLEMENTED) and Trailer Works V8.1,
              # Schedule_I v0.7.9 and the AMC paks have no 0.7.21 build yet.
              # DTF 1.9 must stay with the rest — MoreAttachments/Slide items
              # ride on its composite.
              "AAAA_DataTableFramework_99_P" = true; # DTF 1.9 — 2,057,934 B, sha256 87b3da80…2d78
              "qxZap_satigt3_MoreAttachments_P" = true; # MoreAttachments 1.9 — 54,066,737 B, sha256 32560e87…61538
              "MajasDetailWorksV4.4-7.21-SERVER_P" = true; # Maja Detail Works V4.4 (DEDI SERVER ONLY) — 18,778,407 B, sha256 28df5699…52067
              "SlideZone_Attachments_P" = true; # Slide Industries 2026-12-27 drop — 52,330,931 B, sha256 c61f79b3…5cd8e (was 51,202,305 / 3122c3c7; 2,630→2,710 files, new SlidesStudio/CabStrobe* items)
              "SlideZone_LightController_P" = true; # Slide Industries 2026-12-27 drop — 86,509 B, sha256 ec467ce2…1e5ba (was 83,935 / da6f7d73; same 14 files)
              "ProxyTech_RepairKit_P" = true; # ProxyTech RepairKit 1.0-7.21 — 2,355,969 B, sha256 6fadad9e…1783
              # Slide+ProxyTech compat composite — 2026-12-27 drop renames it to
              # _7.21_ (same 12-file composite set: Items/Vehicles/VehicleParts/
              # CharacterBodyParts/Decals), 208,808 B, sha256 1652f45f…54492.
              # REPLACES the _7.20_ compat (208,708 B, 9a1ba767…b330f3) — only
              # one may be enabled. Staging-boot verified 2026-12-27 (Jeju,
              # 0.7.21 B1193, clean boot + 1-player session, client log clean).
              "zzzzSlideZone_ProxyTech_Compat_7.21_P" = true;
              # GATE's AMC Tires V5.1 (0.7.21) — delta-only repack of the
              # author's AMC_Tires_V5.1_7.21_P.pak (923,514 B, posted in the
              # Discord "AMC Tires" forum thread 2026-12-22): ships only the
              # VehicleParts_AMCTires row table + 30 AMC_* tire assets and
              # DROPS the author's own VehicleParts composite, so DTF 1.9
              # stays the single owner of VehicleParts (its parent list
              # already references VehicleParts_AMCTires). 62 files, 70,510 B,
              # sha256 ebbb32b0…dd43; staging-boot verified 2026-12-24
              # (AMC_Sport_69 installed on a player vehicle, server + client
              # logs clean). Staged in .mod-cache/paks (steam:modders 644) on
              # both hosts + published under releases/mods/. Clients install
              # GATE's AMC_Tires_V5.1_7.21_P.pak from the "AMC Tires" thread.
              "AMC_Tires_V5.1_7.21_Delta_P" = true;
              # Overseas Import v7 REVISION (Catheon, 2026-12-27 Sharry drop,
              # 0.7.21): author kept the v7 client filename but the build
              # changed — 1,965 records vs 1,857 (+108 mirror meshes:
              # RoomMirror + SideMirror_L/R for all 18 cars; 41 updated
              # records incl. every BP_<Car>, EvoV/Fortuner SM_chassis01,
              # Slot17 DealerComponent). Client pak 188,498,148 B, sha256
              # cb7e9a62…f609. Server pak re-stripped with the SAME v2/v6/v7
              # policy: DROP Textures/** (577) + their .ubulk,
              # ReservedRegistration/Catalogs/** (6), Slots/SlotNN/
              # DealerComponent.* (32), _cog/_paintfix/_paint2fix .txt (12)
              # → 1,338 records, 181,267,150 B, sha256 277798f3…a66448;
              # round-trip hash-list verified (added 0 / changed 0 / removed
              # 627). Named _v7b_ so it does not collide with the Dec-26 v7
              # server pak (179,351,906 B, 97199066…, still in both stores).
              # Slot17 DealerComponent pad unchanged vs the live row:
              # (65496.682, 641674.104, -8392.721), yaw -43.225.
              # Staged .mod-cache/paks + /var/lib/mod-releases/mods on both
              # hosts; staging-boot verified 2026-12-27 (Jeju, 0.7.21 B1193,
              # clean boot + 1-player session, client paks 17/17 mounted).
              # Activates at the next Mon/Thu scheduled restart.
              "zzz_OverseasImport_Server_v7b_stripped_P" = true;
              # 0.7.20 reference set (all OFF above the block). Re-enable a key
              # only after its 0.7.21 pak is staged + boot-tested.
              # 0.7.20 (dedi build 26722073). Mods with 0.7.20 paks:
              #   Maja's Detail Works V4 (DEDI SERVER ONLY, uploaded 2026-11-13)
              #   Maja's Trailer Works V8.1 (Nexus mod 13, 2026-11-19): one
              #     universal pak for client + dedicated server, supplied by
              #     freeman; 44,589,203 B, sha256 648316c9… (staged both hosts)
              # Slide Industries Attachments v1.0.2 + ProxyTech RepairKit
              #   (both 0.7.20) RE-ENABLED on prod by operator directive
              #   (2026-11-28), reversing the 2026-11-25 disable. The zzzz
              #   compat pak is the only Items.uasset parent referencing BOTH
              #   child tables (Items_SlidesAttachments/Items_ProxyRepair) AND
              #   Maja's Items_MajasDetailWorks, so no existing rows are
              #   dropped. Verified on the Shuto staging instance: clean
              #   0.7.20 boot with all three paks loaded.
              #     SlideZone_Attachments_P.pak 44,235,092 B, sha256 e05fadfc…d37
              #     ProxyTech_RepairKit_P.pak    2,352,369 B, sha256 f12ac045…ee
              #     zzzzSlideZone_ProxyTech_Compat_7.20_P.pak 193,948 B, sha256 1aa02109…5d3
              # Schedule_I v0.7.9 is DISABLED on prod by operator directive
              # (2026-11-22). Pak stays staged in .mod-cache/paks but the
              # pre-start will not copy it into Content/Paks. Keep the artifact
              # for a quick re-enable; do not delete the cache entry.
              # The others are OFF until their authors ship 0.7.20 builds —
              #   More Attachments        last MoreAttachments1.5 (2026-09-06),
              #                           no 7.20 revision
              # Do NOT re-enable a pak whose game version suffix != 0.7.20: it
              # crash-loops the server at boot (status=3/NOTIMPLEMENTED).
              # Trailer Works needs mh.maxCombinedVehicleLength; already set
              # to 20000 under [ConsoleVariables] in engineIni below (200 m).
              # "MajasDetailWorksV4-7.20-SERVER_P" = true;
              # "Schedule_I_v0.7.9_0.7.20_SERVER_P" = false;
              # "MajasMnTrailerworksV8.1-7.20_P" = true;
              # SlideZone_Attachments_P = true;
              # ProxyTech_RepairKit_P = true;
              # "zzzzSlideZone_ProxyTech_Compat_7.20_P" = true;
              # DTF industry/pyramid set for 0.7.20: DataTableFramework +
              # AMC Industry v0.5.0 (DTFCompat) + Pyramid v0.9.2 SERVER.
              # The DTF-based Items.uasset already includes
              # Items_MajasDetailWorks, Items_SlidesAttachments,
              # Items_ProxyRepair and Items_AMCIndustry, so all existing
              # Maja/SlideZone/ProxyTech rows are preserved. The zzzzz_
              # ..._100_P names sort after and outrank
              # zzzzSlideZone_ProxyTech_Compat_7.20_P by UE patch priority,
              # making this composite the winner without disabling any
              # existing mod entry.
              # "AAAA_DataTableFramework_99_P" = true;
              # "zzzzz_AMC_Industry_v0.5.0_0.7.20_DTFCompat_100_P" = true;
              # "zzzzz_AMC_Pyramid_v0.9.2_0.7.20_SERVER_100_P" = true;
              # AMC Missiles v0.1.7 (2026-12-07): three constructible plants
              # (Launch Complex / Missile Assembly / Uranium Enrichment) plus
              # the uranium-ore -> enriched-uranium -> missile cargo chain.
              # Clears passive_supplies on all converter DPs and assigns unique
              # non-zero CDO DeliveryPointGuids. Pairs with MTDediMod server-v0.44.8
              # (BuildingDPGuid) for unique per-building-instance GUIDs at runtime.
              #   SERVER_P   11,932,513 B  sha256 e6c98f71…0e0a9
              #   CARGO_P     1,856,712 B  sha256 10809eca…87e5
              #   hub _999_P    577,801 B  sha256 b7428ff4…c34ae9b69b3
              # "zzz_AMC_Missile_v0.1.7_0.7.20_SERVER_P" = true;
              # "zzz_AMC_MissileCargo_v0.1.7_0.7.20_P" = true;
              # "zzzz_AMC_Composites_v0.1.0_0.7.20_999_P" = true;
              # Overseas Import cars (11 vehicles, 0.7.20): child-only server
              # pak (228 records, 71,000,655 B, sha256 040efe5c…42d2e, V11+Zlib).
              # Textures, .ubulk, Catalogs, DriveGameModeBP, and DealerComponent
              # records are stripped; DTF (_99_P) registers Slot01..11 in
              # Vehicles/VehicleParts/Decals and AMC backend spawns dealerships
              # via UE4SS POST /dealers/spawn. Zero record overlap with DTF or
              # any other active prod pak.
              # "zzz_OverseasImport_Server_v2_P" = true;
            };
            engineIni = ''
              mh.maxCombinedVehicleLength=20000
              mh.fuelPriceByInventoryMax=3
              mh.housingValidateHousingArea=0
              mh.housingMaxBuildingPerHouse=120
              mh.invalidPartsDisableLeaderboard=0
              mh.refuelEVMinPercentPerSeconds=0.002000000026077032
              mh.refuelkWPerSeconds=0.2
              mh.towPaymentMultiplier=3
              mh.vehicleMaxGVWFinePerTon=1
              mh.vehicleMaxWeightFine=1
              mh.vehicleMaxGVWKg=80000
              mh.deliveryOnlineAccessCostPerHour=1
              mh.eventRacingMoneyPerKm=200
              mh.busPaymentMultiplier=5
              mh.garbageCollectRateDecreasePerSeconds=0.00001
              mk.policeSpikePadDeploySeconds=6
              mk.policeSpikePadDurationSeconds=60

              [/Script/SteamSockets.SteamSocketsNetDriver]
              NetServerMaxTickRate=30

              [/Script/MotorTown.MTSteamSocketsNetDriver]
              NetServerMaxTickRate=30

              [Core.Log]
              LogNet=Log
              LogSteamSockets=Log
            '';
            openFirewall = true;
            user = "steam";
            credentialsFile = config.age.secrets.steam.path;
            discordWebhookEnvironmentFile = config.age.secrets.backend.path;
            relpServerHost = "localhost";
            environment = {
              MOD_SERVER_PORT = "5001";
              MOD_MANAGEMENT_PORT = "5000";
              MOD_WEBHOOK_ENABLE_EVENTS = "none";
              # Hides the replicated bIsAdmin flag from clients (MTDediMod
              # AdminHide). The server keeps the real value, so admin
              # permissions are unaffected; only the star and the " (Admin)"
              # suffix disappear.
              MOD_HIDE_ADMIN_FLAG = "1";
            };
            dedicatedServerConfig = {
              # ServerName = lib.mkDefault "Vanilla+ | ASEAN Motor Club | discord.gg/aseanmotorclub";
              # ServerName = "〈 ASEAN Motor Club 〉 discord.gg/aseanmotorclub";
              ServerName = "ASEAN Motor Club";
              ServerMessage = ''                <Title>ASEAN Motor Club</>
                <Small>Welcome | 你好 | Selamat Datang | Sawasdee Krub | Maligayang Pagdating</>

                <Bold>Slash Commands</>
                Type <Highlight>/help</> to see all available commands, and try them out!
                These custom features are unique to our server.

                <Bold>Read The Rules</>
                - Do not abandon your vehicle and block traffic,
                - Street racing is allowed, but please apologise if you crash into someone,
                - See the discord for all the rules.

                <Bold>Server Settings</>
                - Mods (optional): Road Trains, Maja's Detail Works
                - AI enabled. Max vehicles per player: ${toString config.services.motortown-server.dedicatedServerConfig.MaxVehiclePerPlayer}.
                - Rent lasts ${toString config.services.motortown-server.dedicatedServerConfig.MaxHousingPlotRentalDays} days

                <Bold>Radio</>
                Tune in to our very own Radio ASEAN station!
                www.aseanmotorclub.com/radio
                Submit song requests by using the <Highlight>/song_request</> command.

                <Bold>About ASEAN</>
                The Association of Southeast Asian Nations is made up of 10 Southeast Asian countries:
                Indonesia, Philippines, Vietnam, Thailand, Myanmar, Malaysia, Cambodia, Laos, Singapore, Brunei Darussalam.
              '';
              Password = "";
              MaxPlayers = 99;
              MaxVehiclePerPlayer = 16;
              bAllowPlayerToJoinWithCompanyVehicles = true;
              bAllowAdminToRemoveAdmin = true;
              bAllowCompanyAIDriver = true;
              bAllowCorporation = true;
              MaxHousingPlotRentalPerPlayer = 20;
              MaxHousingPlotRentalDays = 15;
              HousingPlotRentalPriceRatio = 1.0;
              bAllowModdedVehicle = true;
              # Native police whitelist: restrict police vehicles to players
              # with the police role. PoliceRolePlayers is intentionally
              # omitted (empty) for now.
              bAllowPoliceVehicleByPlayerRole = true;
              NPCVehicleDensity = 0.5;
              NPCPoliceDensity = 0.0;
              bEnableHostWebAPIServer = true;
              # Motor Town 0.7.20+ fail-closes the Host Web API when this is
              # empty: every request answers "Invalid password", which silently
              # broke /player/list (and with it /tp2marker, admin checks,
              # kick/ban, announcements).  Must match GAME_SERVER_API_PASSWORD
              # in the amc-backend service env.
              HostWebAPIServerPassword = "hackme";
              HostWebAPIServerPort = lib.mkDefault 8080;
              Admins = [
                {
                  UniqueNetId = "76561198378447512";
                  Nickname = "freeman";
                }
              ];
            };
          };

          networking.firewall.interfaces."tailscale0".allowedTCPPorts = lib.mkIf config.services.tailscale.enable [
            config.services.motortown-server.dedicatedServerConfig.HostWebAPIServerPort
            (lib.strings.toInt config.services.motortown-server.environment.MOD_SERVER_PORT)
          ];
        };

        nixosModules.beammp-server = {
          config,
          pkgs,
          lib,
          ...
        }: {
          imports = [beammp-server.nixosModules.default];
          services.beammp-server = {
            enable = true;
            openFirewall = true;
            name = "★★ ASEAN Motor Club ★★ | BeamNG.drive";
            description = "ASEAN Motor Club BeamMP Server - discord.gg/aseanmotorclub";
            tags = "Freeroam,Modded,lang:english";
            maxPlayers = 20;
            maxCars = 100;
            map = "/levels/west_coast_usa/info.json";
            isPrivate = false;
            allowGuests = true;
            restartSchedule = "*-*-* 09:00:00";
            authKeyFile = config.age.secrets.beammp-auth.path;
            discordWebhookEnvironmentFile = config.age.secrets.backend.path;
            # Mods disabled 2026-10-27 (operator request: run vanilla freeroam for now).
            # enableCareerMP=false also drops the CareerMP client/server Lua resources;
            # enableRLS=false is REQUIRED alongside it (module asserts RLS needs CareerMP).
            # The careerMPVersion/rlsCompatPatchVersion/careerMPConfig values below are
            # kept so re-enabling is a two-line flip back to true.
            enableCareerMP = false;
            careerMPVersion = "v0.0.37";
            enableRLS = false;
            enableRiverHighway = false;
            enableBeamComp = true;
            beamCompVersion = "v0.11.0";
            rlsCompatPatchVersion = "v1.0.0-beta.19";
            serverVersion = "v3.9.3";
            memoryMax = "4096M";
            memoryHigh = "3072M";
            careerMPConfig = {
              server = {
                allowTransactions = true;
              };
              client = {
                # Use a fixed save name so progression survives BeamMP account system outages.
                # With serverSaveNameEnabled = true, CareerMP loads `serverSaveName` for every
                # player instead of keying on (unstable) BeamMP nicknames.
                serverSaveName = "BeamMP";
                serverSaveNameEnabled = true;
                roadTrafficEnabled = true;
                roadTrafficAmount = 10;
                extraTrafficEnabled = true;
                extraTrafficAmount = 5;
                parkedTrafficEnabled = true;
                parkedTrafficAmount = 5;
              };
            };
          };
        };

        nixosModules.assetto-server = {
          config,
          pkgs,
          lib,
          ...
        }: {
          imports = [assetto-server.nixosModules.default];
          services.assetto-server = {
            enable = true;
            openFirewall = true;
            serverName = "★★ ASEAN Motor Club ★★ | Assetto Corsa Freeroam";
            track = "shuto_revival_project_beta";
            maxPlayers = 30;
            enableAi = true;
            aiTrafficSlots = 170;
            password = "";
            isPrivate = false;
            contentHostPath = "/var/lib/ac-content";
            cpuAffinity = "6 7";
            memoryMax = "1G";
            restartSchedule = "*-*-* 09:30:00";
          };
        };

        nixosConfigurations.asean-mt-server = nixpkgs.lib.nixosSystem {
          modules = [
            ./machines/asean-mt-server/configuration.nix
            ragenix.nixosModules.default

            # Unstable nixpkgs available to modules (used by nix/nginx.nix to
            # build nginx from the 1.30.7 upstream tarball).
            {_module.args.nixpkgs-unstable = nixpkgs-unstable;}

            ({
              config,
              lib,
              ...
            }: {
              imports = [
                ragenix.nixosModules.default
              ];
              age.secrets.steam = {
                file = ./secrets/steam.age;
                mode = "400";
                owner = "steam";
              };
              age.secrets.tailscale = {
                file = ./secrets/tailscale.age;
                mode = "400";
              };
              age.secrets.ecoUserToken = {
                file = ./secrets/ecoUserToken.age;
                mode = "400";
                owner = "steam";
              };
              age.secrets.discordlinkBotToken = {
                file = ./secrets/discordlink-bot-token.age;
                mode = "400";
                owner = "steam";
              };

              age.secrets.backend = {
                file = ./secrets/backend.age;
                mode = "400";
              };
              age.secrets.beammp-auth = {
                file = ./secrets/beammp-auth.age;
                mode = "400";
                # owner only exists when the beammp module is enabled and creates
                # the 'beammp' user; omit the owner (falls back to root) when
                # beammp is disabled so agenix chown doesn't fail on a missing user.
                owner = lib.mkIf config.services.beammp-server.enable "beammp";
              };
              age.secrets.pzAdminPassword = {
                file = ./secrets/pz-admin-password.age;
                mode = "400";
                owner = "steam";
              };
              # PZ Discord bot token. Only present once PR #39 (the secret) is
              # merged; the .age file is committed, the plaintext never is.
              age.secrets.pzDiscordToken = {
                file = ./secrets/pz-discord-token.age;
                mode = "400";
                owner = "steam";
              };
              age.secrets.pzUpdateWebhook = {
                file = ./secrets/pz-update-webhook.age;
                mode = "400";
              };
              age.secrets.pzStatusWebhook = {
                file = ./secrets/pz-status-webhook.age;
                mode = "400";
              };
              age.secrets.pzChangelogWebhook = {
                file = ./secrets/pz-changelog-webhook.age;
                mode = "400";
              };
            })

            self.nixosModules.motortown-server
            self.nixosModules.motortown-server-containers
            self.nixosModules.beammp-server
            # self.nixosModules.assetto-server  # disabled for now
            ({
              config,
              pkgs,
              lib,
              ...
            }: let
              # === File-based Update Bridge ===
              # Backend writes a trigger file → host systemd .path unit watches → starts the update service.
              updateTriggerDir = "/var/lib/motortown-update-trigger";

              updateScript = pkgs.writeShellScriptBin "update-motortown" ''
                echo "update requested at $(date)" > ${updateTriggerDir}/trigger
              '';
            in {
              imports = [
                amc-backend.nixosModules.backend
                amc-backend.nixosModules.log-listener
                (import ./nix/db_backup.nix)
              ];

              # GeoDjango native library paths
              environment.variables = {
                GEOS_LIBRARY_PATH = "${pkgs.geos}/lib/libgeos_c.so";
                GDAL_LIBRARY_PATH = "${pkgs.gdal}/lib/libgdal.so";
              };

              # Allow unfree for timescaledb
              nixpkgs.config.allowUnfree = true;

              # --- amc-backend service (production) ---
              services.amc-backend = {
                enable = true;
                # Daily 04:15 +07 surgical prune of /var/lib/amc/error-reports
                # (plan #835; command amc-backend #511; timer module #512).
                errorReportPrune.enable = true;
                port = 9000;
                allowedHosts = [
                  "api.aseanmotorclub.com"
                  "localhost"
                  "127.0.0.1"
                  "server.aseanmotorclub.com"
                  "www.aseanmotorclub.com"
                  "admin.aseanmotorclub.com"
                  "asean-mt-server"
                  # Tailnet IP of asean-mt-server: internal callers on
                  # amc-peripheral (bots SSE, dashboard, proxy) address it
                  # directly. Only reachable inside the tailnet, never public.
                  "100.127.35.95"
                ];
                environmentFile = config.age.secrets.backend.path;
                environment = {
                  MOD_SERVER_API_URL = "http://localhost:5001";
                  GAME_SERVER_API_URL = "http://localhost:8080";
                  # Host Web API password — must match
                  # services.motortown-server...HostWebAPIServerPassword (0.7.20+
                  # rejects every request while it is empty).
                  GAME_SERVER_API_PASSWORD = "hackme";
                  EVENT_GAME_SERVER_API_URL = "http://127.0.0.1:8082";
                  EVENT_MOD_SERVER_API_URL = "http://localhost:5011";
                  MOD_MANAGEMENT_API_URL = "http://localhost:5000";
                  EVENT_MOD_MANAGEMENT_API_URL = "http://localhost:5010";
                  UPDATE_MOTORTOWN_SCRIPT = "${updateScript}/bin/update-motortown";
                  PARTY_BONUS_ENABLED = "1";
                  WEBHOOK_SSE_ENABLED = "1";
                  RADIO_API_URL = "https://radio.aseanmotorclub.com";
                  DISCORD_CRIMINAL_STATS_CHANNEL_ID = "1486645816042061864";
                  DISCORD_COP_STATS_CHANNEL_ID = "1486645931595272222";
                  DISCORD_BEAMMP_STATUS_CHANNEL_ID = "1504133800425291930";
                  # Silent parts audit (amc-backend PR #106): event-join +
                  # /check_all_players reports post here. 0/unset disables
                  # posting (summaries fall back to the worker journal).
                  DISCORD_PARTS_LOG_CHANNEL_ID = "1547184692132843531";
                  # Role gate for the event-admin Discord commands (join/kick to event).
                  # Read by amc-backend PR #79 (DISCORD_EVENT_ADMIN_ROLE_ID).
                  DISCORD_EVENT_ADMIN_ROLE_ID = "1395460420189421713";
                  # Daily "Active" Discord role sync (amc-backend PR #82): linked
                  # players with a game login in the last 30 days hold the role.
                  # Not a secret (public Discord ID) — lives in the plain env
                  # block; 0/unset disables the feature (cron + /active_sync no-op).
                  DISCORD_ACTIVE_ROLE_ID = "1545136541234630686";
                  BEAMMP_SERVER_HOST = "127.0.0.1";
                  BEAMMP_SERVER_PORT = "30814";
                  # --- Automated player-name moderation (auto-rename) ---
                  # Key (OPENAI_API_KEY_OPENROUTER) is injected via the backend age secret.
                  NAMER_ENABLED = "1";
                  NAMER_LLM_MODEL = "openai/gpt-5.6-luna";
                  NAMER_AUTO_CONFIDENCE_THRESHOLD = "0.9";
                  NAMER_REVIEW_CHANNEL_ID = "1366478091131551834";
                  # Fraud clawback Discord alerts (amc-backend PR #110).
                  # Same staff channel as the name-moderation review.
                  DISCORD_FRAUD_ALERT_CHANNEL_ID = "1366478091131551834";
                  NAMER_ANNOUNCE = "1";
                };
              };

              # Point PostgreSQL at the data directory from Phase 1 bind mount
              services.postgresql.dataDir = "/var/lib/amc-postgresql/16";

              # --- Log listener (rsyslogd + RELP) ---
              services.amc-log-listener = {
                enable = true;
                relpPort = 2514;
              };

              # --- nginx vhost for api.aseanmotorclub.com ---
              services.nginx.virtualHosts."api.aseanmotorclub.com" = {
                enableACME = true;
                forceSSL = true;
                locations = {
                  "/" = {
                    proxyPass = "http://127.0.0.1:9000/api/";
                    recommendedProxySettings = true;
                    extraConfig = ''
                      add_header 'Access-Control-Allow-Origin' '*' always;
                      add_header 'Access-Control-Allow-Methods' 'POST, PUT, DELETE, GET, PATCH, OPTIONS' always;
                    '';
                  };
                  "/api" = {
                    proxyPass = "http://127.0.0.1:9000";
                    recommendedProxySettings = true;
                    extraConfig = ''
                      add_header 'Access-Control-Allow-Origin' '*' always;
                      add_header 'Access-Control-Allow-Methods' 'POST, PUT, DELETE, GET, PATCH, OPTIONS' always;
                    '';
                  };
                  "/admin" = {
                    proxyPass = "http://127.0.0.1:9000";
                    recommendedProxySettings = true;
                  };
                  "/static/" = let
                    inherit (amc-backend.packages.${pkgs.system}) staticRoot;
                  in {
                    alias = "${staticRoot}/";
                  };
                  # DokuWiki OAuth endpoints
                  "/o/" = {
                    proxyPass = "http://127.0.0.1:9000";
                    recommendedProxySettings = true;
                  };
                };
              };

              # Expose RELP + PostgreSQL on tailscale interface
              networking.firewall.interfaces."tailscale0".allowedTCPPorts = lib.mkIf config.services.tailscale.enable [
                2514 # RELP log listener
                5432 # PostgreSQL (bot read access)
              ];

              systemd.tmpfiles.rules = [
                "d /var/lib/amc-postgresql 0750 postgres postgres -"
                "d ${updateTriggerDir} 0777 root root -"
                "d /var/lib/amc/error-reports 0755 amc amc -"
                "e /var/lib/amc/error-reports/*.html - - - 30d"
              ];

              # === File-based Update Bridge ===
              # Recovery service: restarts the game server if the update service fails
              systemd.services.motortown-update-recovery = {
                description = "Restart motortown-server after failed update";
                serviceConfig = {
                  Type = "oneshot";
                };
                script = ''
                  systemctl start motortown-server.service
                '';
              };

              # Wire failure recovery to the update service
              systemd.services.motortown-server-update = {
                onFailure = ["motortown-update-recovery.service"];
              };

              # Host-side: watch for trigger file and start the update service
              systemd.paths.motortown-update-trigger = {
                description = "Watch for update trigger from backend";
                wantedBy = ["multi-user.target"];
                pathConfig = {
                  PathChanged = "${updateTriggerDir}/trigger";
                  Unit = "motortown-update-triggered.service";
                };
              };

              # Triggered by the .path unit — starts the existing motortown-server-update service
              systemd.services.motortown-update-triggered = {
                description = "Update motortown-server (triggered from backend)";
                serviceConfig = {
                  Type = "oneshot";
                };
                script = ''
                  rm -f ${updateTriggerDir}/trigger
                  systemctl start motortown-server-update.service
                '';
              };
            })
          ];
        };

        nixosConfigurations.amc-peripheral = nixpkgs.lib.nixosSystem {
          modules = [
            ./machines/amc-peripheral/configuration.nix
            ragenix.nixosModules.default
            amc-peripheral.nixosModules.default
            ./machines/amc-peripheral/hermes.nix

            # Make mt-pak-extract flake available to modules
            {_module.args.mt-pak-extract = mt-pak-extract;}

            # Unstable nixpkgs available to modules (used for
            # services.youtrack.package; the github-runner package above
            # references it directly).
            {_module.args.nixpkgs-unstable = nixpkgs-unstable;}

            # Use opencode from the official flake — nixpkgs versions are too old.
            # Mark prettier as external so bun's bundler skips resolving it.
            # Only the dev-only `generate` command imports prettier; `serve` doesn't.
            ({pkgs, ...}: {
              nixpkgs.overlays = [
                (final: prev: {
                  opencode = (opencode.packages.${prev.system}.default).overrideAttrs (old: {
                    postPatch =
                      (old.postPatch or "")
                      + ''
                        substituteInPlace packages/opencode/script/build.ts \
                          --replace-fail 'external: ["node-gyp"]' \
                            'external: ["node-gyp", "prettier", "prettier/plugins/babel", "prettier/plugins/estree"]'
                      '';
                  });
                })
              ];
            })

            ({
              config,
              pkgs,
              lib,
              ...
            }: {
              age.secrets.peripheral-bots = {
                file = ./secrets/peripheral-bots.age;
                mode = "400";
              };
              age.secrets.cookies = {
                file = ./secrets/cookies.age;
                mode = "400";
              };
              # Discord SSO for the workshop site: client id/secret, session
              # signing key, guild id. Readable by the workshop unit's user.
              age.secrets.workshop-sso = {
                file = ./secrets/workshop-sso.age;
                owner = "hermes";
                group = "hermes";
                mode = "440";
              };
              # Dashboard SESSION_SECRET only (root 0400: systemd's service
              # manager reads EnvironmentFile as root, so DynamicUser works).
              # The committed .age is a no-key placeholder — the owner must
              # re-encrypt a generated value host-side before any traffic.
              age.secrets.dashboard-sso = {
                file = ./secrets/dashboard-sso.age;
                mode = "400";
              };
              age.secrets.opencode-peripheral = {
                file = ./secrets/opencode-peripheral.age;
                mode = "400";
                owner = "opencode";
              };
              age.secrets.oauth2-proxy-peripheral = {
                file = ./secrets/oauth2-proxy-peripheral.age;
                mode = "400";
              };
              age.secrets.coding-agent-app-key = {
                file = ./secrets/coding-agent-app-key.age;
                owner = "opencode";
                group = "root";
                mode = "440";
              };

              # Allow Nix daemon to fetch GitHub repos (rate limit avoidance + private repos).
              # Token is generated by a systemd timer using the GitHub App (see configuration.nix).
              nix.extraOptions = ''
                !include /etc/nix/github-access-tokens.conf
              '';

              # Bootstrap: write an empty file so nix.conf !include doesn't fail on first boot
              system.activationScripts.nix-github-tokens = ''
                mkdir -p /etc/nix
                [ -f /etc/nix/github-access-tokens.conf ] || echo "# awaiting token refresh" > /etc/nix/github-access-tokens.conf
              '';

              services.amc-peripheral = {
                enable = true;
                environmentFile = config.age.secrets.peripheral-bots.path;
                cookiesPath = config.age.secrets.cookies.path;
                # Bots' sqlite DBs live on vda (see amc-peripheral #99); the
                # media cache stays on vdb.
                dbPath = "/var/lib/amc-bots/radio/radio.db";
                icecast.admin.password = "aseanmotorclub1234";
                sharry = {
                  enable = true;
                };
                workshop = {
                  enable = true;
                  environmentFile = config.age.secrets.workshop-sso.path;
                  # Written only by amc-workshop-sync (amc-peripheral #149); the
                  # aggregate/web/similarity units open it read-only.
                  sourceDb = "/var/lib/amc-workshop/source.db";
                  viewerRoot = "/var/www/www.aseanmotorclub.com/vehicles";
                  # Snapshot renders were socket-bound on the public edge
                  # (43 KB/s to a remote renderer vs 19 MB/s here), so assets
                  # come off local disk over the tailnet and a desktop GPU does
                  # the raster work. The local SwiftShader browser stays as the
                  # fallback when the desktop is offline.
                  viewerOrigin = {
                    enable = true;
                    renderUrl = "http://100.126.244.10:7004";
                  };
                  snapshotRemoteUrl = "http://127.0.0.1:18099";
                };
                # Infrastructure only: the app code ships from the separate
                # amc-dashboard repo, so the unit stays in restart-backoff and
                # the vhost 502s until that release is published. The env file
                # is a no-key placeholder until the owner re-encrypts it.
                dashboard = {
                  enable = true;
                  environmentFile = config.age.secrets.dashboard-sso.path;
                  publicUrl = "https://dashboard.aseanmotorclub.com";
                };
              };

              # Workshop snapshot renderer: off. When the remote GPU renderer
              # is unreachable the worker falls back to a local headless
              # Chromium (SwiftShader) that holds a core for as long as it is
              # rendering, competing with the staging Motor Town dedi for the
              # 0-3 CPU set. The unit definition stays in amc-peripheral, so
              # re-enabling is flipping these two lines back.
              systemd.services.amc-workshop-snapshots = {
                enable = false;
                # Drop the [Install] section so a switch also stops the unit.
                wantedBy = lib.mkForce [];
              };

              # Manager-level CPU reservation: everything on the host
              # defaults to cores 0-3. Units with no explicit affinity
              # inherit PID 1's mask, so transient load — nix builds,
              # deploy scripts, CI runner, language servers (pyright),
              # pytest bursts — can no longer land on the radio cores.
              # The realtime radio stack below opts out with
              # AllowedCPUs = "4 5", making those two cores effectively
              # radio-exclusive.
              systemd.extraConfig = ''
                CPUAffinity=0 1 2 3
              '';

              # Radio stack isolation: the realtime chain (liquidsoap radio +
              # fallback + icecast) gets cores 4-5, off the cores the staging
              # Motor Town dedi is confined to (its block above). High weights
              # keep them first in line for those cores; MemoryLow protects
              # their small pages from reclaim/swap under host memory
              # pressure (the dedi + nix builds can push the box into swap,
              # which showed up as icecast dropping listeners).
              systemd.services.radio.serviceConfig = {
                AllowedCPUs = "4 5";
                CPUWeight = 1000;
                MemoryLow = "512M";
              };
              systemd.services.fallback.serviceConfig = {
                AllowedCPUs = "4 5";
                CPUWeight = 1000;
                MemoryLow = "256M";
              };
              systemd.services.icecast.serviceConfig = {
                AllowedCPUs = "4 5";
                CPUWeight = 1000;
                MemoryLow = "256M";
              };
              # amc-radio (bot/API feeding the queue) is not realtime-critical
              # but should stay responsive: high weight, memory protected,
              # not pinned (its yt-dlp downloads may want more parallelism).
              systemd.services.amc-radio.serviceConfig = {
                CPUWeight = 500;
                MemoryLow = "512M";
              };

              services.github-runners."amc-peripheral-deploy" = {
                enable = true;
                replace = true;
                url = "https://github.com/ASEAN-Motor-Club/amc-server";
                name = "amc-peripheral";
                tokenFile = "/var/lib/github-runner-token/token";
                user = "root";
                package = inputs.runner-pkgs.legacyPackages.${pkgs.system}.github-runner;
                extraLabels = ["deploy-peripheral" "nix"];
                extraPackages = with pkgs; [nix git openssh nixos-rebuild gh];
                serviceOverrides = {
                  ProtectHome = "none";
                  ProtectSystem = "false";
                  # The publish workflow builds the workshop closure. Nix needs
                  # real host root to write the release symlink, not a mapped
                  # user-namespace root.
                  PrivateUsers = false;
                };
              };
            })

            # === Staging test server (migrated from asean-mt-server container) ===
            motortown-server.nixosModules.default
            self.nixosModules.gameSyslog

            ({
              config,
              pkgs,
              lib,
              ...
            }: {
              imports = [
                amc-backend.nixosModules.backend
                amc-backend.nixosModules.log-listener

                # --- Third staging instance: Shuto (C1Full, 7.20) ------------
                # Runs as its own service next to the C1 loop server
                # (motortown-server, 27778). Own unit
                # (motortown-server-shuto), own state dir
                # (/var/lib/motortown-server-shuto), own pak cache, own ports.
                # Port map: game 27780 / query 27018 / mod 5012+5013 /
                # webapi 8083.
                #
                # 0.7.20: boot the pure 7.20 server cook. Do not overlay old
                # 7.19 DataAssets; those records crash the GameThread.
                (motortown-server.lib.mkExtraInstance {
                  name = "shuto";
                  settings = {
                    enable = true;
                    enableMods = true;
                    maxFps = 60;
                    betaBranch = "beta";
                    mapName = "/Game/Mods/C1Full/Maps/C1Full";
                    modVersion = (import ./mod-versions.nix).staging;
                    enableExternalMods = {
                      # v11 plus the known-good six-garage map and fuel actor.
                      # 1,632 records / 383,814,784 B, sha256 a91aabf5…28d0.
                      zzz_AMC_Shuto_Server_v12garages_P = true;
                      # Slide Industries Attachments v1.0.2 + ProxyTech RepairKit
                      # (both 0.7.20). The zzzz compat pak is REQUIRED: it is the
                      # only Items.uasset that references both child tables
                      # (Items_SlidesAttachments + Items_ProxyRepair); without
                      # it the alphabetical load order lets Slide's table win
                      # and the RepairKit item is lost.
                      #   SlideZone_Attachments_P.pak          44,235,092 B, sha256 e05fadfc…d37
                      #   ProxyTech_RepairKit_P.pak             2,352,369 B, sha256 f12ac045…ee
                      #   zzzzSlideZone_ProxyTech_Compat_7.20_P.pak 193,948 B, sha256 1aa02109…5d3
                      # All three staged in the shuto .mod-cache and release store.
                      SlideZone_Attachments_P = true;
                      ProxyTech_RepairKit_P = true;
                      "zzzzSlideZone_ProxyTech_Compat_7.20_P" = true;
                      # Cathe0n's Overseas Imports (11 JDM/classic cars, 0.7.20).
                      # Server-side pak only: vanilla client paks carry the meshes.
                      #   228 records, 71,000,664 B,
                      #   sha256 5044ca0cf217a85378396d7f3f71d06971daf8414d38f84c441e356e7263363e
                      # NPCSpawnPrabability=0 on all 11 VehicleRows, so the AI
                      # traffic spawner never picks them up. Staged in the shuto
                      # .mod-cache and the release store.
                      # Zero path overlap with the four paks above (checked with
                      # repak list): all Overseas paths are its own vehicle dirs
                      # (/Game/{ToyotaMRS,RX7,HondaNSX,...}) plus
                      # ReservedRegistration/Slots/Slot01..11, so no load-order
                      # composite conflict.
                      # Note: this instance has no amc-backend, so the Overseas
                      # dealership pads are NOT spawned at boot; spawn them via
                      # POST :5012/dealers/spawn if the cars must be buyable.
                      "zzz_OverseasImport_Server_v2_P" = true;
                    };
                    # AI traffic tuning. Production (asean-mt-server) and the
                    # C1 instance both set these; the Shuto test instance ran
                    # without them and spawns no traffic.
                    engineIni = ''
                      mh.trafficSpawnVehicleMaxDistance=40000.0
                      mh.trafficSpawnVehicleMinDistance=25000.0
                      mh.trafficAgentMaxTickDeltaSeconds=5.0
                      mh.trafficTickPerFrame=20.0
                    '';
                    openFirewall = true;
                    port = 27780;
                    queryPort = 27018;
                    stateDirectory = "motortown-server-shuto";
                    user = "steam";
                    credentialsFile = config.age.secrets.steam-game.path;
                    environment = {
                      MOD_SERVER_PORT = "5012";
                      MOD_MANAGEMENT_PORT = "5013";
                      MOD_WEBHOOK_ENABLE_EVENTS = "none";
                      # In-game chat commands (/tp, /tps, /despawn). This instance
                      # has no amc-backend, so the mod's own chat hook provides
                      # them. Production leaves this unset: its commands come
                      # from the backend registry, and the hook stays off there.
                      MOD_CHAT_COMMANDS = "1";
                      # Named /tp destinations (the six C1 garages), declarative
                      # in nix/c1-tp-locations.json and copied to the store, so
                      # the list survives restarts and game updates. Z values are
                      # garage ground + 100 cm so the capsule clears the floor.
                      MOD_TP_LOCATIONS_FILE = "${./nix/c1-tp-locations.json}";
                    };
                    dedicatedServerConfig = {
                      ServerName = "Shuto Expressway Map | Download on Nexus | ASEAN Motor Club";
                      ServerMessage = ''
                        Welcome to the Shuto Expressway Map!

                        Explore the full C1 map, drive with the community, or run Time Attack.

                        Optional: Cathe0n's ToyotaMRS is installed on this server — get the
                        client mod from the Discord if you want to drive it.

                        Commands:
                        /tps — list available teleport destinations.
                        /tp <name> — teleport to a listed destination.
                        /repair — repair your current or last-used vehicle and fill its tank.

                        Hosted by ASEAN Motor Club.'';
                      Password = "";
                      MaxPlayers = 50;
                      MaxVehiclePerPlayer = 10;
                      bAllowPlayerToJoinWithCompanyVehicles = true;
                      bAllowCompanyAIDriver = true;
                      MaxHousingPlotRentalPerPlayer = 20;
                      MaxHousingPlotRentalDays = 15;
                      HousingPlotRentalPriceRatio = 5.0;
                      bAllowModdedVehicle = true;
                      NPCVehicleDensity = 1.0;
                      NPCPoliceDensity = 0.0;
                      bEnableHostWebAPIServer = true;
                      HostWebAPIServerPassword = "hackme";
                      HostWebAPIServerPort = 8083;
                      # 0.7.20 config schema.
                      PoliceRolePlayers = [];
                      bAllowCorporation = true;
                      bAllowPoliceVehicleByPlayerRole = true;
                      bAllowAdminToRemoveAdmin = true;
                      Admins = [
                        {
                          UniqueNetId = "76561198378447512";
                          Nickname = "freeman";
                        }
                      ];
                    };
                  };
                })
              ];
              age.secrets.backend-staging = {
                file = ./secrets/backend-staging.age;
                mode = "400";
              };
              age.secrets.steam-game = {
                file = ./secrets/steam.age;
                mode = "400";
                owner = "steam";
              };

              environment.variables = {
                GEOS_LIBRARY_PATH = "${pkgs.geos}/lib/libgeos_c.so";
                GDAL_LIBRARY_PATH = "${pkgs.gdal}/lib/libgdal.so";
              };

              nixpkgs.config.allowUnfree = true;

              users.users.steam = {
                isNormalUser = true;
                home = "/home/steam";
                createHome = true;
                shell = pkgs.bash;
                extraGroups = ["modders"];
              };

              services.gameSyslog.relpPort = 2515;

              services.amc-backend = {
                enable = true;
                port = 9001;
                allowedHosts = [
                  "test.aseanmotorclub.com"
                  "localhost"
                  "127.0.0.1"
                ];
                environmentFile = config.age.secrets.backend-staging.path;
                environment = {
                  GAME_SERVER_API_URL = "http://localhost:8081";
                  GAME_SERVER_API_PASSWORD = "hackme";
                  MOD_SERVER_API_URL = "http://localhost:5001";
                  WEBHOOK_SERVER_API_URL = "http://localhost:5000";
                  MOD_MANAGEMENT_API_URL = "http://localhost:5000";
                  PARTY_BONUS_ENABLED = "1";
                  # Bank heist: staging only. Prod leaves this unset, so the
                  # commands there answer "test server only" and the proximity
                  # cron is never scheduled.
                  HEIST_ENABLED = "1";
                  WEBHOOK_SSE_ENABLED = "1";
                  CHAT_VIA_WEBHOOK = "1";
                  CACHE_KEY_PREFIX = "test_";
                  IS_TEST_SERVER = "1";
                  GAME_LOG_TIMEZONE = "UTC";
                };
              };

              services.amc-log-listener = {
                enable = true;
                relpPort = 2515;
              };

              systemd.services.syslog.serviceConfig.TimeoutStopSec = "5s";

              services.motortown-server = {
                # Jeju staging test instance (port 27778, separate from shuto on 27780).
                enable = true;
                enableMods = true;
                maxFps = 30;
                restartSchedule = "3000-01-01 00:00:00";
                # 0.7.21 testbed: the 0.7.21 dedi build (buildid 27589519)
                # lives on the hidden `test` branch, same as prod. `beta`
                # lags the hotfix and a config-absent start would reinstall
                # the 0.7.20 build.
                betaBranch = "test";
                # 0.7.21 testbed: Jeju map. Every 0.7.20 external pak
                # crash-loops a 0.7.21 boot (status=3/NOTIMPLEMENTED); the
                # 0.7.21 external set is enabled below for the boot test.
                modVersion = (import ./mod-versions.nix).staging;
                enableExternalMods = {
                  # 0.7.21 update (2026-12-23): every 0.7.20 external pak was
                  # disabled on staging — a version-mismatched pak crash-loops
                  # a 0.7.21 boot. This instance is the 0.7.21 mod testbed:
                  # re-enable a key only after its 0.7.21 pak is staged +
                  # boot-tested here.
                  # 0.7.21 external pak set (2026-12-24, staging boot test):
                  # 7 paks staged in .mod-cache/paks (steam:modders 644), all
                  # sha256-verified against the operator's Nexus downloads
                  # (128,753,995 B total). DTF 1.9 must stay with the rest —
                  # the MoreAttachments/Slide items ride on its composite.
                  # The 0.7.20 copies they replace are in
                  # .mod-cache/paks-0.7.20-bak/.
                  "AAAA_DataTableFramework_99_P" = true; # DTF 1.9 — 2,057,934 B, sha256 87b3da80…2d78
                  "qxZap_satigt3_MoreAttachments_P" = true; # MoreAttachments 1.9 — 54,066,737 B, sha256 32560e87…61538
                  "MajasDetailWorksV4.4-7.21-SERVER_P" = true; # Maja Detail Works V4.4 (DEDI SERVER ONLY) — 18,778,407 B, sha256 28df5699…52067
                  "SlideZone_Attachments_P" = true; # Slide Industries 2026-12-27 drop — 52,330,931 B, sha256 c61f79b3…5cd8e (was 51,202,305 / 3122c3c7; 2,630→2,710 files, new SlidesStudio/CabStrobe* items)
                  "SlideZone_LightController_P" = true; # Slide Industries 2026-12-27 drop — 86,509 B, sha256 ec467ce2…1e5ba (was 83,935 / da6f7d73; same 14 files)
                  "ProxyTech_RepairKit_P" = true; # ProxyTech RepairKit 1.0-7.21 — 2,355,969 B, sha256 6fadad9e…1783
                  # Slide+ProxyTech compat composite — 2026-12-27 drop renames it to
                  # _7.21_ (same 12-file composite set: Items/Vehicles/VehicleParts/
                  # CharacterBodyParts/Decals), 208,808 B, sha256 1652f45f…54492.
                  # REPLACES the _7.20_ compat (208,708 B) — enable only one of them.
                  "zzzzSlideZone_ProxyTech_Compat_7.21_P" = true;
                  # qxZap MoreTuning 0.7.21 SERVER pak (operator Sharry upload
                  # 2026-12-24): 2,015,922 B, sha256 33ab175a…677c3, 756 files
                  # (376 part assets + its own VehicleParts composite +
                  # VehicleParts_MoreTuning child). DTF 1.9 lists
                  # VehicleParts_MoreTuning and its _99_P patch priority (99)
                  # beats this plain _P composite, so the tuning rows resolve
                  # through DTF. Client carries qxZap_MoreTuning_P.pak
                  # 215,893,287 B (CustomPak accepted + enabled).
                  "qxZap_MoreTuning_Server_P" = true;
                  # AMC 0.7.21 rebuilds (2026-12-24, staging boot test): our own
                  # paks rebuilt against the 0.7.21 client/server paks on top
                  # of the 0.7.21 DTF 1.9 above. Staged in .mod-cache/paks
                  # (steam:modders 644) + /var/lib/mod-releases/mods.
                  #   Industry v0.5.0 DTFCompat — 2,136,857 B, sha256 068a4ccd…e45d
                  #     (10 cargos + recipes, Cargos composite 97 rows +
                  #     Cargos_AMCIndustry 11 rows, 7 parents)
                  #   Missile v0.1.7 SERVER — 11,933,883 B, sha256 b48f4b15…2565c4
                  #     (3 constructible plants, 10 AMC materials/meshes; rebuilt
                  #     2026-12-26 with the Materials-map float fix — the earlier
                  #     build wrote int bits into the Float map and its sites
                  #     showed no required materials; CLIENT pak 8d914df6…1733787).
                  #     Boot-tested on staging 04:45 UTC, session created, 0 errors.
                  #   MissileCargo v0.1.7 — 1,859,285 B, sha256 e5530f94…f97e0
                  #     (Cargos_AMCMissile 3 rows)
                  #   Composites hub 0.1.0 — 748,282 B, sha256 fd23a8ca…e2cb7
                  #     (Buildings 543 rows/8 parents, Cargos 97/10, Items 656/26)
                  #   Pyramid v0.9.2 SERVER 0.7.21 — 3,105,362 B, sha256
                  #     d5b82c1d…3deb0b (19 building rows + 19 blueprint items +
                  #     15 tiered actors + Pyramid_Sink DP + 2 meshes, 52 files;
                  #     segmented rebuild, 0 retries, boot-tested on staging
                  #     03:22–03:28 UTC 2026-12-26 with session created, 0
                  #     errors). CLIENT pak 2,864,308 B, sha256 4914bb25…706b5e
                  #     on /var/lib/mod-releases/mods. Rebuilt with the current
                  #     UAssetTool (clear_static_meshes emits no imports; the
                  #     earlier build appended Name=None imports and crashed
                  #     FAsyncLoadingThread at world load). Staged in
                  #     .mod-cache/paks + /var/lib/mod-releases/mods.
                  "zzzzz_AMC_Pyramid_v0.9.2_0.7.21_SERVER_100_P" = true;
                  "zzzzz_AMC_Industry_v0.5.0_0.7.21_DTFCompat_100_P" = true;
                  "zzz_AMC_Missile_v0.1.7_0.7.21_SERVER_P" = true;
                  "zzz_AMC_MissileCargo_v0.1.7_0.7.21_P" = true;
                  "zzzz_AMC_Composites_v0.1.0_0.7.21_999_P" = true;
                  # GATE's AMC Tires V5.1 (0.7.21) — delta-only repack of the
                  # author's AMC_Tires_V5.1_7.21_P.pak (923,514 B, posted in the
                  # Discord "AMC Tires" forum thread 2026-12-22): ships only the
                  # VehicleParts_AMCTires row table + 30 AMC_* tire assets and
                  # DROPS the author's own VehicleParts composite, so DTF 1.9
                  # stays the single owner of VehicleParts (its parent list
                  # already references VehicleParts_AMCTires). 62 files, 70,510 B,
                  # sha256 ebbb32b0…dd43; round-trip verified (child uexp
                  # e1876eda…d6d7). APF_* rows inside the child table point at
                  # assets from GATE's APF pack (not shipped here).
                  "AMC_Tires_V5.1_7.21_Delta_P" = true;
                  # Overseas Import v7 REVISION (Catheon, 2026-12-27 Sharry drop,
                  # 0.7.21): author kept the v7 client filename but the build
                  # changed — 1,965 records vs 1,857 (+108 mirror meshes:
                  # RoomMirror + SideMirror_L/R for all 18 cars; 41 updated
                  # records incl. every BP_<Car>, EvoV/Fortuner SM_chassis01,
                  # Slot17 DealerComponent). Client pak 188,498,148 B, sha256
                  # cb7e9a62…f609. Server pak re-stripped with the SAME v2/v6/v7
                  # policy: DROP Textures/** (577) + their .ubulk,
                  # ReservedRegistration/Catalogs/** (6), Slots/SlotNN/
                  # DealerComponent.* (32), _cog/_paintfix/_paint2fix .txt (12)
                  # → 1,338 records, 181,267,150 B, sha256 277798f3…a66448;
                  # round-trip hash-list verified (added 0 / changed 0 / removed
                  # 627). Named _v7b_ so it does not collide with the previous v7
                  # server pak (8422fc40…, still in the store/cache). Staged in
                  # .mod-cache/paks + /var/lib/mod-releases/mods. Dealer pad row
                  # unchanged (Slot17 DealerComponent values are the same).
                  "zzz_OverseasImport_Server_v7b_stripped_P" = true;
                  CarPartsImport_P = false;
                  MoneyRun_P = false;
                  qxZap_CranyUnlocked_P = false;
                  "MajasDetailWorksV3-7.18_P" = false;
                  "MajasMnTrailerworksV6-7.18_P" = false;
                  # Schedule_I illicit-cargo pak (0.7.19). v0.4.21 (2026-09-22)
                  # = pure-client provenance build: every asset re-serialized
                  # from the CLIENT pak, with the Cargos composite written
                  # VERSIONED (WRITE_VERSIONED=1, mt-pak-extract @ cae3225) —
                  # a versioned write needs no unversioned schema contract and
                  # the client engine reads both formats. Freeman client-
                  # verified (loads, all names, Iron Mine prompt, gold bar
                  # furniture). Staging server-side test pending this deploy.
                  # md5 17dfee6cf866738ba30488c93dcc1164, 2099014 bytes.
                  # v0.7.0-rc1 (mt-pak-extract @ ce1b6c0b): meth chain (Phosphorus
                  # quarry->Nobong cook->Nivart furniture->shops->residents).
                  # Server pak md5 09a3eb91e0edd81487cc99cce9088f9e. Do NOT
                  # enable a pak whose game version suffix != 0.7.19.
                  # Do NOT enable a pak whose game
                  # version suffix != 0.7.19: the 0.7.18-era pak crash-loops
                  # this server at boot (status=3/NOTIMPLEMENTED, UE5 asset
                  # mismatch).
                  # v0.7.2 (mt-pak-extract @ 92d8e38): moonshine-keg->bottles
                  # restored, DestTypes [Errand,Factory], Money/pseudo storage
                  # 10, furniture Money outputs, Farm_Sunflower SunflowerSeed
                  # 500 (replace_storage:false). Server pak md5
                  # 848662a528381aaffe31b9c8cf29634e.
                  # v0.7.3 (mt-pak-extract @ a65066b): supply-chain storage
                  # rebalance — Sunflower Acetone 100 / HCl 50 (+ LiquidCocaine
                  # 40 new slot), Refinery CrudeOil 50 / Acetone 100, Hemp
                  # Kerosene 50, Quicklime CocaineBricks 50, Mine CornPallet
                  # 40, Courier 10/20, Export_Harbor Money 50; supermarket
                  # pseudo kept 10 (deliberate). Staging-tested 2026-09-29.
                  # Client pak md5 90737b6146869a8827a8df72eb603e68. Server
                  # pak md5 88e247e98cee6b384ddb7be5589998f3.
                  # v0.7.4 (mt-pak-extract @ a0f1c69): Moonshine Keg demand
                  # MaxStorage 20->5 at Supermarket + GasStation (pays
                  # unchanged 1.5x/1.2x). Server pak md5
                  # dc62fc777fdd977facb74fa19c36fcab.
                  # v0.7.5 (mt-pak-extract #44): CourierService transform 1
                  # CocainePacket -> 1 CocaineBag (was 1->5, time 120s kept).
                  # Server pak md5 8bee2538a70df6de5100d490281ec34c (v0.7.8).
                  # v0.7.7 (#47): money moved to furniture-factory recipes.
                  # v0.7.8 (#48): moonshine pays 50% of cocaine bags, no scaling; pseudo per-km x2.
                  # v0.7.6 (mt-pak-extract #45): pseudo production moved
                  # Supermarket -> pallet warehouses (Money 1 -> Pseudoephedrine
                  # x1 @60s, Money demand max 40, storages 10/10 matching SM);
                  # no resident pseudo demand; quicklime-only consumption (demand
                  # max 30); quicklime CocaineBricks/MethBase production 120s;
                  # all our recipes capped at 300s.
                  # v0.7.9: rebuilt for game 0.7.20 (client build 26722054) —
                  # 1,202,204 B, sha256 2d9482c3…, 88 entries, 21 cargos.
                  # STAGING IS THE 0.7.20 TEST: only this pak is enabled; the
                  # 7.19 paks below stay OFF because a mismatched version
                  # crash-loops the server at boot (status=3/NOTIMPLEMENTED).
                  # "Schedule_I_v0.7.9_0.7.20_SERVER_P" = true;
                  # MoreAttachments 1.6 (qxZap, workshop 2026-11-18) — testing
                  # alongside schedule-i on 0.7.20: 19,420,899 B, V8B pak,
                  # 860 asset pairs. Ships its own DataAsset/Items/Items table
                  # and needs the DataTable Framework; verify it does not
                  # clobber 0.7.20 vanilla rows.
                  # qxZap_satigt3_MoreAttachments_P = true;
                  # AMC Missiles v0.1.0 (0.7.20 test build): 3 constructible
                  # buildings (Launch Complex / Missile Assembly Plant /
                  # Uranium Enrichment Plant), 3 cargos (Ballistic Missile,
                  # Uranium Ore [Dump, IronOre-based], Enriched Uranium) and
                  # the Quarry 05 ore source.
                  #   SERVER pak 12,474,816 B sha256 85d67397…fba5
                  #   CARGO  pak  1,914,588 B sha256 6ded1abb…d06a
                  # The CARGO pak is the _102_P build, NOT the published
                  # _101_P: it hosts the UraniumOre row in its own
                  # Cargos_AMCMissile child instead of replacing vanilla
                  # Cargos_01, and its Cargos composite registers
                  # Cargos_ScheduleI as an import-only parent. That keeps
                  # Schedule_I's cargo rows (CocaPaste et al.) alive —
                  # zzz_AMC_* sorts after Schedule_I_v*, so a composite that
                  # did not name Cargos_ScheduleI would drop them silently.
                  # Do not swap in the store's _101_P here.
                  # "zzz_AMC_Missile_v0.1.4_0.7.20_SERVER_101_P" = true;
                  # "zzz_AMC_MissileCargo_v0.1.4_0.7.20_DTFCompat_102_P" = true;
                  # DataTableFramework + Overseas Import cars (0.7.20): aligns
                  # staging with prod and replaces the ephemeral runtime drop-in.
                  # "AAAA_DataTableFramework_99_P" = true;
                  # "zzz_OverseasImport_Server_v2_P" = true;
                  # C1 Shuto loop dedicated-server pak (WindowsServer cook of the
                  # C1 project, 61,986,235 B, sha256 ed3fcfd5a8d20546d8a412dd8521
                  # 8226ac812c9bb0ac9393fd713903075d83f6). Render assets stripped,
                  # collision byte-identical to the client pak. Served from
                  # /var/lib/mod-releases/mods/ on amc-peripheral.
                  # C1 Shuto paks are 0.7.19 cooks — OFF for the 0.7.20 test.
                  zzz_AMC_C1_Server_P = false;
                };
                engineIni = ''
                  mh.maxCombinedVehicleLength=4000
                  mh.cargoStackMaxVehicleHeight=420
                  mh.eventRacingMoneyPerKm=300
                  mh.fuelPriceByInventoryMax=5
                  mh.housingValidateHousingArea=0
                  mh.invalidPartsDisableLeaderboard=0
                  mh.cargoPaymentMultiplier=10
                  mh.refuelEVMinPercentPerSeconds=0.002000000026077032
                  mh.refuelkWPerSeconds=0.5
                  mh.trafficSpawnVehicleMaxDistance=20000.0
                  mh.trafficSpawnVehicleMinDistance=10000.0
                  mh.fuelPriceByInventoryMax=10.0
                  mh.fuelPriceByInventoryMin=10.0
                  mh.aiVehicleMaxDistance=50000.0
                  mh.trafficAgentMaxTickDeltaSeconds=5.0
                  mh.trafficTickPerFrame=20.0
                  mh.companyVehicleSlotCostBase=1
                  mh.companyEditorAsDediForCorporation=1
                '';
                enableLogStreaming = true;
                logsTag = "amc-test";
                openFirewall = true;
                port = 27778;
                queryPort = 27016;
                user = "steam";
                relpServerHost = "localhost";
                relpServerPort = 2515;
                environment = {
                  MOD_SERVER_PORT = "5001";
                  MOD_MANAGEMENT_PORT = "5000";
                  MOD_WEBHOOK_ENABLE_EVENTS = "none";
                  # Hides the replicated bIsAdmin flag from clients (MTDediMod
                  # AdminHide, PR #52). Server keeps the real value, so admin
                  # permissions are unaffected; only the star/suffix is hidden.
                  MOD_HIDE_ADMIN_FLAG = "1";
                  MOD_AUTO_INJECT_DP = "1";
                  MOD_INJECT_DP_LOC_X = "-290000";
                  MOD_INJECT_DP_LOC_Y = "190000";
                  MOD_INJECT_DP_LOC_Z = "-21900";
                  MOD_INJECT_DP_NAME = "Maize Farm";
                };
                credentialsFile = config.age.secrets.steam-game.path;
                dedicatedServerConfig = {
                  ServerName = "ASEAN Motor Club - Staging Test";
                  ServerMessage = ''                    THIS IS A TEST SERVER.
                    Please join ASEAN Motor Club instead'';
                  Password = "";
                  MaxPlayers = 50;
                  MaxVehiclePerPlayer = 10;
                  bAllowPlayerToJoinWithCompanyVehicles = true;
                  bAllowCompanyAIDriver = true;
                  MaxHousingPlotRentalPerPlayer = 20;
                  MaxHousingPlotRentalDays = 15;
                  HousingPlotRentalPriceRatio = 0.01;
                  bAllowModdedVehicle = true;
                  NPCVehicleDensity = 0.0;
                  NPCPoliceDensity = 0.0;
                  bEnableHostWebAPIServer = true;
                  HostWebAPIServerPassword = "hackme";
                  HostWebAPIServerPort = 8081;
                  Admins = [
                    {
                      UniqueNetId = "76561198378447512";
                      Nickname = "freeman";
                    }
                  ];
                };
              };

              # Memory backstop for the staging Jeju instance. This is the unit
              # that ballooned to 28.5 GB on 2026-12-05 and took the whole host
              # into a global OOM (amc-bot SIGABRT, wiki php children killed,
              # the agent container died and was restarted by systemd).
              # Steady state is 9-10 GB; MemoryHigh forces reclaim first,
              # MemoryMax kills this cgroup alone instead of the host.
              systemd.services.motortown-server.serviceConfig = {
                MemoryHigh = "12G";
                MemoryMax = "16G";
              };

              # Same deal for the Shuto full-map instance.
              systemd.services.motortown-server-shuto.serviceConfig = {
                Nice = lib.mkForce 10;
                MemoryHigh = "6G";
                MemoryMax = "8G";
              };

              # Use default CPUAffinity from motortown-server.nix ("0 1 2 3")
              # to isolate game server from backend services on shared host.

              networking.firewall.allowedTCPPorts = [
                9001
                8081
                5001
              ];

              services.nginx.virtualHosts."test.aseanmotorclub.com" = {
                enableACME = true;
                forceSSL = true;
                locations = {
                  "/" = {
                    proxyPass = "http://127.0.0.1:9001/api/";
                    recommendedProxySettings = true;
                    extraConfig = ''
                      add_header 'Access-Control-Allow-Origin' '*' always;
                      add_header 'Access-Control-Allow-Methods' 'POST, PUT, DELETE, GET, PATCH, OPTIONS' always;
                    '';
                  };
                  "/api" = {
                    proxyPass = "http://127.0.0.1:9001";
                    recommendedProxySettings = true;
                    extraConfig = ''
                      add_header 'Access-Control-Allow-Origin' '*' always;
                      add_header 'Access-Control-Allow-Methods' 'POST, PUT, DELETE, GET, PATCH, OPTIONS' always;
                    '';
                  };
                  "/admin" = {
                    proxyPass = "http://127.0.0.1:9001";
                    recommendedProxySettings = true;
                  };
                  "/static/" = let
                    inherit (amc-backend.packages.${pkgs.system}) staticRoot;
                  in {
                    alias = "${staticRoot}/";
                  };
                };
              };

              # Public api/server edge on amc-peripheral. Both hostnames terminate
              # here on this host's static public IP and reach the production
              # backend over the tailnet (100.127.35.95), so asean-mt-server no
              # longer needs its own public/static IP. Locations mirror the origin
              # vhosts in machines/asean-mt-server/configuration.nix and the
              # api.aseanmotorclub.com vhost in this flake.
              services.nginx.virtualHosts."api.aseanmotorclub.com" = {
                enableACME = true;
                forceSSL = true;
                locations = {
                  "/" = {
                    proxyPass = "http://100.127.35.95:9000/api/";
                    recommendedProxySettings = true;
                    extraConfig = ''
                      add_header 'Access-Control-Allow-Origin' '*' always;
                      add_header 'Access-Control-Allow-Methods' 'POST, PUT, DELETE, GET, PATCH, OPTIONS' always;
                    '';
                  };
                  "/api" = {
                    proxyPass = "http://100.127.35.95:9000";
                    recommendedProxySettings = true;
                    extraConfig = ''
                      add_header 'Access-Control-Allow-Origin' '*' always;
                      add_header 'Access-Control-Allow-Methods' 'POST, PUT, DELETE, GET, PATCH, OPTIONS' always;
                    '';
                  };
                  "/admin" = {
                    proxyPass = "http://100.127.35.95:9000";
                    recommendedProxySettings = true;
                  };
                  "/static/" = let
                    inherit (amc-backend.packages.${pkgs.system}) staticRoot;
                  in {
                    alias = "${staticRoot}/";
                  };
                  # DokuWiki OAuth endpoints
                  "/o/" = {
                    proxyPass = "http://100.127.35.95:9000";
                    recommendedProxySettings = true;
                  };
                };
              };

              services.nginx.virtualHosts."server.aseanmotorclub.com" = {
                enableACME = true;
                forceSSL = true;
                locations = {
                  "/api/player_positions/" = {
                    proxyPass = "http://100.127.35.95:9000/api/player_positions/";
                    recommendedProxySettings = true;
                    extraConfig = ''
                      proxy_buffering off;
                      add_header 'Access-Control-Allow-Origin' '*' always;
                      add_header 'Access-Control-Allow-Methods' 'POST, PUT, DELETE, GET, PATCH, OPTIONS' always;
                    '';
                  };
                  "/api/player_count/" = {
                    proxyPass = "http://100.127.35.95:9000/api/player_count/";
                    recommendedProxySettings = true;
                    extraConfig = ''
                      proxy_buffering off;
                      add_header 'Access-Control-Allow-Origin' '*' always;
                      add_header 'Access-Control-Allow-Methods' 'GET, OPTIONS' always;
                    '';
                  };
                  "/api/player_positions_b" = {
                    proxyPass = "http://100.127.35.95:9000/api/player_positions_b";
                    recommendedProxySettings = true;
                    extraConfig = ''
                      proxy_http_version 1.1;
                      proxy_set_header Upgrade $http_upgrade;
                      proxy_set_header Connection "upgrade";
                      add_header 'Access-Control-Allow-Origin' '*' always;
                    '';
                  };
                  "/api" = {
                    proxyPass = "http://100.127.35.95:9000/api";
                    recommendedProxySettings = true;
                    extraConfig = ''
                      add_header 'Access-Control-Allow-Origin' '*' always;
                      add_header 'Access-Control-Allow-Methods' 'POST, PUT, DELETE, GET, PATCH, OPTIONS' always;
                      # House viewer GLBs are geometry + JSON (textures are external WebP), so gzip cuts them
                      # to ~31% on the wire. A location-level gzip_types replaces the http-level MIME list,
                      # so keep application/json (API responses) in it.
                      gzip_types application/json model/gltf-binary;
                    '';
                  };
                  "/login/token" = {
                    proxyPass = "http://100.127.35.95:9000/login/token";
                    extraConfig = ''
                      add_header 'Access-Control-Allow-Origin' '*' always;
                      add_header 'Access-Control-Allow-Methods' 'POST, PUT, DELETE, GET, PATCH, OPTIONS' always;
                    '';
                  };
                  "/docs" = {
                    proxyPass = "http://100.127.35.95:8002/docs";
                    extraConfig = ''
                      add_header 'Access-Control-Allow-Origin' '*' always;
                      add_header 'Access-Control-Allow-Methods' 'POST, PUT, DELETE, GET, PATCH, OPTIONS' always;
                    '';
                  };
                  "/openapi.json" = {
                    proxyPass = "http://100.127.35.95:8002/openapi.json";
                    extraConfig = ''
                      add_header 'Access-Control-Allow-Origin' '*' always;
                      add_header 'Access-Control-Allow-Methods' 'POST, PUT, DELETE, GET, PATCH, OPTIONS' always;
                    '';
                  };
                  "/eco" = {
                    proxyPass = "http://100.127.35.95:3001";
                  };
                  # Error-report HTML lives on the prod host's disk; fetch it back
                  # through the origin nginx vhost over the tailnet.
                  "/errors/" = {
                    proxyPass = "https://100.127.35.95/errors/";
                    extraConfig = ''
                      proxy_ssl_server_name on;
                      proxy_ssl_name server.aseanmotorclub.com;
                      proxy_set_header Host server.aseanmotorclub.com;
                      autoindex off;
                    '';
                  };
                  "/" = {
                    root = "/srv/www";
                    extraConfig = ''
                      add_header 'Access-Control-Allow-Origin' '*' always;
                      add_header 'Access-Control-Allow-Methods' 'POST, PUT, DELETE, GET, PATCH, OPTIONS' always;
                    '';
                  };
                };
              };
            })
          ];
        };
      };
      perSystem = {
        config,
        self',
        inputs',
        pkgs,
        system,
        ...
      }: let
        pkgs = nixpkgs.legacyPackages.${system};
      in {
        packages.amc-peripheral-env = amc-peripheral.packages.${system}.default;
        devShells.default = pkgs.mkShell {
          packages =
            [
              pkgs.nil
              pkgs.alejandra
              pkgs.nixos-rebuild
              pkgs.google-cloud-sdk
              pkgs.ffmpeg
              pkgs.rustc
              pkgs.cargo
              pkgs.jq
              pkgs.rsync
              pkgs.gh
              pkgs.git
            ]
            ++ (import ./nix/scripts.nix {
              lib = nixpkgs.lib;
              inherit pkgs;
              argc = pkgs.argc;
            });
          buildInputs = [
            (ragenix.packages.${system}.default)
          ];
        };
      };
    };
}
