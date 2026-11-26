{
  description = "Hermetic toolchain for PARABOLA";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-24.05";
  };

  outputs = { self, nixpkgs }: let
    system = "x86_64-linux";
    pkgs = import nixpkgs { inherit system; };
  in {
    devShells.default = pkgs.mkShell {
      name = "parabola-env";

      nativeBuildInputs = with pkgs; [
        gcc
        gdb
        clang
        lld
        llvm
        pkg-config

        # For your FFmpeg static module work
        ffmpeg
        nasm
        yasm

        # For PARABOLA core
        rustup
        cmake
        ninja

        # For wrapgen, scripting, and misc
        python3
      ];

      # Guarantee our compilers override system junk
      shellHook = ''
        export CC=gcc
        export CXX=g++
        export LD=ld.lld
        echo "[PARABOLA-NIX] Hermetic environment active"
      '';
    };
  };
}
