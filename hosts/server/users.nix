{ config, pkgs, ... }:

let
  rebuild = pkgs.writeShellScriptBin "rebuild" ''
    repo="$(git rev-parse --show-toplevel 2>/dev/null)"
    if [ -z "$repo" ] || [ ! -f "$repo/flake.nix" ]; then
      echo "rebuild: run this command from a NixOS-Config checkout" >&2
      exit 1
    fi
    echo "rebuild: using local checkout $repo" >&2
    exec sudo /run/current-system/sw/bin/nixos-rebuild switch \
      --flake "$repo#server"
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
