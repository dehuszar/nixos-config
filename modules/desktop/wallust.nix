# modules/desktop/wallust.nix
#
# wallust — generate color palettes from wallpapers.
# Better pywal replacement.
{
  inputs,
  pkgs,
  lib,
  ...
}:

{
  # Install wallust from its flake.
  home.packages = [
    pkgs.wallust
  ];

  # Symlink wallust.toml → ~/.config/wallust/wallust.toml
  home.activation.wallust-config = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    $DRY_RUN_CMD ln -sfT "$HOME/nix/nixos-config/modules/desktop/wallust" "$HOME/.config/wallust"
  '';

  # Bootstrap guard: mako/config, mango/theme.conf and mangobar/style.css are
  # wallust-rendered and gitignored.  On a fresh clone they do not exist until
  # the first `wallust run`, but mako/mango/mangobar symlink-loads them at
  # session start — a dangling link means sourcing errors / noisy fallbacks.
  # Create empty placeholders (consumers treat empty as "use defaults"),
  # never clobbering rendered content.
  home.activation.wallust-render-placeholders = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    for f in \
      "$HOME/nix/nixos-config/modules/desktop/mako/config" \
      "$HOME/nix/nixos-config/modules/desktop/mango/theme.conf" \
      "$HOME/nix/nixos-config/modules/desktop/mangobar/style.css"; do
      $DRY_RUN_CMD sh -c '[ -f "$1" ] || : > "$1"' _ "$f"
    done
  '';
}
