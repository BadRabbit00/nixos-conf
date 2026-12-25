{ pkgs, ... }:

{
  programs.ssh = {
    enable = true;
    enableDefaultConfig = false;
    settings = {
      "github.com" = {
        HostName = "github.com";
        IdentityFile = "~/.ssh/id_github";
        User = "git";
      };
      "evaserver-local" = {
        HostName = "192.168.10.52";
        User = "BadRabbit";
        IdentityFile = "~/.ssh/eva_server";
        IdentitiesOnly = true;
        ServerAliveInterval = 60;
      };
    };
  };
}
