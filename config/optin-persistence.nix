# This file defines the "non-hardware dependent" part of opt-in persistence
# It imports impermanence, defines the basic persisted dirs, and ensures each
# users' home persist dir exists and has the right permissions
#
# It works even if / is tmpfs, btrfs snapshot, or even not ephemeral at all.
{
  lib,
  inputs,
  config,
  options,
  utils,
  ...
}: let
  inherit (config.my.persistence) rootDevice;
  rootUnit = "${utils.escapeSystemdPath rootDevice}.device";
in {
  imports = [
    inputs.impermanence.nixosModules.impermanence
  ];

  options.my.persistence.rootDevice = lib.mkOption {
    type = lib.types.str;
    default = "/dev/mapper/enc";
    description = "Block device holding the btrfs root, root-blank and /persist subvolumes.";
  };

  config = {
    # Without this device the rollback unit fails and boot silently keeps the old /.
    assertions = lib.optional (rootDevice == "/dev/mapper/enc") {
      assertion = config.boot.initrd.luks.devices ? enc;
      message = "optin-persistence: rollback needs a LUKS device named \"enc\" (boot.initrd.luks.devices.enc).";
    };

    # Roll / back to the blank snapshot once the root device appears (after
    # LUKS unlock, if any) and before the root filesystem is mounted.
    boot.initrd.systemd.services.rollback = {
      description = "Rollback btrfs root subvolume to a blank state";
      wantedBy = ["initrd.target"];
      requires = [rootUnit];
      after = [rootUnit];
      before = ["sysroot.mount"];
      unitConfig.DefaultDependencies = "no";
      serviceConfig.Type = "oneshot";
      script = ''
        mkdir -p /mnt

        # We first mount the btrfs root to /mnt
        # so we can manipulate btrfs subvolumes.
        mount -o subvol=/ ${rootDevice} /mnt

        # While we're tempted to just delete /root and create
        # a new snapshot from /root-blank, /root is already
        # populated at this point with a number of subvolumes,
        # which makes `btrfs subvolume delete` fail.
        # So, we remove them first.
        #
        # /root contains subvolumes:
        # - /root/var/lib/portables
        # - /root/var/lib/machines
        #
        # I suspect these are related to systemd-nspawn, but
        # since I don't use it I'm not 100% sure.
        # Anyhow, deleting these subvolumes hasn't resulted
        # in any issues so far, except for fairly
        # benign-looking errors from systemd-tmpfiles.
        btrfs subvolume list -o /mnt/root |
        cut -f9 -d' ' |
        while read subvolume; do
          echo "deleting /$subvolume subvolume..."
          btrfs subvolume delete "/mnt/$subvolume"
        done &&
        echo "deleting /root subvolume..." &&
        btrfs subvolume delete /mnt/root

        echo "restoring blank /root subvolume..."
        btrfs subvolume snapshot /mnt/root-blank /mnt/root

        # Once we're done rolling back to a blank snapshot,
        # we can unmount /mnt and continue on the boot process.
        umount /mnt
      '';
    };

    environment.persistence."/persist".directories = [
      "/var/lib/NetworkManager"
      "/var/lib/tailscale"
      "/var/lib/bluetooth"
      "/var/lib/blueman"
      "/var/lib/fprint"
      "/var/lib/docker"
      "/etc/NetworkManager"
      "/var/lib/nixos"
      "/var/lib/libvirt"
      "/var/lib/waydroid"
      # Timers plus credential.secret, which encrypts libvirt's secrets key.
      "/var/lib/systemd"
      # DynamicUser services keep state here (e.g. Ollama models).
      {
        directory = "/var/lib/private";
        mode = "0700";
      }
    ];

    # Keep only the sshd host keys in /persist. Bind-mounting all of /etc/ssh
    # hides the sshd_config and authorized_keys.d that NixOS puts there, which
    # breaks sshd on a fresh install (empty /persist/etc/ssh).
    services.openssh.hostKeys =
      map (key: key // {path = "/persist${key.path}";})
      options.services.openssh.hostKeys.default;

    environment.etc.machine-id.source = "/persist/etc/machine-id";

    programs.fuse.userAllowOther = true;

    system.activationScripts.persistent-dirs.text = let
      mkHomePersist = user:
        lib.optionalString user.createHome ''
          mkdir -p /persist/${user.home}
          chown ${user.name}:${user.group} /persist/${user.home}
          chmod ${user.homeMode} /persist/${user.home}
        '';
      users = lib.attrValues config.users.users;
    in
      lib.concatLines (map mkHomePersist users);
  };
}
