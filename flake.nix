{
  description = "Mullvad VPN — declarative daemon and GUI preferences";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-parts.url = "github:hercules-ci/flake-parts";
    git-hooks = {
      url = "github:cachix/git-hooks.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    std = {
      url = "github:Daaboulex/nix-packaging-standard/release";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.git-hooks.follows = "git-hooks";
    };
  };

  outputs =
    inputs@{
      flake-parts,
      ...
    }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];

      imports = [
        inputs.std.flakeModules.base
        {
          perSystem.std.option-reference = {
            "NixOS module" = ./nixos-module.nix;
            "Home Manager module" = ./hm-module.nix;
          };
        }
      ];

      flake.nixosModules.default = import ./nixos-module.nix;
      flake.homeModules.default = import ./hm-module.nix;

      perSystem =
        { system, pkgs, ... }:
        let
          inherit (inputs.nixpkgs) lib;

          everyOption.services.mullvad-vpn-declarative = {
            enable = true;
            package = pkgs.mullvad;
            settings = {
              autoConnect = true;
              lockdownMode = true;
              lan = true;
              betaProgram = true;
              dns = {
                mode = "custom";
                blockAds = true;
                blockTrackers = true;
                blockMalware = true;
                blockAdultContent = true;
                blockGambling = true;
                blockSocialMedia = true;
                customServers = [
                  "9.9.9.9"
                  "2620:fe::fe"
                ];
              };
              obfuscation = {
                mode = "lwo";
                udp2tcpPort = 443;
                shadowsocksPort = 51900;
                wireguardPort = 51820;
                lwoPort = 51820;
              };
              multihop.enable = true;
              relay = {
                ipVersion = "v4";
                providers = [
                  "31173"
                  "M247"
                ];
                ownership = "owned";
              };
              apiAccess = {
                direct = true;
                mullvadBridges = true;
                encryptedDnsProxy = true;
              };
              tunnel = {
                quantumResistant = "on";
                ipv6 = true;
                mtu = 1280;
                allowedIps = [
                  "10.0.0.0/8"
                  "fd00::/8"
                ];
                userspace = true;
                rotationIntervalHours = 24;
                daita = {
                  enable = true;
                  useMultihopIfNecessary = true;
                };
              };
            };
          };
        in
        {
          packages.mullvad-vpn = pkgs.mullvad-vpn;
          packages.default = pkgs.mullvad-vpn;

          checks.module-eval-nixos = inputs.std.lib.nixosModuleCheck {
            inherit (inputs) nixpkgs;
            inherit system;
            module = ./nixos-module.nix;
            config = everyOption;
          };

          std.vm.daemon = {
            emulate = true;
            nodes.machine.imports = [
              ./nixos-module.nix
              everyOption
            ];
            testScript = ''
              import json


              def settings():
                  return json.loads(machine.succeed("cat /etc/mullvad-vpn/settings.json"))


              with subtest("the daemon takes every declared setting"):
                  machine.wait_for_unit("mullvad-daemon.service")
                  machine.succeed("systemctl start mullvad-apply-settings.service")

              with subtest("the daemon reports what was declared"):
                  for command, answer in {
                      "auto-connect get": "Autoconnect: on",
                      "lockdown-mode get": "on",
                      "lan get": "allow",
                      "dns get": "9.9.9.9",
                      "relay get": "31173",
                      "anti-censorship get": "51820",
                  }.items():
                      said = machine.succeed(f"mullvad {command}")
                      assert answer in said, f"mullvad {command} says {said}, without {answer}"
                  tunnel = settings()["tunnel_options"]
                  assert tunnel["wireguard"]["mtu"] == 1280, tunnel
                  assert tunnel["wireguard"]["userspace"] is True, tunnel
                  assert "fd00::/8" in machine.succeed("cat /etc/mullvad-vpn/settings.json")

              with subtest("applying the settings again changes none"):
                  before = settings()
                  machine.succeed("systemctl start mullvad-apply-settings.service")
                  assert settings() == before
            '';
          };

          checks.module-eval-hm = inputs.std.lib.homeModuleCheck {
            inherit (inputs) nixpkgs home-manager;
            inherit system;
            module = ./hm-module.nix;
            config.programs.mullvad-vpn-gui = {
              enable = true;
              package = pkgs.mullvad-vpn;
              autostart = true;
              settings = {
                preferredLocale = "de";
                autoConnect = true;
                enableSystemNotifications = true;
                monochromaticIcon = true;
                startMinimized = true;
                unpinnedWindow = true;
                animateMap = true;
              };
            };
          };

          checks.apply-commands-parse =
            let
              evaluate =
                config:
                lib.evalModules {
                  modules = [
                    ./nixos-module.nix
                    config
                    {
                      options.systemd.services = lib.mkOption { type = lib.types.attrsOf lib.types.anything; };
                      config._module = {
                        args = { inherit pkgs; };
                        check = false;
                      };
                    }
                  ];
                };

              leafOptions =
                options:
                lib.concatMap (
                  option:
                  let
                    nested = removeAttrs (option.type.getSubOptions option.loc) [ "_module" ];
                  in
                  if option.internal or false || !(option.visible or true) then
                    [ ]
                  else if nested == { } then
                    [ option ]
                  else
                    leafOptions nested
                ) (lib.collect lib.isOption options);

              declared = leafOptions (evaluate { }).options.services.mullvad-vpn-declarative;
              unset = lib.filter (option: !lib.hasAttrByPath option.loc everyOption) declared;

              ofType = name: lib.filter (option: option.type.name == name) declared;

              # why: one configuration tries one value of an enum, and a value the client refuses hides behind it
              everyChoice = lib.concatMap (
                option:
                map (
                  value: lib.recursiveUpdate everyOption (lib.setAttrByPath option.loc value)
                ) option.type.functor.payload.values
              ) (ofType "enum");

              enabled.services.mullvad-vpn-declarative.enable = true;
              everySwitchOff = lib.recursiveUpdate (lib.foldl' (
                config: option: lib.recursiveUpdate config (lib.setAttrByPath option.loc false)
              ) everyOption (ofType "bool")) enabled;
            in
            lib.throwIf (unset != [ ])
              "apply-commands-parse sets no value for ${lib.concatMapStringsSep ", " toString unset}"
              (
                inputs.std.lib.commandsParse {
                  inherit pkgs;
                  name = "apply-commands-parse";
                  client = pkgs.mullvad;
                  program = "mullvad";
                  command = "^[[:space:]]*run (mullvad .*)$";
                  scripts =
                    map
                      (config: (evaluate config).config.systemd.services.mullvad-apply-settings.serviceConfig.ExecStart)
                      (
                        [
                          enabled
                          everySwitchOff
                        ]
                        ++ everyChoice
                      );
                }
              );
        };
    };
}
