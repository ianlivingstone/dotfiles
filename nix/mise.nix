# mise for Linux, from the upstream static (musl) release binary. nixpkgs' build is
# slow to start and its HTTP client can't reach TLS 1.3-only hosts, which breaks
# mise's signature checks.
#
# Not used on macOS: launched from the read-only /nix/store, macOS re-runs its launch
# security check on large binaries every time (~150 ms for mise's 180 MB; mise runs on
# every prompt and shim call). macOS gets mise from Homebrew instead (nix/darwin.nix).
#
# Bump: version + both hashes (the release's SHASUMS256.txt, then
# `nix hash convert --hash-algo sha256 --to sri <hex>`).
{ lib, stdenvNoCC, fetchurl }:
let
  version = "2026.12.18";
  platforms = {
    x86_64-linux = { asset = "linux-x64-musl"; hash = "sha256-+4XKGcl7OAxHj0Iq4Szc+i0+nqtHT3fWgPH7RZaajOI="; };
    aarch64-linux = { asset = "linux-arm64-musl"; hash = "sha256-HiZ+qV8fDpPPT2aAq1cQVhN5g+Rghq1+rZTC5PoZHBU="; };
  };
  system = stdenvNoCC.hostPlatform.system;
  platform = platforms.${system} or (throw "nix/mise.nix: no mise release for ${system}");
in
stdenvNoCC.mkDerivation {
  pname = "mise";
  inherit version;
  src = fetchurl {
    url = "https://github.com/jdx/mise/releases/download/v${version}/mise-v${version}-${platform.asset}.tar.gz";
    inherit (platform) hash;
  };
  sourceRoot = "mise";
  # Static binary: copy it as-is.
  dontConfigure = true;
  dontBuild = true;
  dontFixup = true;
  installPhase = ''
    runHook preInstall
    install -Dm755 bin/mise $out/bin/mise
    runHook postInstall
  '';
  meta = {
    description = "Polyglot runtime and tool version manager (upstream binary)";
    homepage = "https://mise.jdx.dev";
    mainProgram = "mise";
    platforms = lib.attrNames platforms;
  };
}
