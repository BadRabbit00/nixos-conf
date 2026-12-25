{ pkgs, config, ... }:

{
  time.timeZone = "Asia/Almaty";

  # Catppuccin: явно фиксируем поведение, чтобы убрать warning о будущем авто-энроле.
  # autoEnable = false сохраняет текущее состояние (порты не подключаются автоматически),
  # enable = true — новый глобальный тумблер (без autoEnable ничего не темится).
  catppuccin.enable = true;
  catppuccin.autoEnable = false;

  # DDC/CI: /dev/i2c-* (группа i2c) для яркости внешних мониторов через ddcutil.
  hardware.i2c.enable = true;

  i18n.defaultLocale = "en_US.UTF-8";
  i18n.extraLocaleSettings = {
    LC_ADDRESS = "ru_RU.UTF-8";
    LC_IDENTIFICATION = "ru_RU.UTF-8";
    LC_MEASUREMENT = "ru_RU.UTF-8";
    LC_MONETARY = "ru_RU.UTF-8";
    LC_NAME = "ru_RU.UTF-8";
    LC_NUMERIC = "ru_RU.UTF-8";
    LC_PAPER = "ru_RU.UTF-8";
    LC_TELEPHONE = "ru_RU.UTF-8";
    LC_TIME = "ru_RU.UTF-8";
  };

  nix.settings = {
    experimental-features = [ "nix-command" "flakes" ];
    auto-optimise-store = true; # Deduplicate identical files
    builders-use-substitutes = true;
    
    # Optimization for faster downloads
    substituters = [
      "https://cache.nixos.org"
      "https://nix-community.cachix.org"
      "https://catppuccin.cachix.org"
      "https://cache.nixos-cuda.org"
    ];
    trusted-public-keys = [
      "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
      "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
      "catppuccin.cachix.org-1:noG/4HkbhJb+lUAdKrph6LaozJvAeEEZj4N732IysmU="
      "cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M="
    ];

    # Ограничение параллелизма: до 2 пакетов одновременно по 12 ядер на каждый.
    # Бережём 24 ядра + 32GB от свапа на тяжёлых C++/CUDA-сборках (llama-cpp).
    max-jobs = 2;
    cores = 12;
    http-connections = 50;
    stalled-download-timeout = 90;
    download-attempts = 10;
    trusted-users = [ "root" "BadRabbit" "@wheel" ];
  };

  # Garbage collection to save disk space
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 7d";
  };
  
  # Журнал systemd разрастался до ~900 MB без ограничений и молча ел место.
  # Держим в узде: старое вытесняется, а не копится вечно.
  services.journald.settings.Journal.SystemMaxUse = "500M";

  # /tmp чистится ТОЛЬКО при загрузке, и остаётся на диске (btrfs-субволюм).
  #
  # Почему не tmpfs: у nix-daemon нет TMPDIR, значит Nix распаковывает и
  # собирает всё в /tmp. Дерево сборки CUDA-llama-cpp/LLVM при max-jobs=2 ×
  # cores=12 — это гигабайты; в tmpfs они лежали бы в RAM, переливались в
  # zram и душили сам компилятор. На диске есть десятки GiB и уже включён
  # compress=zstd:3. Горячие мелкие файлы и так живут в $XDG_RUNTIME_DIR.
  #
  # Почему cleanOnBoot, а не age-правило: systemd-tmpfiles удаляет запись
  # лишь когда atime, mtime и ctime ВСЕ старше порога. Любой сквозной обход
  # каталога поднимает atime всему /tmp разом, и штатное `q /tmp ... 10d`
  # перестаёт срабатывать — так тут и накопилось 14 GiB из 3583 каталогов,
  # часть с марта. `D!` при загрузке сносит их безусловно, не глядя на время.
  boot.tmp.cleanOnBoot = true;

  # Fonts configuration
  fonts.packages = with pkgs; [
    nerd-fonts.space-mono
    nerd-fonts.jetbrains-mono
    noto-fonts-color-emoji
    noto-fonts-cjk-sans
  ];

  # Legion specific support
  # boot.extraModulePackages для lenovo-legion-module живёт в legion.nix (не дублируем).
  environment.systemPackages = with pkgs; [
    lenovo-legion
  ];

  # Allow unfree packages (needed for Chrome, VS Code, etc.)
  nixpkgs.config.allowUnfree = true;
  environment.sessionVariables.NIXPKGS_ALLOW_UNFREE = "1";

  # zRAM - RAM compression for heavy workloads
  zramSwap = {
    enable = true;
    algorithm = "zstd";
    memoryPercent = 60;
    priority = 100;
  };

  # oomd is on by default but monitors no cgroups; watch user slices so a runaway
  # process is killed under sustained memory pressure before the system freezes.
  systemd.oomd.enableUserSlices = true;

  # Udev rules for backlight permissions
  services.udev.extraRules = ''
    ACTION=="add", SUBSYSTEM=="backlight", RUN+="/bin/sh -c 'chgrp video /sys/class/backlight/%k/brightness && chmod g+w /sys/class/backlight/%k/brightness'"
  '';
}
