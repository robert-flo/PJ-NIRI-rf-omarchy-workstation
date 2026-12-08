#!/usr/bin/env bash
# ==============================================================================
# install-clavis.sh — Despliegue integral e idempotente de Clavis Shell + Niri
#                     para el usuario de producción 'niri'
# ==============================================================================
# Invocado directamente vía `make install-clavis` o embebido desde
# `converge-workstation.sh` (`make install` / `make converge` / `make audit`).
#
# Alcance (enfocado solo en dejar listo el usuario 'niri' rápidamente):
#   1. Usuario 'niri', grupos, contraseña desbloqueada, linger y sudoers.
#   2. Paquetes oficiales y AUR de Niri + Clavis (sin conflictos con quickshell-git
#      ni mpvpaper).
#   3. Almacenamiento compartido mínimo (/z, /z/rf-dotfiles, /z/wallpaper-collection
#      y fondos base en /usr/share/backgrounds).
#   4. Compilación e instalación de niri-edge, key-cli, Clavis Shell (/usr),
#      clavis-fish-theme y my_zsh_prompt desde los forks (rama personal).
#   5. Tema MacTahoe (iconos, cursores, GTK + defaults de sistema) y Zen Browser.
#   6. Despliegue de dotfiles de 'niri' vía Chezmoi (/z/rf-dotfiles), paleta
#      Matugen, clavis/outputs.kdl, gsettings y servicios de usuario Clavis.
#   7. Actualizador (/usr/local/bin/update-niri-desktop.sh + niri-update.timer),
#      SDDM habilitado y definiciones forkhub de Clavis.
# ==============================================================================

set -euo pipefail

# /tmp es un tmpfs pequeño en esta estación. Clones y builds grandes pueden
# llenarlo; se prefiere /zt/.tmp (disco real) cuando existe.
if [[ -z "${TMPDIR:-}" || "${TMPDIR}" == "/tmp" ]]; then
  RF_TMP_ROOT="${RF_TMP_ROOT:-/zt/.tmp}"
  if mkdir -p "$RF_TMP_ROOT" 2>/dev/null && [[ -w "$RF_TMP_ROOT" ]]; then
    export TMPDIR="$RF_TMP_ROOT"
  fi
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
SYS_ASSETS="${REPO_ROOT}/assets/system"
BUILD_DIR="${BUILD_DIR:-/opt/src}"

# shellcheck source=lib-user-provisioning.sh
source "${SCRIPT_DIR}/lib-user-provisioning.sh"

# Parámetros del build de Clavis (los defaults preservan el comportamiento histórico)
QUICKSHELL_BRANCH="personal"
QUICKSHELL_SRC="${BUILD_DIR}/quickshell"
INSTALL_PREFIX="/usr"
CLAVIS_CONFIG_DIR="/etc/xdg/quickshell/clavis"

TARGET_USER="niri"
DRY_RUN=false
SKIP_BUILDS=false
SKIP_CHEZMOI=false
WIPE_HOME=false
FORCE_WIPE=false
EMBEDDED=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    -n|--dry-run)
      DRY_RUN=true
      shift
      ;;
    --skip-builds)
      SKIP_BUILDS=true
      shift
      ;;
    --skip-chezmoi)
      SKIP_CHEZMOI=true
      shift
      ;;
    --wipe)
      WIPE_HOME=true
      shift
      ;;
    -f|--force)
      FORCE_WIPE=true
      shift
      ;;
    --embedded)
      EMBEDDED=true
      shift
      ;;
    --user)
      if [[ $# -lt 2 || -z "${2:-}" || "$2" == -* ]]; then
        echo "Error: --user requiere un nombre de usuario." >&2
        exit 2
      fi
      TARGET_USER="$2"
      shift 2
      ;;
    --quickshell-branch)
      if [[ $# -lt 2 || -z "${2:-}" || "$2" == -* ]]; then
        echo "Error: --quickshell-branch requiere un nombre de rama." >&2
        exit 2
      fi
      QUICKSHELL_BRANCH="$2"
      shift 2
      ;;
    --quickshell-src)
      if [[ $# -lt 2 || -z "${2:-}" || "$2" == -* ]]; then
        echo "Error: --quickshell-src requiere un directorio." >&2
        exit 2
      fi
      QUICKSHELL_SRC="$2"
      shift 2
      ;;
    --install-prefix)
      if [[ $# -lt 2 || -z "${2:-}" || "$2" == -* ]]; then
        echo "Error: --install-prefix requiere una ruta." >&2
        exit 2
      fi
      INSTALL_PREFIX="$2"
      shift 2
      ;;
    --config-dir)
      if [[ $# -lt 2 || -z "${2:-}" || "$2" == -* ]]; then
        echo "Error: --config-dir requiere una ruta." >&2
        exit 2
      fi
      CLAVIS_CONFIG_DIR="$2"
      shift 2
      ;;
    -h|--help)
      cat << 'EOF'
Uso:
  sudo ./scripts/omarchy-onboarding/install-clavis.sh [opciones]

Opciones:
  -n, --dry-run    Simula y audita sin modificar el sistema
  --skip-builds    Omite la compilación de niri-edge, key-cli, Clavis y prompts
  --skip-chezmoi   Omite el bloque de Chezmoi/post-aprovisionamiento (usado por converge-workstation.sh)
  --wipe           Vacía y regenera /home/<user> desde cero sin /etc/skel (preservando UID/GID)
  -f, --force      Omite confirmación interactiva [s/N] al usar --wipe (equivalente a FORCE=1)
  --user <nombre>  Usuario objetivo de Clavis (default: niri)
  --quickshell-branch <rama>
                   Rama de robert-flo/quickshell a compilar (default: personal)
  --quickshell-src <dir>
                   Árbol de fuentes de quickshell (default: $BUILD_DIR/quickshell)
  --install-prefix <ruta>
                   CMAKE_INSTALL_PREFIX de Clavis (default: /usr)
  --config-dir <ruta>
                   Directorio de configuración de Clavis (default: /etc/xdg/quickshell/clavis)
  --embedded       Modo invocado desde converge-workstation.sh (omite banner final)
  -h, --help       Muestra esta ayuda
EOF
      exit 0
      ;;
    *)
      echo "Opción desconocida: $1" >&2
      exit 2
      ;;
  esac
done

if [[ "${DRY_RUN:-false}" == "1" ]]; then
  DRY_RUN=true
fi

if [[ -t 1 ]]; then
  C_RESET="\033[0m"
  C_INFO="\033[1;34m"
  C_OK="\033[1;32m"
  C_WARN="\033[1;33m"
  C_ERR="\033[1;31m"
else
  C_RESET="" C_INFO="" C_OK="" C_WARN="" C_ERR=""
fi

log_info()   { echo -e "${C_INFO}[INFO]${C_RESET} $*"; }
log_ok()     { echo -e "${C_OK}$*${C_RESET}"; }
log_change() { echo -e "${C_WARN}$*${C_RESET}"; }
log_warn()   { echo -e "${C_WARN}[WARN]${C_RESET} $*" >&2; }
log_err()    { echo -e "${C_ERR}[ERROR]${C_RESET} $*" >&2; }

CHANGES=0
CLEANUP_ITEMS=()

cleanup() {
  for item in "${CLEANUP_ITEMS[@]}"; do
    rm -rf "$item" 2>/dev/null || true
  done
}
trap cleanup EXIT INT TERM

run() {
  if [[ "$DRY_RUN" == true ]]; then
    echo -e "${C_WARN}[DRY-RUN]${C_RESET} $*"
  else
    "$@"
  fi
}

if [[ "$DRY_RUN" == false && $EUID -ne 0 ]]; then
  log_err "Ejecuta este script con sudo: sudo $0 $*"
  exit 1
fi

INVOKING_USER="${INVOKING_USER:-${SUDO_USER:-${USER:-$(id -un)}}}"
if [[ "$INVOKING_USER" == "root" ]]; then
  INVOKING_USER="$(awk -F: '$3 >= 1000 && $3 < 60000 && $1 != "niri" {print $1; exit}' /etc/passwd || echo "omarchy")"
fi
BUILD_USER="$INVOKING_USER"
if ! id "$BUILD_USER" >/dev/null 2>&1; then
  BUILD_USER="$TARGET_USER"
fi

# Helper idempotente para instalar archivos espejados en assets/system/<ruta>
install_sys_file() {
  local rel_path="$1"
  local mode="${2:-0644}"
  local owner="${3:-root:root}"
  local src="${SYS_ASSETS}${rel_path}"
  local dst="${rel_path}"

  if [[ ! -e "$src" && ! -L "$src" ]]; then
    return 0
  fi

  if [[ -L "$src" ]]; then
    local target_link
    target_link="$(readlink "$src")"
    if [[ -L "$dst" && "$(readlink "$dst")" == "$target_link" ]]; then
      return 0
    fi
    log_change "[CAMBIO] Creando symlink $dst -> $target_link..."
    CHANGES=$((CHANGES + 1))
    run mkdir -p "$(dirname "$dst")"
    run ln -sfn "$target_link" "$dst"
    return 0
  fi

  if [[ -f "$dst" ]] && cmp -s "$src" "$dst"; then
    local cur_mode
    cur_mode="$(stat -c '%a' "$dst" 2>/dev/null || echo "")"
    if [[ "0${cur_mode}" == "$mode" || "$cur_mode" == "${mode#0}" ]]; then
      return 0
    fi
  fi

  log_change "[CAMBIO] Instalando $dst ($mode $owner)..."
  CHANGES=$((CHANGES + 1))
  if [[ "$DRY_RUN" == true ]]; then
    run install -D -m "$mode" -o "${owner%:*}" -g "${owner#*:}" "$src" "$dst"
  else
    mkdir -p "$(dirname "$dst")"
    if [[ "$dst" == /etc/sudoers.d/* ]]; then
      visudo -cf "$src" >/dev/null
    fi
    install -D -m "$mode" -o "${owner%:*}" -g "${owner#*:}" "$src" "$dst"
  fi
}

install_sudoers_rule_inline() {
  local user_name="$1"
  local dst="/etc/sudoers.d/zz_04_${user_name}"
  local tmp
  tmp="$(mktemp "${TMPDIR:-/tmp}/zz_sudo_${user_name}.XXXXXX")"
  CLEANUP_ITEMS+=("$tmp")
  printf '%s ALL=(ALL) NOPASSWD: ALL\nDefaults:%s verifypw = any\n' "$user_name" "$user_name" > "$tmp"

  if [[ -r "$dst" ]] && cmp -s "$tmp" "$dst"; then
    return 0
  fi
  log_change "[CAMBIO] Instalando regla sudoers final $dst..."
  CHANGES=$((CHANGES + 1))
  if [[ "$DRY_RUN" == true ]]; then
    run install -o root -g root -m 0440 "$tmp" "$dst"
  else
    visudo -cf "$tmp" >/dev/null
    install -o root -g root -m 0440 "$tmp" "$dst"
  fi
}

clone_or_update_fork() {
  local dir_name="$1"
  local fork_url="$2"
  local branch="$3"
  local upstream_url="$4"
  local target_dir="${BUILD_DIR}/${dir_name}"

  if [[ ! -d "${target_dir}/.git" ]]; then
    log_change "[CAMBIO] Clonando ${dir_name} (${branch}) en ${target_dir}..."
    CHANGES=$((CHANGES + 1))
    if [[ "$DRY_RUN" == false ]]; then
      sudo -u "$BUILD_USER" -H git clone -b "$branch" "$fork_url" "$target_dir"
      if [[ -n "$upstream_url" ]]; then
        sudo -u "$BUILD_USER" -H git -C "$target_dir" remote add upstream "$upstream_url" || true
        sudo -u "$BUILD_USER" -H git -C "$target_dir" remote set-url --push upstream DISABLE || true
      fi
      chmod -R g+rwX "$target_dir"
    fi
    return 0
  fi
  return 1
}

if [[ "$EMBEDDED" == false ]]; then
  echo ""
  log_info "=== Instalación Integral de Clavis Shell + Niri para '${TARGET_USER}' ==="
fi

# ==============================================================================
# 1. Usuario objetivo ('niri'), grupos, contraseña, linger y sudoers
# ==============================================================================
if ! getent group adbusers >/dev/null 2>&1; then
  log_change "[CAMBIO] Creando grupo de sistema 'adbusers'..."
  CHANGES=$((CHANGES + 1))
  run groupadd -f adbusers
fi

DESIRED_GROUPS=(wheel audio video input storage optical lp scanner kvm render adbusers)
EXISTING_GROUPS=()
for grp in "${DESIRED_GROUPS[@]}"; do
  if getent group "$grp" >/dev/null 2>&1; then
    EXISTING_GROUPS+=("$grp")
  fi
done
GROUPS_CSV="$(IFS=,; echo "${EXISTING_GROUPS[*]}")"

if ! id "$TARGET_USER" >/dev/null 2>&1; then
  log_change "[CAMBIO] Creando usuario '${TARGET_USER}' sin /etc/skel (home vacío 0700) con grupos (${GROUPS_CSV})..."
  CHANGES=$((CHANGES + 1))
  TARGET_HOME="${UP_HOME_ROOT%/}/${TARGET_USER}"
  if [[ "$DRY_RUN" == true ]]; then
    up_create_user_no_skel --dry-run --shell /bin/bash --groups "$GROUPS_CSV" --home "$TARGET_HOME" "$TARGET_USER"
  else
    up_create_user_no_skel --shell /bin/bash --groups "$GROUPS_CSV" --home "$TARGET_HOME" "$TARGET_USER"
  fi
else
  TARGET_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"
  for grp in "${EXISTING_GROUPS[@]}"; do
    if ! id -nG "$TARGET_USER" | tr ' ' '\n' | grep -qx "$grp"; then
      log_change "[CAMBIO] Añadiendo '${TARGET_USER}' al grupo '${grp}'..."
      CHANGES=$((CHANGES + 1))
      run usermod -aG "$grp" "$TARGET_USER"
    fi
  done

  if [[ "$WIPE_HOME" == true ]]; then
    log_change "[CAMBIO] Ejecutando wipe seguro de ${TARGET_HOME} vía helper compartido (preservando UID/GID, sin /etc/skel)..."
    CHANGES=$((CHANGES + 1))
    wipe_args=(--admin "$INVOKING_USER")
    [[ "$DRY_RUN" == true ]] && wipe_args+=(--dry-run)
    [[ "$FORCE_WIPE" == true ]] && wipe_args+=(--force)
    up_wipe_and_recreate_home "${wipe_args[@]}" "$TARGET_USER"
  elif [[ ! -d "$TARGET_HOME" ]]; then
    log_change "[CAMBIO] Creando ${TARGET_HOME} vacío sin /etc/skel..."
    CHANGES=$((CHANGES + 1))
    if [[ "$DRY_RUN" == true ]]; then
      up_ensure_empty_home --dry-run --owner "$(id -u "$TARGET_USER")" --group "$(id -g "$TARGET_USER")" "$TARGET_HOME"
    else
      up_ensure_empty_home --owner "$(id -u "$TARGET_USER")" --group "$(id -g "$TARGET_USER")" "$TARGET_HOME"
    fi
  fi
fi

# Desbloquear cuenta si no tiene contraseña activa (hereda hash del admin)
if [[ "$DRY_RUN" == false ]] && id "$TARGET_USER" >/dev/null 2>&1; then
  cur_pw_status="$(passwd -S "$TARGET_USER" 2>/dev/null | awk '{print $2}' || echo "")"
  if [[ "$cur_pw_status" != "P" ]]; then
    admin_hash="$(awk -F: -v u="$INVOKING_USER" '$1 == u {print $2}' /etc/shadow 2>/dev/null || true)"
    if [[ -n "$admin_hash" && "$admin_hash" != "!"* && "$admin_hash" != "*" ]]; then
      log_change "[CAMBIO] Desbloqueando cuenta '${TARGET_USER}' con hash inicial del administrador..."
      CHANGES=$((CHANGES + 1))
      usermod -p "$admin_hash" "$TARGET_USER"
    fi
  fi
fi

if [[ ! -f "/var/lib/systemd/linger/${TARGET_USER}" ]]; then
  log_change "[CAMBIO] Habilitando systemd linger para '${TARGET_USER}'..."
  CHANGES=$((CHANGES + 1))
  run loginctl enable-linger "$TARGET_USER" || true
fi

install_sys_file "/etc/sudoers.d/00-omarchy-wheel" "0440" "root:root"
install_sys_file "/etc/sudoers.d/04_${TARGET_USER}" "0440" "root:root"
install_sudoers_rule_inline "$TARGET_USER"
if [[ "$BUILD_USER" != "$TARGET_USER" && "$BUILD_USER" != "root" ]]; then
  install_sudoers_rule_inline "$BUILD_USER"
fi

# ==============================================================================
# 2. Paquetes oficiales y AUR requeridos por Niri + Clavis (sin conflictos)
# ==============================================================================
CLAVIS_REPO_PKGS=(
  base-devel rust clang cmake ninja git acl jq chezmoi
  qt6-base qt6-declarative qt6-svg qt6-wayland qt6-5compat
  qt6-lottie qt6-location qt6-positioning qt6-tools
  maplibre-native-qt qtkeychain-qt6 vulkan-headers
  libpipewire systemd-libs libxkbcommon
  matugen awww brightnessctl ddcutil imagemagick xdg-terminal-exec
  networkmanager bluez upower pipewire wireplumber
  gsettings-desktop-schemas wl-clipboard fd slurp grim
  gpu-screen-recorder ffmpeg libpulse hyprpicker
  xwayland-satellite xdg-desktop-portal-gnome polkit-gnome
  playerctl cliphist libqalculate wlsunset gtk-layer-shell
  cava sassc python-evdev python-pyudev python-gobject python-cairo
  ghostty kitty alacritty zsh fish yazi atuin fastfetch eza fzf zen-browser-bin
  ttf-material-symbols-variable ttf-ibm-plex ttf-ibmplex-mono-nerd noto-fonts-emoji
  fcitx5 fcitx5-configtool fcitx5-gtk fcitx5-qt fcitx5-rime
)

MISSING_REPO=()
for pkg in "${CLAVIS_REPO_PKGS[@]}"; do
  if ! pacman -Q "$pkg" >/dev/null 2>&1; then
    if pacman -Si "$pkg" >/dev/null 2>&1; then
      MISSING_REPO+=("$pkg")
    fi
  fi
done

if [[ ${#MISSING_REPO[@]} -gt 0 ]]; then
  log_change "[CAMBIO] Instalando ${#MISSING_REPO[@]} paquetes de repositorio para Clavis: ${MISSING_REPO[*]}..."
  CHANGES=$((CHANGES + 1))
  run pacman -S --needed --noconfirm "${MISSING_REPO[@]}"
else
  log_ok "[✓] ya los paquetes de repositorio de Clavis están instalados."
fi

# Proveedor único de Quickshell (nunca instalar quickshell y quickshell-git juntos)
if ! pacman -Q quickshell >/dev/null 2>&1; then
  log_change "[CAMBIO] Instalando quickshell (proveedor de /usr/bin/qs)..."
  CHANGES=$((CHANGES + 1))
  if pacman -Si quickshell >/dev/null 2>&1; then
    run pacman -S --needed --noconfirm quickshell
  elif pacman -Si quickshell-git >/dev/null 2>&1; then
    run pacman -S --needed --noconfirm quickshell-git
  elif command -v yay >/dev/null 2>&1; then
    run sudo -u "$BUILD_USER" -H yay -S --needed --noconfirm quickshell-git
  fi
else
  log_ok "[✓] ya existe proveedor de Quickshell ($(pacman -Q quickshell 2>/dev/null | head -n1))."
fi

# Paquetes AUR requeridos por Clavis (respetando Provides para evitar colisiones)
MISSING_AUR=()
pacman -Q qt6-m3shapes-git >/dev/null 2>&1       || MISSING_AUR+=(qt6-m3shapes-git)
pacman -Q libcava >/dev/null 2>&1                || MISSING_AUR+=(libcava)
pacman -Q ttf-lxgw-wenkai-screen >/dev/null 2>&1 || MISSING_AUR+=(ttf-lxgw-wenkai-screen)
pacman -Q mpvpaper >/dev/null 2>&1               || MISSING_AUR+=(mpvpaper)
pacman -Q rime-ice-git >/dev/null 2>&1           || MISSING_AUR+=(rime-ice-git)

if [[ ${#MISSING_AUR[@]} -gt 0 ]]; then
  if command -v yay >/dev/null 2>&1; then
    log_change "[CAMBIO] Instalando paquetes AUR de Clavis (${MISSING_AUR[*]}) como '${BUILD_USER}'..."
    CHANGES=$((CHANGES + 1))
    run sudo -u "$BUILD_USER" -H yay -S --needed --noconfirm "${MISSING_AUR[@]}"
  else
    log_warn "yay no está instalado; no se pudieron instalar paquetes AUR de Clavis: ${MISSING_AUR[*]}"
  fi
else
  log_ok "[✓] ya los paquetes AUR de Clavis (qt6-m3shapes-git, libcava, ttf-lxgw-wenkai-screen, mpvpaper, rime-ice-git) están instalados."
fi

# ==============================================================================
# 3. Almacenamiento compartido mínimo (/z, rf-dotfiles, wallpapers)
# ==============================================================================
for shared_dir in /z /z/wallpaper-collection; do
  if [[ ! -d "$shared_dir" ]]; then
    log_change "[CAMBIO] Creando directorio compartido ${shared_dir} (2770 root:wheel)..."
    CHANGES=$((CHANGES + 1))
    run install -d -o root -g wheel -m 2770 "$shared_dir"
    run setfacl -m g:wheel:rwx -m d:g:wheel:rwx "$shared_dir"
  fi
done

RF_DOTFILES_DIR="/z/rf-dotfiles"
if [[ ! -d "${RF_DOTFILES_DIR}/.git" ]]; then
  log_change "[CAMBIO] Clonando repositorio canónico de dotfiles rf-dotfiles en ${RF_DOTFILES_DIR}..."
  CHANGES=$((CHANGES + 1))
  if [[ "$DRY_RUN" == false ]]; then
    git clone https://github.com/robert-flo/rf-dotfiles.git "$RF_DOTFILES_DIR"
    chown -R "${BUILD_USER}:wheel" "$RF_DOTFILES_DIR"
    chmod -R g+rwX "$RF_DOTFILES_DIR"
    chmod g+s "$RF_DOTFILES_DIR"
    git -C "$RF_DOTFILES_DIR" config core.fileMode false
  fi
else
  log_ok "[✓] ya el repositorio compartido de dotfiles ${RF_DOTFILES_DIR} existe."
fi

WALLPAPER_COLLECTION_DIR="/z/wallpaper-collection"
if [[ ! -d "${WALLPAPER_COLLECTION_DIR}/.git" ]]; then
  log_change "[CAMBIO] Clonando repositorio canónico de wallpapers en ${WALLPAPER_COLLECTION_DIR}..."
  CHANGES=$((CHANGES + 1))
  if [[ "$DRY_RUN" == false ]]; then
    git clone https://github.com/robert-flo/wallpaper-collection.git "$WALLPAPER_COLLECTION_DIR"
    chown -R "${BUILD_USER}:wheel" "$WALLPAPER_COLLECTION_DIR"
    chmod -R g+rwX "$WALLPAPER_COLLECTION_DIR"
    chmod g+s "$WALLPAPER_COLLECTION_DIR"
    git -C "$WALLPAPER_COLLECTION_DIR" config core.fileMode false
  fi
else
  log_ok "[✓] ya el repositorio compartido de wallpapers ${WALLPAPER_COLLECTION_DIR} existe."
fi

mkdir -p /usr/share/backgrounds 2>/dev/null || true
if [[ ! -f /usr/share/backgrounds/wallhaven-5y3571.jpg ]]; then
  log_change "[CAMBIO] Descargando wallpaper /usr/share/backgrounds/wallhaven-5y3571.jpg..."
  CHANGES=$((CHANGES + 1))
  run curl -sL -o /usr/share/backgrounds/wallhaven-5y3571.jpg https://w.wallhaven.cc/full/5y/wallhaven-5y3571.jpg || true
fi
if [[ ! -f /usr/share/backgrounds/wallhaven-rq6yqm.jpg ]]; then
  log_change "[CAMBIO] Descargando wallpaper /usr/share/backgrounds/wallhaven-rq6yqm.jpg..."
  CHANGES=$((CHANGES + 1))
  run curl -sL -o /usr/share/backgrounds/wallhaven-rq6yqm.jpg https://w.wallhaven.cc/full/rq/wallhaven-rq6yqm.jpg || true
fi

# ==============================================================================
# 4. Compilación e instalación de Niri Edge, key-cli, Clavis Shell y prompts
# ==============================================================================
if [[ ! -d "$BUILD_DIR" ]]; then
  log_change "[CAMBIO] Creando directorio de compilación ${BUILD_DIR}..."
  CHANGES=$((CHANGES + 1))
  run install -d -o "$BUILD_USER" -g wheel -m 2770 "$BUILD_DIR"
fi
if ! git -C / config --system --get-all safe.directory 2>/dev/null | grep -qxF "${BUILD_DIR}/*"; then
  run git -C / config --system --add safe.directory "${BUILD_DIR}/*"
fi

if [[ "$SKIP_BUILDS" == false ]]; then
  # 4.1 niri-edge
  clone_or_update_fork "niri-edge" "https://github.com/robert-flo/PJ-NIRI-fo-niri-edge.git" "personal" "https://github.com/StatIndet/niri-edge.git" || true
  if [[ ! -x /usr/local/bin/niri ]]; then
    log_change "[CAMBIO] Compilando e instalando niri-edge desde ${BUILD_DIR}/niri-edge..."
    CHANGES=$((CHANGES + 1))
    if [[ "$DRY_RUN" == false && -d "${BUILD_DIR}/niri-edge" ]]; then
      (
        cd "${BUILD_DIR}/niri-edge"
        sudo -u "$BUILD_USER" -H env CARGO_NET_GIT_FETCH_WITH_CLI=true cargo build --release
        install -Dm755 target/release/niri /usr/local/bin/niri
        ln -sf /usr/local/bin/niri /usr/bin/niri
        install -Dm755 resources/niri-session /usr/local/bin/niri-session
        ln -sf /usr/local/bin/niri-session /usr/bin/niri-session
        install -Dm644 resources/niri.desktop /usr/share/wayland-sessions/niri.desktop
        install -Dm644 resources/niri.desktop /usr/local/share/wayland-sessions/niri.desktop
        install -Dm644 resources/niri-portals.conf /usr/share/xdg-desktop-portal/niri-portals.conf
        install -Dm644 resources/niri-portals.conf /usr/local/share/xdg-desktop-portal/niri-portals.conf
        install -Dm644 resources/niri.service /usr/lib/systemd/user/niri.service
        install -Dm644 resources/niri-shutdown.target /usr/lib/systemd/user/niri-shutdown.target
        mkdir -p /usr/share/bash-completion/completions /usr/share/zsh/site-functions /usr/share/fish/vendor_completions.d
        target/release/niri completions bash > /usr/share/bash-completion/completions/niri || true
        target/release/niri completions zsh > /usr/share/zsh/site-functions/_niri || true
        target/release/niri completions fish > /usr/share/fish/vendor_completions.d/niri.fish || true
        chmod 644 /usr/share/bash-completion/completions/niri /usr/share/zsh/site-functions/_niri /usr/share/fish/vendor_completions.d/niri.fish 2>/dev/null || true
      )
    fi
  else
    log_ok "[✓] ya /usr/local/bin/niri está compilado e instalado."
  fi

  # 4.2 key-cli
  clone_or_update_fork "key-cli" "https://github.com/robert-flo/PJ-NIRI-fo-key-cli.git" "personal" "https://github.com/StatIndet/key-cli.git" || true
  if ! command -v key >/dev/null 2>&1 && [[ ! -x /usr/local/bin/key ]]; then
    log_change "[CAMBIO] Instalando key-cli desde ${BUILD_DIR}/key-cli..."
    CHANGES=$((CHANGES + 1))
    if [[ "$DRY_RUN" == false && -d "${BUILD_DIR}/key-cli" ]]; then
      (
        cd "${BUILD_DIR}/key-cli"
        sudo -u "$BUILD_USER" -H /usr/bin/python3 scripts/installer.py || true
        sudo -u "$BUILD_USER" -H /usr/bin/python3 scripts/installer.py --keyboard enable --acknowledge-keyboard-access --apply || true
        if [[ -f /usr/local/libexec/key-cli/key-cpu-power ]]; then
          setcap 'cap_dac_read_search=ep' /usr/local/libexec/key-cli/key-cpu-power || true
        fi
        if [[ -f completions/key.fish ]]; then
          install -Dm644 completions/key.fish /usr/share/fish/vendor_completions.d/key.fish
        fi
      )
    fi
  else
    log_ok "[✓] ya key-cli está instalado."
  fi

  # 4.3 Clavis Shell (robert-flo/quickshell, rama configurable, en INSTALL_PREFIX)
  if [[ "$QUICKSHELL_SRC" == "${BUILD_DIR}/quickshell" ]]; then
    clone_or_update_fork "quickshell" "https://github.com/robert-flo/quickshell.git" "$QUICKSHELL_BRANCH" "https://github.com/StatIndet/quickshell.git" || true
  elif [[ ! -d "$QUICKSHELL_SRC" && "$DRY_RUN" == false ]]; then
    log_err "No existe el árbol de fuentes de quickshell: $QUICKSHELL_SRC"
    exit 1
  fi
  if [[ ! -d "$CLAVIS_CONFIG_DIR" ]]; then
    log_change "[CAMBIO] Compilando e instalando Clavis Shell (${QUICKSHELL_BRANCH}) desde ${QUICKSHELL_SRC} en ${INSTALL_PREFIX}..."
    CHANGES=$((CHANGES + 1))
    if [[ "$DRY_RUN" == false && -d "$QUICKSHELL_SRC" ]]; then
      (
        cd "$QUICKSHELL_SRC"
        sudo -u "$BUILD_USER" -H /usr/bin/python3 scripts/release.py bundle-resources --cache /tmp/clavis-cache || true
        sudo -u "$BUILD_USER" -H cmake -S . -B build -G Ninja \
          -DCMAKE_BUILD_TYPE=Release \
          -DBUILD_TESTING=OFF \
          -DCMAKE_INSTALL_PREFIX="$INSTALL_PREFIX" \
          -DCMAKE_INSTALL_LIBDIR=lib \
          -DCLAVIS_CONFIG_INSTALL_DIR="$CLAVIS_CONFIG_DIR" \
          -DPython3_EXECUTABLE=/usr/bin/python3
        sudo -u "$BUILD_USER" -H cmake --build build -j"$(nproc)"
        cmake --install build
      )
    fi
  else
    log_ok "[✓] ya Clavis Shell (${CLAVIS_CONFIG_DIR}) está instalado."
  fi

  # 4.4 Prompts de Shell Clavis: clavis-fish-theme y my_zsh_prompt
  clone_or_update_fork "clavis-fish-theme" "https://github.com/robert-flo/PJ-NIRI-fo-clavis-fish-theme.git" "personal" "https://github.com/StatIndet/clavis-fish-theme.git" || true
  if [[ ! -x /usr/local/bin/clavis-fish-theme ]]; then
    log_change "[CAMBIO] Compilando e instalando clavis-fish-theme desde ${BUILD_DIR}/clavis-fish-theme..."
    CHANGES=$((CHANGES + 1))
    if [[ "$DRY_RUN" == false && -d "${BUILD_DIR}/clavis-fish-theme" ]]; then
      (
        cd "${BUILD_DIR}/clavis-fish-theme"
        sudo -u "$BUILD_USER" -H env CARGO_NET_GIT_FETCH_WITH_CLI=true cargo build --release
        install -Dm755 target/release/clavis-fish-theme /usr/local/bin/clavis-fish-theme
      )
    fi
  else
    log_ok "[✓] ya clavis-fish-theme está compilado e instalado en /usr/local/bin/clavis-fish-theme."
  fi

  clone_or_update_fork "my_zsh_prompt" "https://github.com/robert-flo/PJ-NIRI-fo-my_zsh_prompt.git" "personal" "https://github.com/StatIndet/my_zsh_prompt.git" || true
  if [[ ! -x /usr/local/bin/prompt ]]; then
    log_change "[CAMBIO] Compilando e instalando prompt desde ${BUILD_DIR}/my_zsh_prompt..."
    CHANGES=$((CHANGES + 1))
    if [[ "$DRY_RUN" == false && -d "${BUILD_DIR}/my_zsh_prompt" ]]; then
      (
        cd "${BUILD_DIR}/my_zsh_prompt"
        if [[ -f Makefile ]]; then
          sudo -u "$BUILD_USER" -H make
          if [[ -x prompt_dev ]]; then
            install -Dm755 prompt_dev /usr/local/bin/prompt
          elif [[ -x prompt ]]; then
            install -Dm755 prompt /usr/local/bin/prompt
          fi
        else
          sudo -u "$BUILD_USER" -H g++ -O3 -std=c++17 prompt.cpp -o prompt
          install -Dm755 prompt /usr/local/bin/prompt
        fi
      )
    fi
  else
    log_ok "[✓] ya prompt está compilado e instalado en /usr/local/bin/prompt."
  fi
fi

# ==============================================================================
# 5. Apariencia Clavis (MacTahoe + defaults de sistema + Zen Browser)
# ==============================================================================
if [[ ! -d /usr/share/icons/MacTahoe-dark ]]; then
  log_change "[CAMBIO] Instalando iconos y cursores MacTahoe en /usr/share/icons..."
  CHANGES=$((CHANGES + 1))
  if [[ "$DRY_RUN" == false ]]; then
    tmp_mt="$(mktemp -d)"
    CLEANUP_ITEMS+=("$tmp_mt")
    if git clone --depth 1 https://github.com/vinceliuice/MacTahoe-icon-theme.git "$tmp_mt/MacTahoe" 2>/dev/null; then
      (cd "$tmp_mt/MacTahoe" && ./install.sh -d /usr/share/icons) || true
      (cd "$tmp_mt/MacTahoe/cursors" && ./install.sh) || true
    fi
  fi
else
  log_ok "[✓] ya el tema MacTahoe está instalado en /usr/share/icons."
fi

# Qt no logra renderizar el obsidian.svg de MacTahoe (warning qt.svg: Could not
# resolve property). Se usa el PNG oficial de Obsidian, que sí carga.
for mt_icon_theme in MacTahoe MacTahoe-dark; do
  if [[ -f "/usr/share/icons/$mt_icon_theme/apps/scalable/obsidian.svg" ]]; then
    log_change "[CAMBIO] Reemplazando el obsidian.svg inválido de $mt_icon_theme por el PNG oficial..."
    CHANGES=$((CHANGES + 1))
    run rm -f "/usr/share/icons/$mt_icon_theme/apps/scalable/obsidian.svg"
  fi
  if [[ -f /usr/share/icons/hicolor/512x512/apps/obsidian.png && ! -f "/usr/share/icons/$mt_icon_theme/apps/256/obsidian.png" ]]; then
    log_change "[CAMBIO] Instalando el icono PNG de Obsidian en $mt_icon_theme..."
    CHANGES=$((CHANGES + 1))
    run install -Dm644 /usr/share/icons/hicolor/512x512/apps/obsidian.png "/usr/share/icons/$mt_icon_theme/apps/256/obsidian.png"
  fi
done

if [[ ! -d /usr/share/themes/MacTahoe-Dark ]]; then
  log_change "[CAMBIO] Instalando tema MacTahoe GTK en /usr/share/themes..."
  CHANGES=$((CHANGES + 1))
  if [[ "$DRY_RUN" == false ]]; then
    tmp_mgt="$(mktemp -d)"
    CLEANUP_ITEMS+=("$tmp_mgt")
    if git clone --depth 1 https://github.com/vinceliuice/MacTahoe-gtk-theme.git "$tmp_mgt/MacTahoe" 2>/dev/null; then
      (cd "$tmp_mgt/MacTahoe" && ./install.sh -d /usr/share/themes) || true
    fi
  fi
else
  log_ok "[✓] ya el tema MacTahoe GTK está instalado en /usr/share/themes."
fi

SCHEMA_OVERRIDE="/usr/share/glib-2.0/schemas/99_mactahoe_workstation.gschema.override"
mactahoe_before="$CHANGES"
install_sys_file "$SCHEMA_OVERRIDE" "0644" "root:root"
install_sys_file "/etc/dconf/profile/user" "0644" "root:root"
install_sys_file "/etc/dconf/db/local.d/00-mactahoe" "0644" "root:root"
install_sys_file "/etc/gtk-3.0/settings.ini" "0644" "root:root"
install_sys_file "/usr/share/icons/default/index.theme" "0644" "root:root"
install_sys_file "/etc/environment.d/10-theme-mactahoe.conf" "0644" "root:root"
if [[ "$CHANGES" -gt "$mactahoe_before" && "$DRY_RUN" == false ]]; then
  glib-compile-schemas /usr/share/glib-2.0/schemas || true
  dconf update || true
else
  log_ok "[✓] ya MacTahoe está configurado como tema por defecto a nivel de sistema."
fi

install_sys_file "/etc/xdg/mimeapps.list" "0644" "root:root"
install_sys_file "/etc/environment.d/10-default-browser.conf" "0644" "root:root"
if [[ -d /opt/zen-browser-bin/distribution ]]; then
  install_sys_file "/opt/zen-browser-bin/distribution/policies.json" "0644" "root:root"
fi

# ==============================================================================
# 6. Dotfiles de 'niri' vía Chezmoi y post-aprovisionamiento Clavis
# ==============================================================================
if [[ "$SKIP_CHEZMOI" == false ]] && id "$TARGET_USER" >/dev/null 2>&1; then
  TARGET_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"
  TARGET_UID="$(id -u "$TARGET_USER")"

  chezmoi_applied=false
  if [[ -d "$TARGET_HOME" && -d "$RF_DOTFILES_DIR" ]]; then
    # Reconciliar propiedad en ~/.config y ~/.local si existían carpetas creadas como root
    bad_owner="$(find "${TARGET_HOME}/.config" "${TARGET_HOME}/.local" -not -user "$TARGET_USER" -print -quit 2>/dev/null || true)"
    if [[ -n "$bad_owner" ]]; then
      log_change "[CAMBIO] Corrigiendo propiedad de archivos en ${TARGET_HOME}/{.config,.local} para '${TARGET_USER}'..."
      CHANGES=$((CHANGES + 1))
      if [[ "$DRY_RUN" == false ]]; then
        [[ -d "${TARGET_HOME}/.config" ]] && chown -R "${TARGET_USER}:${TARGET_USER}" "${TARGET_HOME}/.config"
        [[ -d "${TARGET_HOME}/.local" ]] && chown -R "${TARGET_USER}:${TARGET_USER}" "${TARGET_HOME}/.local"
      fi
    fi

    # Excluir scripts globales de rf-dotfiles (evita disparar la instalación de paquetes de toda la flota);
    # el postinstall específico de Clavis se ejecuta de forma controlada tras asegurar clavis/outputs.kdl.
    raw_diff="$(sudo -u "$TARGET_USER" -H chezmoi diff --exclude=scripts --source="$RF_DOTFILES_DIR" 2>/dev/null || true)"
    diff_count=$(echo "$raw_diff" | grep -c '^diff ' || true)
    diff_count="$(echo "$diff_count" | tr -dc '0-9')"
    diff_count="${diff_count:-0}"
    if [[ "$DRY_RUN" == true ]]; then
      if [[ "$diff_count" -gt 0 || ! -f "${TARGET_HOME}/.config/niri/config.kdl" ]]; then
        log_change "[CAMBIO] [DRY-RUN] Usuario '${TARGET_USER}' tiene ${diff_count} archivos con diferencias pendientes en Chezmoi."
        CHANGES=$((CHANGES + 1))
      else
        log_ok "[✓] ya los dotfiles de '${TARGET_USER}' están sincronizados con Chezmoi."
      fi
    else
      if [[ "$diff_count" -gt 0 || ! -f "${TARGET_HOME}/.config/niri/config.kdl" ]]; then
        log_change "[CAMBIO] Convergiendo dotfiles vía Chezmoi para '${TARGET_USER}'..."
        CHANGES=$((CHANGES + 1))
        if [[ -d "${TARGET_HOME}/.local/share/clavis/wallpapers/video" && ! -L "${TARGET_HOME}/.local/share/clavis/wallpapers/video" ]]; then
          rm -rf "${TARGET_HOME}/.local/share/clavis/wallpapers/video"
        fi
        if [[ -e "${TARGET_HOME}/.local/share/clavis/wallpapers/favorites" || -L "${TARGET_HOME}/.local/share/clavis/wallpapers/favorites" ]]; then
          rm -rf "${TARGET_HOME}/.local/share/clavis/wallpapers/favorites"
        fi
        sudo -u "$TARGET_USER" -H chezmoi apply --exclude=scripts --source="$RF_DOTFILES_DIR" --force
        chezmoi_applied=true
      else
        log_ok "[✓] ya los dotfiles de '${TARGET_USER}' están sincronizados con ${RF_DOTFILES_DIR}."
      fi
    fi
  elif [[ "$DRY_RUN" == true ]]; then
    log_change "[CAMBIO] [DRY-RUN] Aplicaría chezmoi apply --source=${RF_DOTFILES_DIR} para '${TARGET_USER}'."
    CHANGES=$((CHANGES + 1))
  fi

  # Paleta Matugen (colors.json)
  if [[ ! -f "${TARGET_HOME}/.local/share/clavis/profiles/default/generated/clavis/colors.json" \
        && -f "${TARGET_HOME}/.config/clavis/config.json" \
        && -x "${CLAVIS_CONFIG_DIR}/scripts/theme/generate_matugen_colors.sh" ]]; then
    log_change "[CAMBIO] Generando paleta de tema Matugen (colors.json) para '${TARGET_USER}'..."
    CHANGES=$((CHANGES + 1))
    if [[ "$DRY_RUN" == false ]]; then
      wp_path="$(grep -oP '"path":\s*"\K[^"]+' "${TARGET_HOME}/.config/clavis/config.json" | head -n1 || echo "")"
      wp_mode="$(grep -oP '"mode":\s*"\K[^"]+' "${TARGET_HOME}/.config/clavis/config.json" | head -n1 || echo "light")"
      if [[ ! -f "$wp_path" && -f /usr/share/backgrounds/wallhaven-5y3571.jpg ]]; then
        wp_path="/usr/share/backgrounds/wallhaven-5y3571.jpg"
      fi
      if [[ -f "$wp_path" ]]; then
        sudo -u "$TARGET_USER" -H "${CLAVIS_CONFIG_DIR}/scripts/theme/generate_matugen_colors.sh" \
          --image "$wp_path" --mode "$wp_mode" \
          --templates fcitx5_theme,fcitx5_panel,fcitx5_highlight,fcitx5_radio,fcitx5_arrow,clavis_fish,niri_focus_ring,btop,cava,kitty,yazi >/dev/null 2>&1 || true
      fi
    fi
  else
    log_ok "[✓] ya la paleta Matugen (colors.json) está generada para '${TARGET_USER}'."
  fi

  # Salidas de pantalla gestionadas por Clavis (clavis/outputs.kdl)
  if [[ "$DRY_RUN" == false ]]; then
    sudo -u "$TARGET_USER" -H mkdir -p "${TARGET_HOME}/.config/niri/clavis"
  fi
  active_conn="$(for p in /sys/class/drm/card*-*/status; do if [[ "$(cat "$p" 2>/dev/null)" == "connected" ]]; then basename "$(dirname "$p")" | sed 's/^card[0-9]*-//'; break; fi; done)"

  if [[ -f "${TARGET_HOME}/.config/niri/outputs.kdl" ]] && grep -q 'output "' "${TARGET_HOME}/.config/niri/outputs.kdl"; then
    if [[ ! -f "${TARGET_HOME}/.config/niri/clavis/outputs.kdl" ]] || ! grep -q 'output "' "${TARGET_HOME}/.config/niri/clavis/outputs.kdl"; then
      log_change "[CAMBIO] Migrando configuración de salida de outputs.kdl a clavis/outputs.kdl para '${TARGET_USER}'..."
      CHANGES=$((CHANGES + 1))
      if [[ "$DRY_RUN" == false ]]; then
        printf '// Managed by Clavis.\n' > "${TARGET_HOME}/.config/niri/clavis/outputs.kdl"
        grep -A 10 'output "' "${TARGET_HOME}/.config/niri/outputs.kdl" >> "${TARGET_HOME}/.config/niri/clavis/outputs.kdl"
        cat << 'EOF' > "${TARGET_HOME}/.config/niri/outputs.kdl"
// Machine-specific manual outputs override (opcional).
// Las pantallas gestionadas por la interfaz de Clavis residen en clavis/outputs.kdl.
EOF
        chown "${TARGET_USER}:${TARGET_USER}" "${TARGET_HOME}/.config/niri/clavis/outputs.kdl" "${TARGET_HOME}/.config/niri/outputs.kdl"
      fi
    else
      log_change "[CAMBIO] Limpiando bloques duplicados en outputs.kdl para '${TARGET_USER}'..."
      CHANGES=$((CHANGES + 1))
      if [[ "$DRY_RUN" == false ]]; then
        cat << 'EOF' > "${TARGET_HOME}/.config/niri/outputs.kdl"
// Machine-specific manual outputs override (opcional).
// Las pantallas gestionadas por la interfaz de Clavis residen en clavis/outputs.kdl.
EOF
        chown "${TARGET_USER}:${TARGET_USER}" "${TARGET_HOME}/.config/niri/outputs.kdl"
      fi
    fi
  fi

  if [[ ! -f "${TARGET_HOME}/.config/niri/clavis/outputs.kdl" ]] || ! grep -q 'output "' "${TARGET_HOME}/.config/niri/clavis/outputs.kdl"; then
    if [[ -n "$active_conn" ]]; then
      log_change "[CAMBIO] Generando clavis/outputs.kdl (${active_conn}) para '${TARGET_USER}'..."
      CHANGES=$((CHANGES + 1))
      if [[ "$DRY_RUN" == false ]]; then
        cat << EOF > "${TARGET_HOME}/.config/niri/clavis/outputs.kdl"
// Managed by Clavis.
output "${active_conn}" {
    mode "1920x1080@60.000"
    scale 1.0
}
EOF
        chown "${TARGET_USER}:${TARGET_USER}" "${TARGET_HOME}/.config/niri/clavis/outputs.kdl"
      fi
    fi
  else
    log_ok "[✓] ya clavis/outputs.kdl cuenta con configuración de salida para '${TARGET_USER}'."
  fi

  if [[ ! -f "${TARGET_HOME}/.config/niri/outputs.kdl" ]]; then
    log_change "[CAMBIO] Creando outputs.kdl vacío para '${TARGET_USER}'..."
    CHANGES=$((CHANGES + 1))
    if [[ "$DRY_RUN" == false ]]; then
      cat << 'EOF' > "${TARGET_HOME}/.config/niri/outputs.kdl"
// Machine-specific manual outputs override (opcional).
// Las pantallas gestionadas por la interfaz de Clavis residen en clavis/outputs.kdl.
EOF
      chown "${TARGET_USER}:${TARGET_USER}" "${TARGET_HOME}/.config/niri/outputs.kdl"
    fi
  fi

  if [[ -f "${TARGET_HOME}/.config/niri/config.kdl" ]] && ! grep -q 'clavis/outputs.kdl' "${TARGET_HOME}/.config/niri/config.kdl"; then
    log_change "[CAMBIO] Añadiendo include 'clavis/outputs.kdl' a config.kdl para '${TARGET_USER}'..."
    CHANGES=$((CHANGES + 1))
    if [[ "$DRY_RUN" == false ]]; then
      printf '\ninclude "clavis/outputs.kdl";\n' >> "${TARGET_HOME}/.config/niri/config.kdl"
      chown "${TARGET_USER}:${TARGET_USER}" "${TARGET_HOME}/.config/niri/config.kdl"
    fi
  fi

  # config.kdl incluye clavis/outputs.kdl de forma no opcional; si el usuario
  # aún no lo tiene (primera convergencia), niri validate falla. Se crea vacío
  # y converge-workstation.sh lo poblará con la salida activa.
  if [[ "$DRY_RUN" == false && -f "${TARGET_HOME}/.config/niri/config.kdl" ]] \
     && grep -q 'clavis/outputs.kdl' "${TARGET_HOME}/.config/niri/config.kdl" \
     && [[ ! -f "${TARGET_HOME}/.config/niri/clavis/outputs.kdl" ]]; then
    log_change "[CAMBIO] Creando clavis/outputs.kdl para '${TARGET_USER}'..."
    CHANGES=$((CHANGES + 1))
    mkdir -p "${TARGET_HOME}/.config/niri/clavis"
    printf '// Managed by Clavis.\n' > "${TARGET_HOME}/.config/niri/clavis/outputs.kdl"
    chown -R "${TARGET_USER}:${TARGET_USER}" "${TARGET_HOME}/.config/niri/clavis"
  fi

  # Ejecutar postinstall de Clavis tras asegurar clavis/outputs.kdl (solo cuando Chezmoi aplicó cambios)
  if [[ "$DRY_RUN" == false && "$chezmoi_applied" == true && -x "${TARGET_HOME}/.local/bin/niri-dotfiles-postinstall" ]]; then
    sudo -u "$TARGET_USER" -H "${TARGET_HOME}/.local/bin/niri-dotfiles-postinstall" || true
  fi

  # Validar config.kdl con niri si está instalado
  if [[ "$DRY_RUN" == false && -x /usr/local/bin/niri && -f "${TARGET_HOME}/.config/niri/config.kdl" ]]; then
    if sudo -u "$TARGET_USER" -H /usr/local/bin/niri validate -c "${TARGET_HOME}/.config/niri/config.kdl" >/dev/null 2>&1; then
      log_ok "[✓] niri validate: config.kdl de '${TARGET_USER}' válido."
    else
      log_warn "niri validate reportó advertencias/errores en ${TARGET_HOME}/.config/niri/config.kdl (revisar tras login)."
    fi
  fi

  # Aplicar gsettings solo si difieren (idempotente)
  if [[ "$DRY_RUN" == false ]]; then
    gs_cmd=()
    if [[ -S "/run/user/${TARGET_UID}/bus" ]]; then
      gs_cmd=(sudo -u "$TARGET_USER" -H env DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/${TARGET_UID}/bus" gsettings)
    elif command -v dbus-run-session >/dev/null 2>&1; then
      gs_cmd=(sudo -u "$TARGET_USER" -H dbus-run-session gsettings)
    fi
    if [[ ${#gs_cmd[@]} -gt 0 ]]; then
      declare -A DESIRED_GS=(
        [color-scheme]="'prefer-light'"
        [gtk-theme]="'MacTahoe-Dark'"
        [icon-theme]="'MacTahoe-dark'"
        [cursor-theme]="'MacTahoe-dark'"
      )
      gs_changed=false
      for k in color-scheme gtk-theme icon-theme cursor-theme; do
        cur_v="$("${gs_cmd[@]}" get org.gnome.desktop.interface "$k" 2>/dev/null || echo "")"
        if [[ "$cur_v" != "${DESIRED_GS[$k]}" ]]; then
          "${gs_cmd[@]}" set org.gnome.desktop.interface "$k" "${DESIRED_GS[$k]}" 2>/dev/null || true
          gs_changed=true
        fi
      done
      if [[ "$gs_changed" == true ]]; then
        log_change "[CAMBIO] Aplicados gsettings MacTahoe para '${TARGET_USER}'."
        CHANGES=$((CHANGES + 1))
      fi
    fi

    # Habilitar servicios de sesión Clavis (clavis-shell y clavis-clipboard) si existen
    if [[ -S "/run/user/${TARGET_UID}/bus" ]]; then
      sudo -u "$TARGET_USER" -H env XDG_RUNTIME_DIR="/run/user/${TARGET_UID}" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/${TARGET_UID}/bus" \
        systemctl --user daemon-reload 2>/dev/null || true
      for cl_svc in clavis-shell.service clavis-clipboard.service; do
        if [[ -f "${TARGET_HOME}/.config/systemd/user/${cl_svc}" || -f "/usr/lib/systemd/user/${cl_svc}" ]]; then
          if ! sudo -u "$TARGET_USER" -H env XDG_RUNTIME_DIR="/run/user/${TARGET_UID}" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/${TARGET_UID}/bus" \
               systemctl --user is-enabled --quiet "$cl_svc" 2>/dev/null; then
            log_change "[CAMBIO] Habilitando ${cl_svc} para '${TARGET_USER}'..."
            CHANGES=$((CHANGES + 1))
            sudo -u "$TARGET_USER" -H env XDG_RUNTIME_DIR="/run/user/${TARGET_UID}" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/${TARGET_UID}/bus" \
              systemctl --user enable "$cl_svc" 2>/dev/null || true
          fi
        fi
      done
    fi
  fi
fi

# ==============================================================================
# 7. Actualizador Niri/Clavis, SDDM y definiciones forkhub de Clavis
# ==============================================================================
install_sys_file "/usr/local/bin/update-niri-desktop.sh" "0755" "root:root"
install_sys_file "/etc/systemd/system/niri-update.service" "0644" "root:root"
install_sys_file "/etc/systemd/system/niri-update.timer" "0644" "root:root"

for fk_name in niri-edge.conf key-cli.conf quickshell.conf clavis-fish-theme.conf my_zsh_prompt.conf; do
  install_sys_file "/etc/forkhub/repos.d/${fk_name}" "0664" "root:wheel"
done

if [[ "$DRY_RUN" == false ]]; then
  if ! systemctl is-enabled --quiet niri-update.timer 2>/dev/null; then
    log_change "[CAMBIO] Habilitando niri-update.timer..."
    CHANGES=$((CHANGES + 1))
    systemctl daemon-reload
    systemctl enable --now niri-update.timer 2>/dev/null || systemctl enable niri-update.timer 2>/dev/null || true
  else
    log_ok "[✓] ya niri-update.timer está habilitado."
  fi

  if ! pacman -Qq sddm >/dev/null 2>&1; then
    log_change "[CAMBIO] Instalando sddm (Display Manager obligatorio)..."
    CHANGES=$((CHANGES + 1))
    pacman -S --needed --noconfirm sddm
  fi
  if ! systemctl is-enabled --quiet sddm.service 2>/dev/null; then
    log_change "[CAMBIO] Habilitando sddm.service..."
    CHANGES=$((CHANGES + 1))
    systemctl disable greetd.service 2>/dev/null || true
    systemctl enable --force sddm.service
  fi
fi

if [[ "$EMBEDDED" == false ]]; then
  echo ""
  echo "=========================================================================="
  if [[ "$DRY_RUN" == true ]]; then
    echo "Cambios previstos para Clavis ('${TARGET_USER}'): ${CHANGES}"
    log_ok "[✓] Simulación de perfil Clavis ('${TARGET_USER}') completada sin errores."
  else
    echo "Cambios aplicados para Clavis ('${TARGET_USER}'): ${CHANGES}"
    log_ok "[✓] Clavis Shell + Niri listo para trabajar en el usuario '${TARGET_USER}'."
  fi
  echo "=========================================================================="
fi
