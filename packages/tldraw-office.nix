# tldraw-office — "tldraw office", a desktop app for tldraw with local files.
#
# Not in nixpkgs (as of 2026-11).  Upstream publishes electron-builder artifacts
# (deb / AppImage / NSIS / dmg) at:
#   https://github.com/tldraw/tldraw-office/releases
#
# Why the AppImage and not the .deb:  this is an Electron app, whose runtime
# expects a full FHS userspace (glibc, libnss3, libgbm, alsa, cups, …).
# `appimageTools.wrapType2` builds exactly that environment via buildFHSEnv, so
# we get a working launch wrapper for free.  Wrapping the .deb instead would
# mean hand-listing every library and reproducing that work by hand.
#
# ## Updating
#
# 1. Check `latest-linux.yml` in the release for the current version + asset list:
#      https://github.com/tldraw/tldraw-office/releases/latest/download/latest-linux.yml
# 2. Update `version` and both hashes in `artifact` below.
# 3. Get the new hash — GitHub's releases API reports a sha256 `digest` per
#    asset, so you can read it off the API without building:
#      curl -s https://api.github.com/repos/tldraw/tldraw-office/releases/latest \
#        | jq -r '.assets[] | "\(.name) \(.digest)"'
#    or from the downloaded file:
#      nix hash file ~/Downloads/tldraw-office-linux-x86_64.AppImage
#    (a plain sha256sum works too; convert with
#     `nix hash convert --hash-algo sha256 --to sri <hex>`)
# 4. Rebuild home-manager.
{
  lib,
  stdenv,
  appimageTools,
  fetchurl,
}:
let
  # NOTE ON NAMING: upstream ships its own binaries, .desktop file, icon files
  # and mime xml under an internal basename that does *not* match the product
  # name.  Nothing here hardcodes it — the metadata copy below globs instead, so
  # a future rename upstream can't silently break this derivation.
  pname = "tldraw-office";
  version = "1.24.1";

  # Upstream ships one AppImage per architecture.  Keeping the filename suffix
  # and the hash together means an update only touches one place per arch.
  artifact =
    {
      x86_64-linux = {
        suffix = "x86_64";
        hash = "sha256-X7CE3ypFnJIlnEQMDcpcUOEWEtGdBXXJzTxQGmOUGUE=";
      };
      aarch64-linux = {
        suffix = "arm64";
        hash = "sha256-/+GV2YK5s3maNMCWufBMPfAH6vSi+vsNO3I8NumEl60=";
      };
    }.${stdenv.hostPlatform.system} or (throw "unsupported system: ${stdenv.hostPlatform.system}");

  src = fetchurl {
    url = "https://github.com/tldraw/tldraw-office/releases/download/v${version}/tldraw-office-linux-${artifact.suffix}.AppImage";
    hash = artifact.hash;
  };

  # GitHub release assets are stable, public, and need no auth, so fetchurl is
  # enough here — unlike the gated-installers packages (pianoteq, vcvrack,
  # osci-installer...), which read blobs from a *per-flake* gitignored
  # sources/ dir next to their consumer.  Convention: every flake/config
  # that needs locally-supplied proprietary installers owns its own
  # sources/ (this repo: nixos-config/sources/; audio stack:
  # ../nix-flakes/nixos-recording/sources/).  Once an .AppImage is in the
  # store, rebuilds are network-free; for a first build on an air-gapped
  # box this `src` can be swapped for `builtins.path` over a file in
  # ./sources/, which needs the `--impure` that `make switch` passes.)
in
appimageTools.wrapType2 (finalAttrs: {
  inherit pname version src;

  # buildFHSEnv creates the launcher as $out/bin/<executableName>, defaulting to
  # `pname`.  Pinned explicitly rather than left to the default, so the exposed
  # command name is a declared input of this derivation instead of something we
  # infer from the builder's internals.  (An earlier revision of this file tried
  # to `mv` a $out/bin/${pname}-${version} produced by an older builder — that
  # name does not exist, and failed with "cannot stat" at build time.)
  executableName = pname;

  # The deb's Depends list is the authoritative statement of what upstream
  # expects to find at runtime.  Cross-checked against appimageTools'
  # defaultFhsEnvArgs (pkgs/build-support/appimage/default.nix): every one of
  # those deps is already in the generated environment except libnotify, which
  # is the only thing therefore worth adding here.
  extraPkgs =
    pkgs: with pkgs; [
      libnotify
    ];

  # NOTE (unverified — this package was written without a local `nix build`):
  # the bundle ships chrome-sandbox, which wants to be setuid root.  It cannot
  # be, inside the store.  Current Chromium falls back to unprivileged user
  # namespaces, which NixOS enables by default, so this should just work.  If
  # launch dies with a SUID-sandbox error, the fix is to append --no-sandbox to
  # the wrapper's runScript rather than to setuid anything.

  # Copy out the desktop/icon/mime metadata the AppImage ships.  The launcher is
  # already at $out/bin/${pname} thanks to executableName above.
  extraInstallCommands = ''
    # Icons: the full hicolor tree, 16x16 through 512x512.  Copied verbatim —
    # see the Icon= note below.
    mkdir -p $out/share/icons
    cp -r ${finalAttrs.contents}/usr/share/icons/hicolor $out/share/icons/

    # Desktop entry: installed under our own name.  Upstream's Icon= key points
    # at the icon basenames as shipped above, which is why those are left
    # untouched rather than renamed to match ${pname}.
    #
    # install(1) rather than cp: it creates a fresh 0644 file, so the rewrite
    # below cannot fail with EACCES should upstream ship the desktop file
    # read-only inside the squashfs.  --replace-fail then turns a dangling
    # Exec=AppRun into a build error instead of a silently broken launcher.
    mkdir -p $out/share/applications
    install -m 0644 ${finalAttrs.contents}/*.desktop $out/share/applications/${pname}.desktop
    substituteInPlace $out/share/applications/${pname}.desktop \
      --replace-fail 'Exec=AppRun' 'Exec=${pname}'
    chmod 444 $out/share/applications/${pname}.desktop

    # File-type registration (.tldraw / .tldr) and the custom URL handlers.
    mkdir -p $out/share/mime/packages
    cp ${finalAttrs.contents}/usr/share/mime/packages/*.xml $out/share/mime/packages/
  '';

  meta = {
    description = "Desktop app for using tldraw with local files";
    homepage = "https://office.tldraw.com";
    downloadPage = "https://github.com/tldraw/tldraw-office/releases";
    # No LICENSE file in the repo or in the artifact (only Electron/Chromium's
    # own notices), so treat the app itself as unfree until upstream says
    # otherwise.
    license = lib.licenses.unfree;
    platforms = [ "x86_64-linux" "aarch64-linux" ];
    mainProgram = pname;
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
  };
})
