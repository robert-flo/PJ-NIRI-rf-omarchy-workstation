---
title: "Arquitectura Workstation: Mapa General del Sistema (MOC)"
tags:
  - capa-00-topologia
aliases:
  - Índice General
  - MOC
  - Home
  - Workstation MOC
date: 2026-10-23
---

# 🌌 Arquitectura Workstation por Capas — Mapa General (MOC)

> [!NOTE]
> **Bienvenido al mapa de mi workstation:**
> Acá tengo documentado, paso a paso y sin enredos, cómo armo y mantengo al cien mi máquina en Arch Linux / Omarchy.
>
> En lugar de un solo script eterno donde después nadie entiende qué tocó, todo está ordenado en **8 capas** que van desde la base del sistema y el disco compartido hasta los escritorios que uso a diario: **[Clavis](https://github.com/robert-flo/quickshell/tree/personal)** y **[Nyxuri](https://github.com/robert-flo/PJ-NIRI-fo-nyxuri/tree/personal)** corriendo sobre **Niri**, y **[Omarchy](https://github.com/robert-flo/omarchy/tree/personal)** junto a **[alexsh (quickshell-dots)](https://github.com/robert-flo/quickshell-dots/tree/personal)** (fork de [alexsh-coder/quickshell-dots](https://github.com/alexsh-coder/quickshell-dots)) sobre **Hyprland**. Para programar y trabajar con agentes tengo mi propio **rvim**, bien tuneado para el flujo agéntico, más mis ajustes en **agy CLI** y **cursor CLI** con statuslines hechos a la medida para ver de un vistazo cuánta cuota queda disponible y cuándo cae el próximo reset, todo acompañado de mis dotfiles y mantenimiento al día.

---

## 🎬 Demostraciones del Entorno (Showcase)

| Clavis Shell (Quickshell + Niri Edge) | Nyxuri Shell (Niri + mpvpaper) | alexsh (quickshell-dots + Hyprland) |
|---|---|---|
| ![[assets/niri_showcase_unixporn_720p.mp4]] | ![[assets/nyxury-showcase.mp4]] | ![[assets/alexsh-showcase.mp4]] |
| *Estética macOS / Liquid Glass y widgets C++* | *Entorno dinámico sobre Niri con wallpapers en video y widgets QML* | *Entorno Hyprland con Quickshell — [post en r/unixporn](https://www.reddit.com/r/unixporn/s/Pd2AGiZxA8)* |

*(Consulta las demostraciones en alta resolución y la guía de medios en [[07.3 - Guia de Video Showcase y Recursos Audiovisuales|07.3 - Guía de Video Showcase y Recursos Audiovisuales]])*

---

## 🗺️ Mapa de Arquitectura del Sistema

```mermaid
flowchart TD
    subgraph Capa0["00 - MOC & Topología"]
        MOC["00_0 Mapa General (MOC)"]
        TOP["00_1 Topología de Usuarios & Perfiles"]
    end

    subgraph Capa1["01 - Core del Sistema & Hardware"]
        SUDO["01.1 Sudo sin Contraseña"]
        HW["01.2 Hardware & Fix Intel i915"]
        USERS["01.3 Creación de Usuarios"]
        SDDM["01.4 Display Manager SDDM (Herald OS)"]
        BTRFS["01.5 Snapshots Btrfs & Snapper"]
        SECRETS["01.6 Gestión de Secretos (age)"]
        GUEST["01.7 Sandbox Amnésico (guest)"]
        SANDBOX["01.8 Sandbox Btrfs (sandbox)"]
    end

    subgraph Capa2["02 - Almacenamiento Compartido (/z)"]
        ZPOOL["02.1 Pool Compartido /z (ACLs & Git)"]
        ZMEDIA["02.2 Wallpapers & Medios Compartidos"]
        ZDRIVE["02.3 Espacio Colaborativo /z-drive & Cloud"]
        SYNCHUB["02.4 Suite Declarativa synchub & Udev"]
    end

    subgraph Capa3["03 - Toolchain Global & Workstation"]
        GLOBAL["03.1 Paquetes Globales & Browsers"]
        DEV["03.2 Toolchain Dev (C, Rust, Node, Python)"]
        TERM["03.3 Terminal Ghostty & Herdr/Tmux"]
        FONTS["03.4 Tipografías (BlexMono & PlemolJP)"]
    end

    subgraph Capa4["04 - Entornos de Escritorio (Desktop Flavors)"]
        NIRI["04.1 Niri Core (niri-edge & key-cli)"]
        CLAVIS["04.2 Flavor Clavis (Quickshell & Updater)"]
        MACTAHOE["04.3 Apariencia Clavis (MacTahoe & Fcitx5)"]
        APPS["04.4 Suite Apps Clavis (SPlayer, etc.)"]
        NYXURI["04.5 Flavor Nyxuri (Nyxuri Shell & mpvpaper)"]
    end

    subgraph Capa5["05 - Desarrollo & Flujo Agéntico (rvim)"]
        NVZ["05.1 Arquitectura Neovim Compartida (/z/nvims)"]
        RVIM["05.2 rvim para Flujo Agéntico & Ajustes CLI"]
    end

    subgraph Capa6["06 - Dotfiles & Ciclo de Vida"]
        DOTBARE["06.1 Gestión de Dotfiles (dotbare)"]
        TESTBENCH["06.2 Testbench en Usuarios Limpios"]
        PLAN["06.3 Dotfiles Omarchy para gracie"]
    end

    subgraph Capa7["07 - Referencias & Assets"]
        KEYS["07.1 Mapa Completo de Atajos"]
        UPSTREAM["07.2 Repositorios Upstream & Forks"]
        VIDEO["07.3 Videos Showcase"]
        SYSASSETS["07.4 Archivos de Sistema (assets/system)"]
        CLIS["07.5 Catálogo y Manual de Herramientas CLI"]
        DUOREPOS["07.6 Estándar Dúo Repositorios & Árbol de Decisión"]
        SCRIPTSMAP["07_7 Mapa de Scripts del Repositorio"]
    end

    subgraph Capa8["08 - AI Developer Workflows"]
        AIWF["08.0 AI Developer Workflows (MOC)"]
        TOPO["08.3 Topología Canónica & Worktrees"]
    end

    Capa0 --> Capa1
    Capa1 --> Capa2
    Capa2 --> Capa3
    Capa3 --> Capa4
    Capa3 --> Capa5
    Capa4 --> Capa6
    Capa5 --> Capa6
    Capa6 --> Capa7
    Capa7 --> Capa8

    classDef default fill:#1e1e2e,stroke:#cba6f7,stroke-width:2px,color:#cdd6f4;
    classDef phase fill:#181825,stroke:#89b4fa,stroke-width:2px,color:#89b4fa;
```

---

## 🗂️ Navegación por Capas del Sistema

A continuación se presentan los módulos centrales de cada capa. Puedes acceder al índice dedicado de cada capa para explorar sus notas detalladas:

| Capa | Hub de Capa (MOC) | Descripción Arquitectónica |
|---|---|---|
| **Capa 00** | [[00_1_topologia_de_usuarios_y_perfiles\|👥 Topología de Usuarios y Perfiles]] | Modelo de cuentas, grupos y convivencia Omarchy / alexsh / Clavis / Nyxuri |
| **Capa 01** | [[01.0 - Core del Sistema (MOC)\|⚙️ Capa 01 — Core del Sistema y Hardware]] | Sudoers, mitigación i915, provisión multiusuario, SDDM y Btrfs |
| **Capa 02** | [[02.0 - Almacenamiento Compartido (MOC)\|💾 Capa 02 — Almacenamiento Compartido (z)]] | Montaje `/z`, ACLs multiusuario, Git `safe.directory` y medios |
| **Capa 03** | [[03.0 - Toolchain Global y Estacion de Trabajo (MOC)\|🛠️ Capa 03 — Toolchain Global]] | Paquetes del sistema, compiladores, Ghostty, multiplexores y fuentes |
| **Capa 04** | [[04.0 - Entornos de Escritorio (MOC)\|🪟 Capa 04 — Entornos de Escritorio]] | Niri (Clavis y Nyxuri) y Hyprland (Omarchy y alexsh) |
| **Capa 05** | [[05.0 - Suite de Desarrollo Neovim (MOC)\|💻 Capa 05 — Desarrollo con rvim y Flujo Agéntico]] | `rvim` personalizado para flujo agéntico en `/z/nvims/` + ajustes agénticos (`agy` CLI / `cursor` CLI) |
| **Capa 06** | [[06.0 - Dotfiles y Ciclo de Vida (MOC)\|🔄 Capa 06 — Dotfiles y Ciclo de Vida]] | Gestión con `dotbare`, testbench en `sura`/`nyxuri-upstream` y dotfiles `gracie` |
| **Capa 07** | [[07.0 - Referencias del Sistema (MOC)\|📚 Capa 07 — Referencias y Assets]] | Hoja de atajos, upstream matrix, video showcase, réplicas de sistema y [[07_7_mapa_de_scripts_del_repositorio\|mapa de scripts]] |
| **Capa 08** | [[08.0 - AI Developer Workflows (MOC)\|🤖 Capa 08 — AI Developer Workflows]] | Topología canónica de repos/worktrees, `herdr`/`tmux`, movilidad y `Daily Workflows` |
| **Proyectos** | [[proyectos/00 - Proyectos (MOC)\|🚀 Proyectos PJ-CLAVIS]] | Proyectos multi-sesión en evolución (`forkhub` como primer proyecto) |

---

## 🏛️ Registros de Decisiones de Arquitectura (ADR)

Las decisiones estructurales y directrices vinculantes del sistema se formalizan en registros de arquitectura (ADR):

- [[docs/adr/0001-una-sola-puerta-y-meta-workspace|ADR 0001: Una Sola Puerta a la Raíz y Meta-Workspace /z/pj-omarchy]]
- [[docs/adr/0002-arbol-de-decision-y-estandar-duo-repositorios|ADR 0002: Árbol de Decisión y Estándar de Dúo de Repositorios (Arquetipo A git-setup vs. Arquetipo B shared_dir)]]
- [[docs/adr/0003-chezmoi-unificacion-dotfiles-y-paquetes|ADR 0003: Unificación de Dotfiles y Manifiesto de Paquetes en Chezmoi SSoT (rf-dotfiles)]]
- [[docs/adr/0004-provision-zero-skel-regeneracion-uid-y-shell-unico|ADR 0004: Provisión Zero-/etc/skel, Regeneración Segura Preservando UID/GID y Shell Único]]

