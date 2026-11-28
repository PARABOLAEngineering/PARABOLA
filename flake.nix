{
  description = "Hermetic development toolchain for PARABOLA (Laminar One core, CLI and Flutter GUI)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-25.11";
  };

  outputs = { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" "x86_64-darwin" "aarch64-darwin" ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f system);

      mkShell = system:
        let
          pkgs = import nixpkgs { inherit system; };
          # Packages that only exist on some channels/platforms.
          optional = p: if p == null then [ ] else [ p ];
          blaze = pkgs.blaze or null;
          linuxOnly = pkgs.lib.optionals pkgs.stdenv.isLinux [
            pkgs.valgrind
            pkgs.flatpak-builder
          ];
        in
        pkgs.mkShell {
          name = "parabola-env-${system}";

          packages = with pkgs; [
            # Rust core, CLI and daemon
            rustc
            cargo
            rustfmt
            clippy
            rust-analyzer
            rustup

            # Native/FFI toolchain
            pkg-config
            cmake
            ninja
            python3

            # Icons, screenshots and release assets
            imagemagick

            # Flutter/GUI helper tools (Flutter itself is installed separately:
            # https://docs.flutter.dev/get-started/install)
            jq
            unzip
            zip
          ] ++ linuxOnly ++ optional blaze;

          shellHook = ''
            export CC=${pkgs.stdenv.cc}/bin/cc
            export CXX=${pkgs.stdenv.cc}/bin/c++
            export RUST_BACKTRACE=1
            # Build scripts prefer blaze and fall back to cargo automatically.
            export PARABOLA_USE_BLAZE=1
            echo "[PARABOLA-NIX] ${system} toolchain active (rustc $(rustc --version 2>/dev/null | cut -d' ' -f2))"
          '';
        };
    in
    {
      devShells = forAllSystems (system: {
        default = mkShell system;
      });

      formatter = forAllSystems (system: (import nixpkgs { inherit system; }).nixfmt-rfc-style);
    };
}
