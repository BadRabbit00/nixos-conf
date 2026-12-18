# 🩸 NixOS "Infernal Mecha" Configuration - Project Context

This repository contains a highly modular, aesthetic-driven NixOS configuration managed via **Flakes** and **Home Manager**. It is designed with an "Infernal Blood" mecha theme, prioritizing a high-performance, keyboard-centric workflow.

## 🛠️ Project Architecture

The configuration is split into three main layers to ensure modularity and ease of maintenance:

*   **Flake Entry (`flake.nix`)**: Defines `nixosConfigurations.badrabbitpc` (`BadRabbit`) and standalone `homeConfigurations."badrabbit@ARCH-BOX"` (`badrabbit`, `/home/badrabbit`). Both use the same `home/` modules and shared package fixes.
*   **Host Layer (`hosts/desktop/`)**: Contains system-level NixOS modules specific to the hardware and core OS settings (bootloader, networking, drivers, NVIDIA).
*   **User Layer (`home/`)**: Managed by Home Manager, this directory handles all dotfiles, application settings, and the "Infernal Blood" aesthetic.
*   **Arch System Layer (`arch/`)**: `setup-system.sh` installs pacman packages and updates only badrabbit's GDM session. `nixgl.nix` adapts nixGL auto-detection to nvidia-open and the pinned nixpkgs. `gpu/` holds the system GPU policy: every desktop (niri, GNOME, GDM) renders on the Intel iGPU, the RTX only scans out the HDMI monitor and runs CUDA for both accounts. All user applications come from Nix; Home Manager never needs root.
*   **Shared Modules (`modules/`)**: Reusable Nix expressions for system-wide services. Core modules under `modules/core/`: `system.nix`, `bootloader.nix`, `network.nix`, `remote.nix` (Tailscale, SSH/mosh, Sunshine — inbound only on `tailscale0`), `user.nix`, `audio.nix`, `nvidia.nix`, `legion.nix` (Lenovo Legion tuning), `gaming.nix` (Steam/gamescope), `docker.nix`, `ai.nix` (CUDA llama.cpp + `ai` specialisation), `secrets.nix` (sops-nix), plus `modules/niri/default.nix` (system-level compositor).

## 🎨 Aesthetic Profile: "Infernal Blood"

*   **Color Palette**: Deep Void (`#0c0c0c`) background with Blood Red (`#d33637`) accents.
*   **Visual Style**: Aggressive, mechanical UI inspired by mecha-cockpit displays.
*   **Core UI Components**:
    *   **Niri**: Scrollable tiling Wayland compositor with red-themed focus rings and smooth animations.
    *   **Mechabar (Waybar)**: Heavily customized top bar featuring slanted dividers and dynamic system monitoring.
    *   **Terminal (Kitty)**: Uses `CommitMono Nerd Font` with red-themed syntax highlighting and shell integration.

## 🚀 Key Commands & Workflow

### System Management
*   **Rebuild System**: `sudo nixos-rebuild switch --flake .#badrabbitpc`
*   **Update Flake**: `nix flake update`
*   **Update Arch Home**: `home-manager switch --impure --flake .#badrabbit@ARCH-BOX` (or `--impure --flake .` on ARCH-BOX). After a pacman NVIDIA update, reboot first, then rebuild HM on ARCH-BOX so nixGL detects the loaded module.
*   **Validate Both Targets**: `nix flake check`, `nix build --impure '.#homeConfigurations."badrabbit@ARCH-BOX".activationPackage'`, `nixos-rebuild build --flake .#badrabbitpc` (no switch).
*   **Personalization (NixOS only)**: `./setup.sh` renames the NixOS user/hostname; do not run it for Arch.

### Navigation (Arrow-Mecha)
Navigation uses the `SUPER` (Win) key with standard arrow keys:
*   **Focus**: `SUPER + Left/Right` (Columns), `SUPER + Up/Down` (Windows).
*   **Resize**: `CTRL + ALT + Arrows`
*   **Launchers**: `SUPER + Enter` (Kitty), `SUPER + R` (Rofi).
*   **Session**: `SUPER + Q` (Close Window), `SUPER + SHIFT + E` (Power Menu).

## 📂 Key File Map

| File/Directory | Description |
| :--- | :--- |
| `flake.nix` | NixOS and standalone Arch HM outputs, shared overlays and sops HM module. |
| `arch/` | System setup, nixGL compatibility adapter and helper regression tests. |
| `home/generic-linux.nix` | Arch user session environment and fonts, guarded by `isNixOS`. |
| `hosts/desktop/default.nix` | System-level entry point (Hardware, Boot, Core Modules). |
| `home/default.nix` | Home Manager entry point (User apps, UI theme). |
| `home/desktop/niri/` | Core window manager logic and keybindings. |
| `home/desktop/waybar/` | "Mechabar" styling and integrated scripts. |
| `modules/core/` | System-wide service configurations (Audio, Nvidia, etc.). |
| `home/ai/` | Coding agents (claude-code, codex, agy): `lib.nix` (agent roots, file fan-out, JSON/TOML merge), `profiles.nix` + `profiles/{code,montage,design}` (separate `CLAUDE_CONFIG_DIR` homes: `claude` for code with warren, `claude-montage` for video editing with 193 pinned skills, ffmpeg/whisper/remotion/hyperframes/blender in its PATH only, heavy ML in `nix develop .#montage-ml`; `claude-design` in `~/.claude-design` for design work: designer-skills, Anthropic design skills, ui-ux-pro-max, emil, colour/motion skills, impeccable skill + agents (flake input `impeccable-nix`), 34 slash commands, figma MCP, imagemagick/inkscape/python+opencv+scikit-image in its PATH only), `mcp/`, `ask-models/`, `nix-toolkit/`, `gemini/`. |
| `home/ai/skills/` | Third-party SKILL.md skills for claude, codex and agy, each pinned by rev/hash with Nix-wrapped scripts. |
| `home/ai/warren/` | warren (`br`) agent layer for the `code` profile, taken from the flake input `warren` (`BadRabbit00/warren`, branch `develop`), which holds the agents, skills, commands, workflows, rules, `br-hook` and the whole Nix packaging (`lib.mk` -> `{ payload hook python }`). `default.nix` here only lays the payload out into `~/.claude`, `~/.codex` and agy's root, and `warren-sync` merges `hooks.json` + `settings.fragment.json` into `~/.claude/settings.json` and `codex/agents.toml` into `~/.codex/config.toml`. The security profiles (`home/ai/profiles/security`) take their skills and agy agents from the same `warren` payload; the `ecc` input is gone. `home/ai/nix-toolkit/` keeps only the Nix tool packages. |
| `setup.sh` | Utility script for initial deployment and renaming. |

## ⚙️ Development Conventions

*   **Isolation**: All user applications come from Nix. Arch GPU support uses the shared `gpuWrap` helper and process-local nixGL with the `mesa` (Intel iGPU) wrapper; never route desktop apps to NVIDIA. The only global GPU settings are `arch/gpu/` (mutter primary GPU, NVIDIA Vulkan driver hidden); no root HM activation. Bind all Arch autostart to `niri.service`, including D-Bus and optional sops; never alter other accounts. Keep sockets/temporary session files in `$XDG_RUNTIME_DIR`.
*   **Two Platforms**: Pass `isNixOS` explicitly through HM `extraSpecialArgs` (`true` for NixOS, `false` for standalone). Guard every platform difference with it; never copy `home/` into an Arch-specific module tree. Preserve NixOS behavior.
*   **Module Ownership**: HM uses Catppuccin packages, not `catppuccin.*` options. The sops HM module comes from `sharedHomeModules`; Arch decryption is opt-in via the string argument `sopsAgeKeyFile`. Never commit private keys or read them into the Nix store.
*   **Generated Files**: Keep `graphify-out/`, build results, logs, caches and credentials ignored. Track new source files explicitly and maintain `.gitattributes` for text/binary formats.
*   **Modular Imports**: Always prefer adding new logic to a separate file in `modules/` or `home/` and importing it, rather than bloating main entry points.
*   **Git Awareness**: As a Flake-based project, **all new files must be tracked by Git** (`git add .`) before they can be seen by the Nix evaluator.
*   **Path Management**: Use absolute flake paths (e.g., `./modules/...`) or Home Manager relative paths to ensure reproducibility.
*   **Niri Validation**: ALWAYS run `niri validate --config home/desktop/niri/config.kdl` before performing a system rebuild if Niri configuration was modified.

---
*Forged in blood and code for the Architect.* 🧛‍♀️🩸
