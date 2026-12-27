# GnuPG 2.5.x. nixpkgs only packages the 2.4 LTS branch, so override it with the
# upstream release, unpatched like Homebrew's (nixpkgs' patches are FreePG behavior
# changes written for 2.4). Not in the binary cache: a bump rebuilds locally (~40 min,
# mostly the test suite). Bump: version + hash (`nix store prefetch-file <url>`).
{ gnupg, fetchurl }:
gnupg.overrideAttrs (old: rec {
  version = "2.5.24";
  src = fetchurl {
    url = "mirror://gnupg/gnupg/gnupg-${version}.tar.bz2";
    hash = "sha256-vxSdAaK5/MDkWJuK6Gl9PVxVfqSO2Vo/pV3TsRh+YDk=";
  };
  patches = [ ];
  # 2.4's postPatch swaps the Ubuntu keyserver default; 2.5 no longer ships it.
  postPatch = "";
})
