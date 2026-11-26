Locally-downloaded blobs that nixpkgs cannot fetch itself — gated downloads,
expiring URLs, paid-license installers — consumed by derivations in THIS
repo (packages/*.nix, home.nix, modules/).

Convention (applies repo-wide): every flake/config that needs proprietary
binaries keeps its OWN gitignored sources/ next to its consumers, so the
blob and the code that reads it always live in the same tree:

  nixos-config/sources/                      ← here (e.g. tldraw AppImage
                                               if its GitHub release ever
                                               needs air-gapped sourcing)
  nix-flakes/nixos-recording/sources/        ← audio stack (pianoteq,
                                               vcvrack, u-he, osci-installer)

Nothing here is committed except this README (.gitignore covers the rest).
References from Nix use builtins.path over ${builtins.getEnv "HOME"}/...
which is why make switch runs with --impure.
