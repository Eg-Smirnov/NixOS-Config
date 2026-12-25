{ ... }:

{
  fileSystems."/media-toshiba" = {
    device = "/dev/disk/by-uuid/f32ced7d-8a74-490f-b1c0-f631544e6314";
    fsType = "ext4";
    options = [ "nofail" "x-systemd.device-timeout=10s" ];
  };

  systemd.tmpfiles.rules = [
    "d /media-toshiba/series 2775 root media -"
    "d /media-toshiba/movies 2775 root media -"
    "d /media-toshiba/downloads 2775 root media -"
  ];

  systemd.services.jellyfin.unitConfig.RequiresMountsFor = [
    "/media"
    "/media-toshiba"
  ];

  systemd.services.sonarr.unitConfig.RequiresMountsFor = [
    "/media"
    "/media-toshiba"
  ];

  systemd.services.radarr.unitConfig.RequiresMountsFor = [
    "/media"
    "/media-toshiba"
  ];

  systemd.services.qbittorrent.unitConfig.RequiresMountsFor = [
    "/media"
    "/media-toshiba"
  ];
}
