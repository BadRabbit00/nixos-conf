# Google Drive: двусторонняя синхронизация ~/GoogleDrive <-> gdrive:LegionNixOS,
# обработчик документов gdrive-open и дефолты xdg-mime для документов.
# Токен rclone остаётся в ~/.config/rclone (один раз руками: `rclone config`,
# remote с именем `gdrive`); в store он не попадает.
{ lib, pkgs, config, inputs, gpuWrap, isNixOS ? true, ... }:

let
  craft = inputs.craftapps.packages.${pkgs.stdenv.hostPlatform.system};

  # Общий детектор квоты: один источник правды для gdrive-sync и gdrive-open.
  gdrive-quota = pkgs.writeShellApplication {
    name = "gdrive-quota";
    runtimeInputs = with pkgs; [ rclone jq coreutils libnotify ];
    text = builtins.readFile ./gdrive-quota.sh;
  };

  gdrive-sync = pkgs.writeShellApplication {
    name = "gdrive-sync";
    runtimeInputs = (with pkgs; [ rclone util-linux coreutils gnugrep libnotify ]) ++ [ gdrive-quota ];
    text = builtins.readFile ./gdrive-sync.sh;
  };

  gdrive-watch = pkgs.writeShellApplication {
    name = "gdrive-watch";
    runtimeInputs = with pkgs; [ inotify-tools systemd coreutils ];
    text = builtins.readFile ./gdrive-watch.sh;
  };

  gdrive-open = pkgs.writeShellApplication {
    name = "gdrive-open";
    runtimeInputs = (with pkgs; [
      rclone jq git libnotify xdg-utils coreutils file util-linux
    ]) ++ [ gdrive-quota ] ++ map gpuWrap [ craft.pdfcraft craft.wordcraft craft.gridcraft craft.deckcraft ];
    # systemctl берём из HM-конфига (как в session.nix); тестам разрешено переопределить.
    text = ''
      GDRIVE_SYSTEMCTL="''${GDRIVE_SYSTEMCTL:-${config.systemd.user.systemctlPath}}"
    '' + builtins.readFile ./gdrive-open.sh;
  };

  # На Arch автозапуск привязан к niri.service, на NixOS — к обычным таргетам.
  # У таймера нет After/Requisite на niri.service: таймер неявно идёт Before=timers.target,
  # а niri.service After=basic.target After=timers.target, и порядок замкнулся бы в цикл.
  timerUnit = lib.optionalAttrs (!isNixOS) { PartOf = [ "niri.service" ]; };
  niriUnit = lib.optionalAttrs (!isNixOS) {
    After = [ "niri.service" ];
    PartOf = [ "niri.service" ];
    Requisite = [ "niri.service" ];
  };
  wantedBy = if isNixOS then [ "default.target" ] else [ "niri.service" ];
  timerWantedBy = if isNixOS then [ "timers.target" ] else [ "niri.service" ];

  documentTypes = [
    "application/pdf"
    "application/msword"
    "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
    "application/vnd.oasis.opendocument.text"
    "application/rtf"
    "application/vnd.ms-excel"
    "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
    "application/vnd.oasis.opendocument.spreadsheet"
    "application/vnd.ms-powerpoint"
    "application/vnd.openxmlformats-officedocument.presentationml.presentation"
    "application/vnd.oasis.opendocument.presentation"
  ];
in
{
  home.packages = [ gdrive-sync gdrive-open pkgs.rclone ];

  systemd.user = {
    services = {
      gdrive-sync = {
        Unit.Description = "Google Drive bisync (~/GoogleDrive <-> gdrive:LegionNixOS)";
        Service = {
          Type = "oneshot";
          ExecStart = lib.getExe gdrive-sync;
          # 75 = Drive недоступен: ждём следующего тика, юнит не считается упавшим.
          SuccessExitStatus = 75;
          TimeoutStartSec = "20min";
          Environment = [ "TMPDIR=%t" ];
        };
      };

      gdrive-watch = {
        Unit = {
          Description = "Google Drive folder watcher";
          StartLimitIntervalSec = 600;
          StartLimitBurst = 5;
        } // niriUnit;
        Service = {
          ExecStart = lib.getExe gdrive-watch;
          Restart = "always";
          RestartSec = 30;
          Environment = [ "TMPDIR=%t" ];
        };
        Install.WantedBy = wantedBy;
      };
    };

    timers.gdrive-sync = {
      Unit = { Description = "Google Drive bisync every minute"; } // timerUnit;
      Timer = {
        OnBootSec = "1min";
        OnUnitActiveSec = "1min";
      };
      Install.WantedBy = timerWantedBy;
    };
  };

  xdg = {
    desktopEntries.gdrive-open = {
      name = "Google Drive Open";
      genericName = "Document opener";
      exec = "${lib.getExe gdrive-open} %f";
      terminal = false;
      noDisplay = true;
      categories = [ "Office" "Viewer" ];
      mimeType = documentTypes;
    };

    # force: старый императивный ~/.config/mimeapps.list (и копия в
    # ~/.local/share/applications) заменяется декларативным. Записи программ
    # (xdg-mime default, Chrome) при следующем switch сознательно отбрасываются:
    # владелец дефолтов здесь, в конфиге.
    configFile."mimeapps.list".force = true;
    dataFile."applications/mimeapps.list".force = true;

    mimeApps = {
      enable = true;
      defaultApplications = {
        # Наследие: перенесено из императивного ~/.config/mimeapps.list.
        "text/html" = "google-chrome.desktop";
        "x-scheme-handler/http" = "google-chrome.desktop";
        "x-scheme-handler/https" = "google-chrome.desktop";
        "x-scheme-handler/about" = "google-chrome.desktop";
        "x-scheme-handler/unknown" = "google-chrome.desktop";
        "x-scheme-handler/tg" = "org.telegram.desktop.desktop";
        "x-scheme-handler/tonsite" = "org.telegram.desktop.desktop";
        "x-scheme-handler/discord-1216669957799018608" = "discord-1216669957799018608.desktop";
        "audio/x-opus+ogg" = "com.google.Chrome.desktop";
        "audio/vnd.wave" = "google-chrome.desktop";
        "application/x-zerosize" = "com.google.Chrome.desktop";
        "video/webm" = "google-chrome.desktop";
        "x-scheme-handler/claude-cli" = "claude-code-url-handler.desktop";
        "x-scheme-handler/ton" = "org.telegram.desktop.desktop";
        "x-scheme-handler/mailto" = "google-chrome.desktop";
        "x-scheme-handler/codex" = "chatgpt.desktop";
      } // lib.genAttrs documentTypes (_: "gdrive-open.desktop");
      associations.added = {
        # Наследие: перенесено из императивного ~/.config/mimeapps.list.
        "x-scheme-handler/tg" = "org.telegram.desktop.desktop";
        "x-scheme-handler/tonsite" = "org.telegram.desktop.desktop";
        "text/x-typst" = [ "code.desktop" "nvim.desktop" ];
        "audio/x-opus+ogg" = "com.google.Chrome.desktop";
        "audio/vnd.wave" = "google-chrome.desktop";
        "application/x-zerosize" = "com.google.Chrome.desktop";
        "video/webm" = "google-chrome.desktop";
        "x-scheme-handler/ton" = "org.telegram.desktop.desktop";
      };
    };
  };
}
