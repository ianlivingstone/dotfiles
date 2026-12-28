# nix-darwin: CLI tools from nix/packages.nix and GUI apps as Homebrew casks.
# Files in $HOME belong to GNU Stow; nothing here writes there.
{ pkgs, user, ... }:
{
  nixpkgs.hostPlatform = "aarch64-darwin";
  system.stateVersion = 6;
  system.primaryUser = user; # the homebrew module runs brew as this user
  nix.enable = false; # Determinate Nix manages the daemon

  environment.systemPackages = import ./packages.nix { inherit pkgs; };
  # Lets ~/.config/direnv/direnvrc load nix-direnv from a stable path.
  environment.pathsToLink = [ "/share/nix-direnv" ];

  # Leave /etc/zshrc, /etc/zshenv, /etc/bashrc alone (Apple's + the Nix installer's).
  # nix-darwin's versions drop Apple's Home/End/Delete key bindings and turn on
  # SHARE_HISTORY. shell/core.sh adds this system's bin dir and completions instead.
  programs.zsh.enable = false;
  programs.bash.enable = false;

  homebrew = {
    enable = true;
    # mise runs on every prompt; from /nix/store macOS re-checks its 180 MB binary on
    # each launch (~150 ms), from Homebrew it's ~10 ms. See nix/mise.nix.
    brews = [ "mise" ];
    casks = [
      "claude-code"
      "docker-desktop"
    ];
    # Don't uninstall formulas/casks that aren't listed (hand-installed ones stay).
    onActivation.cleanup = "none";
    # Homebrew 7 asks before installing anything by default; activation has to run
    # unattended (and in CI, with no TTY).
    onActivation.extraEnv.HOMEBREW_NO_ASK = "1";
  };
}
