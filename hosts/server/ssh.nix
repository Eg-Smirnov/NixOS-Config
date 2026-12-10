{ config, pkgs, infrastructure, ... }:

{
  sops.secrets.ssh_private_key = {
    owner = "server";
    group = "users";
    mode = "0400";
  };

  services.openssh = {
    enable = true;

    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PubkeyAuthentication = true;

      AllowUsers = [ "server" "agent" ];
    };

    ports = [ 22 ];
  };

  programs.ssh = {
    extraConfig = ''
      Match localuser server host github.com
        IdentityFile /run/secrets/ssh_private_key
        IdentitiesOnly yes

      Match localuser agent host github.com
        IdentityFile /run/secrets/ssh_git_agent_key
        IdentitiesOnly yes
    '';
  };

  users.users.server.openssh.authorizedKeys.keys = [
    infrastructure.admin.publicKey
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFl12Pmt/WgxuShZMASShnArE/epMQe8DkZlIYtINFiF u0_a265@localhost"
  ];

  # Allow the same SSH keys as server for direct agent access.
  users.users.agent.openssh.authorizedKeys.keys =
    config.users.users.server.openssh.authorizedKeys.keys;

  networking.firewall.allowedTCPPorts = [ 22 ];
  networking.firewall.interfaces.wlp1s0.allowedTCPPorts = [ 8123 ];
}
