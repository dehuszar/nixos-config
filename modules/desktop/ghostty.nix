# modules/desktop/ghostty.nix
#
# Own ~/.config/ghostty/config with a repo symlink (AGENTS.md rule: hot-
# reloadable configs are symlinked from the repo, never copied into the
# store).  The file itself is nearly colorless — it just includes the
# wallust-rendered wallust.conf next to it.
#
# Replaces the Noctalia-generated config that used to live here.
{ lib, ... }:

{
  home.activation.ghostty-config-symlink = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    $DRY_RUN_CMD mkdir -p "$HOME/.config/ghostty"
    # Noctalia wrote a real file here; back it up once rather than silently
    # clobbering anything that was hand-edited outside this repo.
    if [ -f "$HOME/.config/ghostty/config" ] && ! [ -L "$HOME/.config/ghostty/config" ]; then
      $DRY_RUN_CMD mv "$HOME/.config/ghostty/config" "$HOME/.config/ghostty/config.pre-wallust.bak"
    fi
    $DRY_RUN_CMD ln -sf "$HOME/nix/nixos-config/modules/desktop/ghostty/config" "$HOME/.config/ghostty/config"
  '';
}
