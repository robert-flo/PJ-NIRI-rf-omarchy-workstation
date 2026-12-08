#!/usr/bin/env bash
# ==============================================================================
# install-haku.sh — Wrapper delgado sobre install-clavis.sh para el perfil
#                   experimental 'niri-haku' (Haku Shell)
# ==============================================================================
# Haku Shell es la rama 'haku-shell' de robert-flo/quickshell, compilada de forma
# aislada en /opt/clavis-haku para no pisar el Clavis de producción (/etc/xdg).
# El usuario 'niri-haku' usa el perfil Chezmoi 'clavis-upstream', igual que
# 'niri-upstream'.
#
# TODO(niri-haku): caso transitorio. Retirar cuando los dotfiles migren el
# perfil clavis-upstream a Haku. Ver docs/niri-haku.md.
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="${BUILD_DIR:-/opt/src}"
TARGET_USER="niri-haku"
QUICKSHELL_BRANCH="haku-shell"
INSTALL_PREFIX="/opt/clavis-haku"
CONFIG_DIR="${INSTALL_PREFIX}/etc/xdg/quickshell/clavis"
QUICKSHELL_SRC="${BUILD_DIR}/quickshell-haku"
QUICKSHELL_FORK_URL="https://github.com/robert-flo/quickshell.git"

DRY_RUN=false
for arg in "$@"; do
  case "$arg" in
    -n|--dry-run) DRY_RUN=true ;;
  esac
done
[[ "${DRY_RUN:-0}" == "1" ]] && DRY_RUN=true

INVOKING_USER="${INVOKING_USER:-${SUDO_USER:-${USER:-$(id -un)}}}"
if [[ "$INVOKING_USER" == "root" ]]; then
  INVOKING_USER="$(awk -F: '$3 >= 1000 && $3 < 60000 && $1 != "niri-haku" {print $1; exit}' /etc/passwd || echo omarchy)"
fi

# El árbol de fuentes de Haku vive en un worktree de la copia canónica de
# quickshell, igual que los builds de Clavis Classic y Upstream.
if [[ ! -d "$QUICKSHELL_SRC" ]]; then
  if [[ "$DRY_RUN" == true ]]; then
    echo "[DRY-RUN] Prepararía ${QUICKSHELL_SRC} (${QUICKSHELL_BRANCH}) desde ${BUILD_DIR}/quickshell"
  else
    if [[ ! -d "$BUILD_DIR" ]]; then
      if [[ $EUID -eq 0 ]]; then
        install -d -o "$INVOKING_USER" -g wheel -m 2770 "$BUILD_DIR"
      else
        mkdir -p "$BUILD_DIR"
      fi
    fi
    if [[ -d "${BUILD_DIR}/quickshell/.git" ]]; then
      sudo -u "$INVOKING_USER" -H git -C "${BUILD_DIR}/quickshell" fetch origin "$QUICKSHELL_BRANCH"
      if ! sudo -u "$INVOKING_USER" -H git -C "${BUILD_DIR}/quickshell" worktree add "$QUICKSHELL_SRC" "$QUICKSHELL_BRANCH" 2>/dev/null; then
        sudo -u "$INVOKING_USER" -H git -C "${BUILD_DIR}/quickshell" worktree add "$QUICKSHELL_SRC" "origin/${QUICKSHELL_BRANCH}"
      fi
    else
      sudo -u "$INVOKING_USER" -H git clone -b "$QUICKSHELL_BRANCH" "$QUICKSHELL_FORK_URL" "$QUICKSHELL_SRC"
    fi
    chmod -R g+rwX "$QUICKSHELL_SRC" 2>/dev/null || true
  fi
fi

exec bash "${SCRIPT_DIR}/install-clavis.sh" \
  --user "$TARGET_USER" \
  --quickshell-branch "$QUICKSHELL_BRANCH" \
  --quickshell-src "$QUICKSHELL_SRC" \
  --install-prefix "$INSTALL_PREFIX" \
  --config-dir "$CONFIG_DIR" \
  "$@"
