# modules/desktop/mango.nix
#
# Home Manager side of mangowm: minimal Nix config that sources everything
# from ~/.config/mango/*.conf so you can iterate without rebuilding.
{
  inputs,
  pkgs,
  lib,
  ...
}:

{
  imports = [ inputs.mangowm.hmModules.mango ];

  # ── Mango: enable + source external config ────────────────────────────
  wayland.windowManager.mango = {
    enable = true;
    extraConfig = "";
    settings = {
      env = [
        "XCURSOR_THEME,Bibata-Modern-Ice"
        "XCURSOR_SIZE,32"
      ];
      # All bindings, blur, shadows, window rules, etc. live in this file —
      # editable without a Nix rebuild.  Reload with Super+Shift+R or let
      # the config watcher pick up changes automatically.
      source = "~/.config/mango/mango.conf";
    };
    systemd.enable = true;
    systemd.xdgAutostart = true;
  };

  # ── Install config files & scripts ────────────────────────────────────
  # The watcher auto-reloads ~/.config/mango/mango.conf when its mtime
  # changes.  That file should be a symlink to the repo copy so you can
  # edit without rebuilding.

  home.file.".local/bin/nixos-config-spawn" = {
    source = ./mango/nixos-config-spawn;
    executable = true;
  };

  home.file.".local/bin/rss-social-spawn" = {
    source = ./mango/rss-social-spawn;
    executable = true;
  };

  home.file.".local/bin/mango-config-watcher" = {
    source = ./mango/mango-config-watcher;
    executable = true;
  };

  home.file.".local/bin/mango-osk" = {
    source = ./mango/mango-osk;
    executable = true;
  };

  home.file.".local/bin/screenshot" = {
    source = ./mango/screenshot;
    executable = true;
  };

  home.file.".local/bin/mango-network-status" = {
    source = ./mango/mango-network-status;
    executable = true;
  };

  # Sets a power profile and reports the EFFECTIVE profile via mako.
  # Needed because powerprofilesctl is silent and can be overridden by PPD.
  home.file.".local/bin/mango-powerprofile" = {
    source = ./mango/mango-powerprofile;
    executable = true;
  };

  # Locks via waylock unless already locked (guards the double-fire of
  # the lid switchbind followed by swayidle before-sleep on suspend).
  home.file.".local/bin/mango-lock" = {
    source = ./mango/mango-lock;
    executable = true;
  };

  # swayidle supervisor: idle lock + power-profile-aware DPMS timeouts.
  # Restarted whenever PPD's ActiveProfile changes (see the script header
  # for the tunables).
  home.file.".local/bin/mango-idle" = {
    source = ./mango/mango-idle;
    executable = true;
  };

  # ── Symlink repo mango configs so they are authoritative ───────────
  # Runs after writeBoundary so it overrides any Nix store symlink created
  # by the upstream mangowm HM module.  Direct symlink (bypasses the Nix
  # store) so the config watcher sees mtime changes when you edit the repo
  # copy.  NOTE: do NOT use home.file for these — home.file copies the
  # source into the Nix store at build time and links to that read-only
  # snapshot, which is frozen until the next rebuild.  The watcher polls
  # ~/.config/mango/*.conf and runs `mmsg dispatch reload_config`.
  home.activation.mango-conf-symlink = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    $DRY_RUN_CMD mkdir -p "$HOME/.config/mango"
    for f in mango.conf theme.conf; do
      $DRY_RUN_CMD ln -sf "$HOME/nix/nixos-config/modules/desktop/mango/$f" "$HOME/.config/mango/$f"
    done
  '';

  # ── Config watcher service ────────────────────────────────────────────
  # Polls ~/.config/mango/*.conf every second.  When mtime changes,
  # runs `mmsg dispatch reload_config`.
  systemd.user.services.mango-config-watcher = {
    Unit = {
      Description = "Watch Mango config files and hot-reload on change";
      PartOf = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = "%h/.local/bin/mango-config-watcher";
      Restart = "always";
      RestartSec = 2;
    };
    Install = {
      WantedBy = [ "graphical-session.target" ];
    };
  };

  # ── Idle lock + profile-aware DPMS ──────────────────────────────────
  # Runs swayidle with timeouts derived from the active power profile.
  # A proper service (rather than exec_once in mango.conf) so it starts
  # exactly once per session, logs to the journal, and respawns if
  # swayidle is killed.
  systemd.user.services.mango-idle = {
    Unit = {
      Description = "Profile-aware swayidle supervisor (DPMS + idle lock)";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = "%h/.local/bin/mango-idle";
      Restart = "always";
      RestartSec = 2;
    };
    Install = {
      WantedBy = [ "graphical-session.target" ];
    };
  };

  # ── Auto-rotate (iio-sensor-proxy → screen transform) ───────────────
  # Watches the accelerometer orientation published by iio-sensor-proxy
  # (enabled via hardware.sensor.iio.enable in configuration.nix) and applies
  # the matching wlr-randr transform to eDP-1.
  home.file.".local/bin/mango-auto-rotate" = {
    source = ./mango/mango-auto-rotate;
    executable = true;
  };

  systemd.user.services.mango-auto-rotate = {
    Unit = {
      Description = "Auto-rotate Mango display based on accelerometer orientation";
      PartOf = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = "%h/.local/bin/mango-auto-rotate";
      Restart = "always";
      RestartSec = 5;
    };
    Install = {
      WantedBy = [ "graphical-session.target" ];
    };
  };

  # ── awww wallpaper daemon ──────────────────────────────────────────
  # Waypaper is configured to use awww as its backend (see
  # ~/.config/waypaper/config.ini).  awww must stay running as a daemon
  # for the wallpaper to persist — without it the image appears briefly
  # then vanishes.
  systemd.user.services.awww = {
    Unit = {
      Description = "awww wallpaper daemon";
      PartOf = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = "${pkgs.awww}/bin/awww-daemon";
      Restart = "on-failure";
      RestartSec = 3;
    };
    Install = {
      WantedBy = [ "graphical-session.target" ];
    };
  };

  # ── Wallpaper restore ────────────────────────────────────────────────
  # Restores the last-set wallpaper on session start.  Lives here rather
  # than in mango.conf so it runs once per session (not on every config
  # reload) and benefits from systemd lifecycle management.
  systemd.user.services.waypaper-restore = {
    Unit = {
      Description = "Restore waypaper wallpaper on session start";
      After = [ "awww.service" ];
      Wants = [ "awww.service" ];
      PartOf = [ "graphical-session.target" ];
    };
    Service = {
      Type = "oneshot";
      ExecStart = "${pkgs.waypaper}/bin/waypaper --restore";
    };
    Install = {
      WantedBy = [ "graphical-session.target" ];
    };
  };
}
