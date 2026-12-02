{
  lib,
  buildNpmPackage,
  fetchFromGitHub,
}:
# v6.13.9 rejects unsafe paths in torrent metadata; nixpkgs has 6.13.7.
# Drop once nixpkgs reaches it.
buildNpmPackage rec {
  pname = "cross-seed";
  version = "6.13.9";

  src = fetchFromGitHub {
    owner = "cross-seed";
    repo = "cross-seed";
    tag = "v${version}";
    hash = "sha256-8WdSolN/AbW7C7HKrQpA3S+yndYJSq6eQ0/ahqHvHpc=";
  };

  npmDepsHash = "sha256-60YMls10w+PxgNLq2Bl3DXBUt3EWtQL5Zotn/ft+U5E=";

  meta = with lib; {
    description = "Fully-automatic torrent cross-seeding with Torznab";
    homepage = "https://cross-seed.org";
    license = licenses.asl20;
    mainProgram = "cross-seed";
    maintainers = [maintainers.mkez];
  };
}
