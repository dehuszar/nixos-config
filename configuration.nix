# configuration.nix
#
# Shared NixOS core for every machine: boot, hardware, locale, networking,
# Nix settings, and the `sam` user. The desktop stack lives in
# modules/desktop.nix; VM-only concerns live in modules/vm.nix.
{ pkgs, ... }:

let
  # Shared probe/rebind script for the two ish-accel services below.
  # Enables the accel IIO buffer and reads a few bytes; if the stream is
  # silent (ISh hub wedged), reloads hid_sensor_accel_3d and re-probes,
  # up to 3 times.  Healthy state = no-op.
  ish-accel-probe-script = pkgs.writeShellScript "ish-accel-probe" ''
    ${pkgs.coreutils}/bin/sleep 3   # let the ISH hub client finish init
    probe() {
      local dev="$1"
      local trig=""
      local t
      for t in /sys/bus/iio/devices/trigger*; do
        case "$(${pkgs.coreutils}/bin/cat "$t/name" 2>/dev/null)" in
          accel_3d*) trig="$(${pkgs.coreutils}/bin/cat "$t/name")";;
        esac
      done
      [ -n "$trig" ] || return 1
      echo "$trig" > "$dev/trigger/current_trigger" 2>/dev/null || return 1
      local ax
      for ax in x y z; do
        echo 1 > "$dev/scan_elements/in_accel''${ax}_en" 2>/dev/null
      done
      echo 16 > "$dev/buffer/length" 2>/dev/null
      echo 1 > "$dev/buffer/enable"
      local ok=0
      if ${pkgs.coreutils}/bin/timeout 3 ${pkgs.coreutils}/bin/dd \
           if="/dev/''${dev##*/}" bs=32 count=1 of=/dev/null 2>/dev/null; then
        ok=1
      fi
      echo 0 > "$dev/buffer/enable"
      [ "$ok" = 1 ]
    }

    for attempt in 1 2 3; do
      dev=""
      for d in /sys/bus/iio/devices/iio:device*; do
        [ "$(${pkgs.coreutils}/bin/cat "$d/name" 2>/dev/null)" = "accel_3d" ] && dev="$d"
      done
      [ -n "$dev" ] || { echo "accel_3d not present; giving up"; exit 0; }
      if probe "$dev"; then
        echo "accel stream healthy (attempt $attempt)"
        exit 0
      fi
      echo "accel stream silent (attempt $attempt); rebinding hid_sensor_accel_3d"
      ${pkgs.kmod}/bin/modprobe -r hid_sensor_accel_3d
      ${pkgs.coreutils}/bin/sleep 1
      ${pkgs.kmod}/bin/modprobe hid_sensor_accel_3d
      # If iio-sensor-proxy is running it has a dead fd on the old device;
      # restart it (no-op when inactive/D-Bus-unactivated).
      ${pkgs.systemd}/bin/systemctl try-restart iio-sensor-proxy 2>/dev/null || true
      ${pkgs.coreutils}/bin/sleep 1
    done
    echo "accel still silent after 3 rebind attempts"
    exit 0
  '';
in
{
  imports = [
    ./modules/desktop.nix
    ./modules/first-boot.nix
  ];

  boot.loader.systemd-boot = {
    enable = true;
    configurationLimit = 5;
  };
  boot.loader.efi.canTouchEfiVariables = true;
  # --- UEFI Secure Boot (lanzaboote) - commented out until needed ---
  # Requires the lanzaboote input + module in flake.nix; REPLACES systemd-boot.
  # boot.loader.systemd-boot.enable = lib.mkForce false;
  # boot.lanzaboote.enable = true;
  # boot.lanzaboote.pkiBundle = "/var/lib/sbctl";

  # 3D acceleration + firmware. Intel/AMD are both in-kernel DRM drivers + mesa,
  # so one setting covers both; only NVIDIA needs extra driver config.
  # Redistributable firmware covers amdgpu/i915/wifi/bluetooth.
  hardware.bluetooth.enable = true;
  hardware.graphics.enable = true;
  hardware.enableRedistributableFirmware = true;

  time.timeZone = "America/Detroit"; # US Eastern (EST/EDT)
  i18n.defaultLocale = "en_US.UTF-8";

  environment.systemPackages = with pkgs; [
    dust
    gdb
    git
    gnumake
    iw
    jq
    kdePackages.qt5compat
    nss
    nssTools
    openssl
    quickshell
    # sbctl   # uncomment with the Secure Boot block above
    wget
    yazi
  ];
  environment.variables.EDITOR = "nvim";
  environment.variables.SUDO_EDITOR = "nvim";

  networking.hostName = "creation-station";
  networking.networkmanager.enable = true;
  networking.networkmanager.wifi.backend = "iwd";
  networking.wireless.iwd.settings.General.Country = "US";

  nixpkgs.config.allowUnfree = true;
  nixpkgs.config.permittedInsecurePackages = [
    # "ladybird-0-unstable-2026-06-05"
  ];
  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];
  powerManagement.enable = true;

  programs.steam.enable = true;

  services.avahi = {
    enable = true;
    nssmdns4 = true;
    openFirewall = true;
  };

  # Real-time audio: rtkit manages memlock limits and RT scheduling for
  # PipeWire/JACK clients, preventing audio dropouts from swap activity.
  security.rtkit.enable = true;

  # iio-sensor-proxy: userspace daemon for the Intel ISH HID sensors on the
  # X1 Yoga (accelerometer, ambient light).  The kernel's hid-sensor devices
  # only stream when their IIO trigger buffer is enabled; this daemon does
  # that, applies the ACPI mount matrix, and exposes AccelOrientation on
  # D-Bus for mango-auto-rotate.  (Note: unrelated to the GMMS black-screen
  # issue — that fires from the ACPI path, not from these sensors.)
  hardware.sensor.iio.enable = true;

  # Watchdog for the Intel ISH accelerometer, run at boot AND after every
  # resume (see ish-accel-resume below).  Two distinct failure modes, same
  # cure:
  #   1. Boot-time probe race (kernel 6.18.x, X1 Yoga Gen 8):
  #      hid-sensor-accel-3d binds its IIO device before the ISH hub client
  #      is ready to stream — trigger looks bound, buffer enables, zero
  #      samples ever arrive.  iio-sensor-proxy exits with "Buffer
  #      '/dev/iio:deviceN' did not have data within 0.5s"; auto-rotate
  #      falls back to dead sysfs values.
  #   2. s2idle resume wedge: after lid-close/suspend the accel stream goes
  #      silent the same way.  Verified 2026-11: `modprobe -r
  #      hid_sensor_accel_3d && modprobe hid_sensor_accel_3d` revives the
  #      stream after resume too, so the rebind does NOT need an S5 power
  #      cycle (the earlier "firmware is dead until cold boot" conclusion
  #      was from testing PCI-level ishtp rebind, a different layer).
  #      NOTE: /sys/power/mem_sleep shows only [s2idle] on this firmware —
  #      deep sleep is unavailable, so resume-time healing is the fix.
  # The script probes the stream first, so healthy boots/resumes are no-ops.
  systemd.services.ish-accel-probe = {
    description = "Verify Intel ISH accel streaming; rebind driver if silent";
    wantedBy = [ "multi-user.target" ];
    after = [ "systemd-udev-settle.service" ];
    wants = [ "systemd-udev-settle.service" ];
    serviceConfig = {
      type = "oneshot";
      execStart = "${ish-accel-probe-script}";
    };
  };

  # Same healing pass after wake-from-sleep.  NOTE: WantedBy=sleep.target
  # does NOT run on resume — sleep.target is reached on the way INTO sleep
  # (suspend.target pulls it in to quiesce devices first), so the earlier
  # service-version of this ran before suspend and was a no-op.  The
  # supported post-wake hook is system-sleep(8): systemd executes
  # /etc/systemd/system-sleep/* after resume with "$1" = "post".
  environment.etc."systemd/system-sleep/ish-accel-resume".source =
    pkgs.writeShellScript "ish-accel-resume" ''
      [ "$1" = post ] || exit 0   # ignore the pre-suspend pass
      exec ${ish-accel-probe-script}
    '';

  # Enable PipeWire as the system sound server (not just the package).
  # This also enables the JACK compatibility layer by default.
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
    jack.enable = true;
  };
  services.ipp-usb.enable = true;
  services.logind.settings.Login.HandleLidSwitch = "suspend";
  services.logind.settings.Login.HandleLidSwitchDocked = "ignore";
  services.logind.settings.Login.HandleLidSwitchExternalPower = "suspend";
  services.printing = {
    enable = true;
  };
  services.udisks2.enable = true;
  services.udev.extraRules = ''
    SUBSYSTEM=="hidraw", ATTRS{idVendor}=="3297", ATTRS{idProduct}=="1977", GROUP="keymapp", MODE="0660"
  '';

  system.stateVersion = "26.11";

  users.groups.keymapp = { };
  users.users.sam = {
    isNormalUser = true;
    # 'wheel' for sudo; 'video'/'input' for DRM & input device access;
    # 'seat' for the seatd socket; 'audio' for real-time audio devices.
    extraGroups = [
      "audio"
      "keymapp"
      "wheel"
      "video"
      "input"
      "seat"
    ];
  };
}
