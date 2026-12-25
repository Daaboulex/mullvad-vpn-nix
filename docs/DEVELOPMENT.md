# Development

```bash
nix develop
nix flake check --no-build
nix build
nix fmt
```

`nix build` builds `packages.default`, which is nixpkgs' `mullvad-vpn`
unchanged. `packages.mullvad-vpn` is the same package. The flake is declared
for `x86_64-linux` and `aarch64-linux` and follows `nixos-unstable`.

The dev shell, the formatter and the commit hooks come from
`inputs.std.flakeModules.base`, the base module of
`github:Daaboulex/nix-packaging-standard` on its `release` branch.
[`.envrc`](../.envrc) loads the shell through direnv. Run `direnv allow` once
per clone.

## Checks

[`flake.nix`](../flake.nix) declares four checks of its own. The first two
instantiate a module with every option set, so that activation errors surface.

- `checks.module-eval-nixos` instantiates
  [`nixos-module.nix`](../nixos-module.nix) with `everyOption` from
  `flake.nix`.
- `checks.module-eval-hm` instantiates [`hm-module.nix`](../hm-module.nix).
- `checks.apply-commands-parse` builds the apply script from the defaults and
  from `everyOption`, once with every switch off and once for each value of an
  option with a fixed list of values. It runs each `mullvad` command of those
  scripts through the packaged client and fails on one the client refuses. A
  new option fails it until `everyOption` sets that option too.
- `checks.vm-daemon` boots a virtual machine with `everyOption`. The daemon has
  to take every setting, report the declared values, and hold the same settings
  after they are applied a second time. By name: `nix build -L .#vm.daemon`.

No check has an account, so none proves that a tunnel comes up.

## CI

[`ci.yml`](../.github/workflows/ci.yml) runs the standard's package CI
workflow on a push to `main` or `master`, on a pull request and on a manual
dispatch.

[`maintenance.yml`](../.github/workflows/maintenance.yml) runs the standard's
package maintenance workflow on a schedule. It runs weekly unless the
repository variable `MAINTENANCE_CADENCE` says `daily` or `biweekly`.

## Where the version comes from

| | |
|---|---|
| Project | [mullvad/mullvadvpn-app](https://github.com/mullvad/mullvadvpn-app) |
| License | GPL-3.0 |
| Tracked | via nixpkgs (no independent pin) |

[`update.json`](../.github/update.json) states the same: its upstream type is
`none`, so nothing here follows an upstream release. A new Mullvad version
arrives with nixpkgs.
