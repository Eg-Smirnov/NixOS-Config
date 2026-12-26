{ config, pkgs, ... }:

let
  rebuild = pkgs.writeShellScriptBin "rebuild" ''
    repo="$(git rev-parse --show-toplevel 2>/dev/null)"
    if [ "$repo" != "/persist/home/agent/repos/NixOS-Config" ]; then
      echo "rebuild: run this command from /persist/home/agent/repos/NixOS-Config" >&2
      exit 1
    fi
    exec sudo /run/current-system/sw/bin/nixos-rebuild switch \
      --flake /persist/home/agent/repos/NixOS-Config#server
  '';
in
{
  # Keep the helper in server's private package set: agent does not receive
  # the command or any additional sudo permission.
  users.users."server" = {
    isNormalUser = true;
    description = "server";
    extraGroups = [ "networkmanager" "wheel" ];
    packages = with pkgs; [
      tmux
      rebuild
    ];
  };
}
