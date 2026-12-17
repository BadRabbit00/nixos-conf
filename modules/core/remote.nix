{ config, lib, pkgs, ... }:

# 🩸 Удалённый доступ: ноут стоит дома, телефон — тонкий клиент.
#
# Всё входящее принимается ТОЛЬКО на tailscale0. В домашнюю и любую другую сеть
# не открыт ни один порт этого модуля: «снаружи не должно» → «снаружи не может».
#
#   Tailscale          — WireGuard-сеть между телефоном и ноутом, без проброса портов.
#   OpenSSH + mosh     — терминал; mosh переживает смену Wi-Fi/LTE и обрывы.
#   Sunshine/Moonlight — рабочий стол, когда нужно именно окно.
#
# Первый запуск (один раз, руками):
#   sudo tailscale up                      # привязать ноут к tailnet
#   https://localhost:47990                # логин Sunshine и ввод PIN от Moonlight
# Веб-интерфейс Sunshine (47990) в tailnet намеренно не открыт: при нужде с
# телефона — `ssh -L 47990:localhost:47990 badrabbitpc`.

let
  tailnet = config.services.tailscale.interfaceName;

  # База портов Sunshine; смещения те же, что в services.sunshine.openFirewall,
  # кроме +1 (веб-интерфейс).
  sunshinePort = config.services.sunshine.settings.port;
  sunshineTcp = map (o: sunshinePort + o) [ (-5) 0 21 ];
  sunshineUdp = map (o: sunshinePort + o) [ 9 10 11 13 21 ];

  niri = lib.getExe config.programs.niri.package;
in
{
  services = {
    tailscale = {
      enable = true;
      # UDP 41641 — только для прямого WireGuard-канала. Без него трафик идёт через
      # ретрансляторы DERP, и Moonlight превращается в слайд-шоу.
      openFirewall = true;
    };

    openssh = {
      enable = true;
      openFirewall = false;
      settings = {
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
        PermitRootLogin = "no";
      };
    };

    sunshine = {
      enable = true;
      capSysAdmin = true; # захват через DRM/KMS — единственный быстрый путь на niri
      openFirewall = false;

      # Force KMS: auto-detection tries the xdg-desktop-portal path first and hangs
      # on niri (RemoteDesktop CreateSession fails); capSysAdmin above covers KMS.
      settings.capture = "kms";

      # hypridle гасит мониторы через 330 с простоя, а у погашенного выхода нет
      # кадра: Sunshine не находит дисплей, и Moonlight не подключается. Ввод с
      # телефона разбудил бы экран, но он появляется только после старта потока.
      # Поэтому будим мониторы до начала захвата.
      applications.apps = [
        {
          name = "Desktop";
          prep-cmd = [
            { do = "${niri} msg action power-on-monitors"; undo = ""; }
          ];
        }
      ];
    };

    # mDNS-анонс нужен Moonlight только в локальной сети; в tailnet хост
    # добавляется по имени или адресу. Модуль Sunshine включает avahi через mkDefault.
    avahi.enable = false;

    # От сети закрытая крышка ничего не делает — ноут остаётся в строю.
    # На батарее действует HandleLidSwitch хоста (poweroff): в рюкзаке он не греется.
    logind.settings.Login.HandleLidSwitchExternalPower = "ignore";
  };

  # Публичные ключи клиентов (телефон). Публичный ключ — не секрет, коммитить можно.
  users.users.BadRabbit.openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKGtKUIbDfLm/rZiVo1PWdA79KbBIsvVo9x1mpat+yD2 pixel"
  ];

  programs.mosh = {
    enable = true;
    openFirewall = false;
  };

  # Панель ноутбука висит на Intel iGPU, поэтому поток кодирует QuickSync (VAAPI)
  # без копирования кадра между видеокартами. RTX остаётся под CUDA.
  hardware.graphics.extraPackages = [ pkgs.intel-media-driver ];

  networking.firewall.interfaces.${tailnet} = {
    allowedTCPPorts = [ 22 ] ++ sunshineTcp;
    allowedUDPPorts = sunshineUdp;
    allowedUDPPortRanges = [ { from = 60000; to = 61000; } ]; # mosh
  };
}
