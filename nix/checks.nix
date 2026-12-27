# `nix flake check` entries. Each wraps a script in nix/checks/ so the same check
# also runs without Nix: `bash nix/checks/<name>.sh .`
{ pkgs, src }:
let
  check = name: deps:
    pkgs.runCommand "check-${name}" { nativeBuildInputs = deps; } ''
      ${pkgs.bash}/bin/bash ${src}/nix/checks/${name}.sh ${src}
      touch $out
    '';
in
{
  shell = check "shell" [ pkgs.zsh pkgs.shellcheck ];
  stow = check "stow" [ pkgs.stow ];
  no-store-paths = check "no-store-paths" [ ];
  owner-overlap = check "owner-overlap" [ ];
}
