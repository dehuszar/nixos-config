# modules/desktop/mako.nix
#
# mako — the notification daemon.  Kept deliberately minimal: this file owns
# the daemon, its *runtime* config location, and the sender utility, so the
# whole feature can be removed by deleting one import.
#
# Why mako and not Mango?  Mango has no org.freedesktop.Notifications daemon
# — upstream docs explicitly recommend swaync/dunst/mako and only implement
# *idle* reminders internally.
#
# Theming: ./mako/config is a wallust TEMPLATE output (rendered, untracked —
# see .gitignore).  Do not hand-edit generated colors; edit
#   modules/desktop/wallust/templates/mako/config
# then re-run wallust (its `mako` hook issues `makoctl reload`).
{
  pkgs,
  lib,
  ...
}:
{
  # Installs mako and registers it on the session bus so other apps can
  # activate it.  We deliberately pass NO `settings`/`extraConfig`: the module
  # would otherwise write xdg.configFile."mako/config" as a read-only store
  # symlink, which wallust cannot overwrite and which would collide with the
  # repo symlink below.
  services.mako = {
    enable = true;
    package = pkgs.mako;
  };

  # notify-send — the client used by ~/.local/bin/mango-powerprofile.
  home.packages = [ pkgs.libnotify ];

  # Symlink the repo config, same pattern as modules/desktop/mangobar.nix:
  # direct link (bypassing the store) so wallust can rewrite the repo file
  # in place and mako picks it up on reload.  The file itself is GENERATED
  # BY WALLUST (gitignored) — never hand-edit; its template lives at
  # modules/desktop/wallust/templates/mako/config.
  home.activation.mako-config = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    $DRY_RUN_CMD mkdir -p "$HOME/.config/mako"
    $DRY_RUN_CMD ln -sf "$HOME/nix/nixos-config/modules/desktop/mako/config" "$HOME/.config/mako/config"
  '';

  # Mango's systemd integration (wayland.windowManager.mango.systemd.enable)
  # brings up graphical-session.target, which pulls this in.  Managed as a
  # user service rather than `exec_once=mako` in mango.conf so a crash is
  # restarted instead of leaving the session with no notification bus owner.
  systemd.user.services.mako = {
    Unit = {
      Description = "mako notification daemon";
      Documentation = [ "man:mako(1)" "man:mako(5)" ];
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
    };
    Service = {
      Type = "dbus";
      BusName = "org.freedesktop.Notifications";
      # Upstream ships this guard because the greetd session can start the
      # graphical target before WAYLAND_DISPLAY is exported; without it mako
      # fails on a null Wayland display and Type=dbus times out.
      ExecCondition = "/bin/sh -c '[ -n \"$WAYLAND_DISPLAY\" ]'";
      ExecStart = "${pkgs.mako}/bin/mako";
      ExecReload = "${pkgs.mako}/bin/makoctl reload";
      Restart = "on-failure";
      RestartSec = 3;
    };
    Install = {
      WantedBy = [ "graphical-session.target" ];
    };
  };
}
