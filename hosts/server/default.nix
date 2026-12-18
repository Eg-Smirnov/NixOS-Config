{
  imports = [
    ./hardware-configuration.nix

    ./sops.nix
    ./ssh.nix
    ./known-hosts.nix
    ./impermanence.nix
    ./boot.nix
    ../../modules/common/system/locale.nix

    # Disabled while automatic updates are under development.
    # ../../modules/server/auto-update

    ./users.nix
    ./agent-workspace.nix
    ./networking.nix
    ../../modules/server/vpn/amneziawg.nix
    ../../modules/server/reverse-ssh.nix

    ../../modules/common/programs/git.nix

    ../../modules/server/media.nix
    ../../modules/server/media-storage.nix
    ../../modules/server/torrent
    ../../modules/server/arrs/sonarr.nix
    ../../modules/server/arrs/radarr.nix
    ../../modules/server/arrs/prowlarr.nix
    ../../modules/server/arrs/flaresolverr.nix
    
    ../../modules/server/jellyfin
    ../../modules/server/power.nix
    ../../modules/server/night-sleep.nix
    ../../modules/server/thermal-observer.nix
    ../../modules/server/voice-assistant.nix
  ];

  services.serverVoiceAssistant = {
    enable = true;
    # Keep voice-assistant packages and models installed, but stop all runtime services
    # until a better microphone is available.
    servicesEnable = false;
    lva.enable = false;
  };
}
