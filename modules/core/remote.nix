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

  # Панель ноута подгоняется под экран клиента Moonlight: в родном 16:10 поток на
  # 16:9-мониторе получил бы чёрные полосы. Любая ошибка оставляет панель как есть
  # и не мешает старту потока (всегда exit 0).
  sunshinePrep = pkgs.writeShellApplication {
    name = "sunshine-prep";
    runtimeInputs = [ config.programs.niri.package pkgs.jq ];
    text = ''
      state="''${XDG_RUNTIME_DIR:-/tmp}/sunshine-prep-panel"

      # Имя коннектора (eDP-1/eDP-2) меняется между загрузками — ищем каждый раз.
      # Выводит: имя ширина высота частота_мГц масштаб нативная_ширина нативная_высота
      panel_info() {
        niri msg --json outputs | jq -r '
          to_entries | map(select(.key | startswith("eDP"))) | first // empty
          | .key as $n | .value as $o | $o.modes[$o.current_mode] as $m
          | ($o.modes | max_by(.width * .height)) as $nat
          | "\($n) \($m.width) \($m.height) \($m.refresh_rate) \($o.logical.scale) \($nat.width) \($nat.height)"'
      }

      undo_prep() {
        [ -e "$state" ] || return 0
        read -r name mode scale < "$state" || true
        rm -f "$state"
        [ -n "''${name:-}" ] || return 0
        niri msg output "$name" mode "$mode" || true
        niri msg output "$name" scale "$scale" || true
      }

      do_prep() {
        niri msg action power-on-monitors || true

        w="''${SUNSHINE_CLIENT_WIDTH:-}"
        h="''${SUNSHINE_CLIENT_HEIGHT:-}"
        [[ "$w" =~ ^[1-9][0-9]*$ && "$h" =~ ^[1-9][0-9]*$ ]] || return 0

        # Прошлый сеанс не сделал undo: возвращаем исходное состояние, иначе
        # изменённый режим сохранился бы как «нормальный».
        undo_prep

        read -r name cw ch cr scale nw nh < <(panel_info) || return 0
        [ -n "''${nh:-}" ] || return 0

        # Клиент влезает в панель — берём его размер, иначе вписываем по пропорции.
        if [ "$w" -le "$nw" ] && [ "$h" -le "$nh" ]; then
          tw=$w; th=$h
        else
          if [ $((w * nh)) -gt $((h * nw)) ]; then
            tw=$nw; th=$((nw * h / w))
          else
            th=$nh; tw=$((nh * w / h))
          fi
          tw=$((tw - tw % 2)); th=$((th - th % 2))
        fi

        if [ "$tw" -eq "$cw" ] && [ "$th" -eq "$ch" ]; then return 0; fi

        printf '%s %dx%d@%d.%03d %s\n' "$name" "$cw" "$ch" $((cr / 1000)) $((cr % 1000)) "$scale" > "$state"

        niri msg output "$name" custom-mode "''${tw}x''${th}@60" || true
        sleep 1
        # Если niri отказал, режим не изменился: возвращаем режим и масштаб как были.
        read -r _ aw ah _ < <(panel_info) || true
        if [ "''${aw:-}" != "$tw" ] || [ "''${ah:-}" != "$th" ]; then
          undo_prep
        fi
      }

      case "''${1:-}" in
        do) do_prep || true ;;
        undo) undo_prep || true ;;
        *) echo "usage: sunshine-prep do|undo" >&2 ;;
      esac
      exit 0
    '';
  };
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

      # Force KMS. Portal capture needs an on-screen approval dialog and Sunshine
      # opens no ports until it is answered, but nobody is at the laptop; it also
      # delivers the logical (scaled) size 1706x1066, KMS the full framebuffer.
      # capSysAdmin above covers KMS.
      settings.capture = "kms";

      # Pin VAAPI encoding to the Intel iGPU (PCI 00:02.0) that drives the panel.
      # The by-path name survives renderD128/129 swaps between boots.
      settings.adapter_name = "/dev/dri/by-path/pci-0000:00:02.0-render";

      # hypridle гасит мониторы через 330 с простоя, а у погашенного выхода нет
      # кадра: Sunshine не находит дисплей, и Moonlight не подключается. Ввод с
      # телефона разбудил бы экран, но он появляется только после старта потока.
      # Поэтому будим мониторы до начала захвата.
      applications.apps = [
        {
          name = "Desktop";
          prep-cmd = [
            { do = "${lib.getExe sunshinePrep} do"; undo = "${lib.getExe sunshinePrep} undo"; }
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
