{
  description = "Dotfiles: Nix for tools, mise for runtimes, GNU Stow for $HOME";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    nix-darwin.url = "github:nix-darwin/nix-darwin";
    nix-darwin.inputs.nixpkgs.follows = "nixpkgs";
    # Intentionally no home-manager: Stow owns $HOME.
  };

  outputs = { self, nixpkgs, nix-darwin }:
    let
      systems = [ "aarch64-darwin" "x86_64-linux" "aarch64-linux" ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
      # Read at build time (needs --impure) so no username is committed. Under sudo,
      # USER is root; SUDO_USER is the person who ran darwin-rebuild.
      sudoUser = builtins.getEnv "SUDO_USER";
      user = if sudoUser != "" then sudoUser else builtins.getEnv "USER";
    in
    {
      # macOS: sudo darwin-rebuild switch --flake .#default --impure
      darwinConfigurations.default = nix-darwin.lib.darwinSystem {
        specialArgs = { inherit user; };
        modules = [ ./nix/darwin.nix ];
      };

      checks = forAllSystems (pkgs: import ./nix/checks.nix { inherit pkgs; src = self; });
    };
}
