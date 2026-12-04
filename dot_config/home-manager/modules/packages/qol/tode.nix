{ pkgs, lib, ... }:

# terminal-code ("tode") — VS Code in the terminal. Not in nixpkgs, so this
# mirrors the official installer (https://tode.sh/install): same release URLs,
# same sha256 table, pinned at v0.4.7.
#
# Uninstall is two-part:
#   1. data:   `tode --uninstall --yes` — removes XDG data/state/cache, the
#              font, ghostty edits, and the ~/.local/bin shim. The store-root
#              deletion is patched out below (postPatch), so this is safe to
#              run whenever; it never touches the nix store.
#   2. nix:    remove ./tode.nix from default.nix.tmpl, then
#              `chezmoi apply` + `home-manager switch` drops the package and
#              its bin/tode link.
# `tode --upgrade` is likewise patched to refuse (fail with a pointer here)
# instead of trying to swap files inside the read-only store.
let
  version = "0.4.7";

  # system -> { target, hash } — hash table copied verbatim from install.sh.
  systems = {
    "aarch64-darwin" = {
      target = "darwin-arm64";
      hash = "sha256-4rI01jpHUHF3kFY2G12xLZyUnmG7o2TPNaI1j5IMVEs=";
    };
    "x86_64-darwin" = {
      target = "darwin-x64";
      hash = "sha256-InD63ycT5yQtatsiFVaTViRrkDl0AWOySl4OuAlm2dI=";
    };
    "aarch64-linux" = {
      target = "linux-arm64";
      hash = "sha256-a9rQiO0i+b6Q4TDX4TjiZu//gFrOIVHbK5VmKXXbxNk=";
    };
    "x86_64-linux" = {
      target = "linux-x64";
      hash = "sha256-gh0S1R3NtZUzNJDF/7YbK8o4vSqDiBJV6hI4p6Td2GU=";
    };
  };

  system = systems.${pkgs.stdenv.hostPlatform.system}
    or (throw "tode: unsupported system: ${pkgs.stdenv.hostPlatform.system}");

  tode = pkgs.stdenv.mkDerivation {
    pname = "tode";
    inherit version;

    src = pkgs.fetchurl {
      url = "https://github.com/zenbu-labs/terminal-code/releases/download/v${version}/tode-${system.target}.tar.gz";
      inherit (system) hash;
    };

    # Tarball contains a single top-level tode/ directory.
    sourceRoot = "tode";

    nativeBuildInputs = [ pkgs.makeWrapper ];

    # Bundled Electron; stripping would break the signed binaries.
    dontStrip = true;

    postPatch = ''
      # --uninstall would rm the install root; skip anything already in the
      # store (the nix-side uninstall is removing this derivation instead).
      substituteInPlace dist/uninstall.js \
        --replace-fail \
          'if (node_fs_1.default.existsSync(node_path_1.default.join(root, "VERSION")))' \
          'if (node_fs_1.default.existsSync(node_path_1.default.join(root, "VERSION")) && !root.startsWith("${builtins.storeDir}"))'

      # --upgrade swaps files inside the install root, which is read-only in
      # the store; refuse and point at the nix way instead. --check still works.
      substituteInPlace dist/main.js \
        --replace-fail \
          'const check = takeBool(args, "--check");' \
          'const check = takeBool(args, "--check");
    if (!check && paths_1.INSTALL_ROOT.startsWith("${builtins.storeDir}"))
        fail("managed by nix: edit packages/qol/tode.nix and run home-manager switch");'
    '';

    installPhase = ''
      runHook preInstall
      mkdir -p $out/lib/tode $out/bin
      cp -a . $out/lib/tode/
      # Launcher resolves ROOT from TODE_INSTALL_ROOT (else ~/.local/lib/tode).
      makeWrapper $out/lib/tode/bin/tode $out/bin/tode \
        --set TODE_INSTALL_ROOT $out/lib/tode
      runHook postInstall
    '';

    meta = {
      description = "VS Code in the terminal (kitty graphics protocol frontend)";
      homepage = "https://github.com/zenbu-labs/terminal-code";
      license = lib.licenses.mit;
      mainProgram = "tode";
      platforms = builtins.attrNames systems;
    };
  };
in
{
  home.packages = [ tode ];
}
