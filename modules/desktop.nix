# modules/desktop.nix
#
# The graphical desktop, shared by both the `hostname` and `vm` configs:
# mangowm (compositor), seatd (device access), greetd (login/session).
{
  pkgs,
  lib,
  isVM,
  ...
}:
{
  # NixOS-level mango integration (portal, polkit, session entry).
  # `programs.mango` has no `settings`/`extraConfig` options and writes no
  # config file - the actual mangowm configuration lives on the Home Manager
  # side in modules/desktop/mango.nix.
  programs.mango.enable = true;

  services.greetd = {
    enable = true;
    settings = {
      initial_session = {
        # Wrap with systemd-cat so stdout/stderr is captured by journald.
        # Without this, Mango's logs are lost when launched via greetd's PAM
        # session (bypasses systemd user services entirely).
        command = "${pkgs.systemd}/bin/systemd-cat -t mango -p info mango";
        user = "sam"; # auto-login on first start, no password required
      };
      default_session = {
        command = "${pkgs.greetd}/bin/tuigreet --time --cmd mango";
        user = "greeter";
      };
    };
  };

  # Not sure this is going to work until I'm on real hardware
  services.power-profiles-daemon.enable = lib.mkIf (!isVM) true;

  # seatd: hands wlroots (mangowm) access to the VT + DRM device when it's not
  # running inside a systemd-logind graphical session. Fixes libseat's
  # "Permission denied" errors.
  services.seatd.enable = true;

  services.upower.enable = true;

  environment.systemPackages = with pkgs; [
    baobab
    bibata-cursors
    btop
    cliphist
    ddcutil
    greetd
    grim
    keymapp
    mpvpaper
    noto-fonts
    pipewire
    pipewire-control-center
    pywalfox-native
    qt6.qt3d
    qt6.qtbase
    fuzzel
    satty
    swayidle
    slurp
    tuigreet
    wayfreeze
    waylock
    wev
    wiremix
    wireplumber
    wl-clip-persist
    wl-clipboard
    wlopm
    wlr-randr
    wvkbd
    xdg-desktop-portal
    xdg-desktop-portal-gtk
    xdg-desktop-portal-wlr
    yazi
  ];

  # ── waylock: PAM service file + shadow read access ─────────────────
  # A: the package installs its PAM config to $out/lib/pam.d/waylock, but
  # NixOS PAM only reads /etc/pam.d — without this symlink every login
  # attempt fails with pam_warn("service not found") regardless of password.
  # nixpkgs already rewrites upstream's "system-auth" to the NixOS
  # "login" service at build time.
  environment.etc."pam.d/waylock".source = "${pkgs.waylock}/lib/pam.d/waylock";

  # B: pam_unix validates by reading /etc/shadow (0640 root:shadow), which
  # an unprivileged waylock cannot.  security.wrappers produces a setgid
  # trampoline at /run/wrappers/bin/waylock; that dir is ahead of the
  # system bin on PATH, so mango-lock/swayidle pick it up unchanged.
  security.wrappers.waylock = {
    source = "${pkgs.waylock}/bin/waylock";
    owner = "root";
    group = "shadow";
    setgid = true;
  };

  fonts.packages = with pkgs; [
    dejavu_fonts
  ];
}
