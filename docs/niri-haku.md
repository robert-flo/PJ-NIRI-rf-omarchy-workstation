---
title: "niri-haku (Haku Shell) — caso transitorio"
tags:
  - onboarding
  - clavis
  - niri
  - quickshell
aliases:
  - Haku Shell
  - niri-haku
date: 2026-12-07
---

# niri-haku (Haku Shell) — caso transitorio

Perfil experimental de escritorio para probar **Haku Shell**, la rama
`haku-shell` de `robert-flo/quickshell`, sin tocar el Clavis de producción.

## Parámetros

| Pieza | Valor |
|---|---|
| Usuario | `niri-haku` (persistente) |
| Rama de quickshell | `haku-shell` (base `upstream/main`) |
| Árbol de fuentes | `/opt/src/quickshell-haku` (worktree de `/opt/src/quickshell`) |
| Prefijo de instalación | `/opt/clavis-haku` |
| Config de Clavis | `/opt/clavis-haku/etc/xdg/quickshell/clavis` |
| Perfil Chezmoi | `clavis-upstream` (el mismo de `niri-upstream`) |

## Cómo se instala

```bash
make install-haku
```

Equivale a `make install-clavis` pero con `--only-user niri-haku`. La
convergencia enruta ese usuario a `install-haku.sh`, que prepara el worktree y
delega en `install-clavis.sh` con `--quickshell-branch haku-shell`,
`--quickshell-src /opt/src/quickshell-haku`, `--install-prefix /opt/clavis-haku`
y `--config-dir /opt/clavis-haku/etc/xdg/quickshell/clavis`.

En los dotfiles, `niri-haku` se trata como `niri-upstream` (perfil
`clavis-upstream`), salvo que las tres plantillas de entorno
(`environment.d`, `niri/config.kdl` y el drop-in de `clavis-shell.service`)
reescriben `/opt/clavis-upstream` por `/opt/clavis-haku`.

## Condición de retiro

Caso transitorio: retirar cuando los dotfiles migren el perfil
`clavis-upstream` a Haku. Los puntos a limpiar están marcados con
`TODO(niri-haku)` en:

- `scripts/omarchy-onboarding/converge-workstation.sh`
- `scripts/omarchy-onboarding/install-haku.sh`
- `make/install.mk`

Y en `rf-dotfiles`, las condiciones por username de `niri-haku`.
