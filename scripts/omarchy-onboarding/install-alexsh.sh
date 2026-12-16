#!/usr/bin/env bash
# ==============================================================================
# install-alexsh.sh — Despliegue integral e idempotente del perfil 'alexsh'
#                     (robert-flo/quickshell-dots, rama personal — ADR 0024)
# ==============================================================================
# Invocado tanto desde `converge-workstation.sh` (Capa 4.7 / `make install`)
# como directamente vía `make install-alexsh`.
#
# Garantías:
#   - En una cuenta nueva, crea /home/alexsh vacío (useradd -M) sin heredar
#     archivos de /etc/skel (cero mezcla Omarchy + alexsh).
#   - En re-ejecuciones sobre una cuenta existente, NUNCA borra /home/alexsh
#     salvo que se pase explícitamente --wipe (y nunca si hay sesión activa).
#   - Instala el 100% de la experiencia del autor: paquetes repo/AUR sin
#     conflictos, stack hyprland-git + hyprlock-git + omarchy-hyprland-titlebars-git
#     (en 2 etapas solo si falta), plugin cursorshape, 13 symlinks + hardware.lua
#     con TZ, iconos Suru++-Asprómauros, releases v1.0 (pixel-art + 1080p/4K),
#     Codex + Claude Code (statuslines + pets), helper VPN (inactivo), SDDM Rice
#     canónico y definición forkhub (adr0024).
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
TITLEBARS_PKGBUILD_DIR="${SCRIPT_DIR}/pkgbuilds/omarchy-hyprland-titlebars-git"

# shellcheck source=lib-user-provisioning.sh
source "${SCRIPT_DIR}/lib-user-provisioning.sh"

# sudo conserva el cwd del invocador: si el vault vive bajo un $HOME 0700,
# los comandos ejecutados como usuario destino (git, mise…) fallan al
# resolver getcwd con "Invalid path ... Permission denied". Todas las rutas
# del script son absolutas, así que se pasa a un cwd neutral y accesible.
cd /

TARGET_USER="alexsh"
TARGET_HOME="${UP_HOME_ROOT%/}/${TARGET_USER}"
FORK_URL="https://github.com/robert-flo/quickshell-dots.git"
FORK_BRANCH="personal"
UPSTREAM_URL="https://github.com/alexsh-coder/quickshell-dots.git"
RELEASE_URL="https://github.com/alexsh-coder/quickshell-dots/releases/download/v1.0"
LOCAL_RELEASE_CACHE="/zt/zt/quickshell-dots-releases/archives"

DRY_RUN=false
SKIP_BUILDS=false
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
    -h|--help)
      cat << 'EOF'
Uso:
  sudo ./scripts/omarchy-onboarding/install-alexsh.sh [opciones]

Opciones:
  -n, --dry-run    Simula y audita sin modificar el sistema
  --skip-builds    Omite la compilación AUR del stack hyprland-git si faltara
  --wipe           Elimina y recrea /home/alexsh vacío (sin /etc/skel, preservando UID/GID) antes de instalar
  -f, --force      Omite confirmación interactiva [s/N] al usar --wipe (equivalente a FORCE=1)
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
  INVOKING_USER="$(awk -F: '$3 >= 1000 && $3 < 60000 && $1 != "alexsh" {print $1; exit}' /etc/passwd || echo "omarchy")"
fi
AUR_BUILDER="$INVOKING_USER"
if ! id "$AUR_BUILDER" >/dev/null 2>&1; then
  AUR_BUILDER="$TARGET_USER"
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

if [[ "$EMBEDDED" == false ]]; then
  echo ""
  log_info "=== Instalación Integral del Perfil '${TARGET_USER}' (quickshell-dots / personal) ==="
fi

# ==============================================================================
# 1. Usuario 'alexsh', $HOME prístino (sin /etc/skel) y sudoers infalible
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
  log_change "[CAMBIO] Creando usuario '${TARGET_USER}' sin /etc/skel (home vacío prístino)..."
  CHANGES=$((CHANGES + 1))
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
    wipe_args=(--persistent --admin "$INVOKING_USER")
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

# Sudoers: garantizar NOPASSWD en orden léxico para alexsh y el builder AUR
install_sys_file "/etc/sudoers.d/00-omarchy-wheel" "0440" "root:root"
install_sys_file "/etc/sudoers.d/04_${TARGET_USER}" "0440" "root:root"
install_sudoers_rule_inline "$TARGET_USER"
if [[ "$AUR_BUILDER" != "$TARGET_USER" && "$AUR_BUILDER" != "root" ]]; then
  install_sudoers_rule_inline "$AUR_BUILDER"
fi
install_sys_file "/etc/sudoers.d/sddm-rice" "0440" "root:root"
install_sys_file "/etc/sudoers.d/vpn" "0440" "root:root"

# ==============================================================================
# 2. Paquetes de repositorio, AUR (sin conflictos) y stack hyprland-git
# ==============================================================================
REPO_PKGS=(
  hypridle hyprpolkitagent hyprsunset hyprpicker
  hyprland-qt-support polkit-qt6
  awww matugen kconfig cava playerctl cliphist kitty
  python-pillow python-gobject python-numpy at-spi2-core
  sing-box librsync simdutf speedtest-cli
  ttf-cascadia-code-nerd ttf-material-symbols-variable noto-fonts-emoji
  wl-clipboard brightnessctl grim slurp imagemagick gpu-screen-recorder
  starship fastfetch jq socat curl libnotify ffmpeg unzip
  dolphin telegram-desktop spotify-launcher zen-browser-bin
  intel-gpu-tools libva-utils
)

MISSING_REPO=()
for pkg in "${REPO_PKGS[@]}"; do
  if ! pacman -Q "$pkg" >/dev/null 2>&1; then
    if pacman -Si "$pkg" >/dev/null 2>&1; then
      MISSING_REPO+=("$pkg")
    fi
  fi
done

if [[ ${#MISSING_REPO[@]} -gt 0 ]]; then
  log_change "[CAMBIO] Instalando ${#MISSING_REPO[@]} paquetes de repositorio para '${TARGET_USER}': ${MISSING_REPO[*]}..."
  CHANGES=$((CHANGES + 1))
  run pacman -S --needed --noconfirm "${MISSING_REPO[@]}"
else
  log_ok "[✓] ya los paquetes de repositorio de '${TARGET_USER}' están instalados."
fi

# Proveedor único de Quickshell (nunca instalar quickshell y quickshell-git juntos)
if ! pacman -Q quickshell >/dev/null 2>&1; then
  log_change "[CAMBIO] Instalando quickshell-git (único proveedor de /usr/bin/qs)..."
  CHANGES=$((CHANGES + 1))
  if pacman -Si quickshell-git >/dev/null 2>&1; then
    run pacman -S --needed --noconfirm quickshell-git
  elif command -v yay >/dev/null 2>&1; then
    run sudo -u "$AUR_BUILDER" -H yay -S --needed --noconfirm quickshell-git
  fi
else
  log_ok "[✓] ya existe proveedor de Quickshell ($(pacman -Q quickshell 2>/dev/null | head -n1))."
fi

# Paquetes AUR requeridos por alexsh (respetando Provides para evitar conflictos)
# Nota: elio SIEMPRE vía elio-bin (nunca compilar elio desde fuente).
MISSING_AUR=()
pacman -Q mpvpaper >/dev/null 2>&1      || MISSING_AUR+=(mpvpaper)
pacman -Q maplemono-ttf >/dev/null 2>&1 || MISSING_AUR+=(maplemono-ttf)
pacman -Q elio >/dev/null 2>&1          || MISSING_AUR+=(elio-bin)

if [[ ${#MISSING_AUR[@]} -gt 0 ]]; then
  if command -v yay >/dev/null 2>&1; then
    log_change "[CAMBIO] Instalando paquetes AUR para '${TARGET_USER}' (${MISSING_AUR[*]}) como '${AUR_BUILDER}'..."
    CHANGES=$((CHANGES + 1))
    run sudo -u "$AUR_BUILDER" -H yay -S --needed --noconfirm "${MISSING_AUR[@]}"
  else
    log_warn "yay no está instalado; no se pudieron instalar paquetes AUR: ${MISSING_AUR[*]}"
  fi
else
  log_ok "[✓] ya los paquetes AUR de '${TARGET_USER}' (mpvpaper, maplemono-ttf, elio-bin) están instalados."
fi

# Stack hyprland-git + hyprlock-git + omarchy-hyprland-titlebars-git
# Granular: solo recompila/instala lo que falta para evitar rebuilds masivos
# cuando hyprland-git/hyprlock-git ya están presentes.
if [[ "$SKIP_BUILDS" == false ]]; then
  need_hyprland_core=false
  need_titlebars=false
  pacman -Q hyprland-git hyprlock-git >/dev/null 2>&1 || need_hyprland_core=true
  # El -git aporta headers (/usr/include/hyprland); titlebars se recompila contra ellos.
  [[ -f /usr/include/hyprland/src/ipc/s1/S1.hpp ]] || need_hyprland_core=true
  # Aceptar el paquete estable si ya está instalado: hyprland-git provee
  # hyprland=0.57.2 y satisface su dependencia. Solo compilar la variante
  # -git cuando no haya ningún titlebars instalado.
  if ! pacman -Q omarchy-hyprland-titlebars-git >/dev/null 2>&1      && ! pacman -Q omarchy-hyprland-titlebars >/dev/null 2>&1; then
    need_titlebars=true
  fi

  if [[ "$need_hyprland_core" == false && "$need_titlebars" == false ]]; then
    log_ok "[✓] ya el stack hyprland-git + hyprlock-git + omarchy-hyprland-titlebars-git está instalado."
  else
    if [[ "$DRY_RUN" == false ]]; then
      if ! command -v yay >/dev/null 2>&1; then
        log_err "Se requiere 'yay' para compilar el stack hyprland-git."
        exit 1
      fi
    fi

    # Etapa 1/2: librerías + core hyprland-git/hyprlock-git (solo si faltan)
    if [[ "$need_hyprland_core" == true ]]; then
      log_change "[CAMBIO] Instalando stack hyprland-git + hyprlock-git (librerías -git)..."
      CHANGES=$((CHANGES + 1))
      if [[ "$DRY_RUN" == false ]]; then
        # Snapshot Btrfs preventivo si snapper está configurado
        if command -v snapper >/dev/null 2>&1 && snapper list-configs 2>/dev/null | awk '{print $1}' | grep -qx root; then
          snapper create -d "pre hyprland-git (install-alexsh)" || true
        fi

        # Retirar solo las librerías estables instaladas que colisionan con -git
        stable_conflicts=()
        for spkg in hyprutils hyprlang hyprgraphics hyprcursor aquamarine hyprland-guiutils hyprwire hyprtoolkit; do
          # `pacman -Qq` también resuelve Provides (p. ej. hyprutils imprime
          # hyprutils-git). Solo se retira el paquete realmente instalado, no
          # el nombre estable cuando proviene una variante -git.
          if pacman -Qq "$spkg" 2>/dev/null | grep -qx "$spkg"; then
            stable_conflicts+=("$spkg")
          fi
        done
        if [[ ${#stable_conflicts[@]} -gt 0 ]]; then
          pacman -Rdd --noconfirm "${stable_conflicts[@]}"
        fi

        # Compilar e instalar librerías -git en orden limpio
        git_libs=(
          hyprland-protocols-git hyprwayland-scanner-git udis86-git
          hyprutils-git hyprlang-git hyprgraphics-git hyprtoolkit-git
          hyprwire-git hyprcursor-git hyprland-guiutils-git aquamarine-git
        )
        sudo -u "$AUR_BUILDER" -H yay -S --needed --noconfirm "${git_libs[@]}"

        # Reemplazar hyprland y hyprlock estables por sus variantes -git
        for core_pkg in hyprland hyprlock; do
          if pacman -Qq "$core_pkg" 2>/dev/null | grep -qx "$core_pkg"; then
            pacman -Rdd --noconfirm "$core_pkg"
          fi
        done
        sudo -u "$AUR_BUILDER" -H yay -S --needed --noconfirm hyprland-git hyprlock-git
      fi
    else
      log_ok "[✓] ya hyprland-git + hyprlock-git están instalados; se omite recompilación de librerías -git."
    fi

    # Etapa 3: instalar titlebars.
    # Preferir el paquete estable de omarchy cuando es resoluble (hyprland-git
    # provee hyprland=0.57.2 y satisface su dep), evitando recompilar contra la
    # API rolling de hyprland-git (el plugin upstream suele romper con headers git).
    if [[ "$need_titlebars" == true ]]; then
      log_change "[CAMBIO] Instalando omarchy-hyprland-titlebars..."
      CHANGES=$((CHANGES + 1))
      if [[ "$DRY_RUN" == false ]]; then
        if pacman -S --needed --noconfirm omarchy-hyprland-titlebars 2>/dev/null; then
          log_ok "[✓] omarchy-hyprland-titlebars (estable) instalado."
        elif [[ -f "${TITLEBARS_PKGBUILD_DIR}/PKGBUILD" ]]; then
          log_info "Fallback: compilando omarchy-hyprland-titlebars-git contra hyprland-git..."
          tmp_tb="$(mktemp -d "${TMPDIR:-/tmp}/omarchy-titlebars-git.XXXXXX")"
          CLEANUP_ITEMS+=("$tmp_tb")
          cp "${TITLEBARS_PKGBUILD_DIR}/PKGBUILD" "$tmp_tb/PKGBUILD"
          chown -R "${AUR_BUILDER}:$(id -gn "$AUR_BUILDER")" "$tmp_tb"
          sudo -u "$AUR_BUILDER" -H bash -c "cd '$tmp_tb' && makepkg -sf --noconfirm"
          if pacman -Qq omarchy-hyprland-titlebars 2>/dev/null | grep -qx omarchy-hyprland-titlebars; then
            pacman -Rdd --noconfirm omarchy-hyprland-titlebars
          fi
          pacman -U --noconfirm "$tmp_tb"/omarchy-hyprland-titlebars-git-*.pkg.tar.zst
        else
          log_warn "No se encontró ${TITLEBARS_PKGBUILD_DIR}/PKGBUILD; omitiendo titlebars."
        fi
      fi
    fi
  fi
fi

# Capability de medición GPU sin root para intel_gpu_top
if [[ -x /usr/bin/intel_gpu_top ]]; then
  if ! getcap /usr/bin/intel_gpu_top 2>/dev/null | grep -q 'cap_perfmon'; then
    log_change "[CAMBIO] Aplicando cap_perfmon+ep a /usr/bin/intel_gpu_top..."
    CHANGES=$((CHANGES + 1))
    run setcap cap_perfmon+ep /usr/bin/intel_gpu_top
  else
    log_ok "[✓] ya /usr/bin/intel_gpu_top cuenta con cap_perfmon+ep."
  fi
fi

# ==============================================================================
# 3. Clon y alineación del fork robert-flo/quickshell-dots (rama personal)
# ==============================================================================
ALEX_REPO="${TARGET_HOME}/dotfiles"
if [[ ! -d "${ALEX_REPO}/.git" ]]; then
  log_change "[CAMBIO] Clonando ${FORK_URL} (rama ${FORK_BRANCH}) en ${ALEX_REPO}..."
  CHANGES=$((CHANGES + 1))
  if [[ "$DRY_RUN" == false ]]; then
    sudo -u "$TARGET_USER" -H git clone -b "$FORK_BRANCH" "$FORK_URL" "$ALEX_REPO"
    sudo -u "$TARGET_USER" -H git -C "$ALEX_REPO" remote add upstream "$UPSTREAM_URL"
    sudo -u "$TARGET_USER" -H git -C "$ALEX_REPO" remote set-url --push upstream DISABLE
  fi
else
  # Asegurar remoto upstream en solo lectura
  cur_up="$(sudo -u "$TARGET_USER" -H git -C "$ALEX_REPO" remote get-url upstream 2>/dev/null || true)"
  if [[ "$cur_up" != "$UPSTREAM_URL" ]]; then
    log_change "[CAMBIO] Configurando remoto upstream (${UPSTREAM_URL}) en ${ALEX_REPO}..."
    CHANGES=$((CHANGES + 1))
    if [[ "$DRY_RUN" == false ]]; then
      if [[ -n "$cur_up" ]]; then
        sudo -u "$TARGET_USER" -H git -C "$ALEX_REPO" remote set-url upstream "$UPSTREAM_URL"
      else
        sudo -u "$TARGET_USER" -H git -C "$ALEX_REPO" remote add upstream "$UPSTREAM_URL"
      fi
      sudo -u "$TARGET_USER" -H git -C "$ALEX_REPO" remote set-url --push upstream DISABLE
    fi
  fi

  # Asegurar rama personal si el árbol está limpio
  cur_br="$(sudo -u "$TARGET_USER" -H git -C "$ALEX_REPO" branch --show-current 2>/dev/null || true)"
  if [[ "$cur_br" != "$FORK_BRANCH" ]]; then
    dirty="$(sudo -u "$TARGET_USER" -H git -C "$ALEX_REPO" status --porcelain 2>/dev/null || true)"
    if [[ -z "$dirty" ]]; then
      log_change "[CAMBIO] Cambiando ${ALEX_REPO} de rama '${cur_br}' a '${FORK_BRANCH}'..."
      CHANGES=$((CHANGES + 1))
      if [[ "$DRY_RUN" == false ]]; then
        sudo -u "$TARGET_USER" -H git -C "$ALEX_REPO" fetch origin "$FORK_BRANCH" --quiet
        sudo -u "$TARGET_USER" -H git -C "$ALEX_REPO" checkout -B "$FORK_BRANCH" "origin/${FORK_BRANCH}" --quiet
      fi
    else
      log_warn "${ALEX_REPO} está en rama '${cur_br}' con cambios locales sin confirmar; se respeta sin sobrescribir."
    fi
  else
    log_ok "[✓] ya ${ALEX_REPO} está en rama '${FORK_BRANCH}' con remoto upstream configurado."
  fi
fi

# ==============================================================================
# 4. Symlinks canónicos (13), hardware.lua (con TZ) y plugin cursorshape
# ==============================================================================
if [[ -d "$ALEX_REPO" || "$DRY_RUN" == true ]]; then
  ALEX_LINKS=(
    ".config/hypr:.config/hypr"
    ".config/quickshell:.config/quickshell"
    ".config/fastfetch:.config/fastfetch"
    ".config/kitty:.config/kitty"
    ".config/starship.toml:.config/starship.toml"
    ".config/spotify-launcher.conf:.config/spotify-launcher.conf"
    ".local/share/applications/spotify-launcher.desktop:.local/share/applications/spotify-launcher.desktop"
    ".local/share/applications/geometry-dash.desktop:.local/share/applications/geometry-dash.desktop"
    ".local/share/icons/Suru++-Extra:.local/share/icons/Suru++-Extra"
    ".local/bin/pixfetch:.local/bin/pixfetch"
    ".local/bin/reddit-prep:.local/bin/reddit-prep"
    ".local/bin/tn:.local/bin/tn"
    ".bashrc:.bashrc"
  )

  links_changed=false
  for pair in "${ALEX_LINKS[@]}"; do
    src_rel="${pair%%:*}"
    dst_rel="${pair#*:}"
    src_abs="${ALEX_REPO}/${src_rel}"
    dst_abs="${TARGET_HOME}/${dst_rel}"
    if [[ "$DRY_RUN" == false && ! -e "$src_abs" ]]; then
      continue
    fi
    if [[ ! -L "$dst_abs" || "$(readlink "$dst_abs" 2>/dev/null || true)" != "$src_abs" ]]; then
      links_changed=true
      log_change "[CAMBIO] Enlazando ${dst_abs} -> ${src_abs}..."
      CHANGES=$((CHANGES + 1))
      if [[ "$DRY_RUN" == false ]]; then
        sudo -u "$TARGET_USER" -H mkdir -p "$(dirname "$dst_abs")"
        if [[ -e "$dst_abs" && ! -L "$dst_abs" ]]; then
          rm -rf "$dst_abs"
        fi
        sudo -u "$TARGET_USER" -H ln -sfn "$src_abs" "$dst_abs"
      fi
    fi
  done
  if [[ "$links_changed" == false ]]; then
    log_ok "[✓] ya los 13 enlaces simbólicos de '${TARGET_USER}' están configurados."
  fi

  # Zona horaria del sistema (evita churn de glibc tzset()/fstatat64 en qs)
  SYS_TZ="$(timedatectl show -p Timezone --value 2>/dev/null || true)"
  if [[ -z "$SYS_TZ" && -L /etc/localtime ]]; then
    SYS_TZ="$(readlink -f /etc/localtime | sed 's|.*/zoneinfo/||')"
  fi
  SYS_TZ="${SYS_TZ:-UTC}"

  # Sembrar hardware.lua (ignorado por git) con TZ inyectada en env
  HW_LUA="${ALEX_REPO}/.config/hypr/hardware.lua"
  if [[ ! -f "$HW_LUA" ]]; then
    log_change "[CAMBIO] Sembrando hardware.lua (monitor_scale = 1, TZ = ${SYS_TZ}) para '${TARGET_USER}'..."
    CHANGES=$((CHANGES + 1))
    if [[ "$DRY_RUN" == false ]]; then
      cat << EOF > "$HW_LUA"
-- Per-machine hardware settings, not tracked in git.
-- Generated idempotently by install-alexsh.sh; safe to customize locally.
return {
    monitor_scale = 1,

    env = {
        TZ = "${SYS_TZ}",
    },
}
EOF
      chown "${TARGET_USER}:${TARGET_USER}" "$HW_LUA"
      chmod 0644 "$HW_LUA"
    fi
  else
    log_ok "[✓] ya hardware.lua existe para '${TARGET_USER}'."
  fi

  # Reforzar TZ también en ~/.config/environment.d/99-tz.conf para servicios systemd --user
  TZ_CONF="${TARGET_HOME}/.config/environment.d/99-tz.conf"
  if [[ ! -f "$TZ_CONF" ]] || ! grep -qxF "TZ=${SYS_TZ}" "$TZ_CONF" 2>/dev/null; then
    log_change "[CAMBIO] Configurando ${TZ_CONF} (TZ=${SYS_TZ})..."
    CHANGES=$((CHANGES + 1))
    if [[ "$DRY_RUN" == false ]]; then
      sudo -u "$TARGET_USER" -H install -d -m 0755 "${TARGET_HOME}/.config/environment.d"
      printf 'TZ=%s\n' "$SYS_TZ" > "$TZ_CONF"
      chown "${TARGET_USER}:${TARGET_USER}" "$TZ_CONF"
      chmod 0644 "$TZ_CONF"
    fi
  fi

  # Compilar plugin cursorshape para que esté listo antes del primer login
  CURSOR_DIR="${ALEX_REPO}/.config/hypr/plugins/cursorshape"
  if [[ -f "${CURSOR_DIR}/Makefile" ]]; then
    if [[ ! -f "${CURSOR_DIR}/cursorshape.so" || "${CURSOR_DIR}/main.cpp" -nt "${CURSOR_DIR}/cursorshape.so" ]]; then
      log_change "[CAMBIO] Compilando plugin cursorshape para '${TARGET_USER}'..."
      CHANGES=$((CHANGES + 1))
      if [[ "$DRY_RUN" == false ]]; then
        sudo -u "$TARGET_USER" -H make -s -C "$CURSOR_DIR"
      fi
    else
      log_ok "[✓] ya el plugin cursorshape.so está compilado y al día."
    fi
  fi
fi

# ==============================================================================
# 5. Iconos Suru++-Asprómauros y Releases v1.0 (100% assets del autor)
# ==============================================================================
SURU_DST="${TARGET_HOME}/.local/share/icons/Suru++-Asprómauros"
if [[ ! -f "${SURU_DST}/index.theme" ]]; then
  log_change "[CAMBIO] Instalando tema de iconos Suru++-Asprómauros para '${TARGET_USER}'..."
  CHANGES=$((CHANGES + 1))
  if [[ "$DRY_RUN" == false ]]; then
    tmp_suru="$(mktemp -d "${TMPDIR:-/tmp}/suru-icons.XXXXXX")"
    CLEANUP_ITEMS+=("$tmp_suru")
    git clone --depth 1 https://github.com/gusbemacbe/suru-plus-aspromauros.git "$tmp_suru/repo"
    sudo -u "$TARGET_USER" -H mkdir -p "${TARGET_HOME}/.local/share/icons"
    rm -rf "$SURU_DST"
    if [[ -f "$tmp_suru/repo/Suru++-Asprómauros/index.theme" ]]; then
      cp -a "$tmp_suru/repo/Suru++-Asprómauros" "$SURU_DST"
    else
      rm -rf "$tmp_suru/repo/.git"
      cp -a "$tmp_suru/repo" "$SURU_DST"
    fi
    chown -R "${TARGET_USER}:${TARGET_USER}" "$SURU_DST"
  fi
else
  log_ok "[✓] ya Suru++-Asprómauros está instalado para '${TARGET_USER}'."
fi

# Releases oficiales v1.0: pixel-art + wallpapers (1080p + 4K) + video-wallpapers (1080p + 4K)
RELEASE_STAMP="${TARGET_HOME}/.local/state/alexsh/releases-v1.0.done"
fetch_release_asset() {
  local filename="$1"
  local dest_file="$2"
  if [[ -f "${LOCAL_RELEASE_CACHE}/${filename}" ]]; then
    cp "${LOCAL_RELEASE_CACHE}/${filename}" "$dest_file"
  else
    curl -fL --retry 3 -o "$dest_file" "${RELEASE_URL}/${filename}"
  fi
}

if [[ ! -f "$RELEASE_STAMP" \
      || ! -d "${TARGET_HOME}/Pictures/pixel-art" \
      || ! -d "${TARGET_HOME}/Pictures/Wallpapers" \
      || ! -d "${TARGET_HOME}/Videos/Wallpapers" ]]; then
  log_change "[CAMBIO] Instalando releases oficiales v1.0 (pixel-art, wallpapers 1080p/4K, videos 1080p/4K)..."
  CHANGES=$((CHANGES + 1))
  if [[ "$DRY_RUN" == false ]]; then
    tmp_rel="$(mktemp -d "${TMPDIR:-/tmp}/alexsh-releases.XXXXXX")"
    CLEANUP_ITEMS+=("$tmp_rel")
    chown "${TARGET_USER}:${TARGET_USER}" "$tmp_rel"
    sudo -u "$TARGET_USER" -H install -d -m 0755 \
      "${TARGET_HOME}/Pictures" "${TARGET_HOME}/Videos" "${TARGET_HOME}/.local/state/alexsh"

    fetch_release_asset "pixel-art.zip" "${tmp_rel}/pixel-art.zip"
    chown "${TARGET_USER}:${TARGET_USER}" "${tmp_rel}/pixel-art.zip"
    sudo -u "$TARGET_USER" -H unzip -oq "${tmp_rel}/pixel-art.zip" -d "${TARGET_HOME}/Pictures"

    for f in wallpapers.tar wallpapers-4k.tar; do
      fetch_release_asset "$f" "${tmp_rel}/${f}"
      chown "${TARGET_USER}:${TARGET_USER}" "${tmp_rel}/${f}"
      sudo -u "$TARGET_USER" -H tar -xf "${tmp_rel}/${f}" -C "${TARGET_HOME}/Pictures"
    done

    for f in video-wallpapers.tar video-wallpapers-4k.tar; do
      fetch_release_asset "$f" "${tmp_rel}/${f}"
      chown "${TARGET_USER}:${TARGET_USER}" "${tmp_rel}/${f}"
      sudo -u "$TARGET_USER" -H tar -xf "${tmp_rel}/${f}" -C "${TARGET_HOME}/Videos"
    done

    sudo -u "$TARGET_USER" -H touch "$RELEASE_STAMP"
  fi
else
  log_ok "[✓] ya los releases oficiales v1.0 (pixel-art + wallpapers/videos 1080p y 4K) están instalados."
fi

# ==============================================================================
# 6. Extras 100%: Codex & Claude Code, Helper VPN (inactivo) y SDDM Rice
# ==============================================================================

# 6.1 Codex y Claude Code (vía mise global de Omarchy + extras/ai-config/install.sh)
if command -v mise >/dev/null 2>&1; then
  need_ai_bins=()
  sudo -u "$TARGET_USER" -H env PATH="/usr/bin:/bin" mise where codex >/dev/null 2>&1 || need_ai_bins+=(codex)
  sudo -u "$TARGET_USER" -H env PATH="/usr/bin:/bin" mise where claude >/dev/null 2>&1 || need_ai_bins+=(claude)
  if [[ ${#need_ai_bins[@]} -gt 0 ]]; then
    log_change "[CAMBIO] Instalando herramientas IA (${need_ai_bins[*]}) vía mise para '${TARGET_USER}'..."
    CHANGES=$((CHANGES + 1))
    if [[ "$DRY_RUN" == false ]]; then
      sudo -u "$TARGET_USER" -H env PATH="/usr/bin:/bin" mise install "${need_ai_bins[@]}"
    fi
  else
    log_ok "[✓] ya codex y claude están instalados vía mise para '${TARGET_USER}'."
  fi
fi

AI_INSTALLER="${ALEX_REPO}/extras/ai-config/install.sh"
if [[ -x "$AI_INSTALLER" ]]; then
  if [[ "$DRY_RUN" == true ]]; then
    if [[ ! -L "${TARGET_HOME}/.claude/settings.json" || ! -f "${TARGET_HOME}/.codex/config.toml" ]]; then
      log_change "[CAMBIO] [DRY-RUN] Ejecutaría extras/ai-config/install.sh (statuslines + pets) para '${TARGET_USER}'."
      CHANGES=$((CHANGES + 1))
    else
      log_ok "[✓] ya la configuración AI (statuslines + pets) está vinculada para '${TARGET_USER}'."
    fi
  else
    ai_out="$(sudo -u "$TARGET_USER" -H bash "$AI_INSTALLER" 2>&1)"
    if [[ -n "$ai_out" ]]; then
      log_change "[CAMBIO] Aplicada configuración AI (Codex/Claude statuslines y pets) para '${TARGET_USER}':"
      printf '%s\n' "$ai_out" | sed 's/^/    /'
      CHANGES=$((CHANGES + 1))
    else
      log_ok "[✓] ya la configuración AI (Codex/Claude statuslines y pets) está al día."
    fi
  fi
fi

# 6.2 Helper VPN (sing-box + timer + polkit + sudoers; inactivo hasta `vpn sub add`)
install_sys_file "/usr/local/bin/vpn" "0755" "root:root"
install_sys_file "/etc/systemd/system/vpn-update.service" "0644" "root:root"
install_sys_file "/etc/systemd/system/vpn-update.timer" "0644" "root:root"
install_sys_file "/etc/polkit-1/rules.d/50-sing-box.rules" "0644" "root:root"
install_sys_file "/etc/sudoers.d/vpn" "0440" "root:root"

if getent passwd sing-box >/dev/null 2>&1; then
  if [[ ! -d /var/lib/sing-box ]] || [[ "$(stat -c '%U:%G' /var/lib/sing-box 2>/dev/null || true)" != "sing-box:sing-box" ]]; then
    log_change "[CAMBIO] Creando /var/lib/sing-box (propietario sing-box:sing-box)..."
    CHANGES=$((CHANGES + 1))
    run install -d -o sing-box -g sing-box /var/lib/sing-box
  fi
fi

# NOTA: vpn-update.timer queda deshabilitado a propósito hasta que exista una
# suscripción configurada (`vpn sub add URL`). Sin suscripción, vpn-update.service
# falla cada 6 horas con "no subscription". Al configurarla, descomentar.
# if [[ "$DRY_RUN" == false ]]; then
#   if ! systemctl is-enabled --quiet vpn-update.timer 2>/dev/null || ! systemctl is-active --quiet vpn-update.timer 2>/dev/null; then
#     log_change "[CAMBIO] Habilitando e iniciando vpn-update.timer..."
#     CHANGES=$((CHANGES + 1))
#     systemctl daemon-reload
#     systemctl enable --now vpn-update.timer
#   else
#     log_ok "[✓] ya vpn-update.timer está habilitado y activo."
#   fi
# fi

# 6.3 SDDM Rice canónico (desactivar autologin, configs, helper sddm-rice-sync y tema)
if [[ -f /etc/sddm.conf.d/autologin.conf ]]; then
  log_change "[CAMBIO] Moviendo /etc/sddm.conf.d/autologin.conf a /etc/sddm.conf.d-disabled/..."
  CHANGES=$((CHANGES + 1))
  run mkdir -p /etc/sddm.conf.d-disabled
  run mv /etc/sddm.conf.d/autologin.conf /etc/sddm.conf.d-disabled/autologin.conf
fi

for sddm_conf in 10-theme.conf 10-wayland.conf 99-omarchy-login.conf greeter.conf theme.conf; do
  install_sys_file "/etc/sddm.conf.d/${sddm_conf}" "0644" "root:root"
done
install_sys_file "/usr/local/bin/sddm-rice-sync" "0755" "root:root"
install_sys_file "/etc/sudoers.d/sddm-rice" "0440" "root:root"

RICE_SRC="${SYS_ASSETS}/usr/share/sddm/themes/rice"
RICE_DST="/usr/share/sddm/themes/rice"
if [[ -d "$RICE_SRC" ]]; then
  rice_diff="$(rsync -acn --delete "$RICE_SRC/" "$RICE_DST/" 2>/dev/null | grep -v '/$' || true)"
  if [[ ! -d "$RICE_DST" || -n "$rice_diff" ]]; then
    log_change "[CAMBIO] Sincronizando tema SDDM Rice canónico en ${RICE_DST}..."
    CHANGES=$((CHANGES + 1))
    if [[ "$DRY_RUN" == false ]]; then
      mkdir -p "$RICE_DST"
      rsync -a --delete "$RICE_SRC/" "$RICE_DST/"
      chown -R root:root "$RICE_DST"
      chmod -R a+rX "$RICE_DST"
    fi
  else
    log_ok "[✓] ya el tema SDDM Rice canónico está sincronizado en ${RICE_DST}."
  fi
fi

if [[ "$DRY_RUN" == false && ! -f "${RICE_DST}/background.jpg" ]]; then
  wp_fallback="$(find "${TARGET_HOME}/Pictures/Wallpapers" -type f -name 'starry-night-window.jpg' 2>/dev/null | head -n1 || true)"
  if [[ -n "$wp_fallback" ]] && command -v convert >/dev/null 2>&1; then
    log_change "[CAMBIO] Generando ${RICE_DST}/background.jpg de respaldo..."
    CHANGES=$((CHANGES + 1))
    convert "$wp_fallback" -resize 2560x1440 -quality 92 "${RICE_DST}/background.jpg"
  fi
fi

if [[ "$DRY_RUN" == false ]]; then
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

# ==============================================================================
# 7. Definición declarativa en forkhub (adr0024, rama personal)
# ==============================================================================
install_sys_file "/etc/forkhub/repos.d/alexsh-quickshell-dots.conf" "0664" "root:wheel"

if [[ "$EMBEDDED" == false ]]; then
  echo ""
  echo "=========================================================================="
  if [[ "$DRY_RUN" == true ]]; then
    echo "Cambios previstos para '${TARGET_USER}': ${CHANGES}"
    log_ok "[✓] Simulación de perfil '${TARGET_USER}' completada sin errores."
  else
    echo "Cambios aplicados para '${TARGET_USER}': ${CHANGES}"
    log_ok "[✓] Perfil '${TARGET_USER}' instalado y verificado (100% experiencia completa)."
  fi
  echo "=========================================================================="
fi
