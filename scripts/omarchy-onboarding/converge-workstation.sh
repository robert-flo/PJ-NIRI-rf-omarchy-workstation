#!/usr/bin/env bash
# ==============================================================================
# converge-workstation.sh — Convergencia Integral Idempotente por Capas (01 a 07)
# ==============================================================================
# Despliega y reconcilia de forma 100% idempotente todas las capas de la
# estación de trabajo (PJ-NIRI-rf-omarchy-workstation):
#   - Capa 01: Sudoers infalible, Fix Intel i915 (SAGV), /etc/skel, Usuarios
#              (niri, niri-test, nyxuri, nyxuri-upstream, omarchy-test,
#               guest, sandbox), SDDM tema Rice (fondo fijo, sin autologin).
#   - Capa 02: Almacenamiento compartido (/z, /zt, /z-drive), Wallpapers,
#              watchers de permisos y suite declarativa synchub + rclone.
#   - Capa 03: Paquetes [omarchy-personal] (ravn-*, herdr), Toolchain global
#              (C/C++, Rust, Go, Java, Node/pnpm, Ghostty, Yazi, Atuin, etc.),
#              tipografías, variables Android SDK y fork-docs.
#   - Capa 04: Compilación e instalación de niri-edge, key-cli, Clavis Shell
#              (Quickshell), MacTahoe, Nyxuri (Edge + Stable) y dotfiles.
#   - Capa 05: Suite Neovim Dual (/z/nvims: rvim, craftzdog:personal, nvim2k) y
#              wrappers globales XDG (/usr/local/bin/{nvim,rvim,cvim,2kvim}).
#   - Capa 07: CLI forkhub, definiciones en /etc/forkhub/repos.d y forkhub.timer.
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

DRY_RUN=false
SKIP_BUILDS=false
NON_INTERACTIVE=false
UNLOCK_SECRETS=false
ONLY_USER=""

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
    --unlock-secrets|--secrets)
      UNLOCK_SECRETS=true
      shift
      ;;
    --non-interactive|--batch|-y)
      NON_INTERACTIVE=true
      shift
      ;;
    --only-user)
      if [[ $# -lt 2 || -z "${2:-}" || "$2" == -* ]]; then
        echo "Error: --only-user requiere un nombre de usuario (ej. --only-user niri)." >&2
        exit 2
      fi
      ONLY_USER="$2"
      shift 2
      ;;
    -h|--help)
      cat << 'EOF'
Uso:
  sudo ./scripts/omarchy-onboarding/converge-workstation.sh [opciones]

Opciones:
  -n, --dry-run          Simula y audita las capas sin modificar el sistema
  --skip-builds          Omite la compilación pesada de niri-edge / quickshell (Clavis)
  --unlock-secrets       Fuerza el desbloqueo interactivo del paquete de secretos (age)
  --non-interactive, -y  Ejecución desatendida sin prompts (hereda credenciales del admin)
  --only-user <user>     Converge todas las capas (01-07) con paridad 100% pero creando y
                         aprovisionando un único perfil de escritorio (ej. --only-user niri)
  -h, --help             Muestra esta ayuda
EOF
      exit 0
      ;;
    *)
      echo "Opción desconocida: $1" >&2
      exit 2
      ;;
  esac
done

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

INVOKING_USER="${SUDO_USER:-${USER:-$(id -un)}}"
if [[ "$INVOKING_USER" == "root" ]]; then
  INVOKING_USER="$(awk -F: '$3 >= 1000 && $3 < 60000 {print $1; exit}' /etc/passwd || echo "rollo")"
fi
INVOKING_HOME="$(getent passwd "$INVOKING_USER" | cut -d: -f6)"

# Helper idempotente para instalar un archivo desde assets/system/<ruta>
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
    install -D -m "$mode" -o "${owner%:*}" -g "${owner#*:}" "$src" "$dst"
  fi
}

# ==============================================================================
# CAPA 01: Core del Sistema, Sudoers, Hardware i915, Usuarios y SDDM
# ==============================================================================
echo ""
log_info "=== [Capa 01] Core del Sistema: Sudoers, Intel i915, Usuarios y SDDM ==="

should_manage_user() {
  [[ -z "$ONLY_USER" || "$ONLY_USER" == "$1" ]]
}

# 1.1 Sudoers infalible (00-omarchy-wheel + 04_* + zz_04_* + sddm-rice + vpn + zz_04_<admin>)
install_sys_file "/etc/sudoers.d/00-omarchy-wheel" "0440" "root:root"
if [[ -n "$ONLY_USER" ]]; then
  install_sys_file "/etc/sudoers.d/04_${ONLY_USER}" "0440" "root:root"
  install_sys_file "/etc/sudoers.d/zz_04_${ONLY_USER}" "0440" "root:root"
  install_sys_file "/etc/sudoers.d/sddm-rice" "0440" "root:root"
  if [[ "$ONLY_USER" == "alexsh" ]]; then
    install_sys_file "/etc/sudoers.d/vpn" "0440" "root:root"
  fi
else
  for sf in "$SYS_ASSETS"/etc/sudoers.d/04_* "$SYS_ASSETS"/etc/sudoers.d/zz_04_alexsh "$SYS_ASSETS"/etc/sudoers.d/sddm-rice "$SYS_ASSETS"/etc/sudoers.d/vpn "$SYS_ASSETS"/etc/sudoers.d/99_guest-deny; do
    [[ -f "$sf" ]] || continue
    install_sys_file "/etc/sudoers.d/$(basename "$sf")" "0440" "root:root"
  done
fi

# Asegurar que el usuario administrador invocador tenga también zz_04_<user> para ganar a cualquier regla alfabética posterior
ZZ_SUDO="/etc/sudoers.d/zz_04_${INVOKING_USER}"
TMP_ZZ="$(mktemp "${TMPDIR:-/tmp}/zz_sudo.XXXXXX")"
trap 'rm -f "$TMP_ZZ"' EXIT
printf "%s\n" "${INVOKING_USER} ALL=(ALL) NOPASSWD: ALL" "Defaults:${INVOKING_USER} verifypw = any" > "$TMP_ZZ"
if [[ -r "$ZZ_SUDO" ]] && cmp -s "$TMP_ZZ" "$ZZ_SUDO"; then
  log_ok "[✓] ya $ZZ_SUDO está activo (NOPASSWD garantizado en orden léxico)."
else
  log_change "[CAMBIO] Instalando regla final $ZZ_SUDO para garantizar NOPASSWD inmediato..."
  CHANGES=$((CHANGES + 1))
  if [[ "$DRY_RUN" == true ]]; then
    run install -o root -g root -m 0440 "$TMP_ZZ" "$ZZ_SUDO"
  else
    visudo -cf "$TMP_ZZ" >/dev/null
    install -o root -g root -m 0440 "$TMP_ZZ" "$ZZ_SUDO"
  fi
fi

# 1.2 Desbloqueo y Aprovisionamiento de Secretos (age) en memoria segura
SECRETS_SCRIPT="${REPO_ROOT}/scripts/secrets/desbloquear-secretos.sh"
SECRETS_ARCHIVE="${REPO_ROOT}/scripts/secrets/secrets.tar.gz.age"
if [[ -f "$SECRETS_ARCHIVE" && -x "$SECRETS_SCRIPT" && "$DRY_RUN" == false ]]; then
  if [[ "$UNLOCK_SECRETS" == true || ! -f "/etc/rclone/rclone.conf" || ! -f "$INVOKING_HOME/.ssh/id_ed25519" ]]; then
    log_info "Desbloqueando paquete de secretos cifrados (${SECRETS_ARCHIVE})..."
    if ! bash "$SECRETS_SCRIPT" "$SECRETS_ARCHIVE"; then
      log_err "El desbloqueo de secretos (age) falló. Los secretos son indispensables para continuar."
      log_err "Verifica la passphrase e intenta de nuevo. Reintento manual:"
      log_err "  ${SECRETS_SCRIPT} ${SECRETS_ARCHIVE}"
      exit 1
    fi
  else
    log_ok "[✓] ya los secretos esenciales (/etc/rclone/rclone.conf y ~/.ssh) están presentes (usa --unlock-secrets para re-desbloquear)."
  fi
elif [[ "$DRY_RUN" == false && ( ! -f "/etc/rclone/rclone.conf" || ! -f "$INVOKING_HOME/.ssh/id_ed25519" ) ]]; then
  log_err "Faltan secretos esenciales (/etc/rclone/rclone.conf o ~/.ssh/id_ed25519) y no se encontró el paquete/ script de desbloqueo."
  log_err "Los secretos son indispensables. Restaura ${SECRETS_ARCHIVE} y ${SECRETS_SCRIPT} antes de continuar."
  exit 1
fi

# 1.2 Fix Intel i915 (FIFO Underrun / SAGV) y OCR global
install_sys_file "/etc/environment.d/10-ocr.conf" "0644" "root:root"
if lspci 2>/dev/null | grep -iE 'vga|3d|display' | grep -qi 'intel'; then
  if [[ -f /etc/modprobe.d/i915.conf ]] && cmp -s "$SYS_ASSETS/etc/modprobe.d/i915.conf" /etc/modprobe.d/i915.conf; then
    log_ok "[✓] ya /etc/modprobe.d/i915.conf (enable_sagv=0) está aplicado."
  else
    install_sys_file "/etc/modprobe.d/i915.conf" "0644" "root:root"
    log_change "[CAMBIO] Regenerando initramfs/UKI con mkinitcpio -P para aplicar i915.conf..."
    run mkinitcpio -P || true
  fi
fi

# 1.3 Plantilla /etc/skel y Creación de Usuarios de la Estación
while IFS= read -r -d '' skel_f; do
  rel="${skel_f#"$SYS_ASSETS"}"
  install_sys_file "$rel" "0644" "root:root"
done < <(find "$SYS_ASSETS/etc/skel" \( -type f -o -type l \) -print0 2>/dev/null)

if ! getent group adbusers >/dev/null 2>&1; then
  log_change "[CAMBIO] Creando grupo de sistema 'adbusers'..."
  CHANGES=$((CHANGES + 1))
  run groupadd -f adbusers
fi

if [[ -n "$ONLY_USER" ]]; then
  WORKSTATION_USERS=("$ONLY_USER")
  PASSWD_CHECK_USERS=("$ONLY_USER")
else
  WORKSTATION_USERS=("niri" "niri-classic" "niri-upstream" "niri-test" "nyxuri" "nyxuri-upstream" "omarchy-test" "hyde" "alexsh")
  PASSWD_CHECK_USERS=("${WORKSTATION_USERS[@]}" guest sandbox)
fi
REQ_GROUPS="wheel,audio,input,video,kvm,storage,render,adbusers"

# Selección interactiva y gestión de contraseñas de usuarios de la estación
ADMIN_HASH=""
if [[ $EUID -eq 0 ]]; then
  ADMIN_HASH="$(awk -F: -v u="$INVOKING_USER" '$1 == u {print $2}' /etc/shadow 2>/dev/null || true)"
fi

PASS_DESKTOP_HASH=""
PASS_VOLATILE_HASH=""
resp_pass=""

# Comprobar si existen cuentas no inicializadas o bloqueadas ('L' o sin contraseña)
NEED_PASSWD_SETUP=false
for chk_u in "${PASSWD_CHECK_USERS[@]}"; do
  if ! id "$chk_u" >/dev/null 2>&1 || [[ "$(passwd -S "$chk_u" 2>/dev/null | awk '{print $2}')" != "P" ]]; then
    NEED_PASSWD_SETUP=true
    break
  fi
done

if [[ "$DRY_RUN" == false && "$NON_INTERACTIVE" == false && "$NEED_PASSWD_SETUP" == true && -t 0 ]]; then
  echo ""
  echo "=========================================================================="
  echo "           Configuración de Cuentas y Contraseñas de la Estación          "
  echo "=========================================================================="
  echo "Cuentas estándar: ${WORKSTATION_USERS[*]}"
  echo "Cuentas volátiles / amnésicas: guest sandbox"
  echo ""
  read -r -p "¿Deseas configurar contraseñas interactivamente para las cuentas creadas? [s/N]: " resp_pass
  if [[ "$resp_pass" =~ ^[sSyY] ]]; then
    read -r -s -p "Introduce contraseña para perfiles de escritorio (${WORKSTATION_USERS[*]}): " p_desk
    echo ""
    read -r -s -p "Confirma contraseña para perfiles de escritorio: " p_desk2
    echo ""
    if [[ -n "$p_desk" && "$p_desk" == "$p_desk2" ]]; then
      PASS_DESKTOP_HASH="$(openssl passwd -6 "$p_desk")"
      log_ok "[✓] Contraseña asignada para perfiles de escritorio estándar."
    else
      log_warn "[!] Las contraseñas no coinciden o están vacías; se usará la clave de '$INVOKING_USER' como fallback."
    fi

    echo ""
    read -r -s -p "Introduce contraseña para perfiles amnésicos/volátiles (guest, sandbox) [Enter para usar la misma]: " p_vol
    echo ""
    if [[ -n "$p_vol" ]]; then
      read -r -s -p "Confirma contraseña para perfiles amnésicos/volátiles: " p_vol2
      echo ""
      if [[ "$p_vol" == "$p_vol2" ]]; then
        PASS_VOLATILE_HASH="$(openssl passwd -6 "$p_vol")"
        log_ok "[✓] Contraseña diferenciada asignada para perfiles volátiles."
      else
        log_warn "[!] Las contraseñas de volátiles no coinciden; se usará la de escritorio."
      fi
    fi
  fi
elif [[ "$NEED_PASSWD_SETUP" == false ]]; then
  log_ok "[✓] ya todas las cuentas cuentan con contraseña activa configurada."
fi

# Fallback por defecto: si no se ingresó contraseña interactiva, usar la del admin para que no queden bloqueadas
if [[ -z "$PASS_DESKTOP_HASH" ]]; then
  PASS_DESKTOP_HASH="$ADMIN_HASH"
fi
if [[ -z "$PASS_VOLATILE_HASH" ]]; then
  PASS_VOLATILE_HASH="$PASS_DESKTOP_HASH"
fi

for wu in "${WORKSTATION_USERS[@]}"; do
  if ! id "$wu" >/dev/null 2>&1; then
    log_change "[CAMBIO] Creando usuario '$wu' sin /etc/skel (home vacío 0700) con grupos ($REQ_GROUPS)..."
    CHANGES=$((CHANGES + 1))
    if [[ "$DRY_RUN" == true ]]; then
      up_create_user_no_skel --dry-run --shell /bin/bash --groups "$REQ_GROUPS" "$wu"
    else
      up_create_user_no_skel --shell /bin/bash --groups "$REQ_GROUPS" "$wu"
    fi
  else
    wu_home="$(getent passwd "$wu" | cut -d: -f6)"
    if [[ -n "$wu_home" && ! -d "$wu_home" ]]; then
      log_change "[CAMBIO] Creando ${wu_home} vacío sin /etc/skel para '$wu'..."
      CHANGES=$((CHANGES + 1))
      if [[ "$DRY_RUN" == true ]]; then
        up_ensure_empty_home --dry-run --owner "$(id -u "$wu")" --group "$(id -g "$wu")" "$wu_home"
      else
        up_ensure_empty_home --owner "$(id -u "$wu")" --group "$(id -g "$wu")" "$wu_home"
      fi
    fi
    for grp in wheel audio input video kvm storage render adbusers; do
      if getent group "$grp" >/dev/null 2>&1 && ! id -nG "$wu" | tr ' ' '\n' | grep -qx "$grp"; then
        log_change "[CAMBIO] Añadiendo usuario '$wu' al grupo '$grp'..."
        CHANGES=$((CHANGES + 1))
        run usermod -aG "$grp" "$wu"
      fi
    done
  fi

  # Desbloquear cuenta si está bloqueada ('L' o '!' en shadow) o aplicar el hash elegido
  if [[ "$DRY_RUN" == false && -n "$PASS_DESKTOP_HASH" && "$PASS_DESKTOP_HASH" != "!"* && "$PASS_DESKTOP_HASH" != "*" ]]; then
    cur_status="$(passwd -S "$wu" 2>/dev/null | awk '{print $2}' || echo "")"
    if [[ "$cur_status" != "P" || -n "$resp_pass" ]]; then
      log_change "[CAMBIO] Estableciendo contraseña y desbloqueando cuenta '$wu' en SDDM..."
      CHANGES=$((CHANGES + 1))
      usermod -p "$PASS_DESKTOP_HASH" "$wu"
    fi
  fi

  if [[ ! -f "/var/lib/systemd/linger/$wu" ]]; then
    log_change "[CAMBIO] Habilitando systemd linger para '$wu'..."
    CHANGES=$((CHANGES + 1))
    run loginctl enable-linger "$wu" || true
  fi
done
log_ok "[✓] ya los perfiles multi-usuario (${WORKSTATION_USERS[*]}) están aprovisionados."

# 1.4 Usuarios Amnésicos (guest UID 1500 y sandbox UID 1501) y Plantilla /etc/amnesic-skel
if [[ -z "$ONLY_USER" || "$ONLY_USER" == "guest" || "$ONLY_USER" == "sandbox" ]]; then
# UIDs reservados para las cuentas amnésicas, fuera del rango secuencial
# (1000+) que useradd asigna a las cuentas persistentes: con 1007/1008 los
# slices y drop-ins de logout terminaban aplicándose a otros perfiles.
GUEST_UID=1500
SANDBOX_UID=1501

install_sys_file "/etc/pam.d/su" "0644" "root:root"
install_sys_file "/etc/pam.d/system-login" "0644" "root:root"
install_sys_file "/etc/ufw/before.rules" "0640" "root:root"
if command -v ufw >/dev/null 2>&1 && systemctl is-active --quiet ufw 2>/dev/null; then
  run ufw reload >/dev/null 2>&1 || true
fi

while IFS= read -r -d '' amn_f; do
  rel="${amn_f#"$SYS_ASSETS"}"
  install_sys_file "$rel" "0644" "root:root"
done < <(find "$SYS_ASSETS/etc/amnesic-skel" \( -type f -o -type l \) -print0 2>/dev/null)

install_sys_file "/etc/guest-skel"
install_sys_file "/etc/sandbox-skel"
install_sys_file "/etc/polkit-1/rules.d/00-guest-block.rules" "0644" "root:root"

# Retirar las unidades heredadas de los UID 1007/1008: si permanecen, systemd
# aplica sus límites y hooks de logout a cualquier cuenta que hoy use esos UID.
for legacy_uid in 1007 1008; do
  if [[ -e "/etc/systemd/system/user-${legacy_uid}.slice" || -d "/etc/systemd/system/user@${legacy_uid}.service.d" ]]; then
    log_change "[CAMBIO] Retirando unidades heredadas del UID ${legacy_uid} (guest/sandbox)..."
    CHANGES=$((CHANGES + 1))
    run rm -f "/etc/systemd/system/user-${legacy_uid}.slice"
    run rm -rf "/etc/systemd/system/user@${legacy_uid}.service.d"
  fi
done

# Migrar cuentas amnésicas existentes que hayan quedado con un UID histórico.
for ann_pair in "guest:${GUEST_UID}" "sandbox:${SANDBOX_UID}"; do
  ann_user="${ann_pair%%:*}"
  ann_uid="${ann_pair##*:}"
  if id "$ann_user" >/dev/null 2>&1; then
    cur_uid="$(id -u "$ann_user")"
    if [[ "$cur_uid" != "$ann_uid" ]]; then
      log_change "[CAMBIO] Migrando cuenta amnésica '${ann_user}' del UID ${cur_uid} al ${ann_uid}..."
      CHANGES=$((CHANGES + 1))
      ann_home="$(getent passwd "$ann_user" | cut -d: -f6)"
      run systemctl stop "user@${cur_uid}.service" 2>/dev/null || true
      run usermod -u "$ann_uid" "$ann_user"
      if [[ -n "$ann_home" && -d "$ann_home" ]]; then
        run chown -R "${ann_user}:${ann_user}" "$ann_home" || true
      fi
    fi
  fi
done

install_sys_file "/etc/systemd/system/user-${GUEST_UID}.slice" "0644" "root:root"
install_sys_file "/etc/systemd/system/user-${SANDBOX_UID}.slice" "0644" "root:root"
install_sys_file "/etc/systemd/system/user@${GUEST_UID}.service.d/cleanup.conf" "0644" "root:root"
install_sys_file "/etc/systemd/system/user@${SANDBOX_UID}.service.d/rollback.conf" "0644" "root:root"
install_sys_file "/etc/systemd/system/sandbox-btrfs-boot-reset.service" "0644" "root:root"
install_sys_file "/usr/local/bin/guest-session-manager.sh" "0755" "root:root"
install_sys_file "/usr/local/bin/sandbox-btrfs-manager.sh" "0755" "root:root"
install_sys_file "/usr/local/bin/disposable-session-manager.sh" "0755" "root:root"
install_sys_file "/usr/local/bin/disposable-session-manager"
install_sys_file "/usr/local/bin/power-menu.sh" "0755" "root:root"

if ! id guest >/dev/null 2>&1; then
  log_change "[CAMBIO] Creando usuario amnésico 'guest' (UID ${GUEST_UID}) sin /etc/skel (home vacío 0700)..."
  CHANGES=$((CHANGES + 1))
  if [[ "$DRY_RUN" == true ]]; then
    up_create_user_no_skel --dry-run --uid "$GUEST_UID" --shell /bin/bash --groups "render,video,audio,input,storage,users" guest || true
  else
    up_create_user_no_skel --uid "$GUEST_UID" --shell /bin/bash --groups "render,video,audio,input,storage,users" guest || true
  fi
fi
if ! id sandbox >/dev/null 2>&1; then
  log_change "[CAMBIO] Creando usuario amnésico 'sandbox' (UID ${SANDBOX_UID}) sin /etc/skel (home vacío 0700)..."
  CHANGES=$((CHANGES + 1))
  if [[ "$DRY_RUN" == true ]]; then
    up_create_user_no_skel --dry-run --uid "$SANDBOX_UID" --shell /bin/bash --groups "render,video,audio,input,users" sandbox || true
  else
    up_create_user_no_skel --uid "$SANDBOX_UID" --shell /bin/bash --groups "render,video,audio,input,users" sandbox || true
  fi
fi

# Desbloquear y asignar contraseña para guest y sandbox
for vol_u in guest sandbox; do
  if id "$vol_u" >/dev/null 2>&1 && [[ "$DRY_RUN" == false && -n "$PASS_VOLATILE_HASH" && "$PASS_VOLATILE_HASH" != "!"* && "$PASS_VOLATILE_HASH" != "*" ]]; then
    cur_vol_status="$(passwd -S "$vol_u" 2>/dev/null | awk '{print $2}' || echo "")"
    if [[ "$cur_vol_status" != "P" || -n "$resp_pass" ]]; then
      log_change "[CAMBIO] Estableciendo contraseña y desbloqueando cuenta volátil '$vol_u' en SDDM..."
      CHANGES=$((CHANGES + 1))
      usermod -p "$PASS_VOLATILE_HASH" "$vol_u"
    fi
  fi
done
fi

# 1.5 SDDM (Tema Rice con fondo fijo y desactivación de autologin.conf)
if [[ -f /etc/sddm.conf.d/autologin.conf ]]; then
  log_change "[CAMBIO] Moviendo /etc/sddm.conf.d/autologin.conf a /etc/sddm.conf.d-disabled/..."
  CHANGES=$((CHANGES + 1))
  run mkdir -p /etc/sddm.conf.d-disabled
  run mv /etc/sddm.conf.d/autologin.conf /etc/sddm.conf.d-disabled/autologin.conf
else
  log_ok "[✓] ya el autologin de SDDM está desactivado."
fi
install_sys_file "/etc/sddm.conf.d/10-theme.conf" "0644" "root:root"
install_sys_file "/etc/sddm.conf.d/10-wayland.conf" "0644" "root:root"
install_sys_file "/etc/sddm.conf.d/99-omarchy-login.conf" "0644" "root:root"
install_sys_file "/etc/sddm.conf.d/greeter.conf" "0644" "root:root"
install_sys_file "/etc/sddm.conf.d/theme.conf" "0644" "root:root"
# Config mínimo del compositor del greeter SDDM en Wayland (referenciado por
# 10-wayland.conf). Upstream lo eliminó al migrar a greetd, pero esta estación
# usa SDDM obligatorio: sin este archivo el greeter no arranca.
install_sys_file "/usr/share/sddm/hyprland.lua" "0644" "root:root"
install_sys_file "/usr/local/bin/sddm-rice-sync" "0755" "root:root"
install_sys_file "/etc/sudoers.d/sddm-rice" "0440" "root:root"

sync_sddm_rice_fonts() {
  local fonts_dir="/usr/share/sddm/themes/rice/fonts"
  local w src target
  for w in Regular Light Medium; do
    target="${fonts_dir}/MapleMono-${w}.ttf"
    # Si el tema canónico ya incluye el archivo real de fuente, respetarlo
    [[ -f "$target" && ! -L "$target" ]] && continue
    src="$(fc-list : file 2>/dev/null | grep -i -m1 "MapleMono.*${w}\.ttf" | cut -d: -f1 || true)"
    [[ -n "$src" && -f "$src" ]] || continue
    if [[ ! -L "$target" || "$(readlink -f "$target" 2>/dev/null || true)" != "$(readlink -f "$src")" ]]; then
      log_change "[CAMBIO] Enlazando fuente SDDM Rice: MapleMono-${w}.ttf -> $src"
      CHANGES=$((CHANGES + 1))
      if [[ "$DRY_RUN" == false ]]; then
        mkdir -p "$fonts_dir"
        ln -sfn "$src" "$target"
        chmod a+rX "$fonts_dir"
      fi
    fi
  done
}

RICE_SRC="${SYS_ASSETS}/usr/share/sddm/themes/rice"
RICE_DST="/usr/share/sddm/themes/rice"
if [[ -d "$RICE_SRC" ]]; then
  rice_diff="$(rsync -acn --delete "$RICE_SRC/" "$RICE_DST/" 2>/dev/null | grep -v '/$' || true)"
  if [[ ! -d "$RICE_DST" || -n "$rice_diff" ]]; then
    log_change "[CAMBIO] Sincronizando tema SDDM Rice canónico (quickshell-dots) en $RICE_DST..."
    CHANGES=$((CHANGES + 1))
    if [[ "$DRY_RUN" == false ]]; then
      mkdir -p "$RICE_DST"
      rsync -a --delete "$RICE_SRC/" "$RICE_DST/"
      chown -R root:root "$RICE_DST"
      chmod -R a+rX "$RICE_DST"
    fi
  else
    log_ok "[✓] ya el tema SDDM Rice está sincronizado en $RICE_DST."
  fi
  sync_sddm_rice_fonts
fi

# Garantizar grupos multimedia, hardware y adbusers para el usuario admin
if id "$INVOKING_USER" >/dev/null 2>&1; then
  for grp in wheel audio input video kvm storage render adbusers; do
    if getent group "$grp" >/dev/null 2>&1 && ! id -nG "$INVOKING_USER" | tr ' ' '\n' | grep -qx "$grp"; then
      log_change "[CAMBIO] Añadiendo administrador '$INVOKING_USER' al grupo '$grp'..."
      CHANGES=$((CHANGES + 1))
      run usermod -aG "$grp" "$INVOKING_USER"
    fi
  done
fi

# Variables de entorno y dotfiles de usuario ($HOME/.bashrc, ~/Android/Sdk,
# enlaces ~/Cloud, ~/Vaughan, ~/Idalia, ~/Uploads-Gracie, ~/_boveda, ~/Work/tries,
# ~/.config/rclone/rclone.conf y alias de administración) se gestionan de forma
# declarativa, unificada e idempotente a través de Chezmoi (/z/rf-dotfiles) en Capa 04.

# ==============================================================================
# CAPA 02: Almacenamiento Compartido (/z, /zt, /z-drive), Wallpapers y synchub
# ==============================================================================
echo ""
log_info "=== [Capa 02] Almacenamiento Compartido (/z, /zt, /z-drive), Wallpapers y synchub ==="

SHARED_DIRS=(
  "/z:2770"
  "/z/nvims:2770"
  "/z/wallpaper-collection:2770"
  "/z/android-projects:2770"
  "/z-home-repos:2770"
  "/zt:2770"
  "/z-drive:2770"
  "/z-drive/tries:2770"
  "/z-drive/vaughan:2770"
  "/z-drive/idalia:2770"
  "/z-drive/uploads-gracie:2770"
  "/z-drive/boveda:2770"
  "/z-drive/cloud:2770"
  "/opt/android-sdk:2770"
)

for entry in "${SHARED_DIRS[@]}"; do
  dir_path="${entry%:*}"
  dir_mode="${entry#*:}"
  if [[ ! -d "$dir_path" ]]; then
    log_change "[CAMBIO] Creando directorio compartido $dir_path ($dir_mode root:wheel)..."
    CHANGES=$((CHANGES + 1))
    run install -d -o root -g wheel -m "$dir_mode" "$dir_path"
    run setfacl -m g:wheel:rwx -m d:g:wheel:rwx "$dir_path"
  elif ! mountpoint -q "$dir_path" 2>/dev/null; then
    cur_stat="$(stat -c '%a:%G' "$dir_path" 2>/dev/null || echo "")"
    cur_acl_hits="$(getfacl -p "$dir_path" 2>/dev/null | grep -Ec '^(group:wheel:rwx|default:group:wheel:rwx)$' || true)"
    if [[ "$cur_stat" != "${dir_mode}:wheel" || "${cur_acl_hits:-0}" -lt 2 ]]; then
      log_change "[CAMBIO] Reparando permisos/ACL en directorio compartido $dir_path ($cur_stat -> ${dir_mode}:wheel)..."
      CHANGES=$((CHANGES + 1))
      run chgrp wheel "$dir_path"
      run chmod "$dir_mode" "$dir_path"
      run setfacl -m g:wheel:rwx -m d:g:wheel:rwx "$dir_path"
    fi
  fi
done
log_ok "[✓] ya la estructura de directorios compartidos (/z, /zt, /z-home-repos, /z-drive, /opt/android-sdk) existe."

# Repositorio canónico unificado de dotfiles (Chezmoi SSoT)
RF_DOTFILES_DIR="/z/rf-dotfiles"
if [[ ! -d "$RF_DOTFILES_DIR/.git" ]]; then
  log_change "[CAMBIO] Clonando repositorio canónico de dotfiles rf-dotfiles en $RF_DOTFILES_DIR..."
  CHANGES=$((CHANGES + 1))
  if [[ "$DRY_RUN" == false ]]; then
    git clone https://github.com/robert-flo/rf-dotfiles.git "$RF_DOTFILES_DIR"
    chown -R "$INVOKING_USER:wheel" "$RF_DOTFILES_DIR"
    chmod -R g+rwX "$RF_DOTFILES_DIR"
    chmod g+s "$RF_DOTFILES_DIR"
    git -C "$RF_DOTFILES_DIR" config core.fileMode false
  fi
else
  if [[ "$DRY_RUN" == false ]]; then
    sudo -u "$INVOKING_USER" git -C "$RF_DOTFILES_DIR" pull --ff-only origin master >/dev/null 2>&1 || true
  fi
  log_ok "[✓] ya el repositorio compartido de dotfiles /z/rf-dotfiles está sincronizado."
fi

# Repositorio canónico unificado de wallpapers (SSoT de fondos compartidos y videos)
WALLPAPER_COLLECTION_DIR="/z/wallpaper-collection"
if [[ ! -d "$WALLPAPER_COLLECTION_DIR/.git" ]]; then
  log_change "[CAMBIO] Clonando repositorio canónico de wallpapers en $WALLPAPER_COLLECTION_DIR..."
  CHANGES=$((CHANGES + 1))
  if [[ "$DRY_RUN" == false ]]; then
    git clone https://github.com/robert-flo/wallpaper-collection.git "$WALLPAPER_COLLECTION_DIR"
    chown -R "$INVOKING_USER:wheel" "$WALLPAPER_COLLECTION_DIR"
    chmod -R g+rwX "$WALLPAPER_COLLECTION_DIR"
    chmod g+s "$WALLPAPER_COLLECTION_DIR"
    git -C "$WALLPAPER_COLLECTION_DIR" config core.fileMode false
  fi
else
  if [[ "$DRY_RUN" == false ]]; then
    sudo -u "$INVOKING_USER" git -C "$WALLPAPER_COLLECTION_DIR" pull --ff-only origin master >/dev/null 2>&1 || true
  fi
  log_ok "[✓] ya el repositorio compartido de wallpapers /z/wallpaper-collection está sincronizado."
fi

# Watchers de permisos y unidades systemd
for bin_f in fix_shared_dir_perms.sh z-perms_watcher.sh zt-perms_watcher.sh z-drive-perms_watcher.sh z-home-repos-perms_watcher.sh android-sdk-perms_watcher.sh android-projects-perms_watcher.sh; do
  install_sys_file "/usr/local/bin/${bin_f}" "0755" "root:root"
done
for unit_f in z-perms.service z-perms.timer zt-perms.service zt-perms.timer z-drive-perms.service z-drive-perms.timer z-home-repos-perms.service z-home-repos-perms.timer android-sdk-perms.service android-sdk-perms.timer android-projects-perms.service android-projects-perms.timer; do
  install_sys_file "/etc/systemd/system/${unit_f}" "0644" "root:root"
done

# Wallpapers de sistema para Clavis
if [[ "$DRY_RUN" == false ]]; then
  mkdir -p /usr/share/backgrounds 2>/dev/null || true
fi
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

# Suite declarativa synchub y rclone
install_sys_file "/etc/fuse.conf" "0644" "root:root"
install_sys_file "/etc/environment.d/20-rclone.conf" "0644" "root:root"
install_sys_file "/etc/profile.d/20-rclone.sh" "0755" "root:root"
install_sys_file "/etc/fish/conf.d/rclone.fish" "0644" "root:root"
install_sys_file "/etc/rclone/exclusiones-sync.txt" "0644" "root:wheel"
install_sys_file "/etc/rclone/sync-idalia.conf" "0644" "root:wheel"
install_sys_file "/etc/rclone/sync-uploads-gracie.conf" "0644" "root:wheel"
if [[ ! -f /etc/rclone/rclone.conf ]]; then
  install_sys_file "/etc/rclone/rclone.conf" "0660" "root:wheel"
fi

for sh_conf in "$SYS_ASSETS"/etc/synchub/targets.d/*.conf; do
  [[ -f "$sh_conf" ]] || continue
  install_sys_file "/etc/synchub/targets.d/$(basename "$sh_conf")" "0644" "root:wheel"
done
for sh_bin in synchub sync-all sync-hub-bar sync-idalia sync-status sync-tries sync-vaughan sync-tries-watcher sync-uploads-gracie upload-moved-gdrive upload-moved-shutdown-supervisor watch-moved; do
  install_sys_file "/usr/local/bin/${sh_bin}" "0755" "root:root"
done
for sh_unit in synchub@.service synchub@.timer synchub-btrfs-attach.service rclone-gdrive-mount.service \
               sync-idalia.service sync-idalia.timer sync-tries.service sync-tries.timer sync-tries-watcher.service \
               sync-vaughan.service sync-vaughan.timer \
               sync-uploads-gracie.service sync-uploads-gracie.timer; do
  install_sys_file "/etc/systemd/system/${sh_unit}" "0644" "root:root"
done
install_sys_file "/etc/udev/rules.d/99-almacen-btrfs.rules" "0644" "root:root"

# ==============================================================================
# CAPA 03: Paquetes [omarchy-personal], Toolchain Global, Fuentes y Android
# ==============================================================================
echo ""
log_info "=== [Capa 03] Paquetes [omarchy-personal], Toolchain Global y Entorno Android ==="

# Asegurar chezmoi y jq para la orquestación y parseo SSoT
for bpkg in chezmoi jq; do
  if ! pacman -Qi "$bpkg" >/dev/null 2>&1; then
    log_change "[CAMBIO] Instalando bootstrap $bpkg vía pacman..."
    CHANGES=$((CHANGES + 1))
    run pacman -S --needed --noconfirm "$bpkg"
  fi
done

# Cargar manifiesto Single Source of Truth desde /z/rf-dotfiles/.chezmoidata/packages.json
CHEZMOI_DATA="/z/rf-dotfiles/.chezmoidata/packages.json"
if [[ -f "$CHEZMOI_DATA" ]] && command -v jq >/dev/null 2>&1; then
  mapfile -t OFFICIAL_PKGS < <(jq -r '.packages.official[]' "$CHEZMOI_DATA")
  mapfile -t PERSONAL_PKGS < <(jq -r '.packages.personal[]' "$CHEZMOI_DATA")
  mapfile -t AUR_PKGS < <(jq -r '.packages.aur[]' "$CHEZMOI_DATA")
else
  PERSONAL_PKGS=(
    herdr
    ravn-trio
    ravn-webapps
    ravn-omarchy-overlay
    ravn-sessionizer
    ravn-git-bare-clone
    ravn-home-common
    ravn-home-niri
  )
  OFFICIAL_PKGS=(
    base-devel clang cmake ninja rust go pnpm
    jdk21-openjdk jdk17-openjdk android-tools android-udev kotlin gradle
    python-evdev python-pyudev python-gobject python-cairo
    inotify-tools age rclone fuse3 git-delta sassc
    brave-origin-bin zen-browser-bin
    ghostty kitty alacritty zsh fish yazi atuin fastfetch zed mission-center thunderbird
    quickshell qt6-base qt6-declarative qt6-svg qt6-wayland qt6-5compat
    qt6-lottie qt6-location qt6-positioning qt6-tools maplibre-native-qt qtkeychain-qt6
    vulkan-headers ttf-material-symbols-variable matugen awww brightnessctl ddcutil
    imagemagick xdg-terminal-exec wl-clipboard slurp grim gpu-screen-recorder ffmpeg mpv
    gst-plugins-base gst-plugins-good gst-plugins-bad gst-plugins-ugly gst-libav gst-plugin-pipewire
    vlc vlc-plugins-all cursor-bin visual-studio-code-bin
    libpulse hyprpicker flatpak waybar fuzzel mako swaybg swaylock xwayland-satellite
    xdg-desktop-portal-gnome polkit-gnome playerctl cliphist libqalculate wlsunset
    gtk-layer-shell cava ttf-ibm-plex ttf-ibmplex-mono-nerd chezmoi jq
    fcitx5 fcitx5-configtool fcitx5-gtk fcitx5-qt fcitx5-rime mangowm obsidian
  )
  AUR_PKGS=(
    qt6-m3shapes-git libcava ttf-lxgw-wenkai-screen mpvpaper-git dotbare rime-ice-git
    android-studio-canary google-chrome google-cloud-cli firebase-tools-bin
    android-sdk-cmdline-tools-latest antigravity antigravity-ide visual-studio-code-insiders-bin
  )
fi

# ==============================================================================
# Resolución de conflictos de archivos conocidos entre paquetes
# ==============================================================================
# folio (nuevo gestor de Omarchy 4.6) y nautilus (dependencia de
# xdg-desktop-portal-gnome) reclaman la misma ruta:
#   /usr/share/dbus-1/services/org.freedesktop.FileManager1.service
# El estándar de esta estación usa Nautilus como gestor de inode/directory
# (ver 07.1 - Mapa Completo de Atajos), así que folio se retira antes de la
# transacción. No es una dependencia de nada instalado: `pacman -R` fallará si
# algún día lo fuera, en vez de forzar el sistema a un estado inconsistente.
if pacman -Qq folio >/dev/null 2>&1; then
  log_change "[CAMBIO] Retirando folio: colisiona con nautilus por FileManager1.service..."
  CHANGES=$((CHANGES + 1))
  run pacman -R --noconfirm folio
fi

MISSING_PKGS=()
for pkg in "${PERSONAL_PKGS[@]}" "${OFFICIAL_PKGS[@]}"; do
  # ravn-webapps se resuelve aparte: se prefiere la versión corregida del repo
  # y, si aún no está publicada, se compila un PKGBUILD vendorizado (ver más
  # abajo).
  [[ "$pkg" == "ravn-webapps" ]] && continue
  if ! pacman -Qi "$pkg" >/dev/null 2>&1; then
    if pacman -Si "$pkg" >/dev/null 2>&1; then
      MISSING_PKGS+=("$pkg")
    fi
  fi
done

# Verificar si herdr tiene upgrade disponible en [omarchy-personal]
if pacman -Qu herdr >/dev/null 2>&1; then
  MISSING_PKGS+=("herdr")
fi

if [[ ${#MISSING_PKGS[@]} -gt 0 ]]; then
  log_change "[CAMBIO] Instalando ${#MISSING_PKGS[@]} paquetes faltantes vía pacman (${MISSING_PKGS[*]})..."
  CHANGES=$((CHANGES + 1))
  run pacman -S --needed --noconfirm "${MISSING_PKGS[@]}"
else
  log_ok "[✓] ya todos los paquetes de [omarchy-personal] y el Toolchain oficial están instalados."
fi

# ravn-webapps: hasta 1.1.8-1 el paquete publicado en [omarchy-personal]
# incluía usr/share/icons/hicolor/{48x48,256x256}/apps/netflix.png, rutas que
# ya pertenecen a omarchy-settings; pacman abortaba la transacción completa con
# "exists in filesystem". Upstream v1.1.9 dejó de empaquetar esos dos iconos
# (el .desktop conserva Icon=netflix y el icono lo aporta omarchy-settings).
# Por eso se prefiere el repo cuando sirve >= 1.1.9; solo si aún sirve la
# receta rota se compila el PKGBUILD vendorizado, que además elimina los
# iconos por defensa. --overwrite no es opción: dejaría la misma ruta
# registrada en dos paquetes y rompería las actualizaciones futuras de ambos.
RAVN_WEBAPPS_MIN_VERSION="1.1.9"
RAVN_WEBAPPS_PKGBUILD_DIR="${SCRIPT_DIR}/pkgbuilds/ravn-webapps"
ravn_repo_ver="$(pacman -Si ravn-webapps 2>/dev/null | awk -F': *' '/^Version/{print $2; exit}' || true)"
ravn_installed_ver="$(pacman -Q ravn-webapps 2>/dev/null | awk '{print $2}' || true)"

if [[ -n "$ravn_repo_ver" ]] && (( $(vercmp "$ravn_repo_ver" "$RAVN_WEBAPPS_MIN_VERSION") >= 0 )); then
  if [[ -z "$ravn_installed_ver" ]] || (( $(vercmp "$ravn_installed_ver" "$ravn_repo_ver") < 0 )); then
    log_change "[CAMBIO] Instalando/actualizando ravn-webapps a ${ravn_repo_ver} desde [omarchy-personal]..."
    CHANGES=$((CHANGES + 1))
    run pacman -S --needed --noconfirm ravn-webapps
  elif pacman -Qlq ravn-webapps 2>/dev/null | grep -q '/netflix\.png$'; then
    # Versión corregida en el repo pero lo instalado aún trae los iconos (build
    # local con el mismo pkgver): reinstalar explícitamente desde el repo.
    log_change "[CAMBIO] Reinstalando ravn-webapps ${ravn_repo_ver} desde [omarchy-personal] sin iconos duplicados..."
    CHANGES=$((CHANGES + 1))
    run pacman -S --noconfirm ravn-webapps
  else
    log_ok "[✓] ya ravn-webapps ${ravn_installed_ver} viene de [omarchy-personal] sin colisión de iconos."
  fi
elif ! pacman -Qq ravn-webapps >/dev/null 2>&1 \
     || pacman -Qlq ravn-webapps 2>/dev/null | grep -q '/netflix\.png$'; then
  log_change "[CAMBIO] Compilando e instalando ravn-webapps sin iconos duplicados de omarchy-settings (repo aún sin ${RAVN_WEBAPPS_MIN_VERSION})..."
  CHANGES=$((CHANGES + 1))
  if [[ "$DRY_RUN" == true ]]; then
    log_change "[DRY-RUN] se compilaría ${RAVN_WEBAPPS_PKGBUILD_DIR}/PKGBUILD y se instalaría con pacman -U."
  else
    if [[ ! -f "${RAVN_WEBAPPS_PKGBUILD_DIR}/PKGBUILD" ]]; then
      log_err "No se encontró ${RAVN_WEBAPPS_PKGBUILD_DIR}/PKGBUILD; no se puede instalar ravn-webapps."
      exit 1
    fi
    tmp_ravn="$(mktemp -d "${TMPDIR:-/tmp}/ravn-webapps-pkg.XXXXXX")"
    cp "${RAVN_WEBAPPS_PKGBUILD_DIR}/PKGBUILD" "$tmp_ravn/PKGBUILD"
    chown -R "$INVOKING_USER:$(id -gn "$INVOKING_USER")" "$tmp_ravn"
    if ! sudo -u "$INVOKING_USER" -H bash -c "cd '$tmp_ravn' && makepkg -f --noconfirm"; then
      rm -rf "$tmp_ravn"
      log_err "No se pudo compilar ravn-webapps parcheado."
      exit 1
    fi
    run pacman -U --noconfirm "$tmp_ravn"/ravn-webapps-*.pkg.tar.zst
    rm -rf "$tmp_ravn"
  fi
else
  log_ok "[✓] ya ravn-webapps está instalado sin colisión de iconos con omarchy-settings (repo aún sin ${RAVN_WEBAPPS_MIN_VERSION})."
fi

# SDDM es obligatorio en esta estación (tema Rice), también en omarchy 4.6
# donde upstream pasó a greetd y el paquete omarchy ya no arrastra sddm como
# dependencia. Se instala explícitamente antes de habilitar el DM.
if ! pacman -Qq sddm >/dev/null 2>&1; then
  log_change "[CAMBIO] Instalando sddm (Display Manager obligatorio de la estación)..."
  CHANGES=$((CHANGES + 1))
  run pacman -S --needed --noconfirm sddm
else
  log_ok "[✓] ya sddm está instalado."
fi

# Garantizar Java 21 como runtime por defecto del sistema
if command -v archlinux-java >/dev/null 2>&1; then
  cur_java="$(archlinux-java get 2>/dev/null || echo "")"
  if [[ "$cur_java" != "java-21-openjdk" && -d "/usr/lib/jvm/java-21-openjdk" ]]; then
    log_change "[CAMBIO] Configurando Java 21 como entorno JVM por defecto del sistema..."
    CHANGES=$((CHANGES + 1))
    if [[ "$DRY_RUN" == false ]]; then
      archlinux-java set java-21-openjdk 2>/dev/null || true
    fi
  fi
fi

# yay corre como INVOKING_USER (sin privilegios) y libalpm valida la firma de
# los repositorios, incluido [omarchy-personal]. /etc/pacman.d/gnupg es
# 0700 root, así que yay aborta con:
#   error: database 'omarchy-personal' is not valid (invalid or corrupted database (PGP signature))
# Se concede lectura al grupo wheel solo sobre el material público del keyring;
# private-keys-v1.d y secring.gpg conservan 0700/0600 de root.
PACMAN_GPGDIR="/etc/pacman.d/gnupg"
if [[ -d "$PACMAN_GPGDIR" && "$(stat -c '%a:%G' "$PACMAN_GPGDIR" 2>/dev/null || true)" != "750:wheel" ]]; then
  log_change "[CAMBIO] Permitiendo al grupo wheel leer el keyring público de pacman (necesario para yay sin root)..."
  CHANGES=$((CHANGES + 1))
  run chgrp wheel "$PACMAN_GPGDIR"
  run chmod 750 "$PACMAN_GPGDIR"
  for _gpg_file in pubring.gpg trustdb.gpg tofu.db gpg.conf gpg-agent.conf; do
    if [[ -f "${PACMAN_GPGDIR}/${_gpg_file}" ]]; then
      run chgrp wheel "${PACMAN_GPGDIR}/${_gpg_file}"
      run chmod 640 "${PACMAN_GPGDIR}/${_gpg_file}"
    fi
  done
else
  log_ok "[✓] el keyring público de pacman ya es legible por el grupo wheel."
fi

# Paquetes de AUR requeridos por Clavis / Nyxuri / Dotfiles y Ecosistema Google/Android
# Respeta los paquetes cargados desde .chezmoidata/packages.json y evita colisiones de Provides
# (ej. mpvpaper vs mpvpaper-git, quickshell vs quickshell-git, elio-bin vs elio).
MISSING_AUR=()
for apkg in "${AUR_PKGS[@]}"; do
  case "$apkg" in
    mpvpaper|mpvpaper-git)
      pacman -Q mpvpaper >/dev/null 2>&1 && continue
      ;;
    quickshell|quickshell-git)
      pacman -Q quickshell >/dev/null 2>&1 && continue
      ;;
    elio|elio-bin)
      pacman -Q elio >/dev/null 2>&1 && continue
      ;;
  esac
  if ! pacman -Q "$apkg" >/dev/null 2>&1; then
    MISSING_AUR+=("$apkg")
  fi
done

if [[ ${#MISSING_AUR[@]} -gt 0 ]] && command -v yay >/dev/null 2>&1; then
  log_change "[CAMBIO] Instalando paquetes AUR faltantes (${MISSING_AUR[*]}) como '$INVOKING_USER'..."
  CHANGES=$((CHANGES + 1))
  if [[ "$DRY_RUN" == true ]]; then
    run sudo -u "$INVOKING_USER" yay -S --needed --noconfirm "${MISSING_AUR[@]}"
  else
    sudo -u "$INVOKING_USER" yay -S --needed --noconfirm "${MISSING_AUR[@]}" || true
  fi
else
  log_ok "[✓] ya los paquetes AUR requeridos están instalados."
fi

# Configuración global de Android SDK y fork-docs
install_sys_file "/etc/environment.d/10-android.conf" "0644" "root:root"
install_sys_file "/etc/profile.d/android.sh" "0755" "root:root"
install_sys_file "/etc/fish/conf.d/android.fish" "0644" "root:root"
install_sys_file "/usr/local/bin/fork-docs" "0755" "root:root"
install_sys_file "/usr/local/bin/google-chrome" "0755" "root:root"

# Aprovisionamiento inicial del SDK Android compartido (/opt/android-sdk)
if [[ -x /opt/android-sdk/cmdline-tools/latest/bin/sdkmanager ]]; then
  if [[ ! -d /opt/android-sdk/platforms/android-35 || ! -d /opt/android-sdk/build-tools/35.0.0 ]]; then
    log_change "[CAMBIO] Aprovisionando componentes base de Android SDK (API 35, Build-Tools 35.0.0, Platform-Tools)..."
    CHANGES=$((CHANGES + 1))
    if [[ "$DRY_RUN" == false ]]; then
      yes | /opt/android-sdk/cmdline-tools/latest/bin/sdkmanager --sdk_root=/opt/android-sdk \
        "platform-tools" "platforms;android-35" "build-tools;35.0.0" || true
      chmod -R g+rwX /opt/android-sdk 2>/dev/null || true
      chgrp -R wheel /opt/android-sdk 2>/dev/null || true
    fi
  else
    log_ok "[✓] ya los componentes base de Android SDK (API 35 y Build-Tools 35.0.0) están aprovisionados."
  fi
fi

# ==============================================================================
# CAPA 04: Entornos de Escritorio (niri-edge, key-cli, Clavis, Nyxuri)
# ==============================================================================
echo ""
log_info "=== [Capa 04] Entornos de Escritorio: Niri Edge, key-cli, Clavis y Nyxuri ==="

if [[ ! -d "$BUILD_DIR" ]]; then
  log_change "[CAMBIO] Creando directorio de compilación $BUILD_DIR..."
  CHANGES=$((CHANGES + 1))
  run install -d -o "$INVOKING_USER" -g wheel -m 2770 "$BUILD_DIR"
fi
if ! git -C / config --system --get-all safe.directory 2>/dev/null | grep -qxF "${BUILD_DIR}/*"; then
  run git -C / config --system --add safe.directory "${BUILD_DIR}/*"
fi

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
      sudo -u "$INVOKING_USER" git clone -b "$branch" "$fork_url" "$target_dir"
      if [[ -n "$upstream_url" ]]; then
        sudo -u "$INVOKING_USER" git -C "$target_dir" remote add upstream "$upstream_url" || true
        sudo -u "$INVOKING_USER" git -C "$target_dir" remote set-url --push upstream DISABLE || true
      fi
      chmod -R g+rwX "$target_dir"
    fi
    return 0
  fi
  return 1
}

# 4.1 - 4.4 Core Niri Edge, key-cli, Clavis Shell (/usr), prompts y MacTahoe
# Delegado a install-clavis.sh (--skip-chezmoi para que Capa 4.6 corra Chezmoi completo con todos los hooks)
# niri-haku es un caso aislado: compila Haku Shell en /opt/clavis-haku.
# TODO(niri-haku): retirar cuando los dotfiles migren el perfil clavis-upstream a Haku.
if [[ "$ONLY_USER" == "niri-haku" ]] && [[ -x "${SCRIPT_DIR}/install-haku.sh" ]]; then
  haku_args=(--embedded --skip-chezmoi)
  [[ "$DRY_RUN" == true ]] && haku_args+=(--dry-run)
  [[ "$SKIP_BUILDS" == true ]] && haku_args+=(--skip-builds)
  INVOKING_USER="$INVOKING_USER" BUILD_DIR="$BUILD_DIR" bash "${SCRIPT_DIR}/install-haku.sh" "${haku_args[@]}"
elif [[ -z "$ONLY_USER" || "$ONLY_USER" == niri* ]] && [[ -x "${SCRIPT_DIR}/install-clavis.sh" ]]; then
  clavis_args=(--embedded --skip-chezmoi)
  [[ "$DRY_RUN" == true ]] && clavis_args+=(--dry-run)
  [[ "$SKIP_BUILDS" == true ]] && clavis_args+=(--skip-builds)
  [[ -n "$ONLY_USER" ]] && clavis_args+=(--user "$ONLY_USER")
  INVOKING_USER="$INVOKING_USER" BUILD_DIR="$BUILD_DIR" bash "${SCRIPT_DIR}/install-clavis.sh" "${clavis_args[@]}"
fi

if [[ "$SKIP_BUILDS" == false ]]; then
  # 4.3.1 Clavis Shell Classic (robert-flo/quickshell rama personal-classic en /opt/clavis-classic)
  if should_manage_user "niri-classic" && [[ -d "$BUILD_DIR/quickshell" ]]; then
    if [[ ! -d "$BUILD_DIR/quickshell-classic" ]]; then
      log_change "[CAMBIO] Creando worktree quickshell-classic (personal-classic) en $BUILD_DIR/quickshell-classic..."
      CHANGES=$((CHANGES + 1))
      if [[ "$DRY_RUN" == false ]]; then
        sudo -u "$INVOKING_USER" git -C "$BUILD_DIR/quickshell" worktree add "$BUILD_DIR/quickshell-classic" personal-classic 2>/dev/null || \
        sudo -u "$INVOKING_USER" git -C "$BUILD_DIR/quickshell" worktree add -B personal-classic "$BUILD_DIR/quickshell-classic" origin/personal-classic
      fi
    fi

    if [[ ! -d /opt/clavis-classic/lib/qt6/qml ]]; then
      log_change "[CAMBIO] Compilando e instalando Clavis Shell Classic en /opt/clavis-classic..."
      CHANGES=$((CHANGES + 1))
      if [[ "$DRY_RUN" == false && -d "$BUILD_DIR/quickshell-classic" ]]; then
        (
          cd "$BUILD_DIR/quickshell-classic"
          sudo -u "$INVOKING_USER" /usr/bin/python3 scripts/release.py bundle-resources --cache /tmp/clavis-cache || true
          sudo -u "$INVOKING_USER" cmake -S . -B build -G Ninja \
            -DCMAKE_BUILD_TYPE=Release \
            -DBUILD_TESTING=OFF \
            -DCMAKE_INSTALL_PREFIX=/opt/clavis-classic \
            -DCMAKE_INSTALL_LIBDIR=lib \
            -DCLAVIS_CONFIG_INSTALL_DIR=/opt/clavis-classic/share/quickshell/clavis \
            -DPython3_EXECUTABLE=/usr/bin/python3
          sudo -u "$INVOKING_USER" cmake --build build -j"$(nproc)"
          cmake --install build
        )
      fi
    else
      log_ok "[✓] ya Clavis Shell Classic (/opt/clavis-classic) está instalado."
    fi
  fi

  # 4.3.2 Clavis Shell Upstream (StatIndet/quickshell rama main puro en /opt/clavis-upstream)
  if should_manage_user "niri-upstream" && [[ -d "$BUILD_DIR/quickshell" ]]; then
    if [[ ! -d "$BUILD_DIR/quickshell-upstream" ]]; then
      log_change "[CAMBIO] Creando worktree quickshell-upstream (upstream/main) en $BUILD_DIR/quickshell-upstream..."
      CHANGES=$((CHANGES + 1))
      if [[ "$DRY_RUN" == false ]]; then
        sudo -u "$INVOKING_USER" git -C "$BUILD_DIR/quickshell" fetch upstream main 2>/dev/null || true
        sudo -u "$INVOKING_USER" git -C "$BUILD_DIR/quickshell" worktree add "$BUILD_DIR/quickshell-upstream" upstream/main 2>/dev/null || \
        sudo -u "$INVOKING_USER" git -C "$BUILD_DIR/quickshell" worktree add -B upstream-main "$BUILD_DIR/quickshell-upstream" upstream/main
      fi
    fi

    if [[ ! -d /opt/clavis-upstream/lib/qt6/qml ]]; then
      log_change "[CAMBIO] Compilando e instalando Clavis Shell Upstream en /opt/clavis-upstream..."
      CHANGES=$((CHANGES + 1))
      if [[ "$DRY_RUN" == false && -d "$BUILD_DIR/quickshell-upstream" ]]; then
        (
          cd "$BUILD_DIR/quickshell-upstream"
          sudo -u "$INVOKING_USER" cmake -S . -B build -G Ninja \
            -DCMAKE_BUILD_TYPE=Release \
            -DBUILD_TESTING=OFF \
            -DCMAKE_INSTALL_PREFIX=/opt/clavis-upstream \
            -DCMAKE_INSTALL_LIBDIR=lib \
            -DCLAVIS_CONFIG_INSTALL_DIR=/opt/clavis-upstream/etc/xdg/quickshell/clavis \
            -DPython3_EXECUTABLE=/usr/bin/python3
          sudo -u "$INVOKING_USER" cmake --build build -j"$(nproc)"
          cmake --install build
        )
      fi
    else
      log_ok "[✓] ya Clavis Shell Upstream (/opt/clavis-upstream) está instalado."
    fi
  fi
fi

# 4.5 Nyxuri Engine (fork personal + upstream puro) y scripts de actualización
if [[ -z "$ONLY_USER" || "$ONLY_USER" == nyxuri* ]]; then
  clone_or_update_fork "nyxuri" "https://github.com/robert-flo/PJ-NIRI-fo-nyxuri.git" "personal" "https://github.com/ech678/Nyxuri.git" || true
  if [[ ! -d "$BUILD_DIR/nyxuri-upstream/.git" ]]; then
    log_change "[CAMBIO] Clonando Nyxuri upstream (main) en $BUILD_DIR/nyxuri-upstream..."
    CHANGES=$((CHANGES + 1))
    if [[ "$DRY_RUN" == false ]]; then
      sudo -u "$INVOKING_USER" git clone https://github.com/ech678/Nyxuri.git "$BUILD_DIR/nyxuri-upstream" || true
    fi
  else
    if [[ "$DRY_RUN" == false ]]; then
      sudo -u "$INVOKING_USER" git -C "$BUILD_DIR/nyxuri-upstream" pull --ff-only origin main >/dev/null 2>&1 || true
    fi
    log_ok "[✓] ya Nyxuri upstream está clonado en $BUILD_DIR/nyxuri-upstream."
  fi

  if [[ -d "$BUILD_DIR/nyxuri" && "$DRY_RUN" == false ]]; then
    chmod +x "$BUILD_DIR/nyxuri/nyxuri/launcher.sh" "$BUILD_DIR/nyxuri/shell/nyxuri-shell" 2>/dev/null || true
    ln -sfn "$BUILD_DIR/nyxuri/nyxuri/launcher.sh" /usr/local/bin/nyxuri
    ln -sfn "$BUILD_DIR/nyxuri/shell/nyxuri-shell" /usr/local/bin/nyxuri-shell
    ln -sfn "$BUILD_DIR/nyxuri" /z/nyxuri
  fi
  if [[ -d "$BUILD_DIR/nyxuri-upstream" && "$DRY_RUN" == false ]]; then
    chmod +x "$BUILD_DIR/nyxuri-upstream/nyxuri/launcher.sh" "$BUILD_DIR/nyxuri-upstream/shell/nyxuri-shell" 2>/dev/null || true
    ln -sfn "$BUILD_DIR/nyxuri-upstream" /z/nyxuri-upstream
  fi

  install_sys_file "/usr/local/bin/update-nyxuri-desktop.sh" "0755" "root:root"
  install_sys_file "/usr/local/bin/noctalia" "0755" "root:root"
  install_sys_file "/etc/greetd/config.toml" "0644" "root:root"
  install_sys_file "/etc/polkit-1/rules.d/50-noctalia-greeter.rules" "0644" "root:root"
fi

install_sys_file "/usr/local/bin/update-niri-desktop.sh" "0755" "root:root"
install_sys_file "/etc/systemd/system/niri-update.service" "0644" "root:root"
install_sys_file "/etc/systemd/system/niri-update.timer" "0644" "root:root"

# Garantizar compatibilidad de comandos CLI para SPlayer-Next (splayer y splayer-next)
if command -v splayer-next >/dev/null 2>&1 && [[ ! -e /usr/local/bin/splayer ]]; then
  log_change "[CAMBIO] Configurando symlink /usr/local/bin/splayer -> $(command -v splayer-next)..."
  CHANGES=$((CHANGES + 1))
  run ln -sfn "$(command -v splayer-next)" /usr/local/bin/splayer
fi

# Registrar sesión Wayland omarchy en el display manager si existe en /usr/local
if [[ -f /usr/local/share/wayland-sessions/omarchy.desktop && ! -e /usr/share/wayland-sessions/omarchy.desktop ]]; then
  log_change "[CAMBIO] Registrando sesión Wayland omarchy en /usr/share/wayland-sessions..."
  CHANGES=$((CHANGES + 1))
  run ln -sfn /usr/local/share/wayland-sessions/omarchy.desktop /usr/share/wayland-sessions/omarchy.desktop
fi

# Asegurar enlaces de fuentes MapleMono para SDDM Rice (tras instalación de tipografías en Capa 03)
sync_sddm_rice_fonts

# SDDM (tema Rice) es el Display Manager obligatorio de la estación, también
# en omarchy 4.6 donde upstream pasó a greetd: greetd queda instalado (es
# dependencia de omarchy) pero deshabilitado, y display-manager apunta a sddm.
if ! systemctl is-enabled sddm.service >/dev/null 2>&1 || systemctl is-enabled greetd.service >/dev/null 2>&1; then
  log_change "[CAMBIO] Habilitando SDDM (tema Rice) como Display Manager por defecto..."
  CHANGES=$((CHANGES + 1))
  if [[ -f /usr/lib/systemd/system/greetd.service || -f /etc/systemd/system/greetd.service ]]; then
    run systemctl disable greetd.service || true
  fi
  run systemctl enable --force sddm.service
else
  log_ok "[✓] ya SDDM (tema Rice) está habilitado como Display Manager por defecto."
fi

# 4.6 Despliegue Unificado de Dotfiles vía Chezmoi (Single Source of Truth, con todos los hooks run_*)
if [[ -n "$ONLY_USER" ]]; then
  DOTFILES_USERS=("$INVOKING_USER")
  if [[ "$ONLY_USER" != "$INVOKING_USER" && "$ONLY_USER" != "alexsh" ]]; then
    DOTFILES_USERS+=("$ONLY_USER")
  fi
else
  DOTFILES_USERS=("$INVOKING_USER" niri niri-classic)
fi
for du in "${DOTFILES_USERS[@]}"; do
  if id "$du" >/dev/null 2>&1; then
    du_home="$(getent passwd "$du" | cut -d: -f6)"
    if [[ -d "$du_home" && -d "/z/rf-dotfiles" ]]; then
      bad_owner="$(find "$du_home/.config" "$du_home/.local" -not -user "$du" -print -quit 2>/dev/null || true)"
      if [[ -n "$bad_owner" ]]; then
        log_change "[CAMBIO] Corrigiendo propiedad de archivos en $du_home/{.config,.local} para '$du'..."
        CHANGES=$((CHANGES + 1))
        if [[ "$DRY_RUN" == false ]]; then
          [[ -d "$du_home/.config" ]] && chown -R "$du:$du" "$du_home/.config"
          [[ -d "$du_home/.local" ]] && chown -R "$du:$du" "$du_home/.local"
        fi
      fi
      # `chezmoi status` marca los run_* como `R`. No son drift de archivos:
      # se ejecutan en cada apply por diseño (p. ej. reinyectar statuslines).
      chezmoi_status="$(sudo -u "$du" -H chezmoi status --source=/z/rf-dotfiles 2>/dev/null || true)"
      file_count=$(printf '%s\n' "$chezmoi_status" | awk 'NF && $1 != "R" {n++} END {print n+0}')
      script_count=$(printf '%s\n' "$chezmoi_status" | awk '$1 == "R" {n++} END {print n+0}')
      if [[ "$DRY_RUN" == true ]]; then
        if [[ "$file_count" -gt 0 ]]; then
          log_change "[CAMBIO] [DRY-RUN] Usuario '$du' tiene $file_count entradas con diferencias reales en Chezmoi."
          CHANGES=$((CHANGES + 1))
        else
          log_ok "[✓] ya los dotfiles de '$du' están sincronizados con Chezmoi."
        fi
      else
        du_uid="$(id -u "$du")"
        chezmoi_env=(XDG_RUNTIME_DIR="/run/user/${du_uid}")
        if [[ -S "/run/user/${du_uid}/bus" ]]; then
          chezmoi_env+=(DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/${du_uid}/bus")
        fi
        if [[ "$file_count" -gt 0 || ! -f "$du_home/.config/chezmoi/chezmoistate.boltdb" ]]; then
          log_change "[CAMBIO] Convergiendo dotfiles vía Chezmoi (completo con hooks) para '$du'..."
          CHANGES=$((CHANGES + 1))
          # Limpieza de directorios obsoletos y migración de video a enlace simbólico
          if [[ -d "$du_home/.local/share/clavis/wallpapers/video" && ! -L "$du_home/.local/share/clavis/wallpapers/video" ]]; then
            rm -rf "$du_home/.local/share/clavis/wallpapers/video"
          fi
          if [[ -e "$du_home/.local/share/clavis/wallpapers/favorites" || -L "$du_home/.local/share/clavis/wallpapers/favorites" ]]; then
            rm -rf "$du_home/.local/share/clavis/wallpapers/favorites"
          fi
          # config.kdl incluye clavis/outputs.kdl de forma no opcional. En la
          # primera convergencia de un usuario ese archivo aún no existe y el
          # hook de chezmoi (niri-dotfiles-postinstall) falla al validar. Se
          # crea vacío aquí; Capa 04 lo rellena luego con la salida activa.
          case "$du" in
            niri|niri-classic|niri-test|niri-upstream|niri-haku|sura)
              # mkdir corre como root: garantizar que .config y .config/niri
              # pertenezcan a $du para que chezmoi (que corre como $du) escriba.
              if [[ -d "$du_home/.config" ]]; then
                chown "$du:$du" "$du_home/.config" "$du_home/.config/niri" 2>/dev/null || true
              fi
              if [[ ! -f "$du_home/.config/niri/clavis/outputs.kdl" ]]; then
                mkdir -p "$du_home/.config/niri/clavis"
                chown "$du:$du" "$du_home/.config" "$du_home/.config/niri"
                printf '// Managed by Clavis.\n' > "$du_home/.config/niri/clavis/outputs.kdl"
                chown -R "$du:$du" "$du_home/.config/niri/clavis"
              fi
              ;;
          esac
          # Los hooks de chezmoi usan `systemctl --user` y gsettings; el
          # entorno de sesión ya se preparó arriba.
          sudo -u "$du" -H env "${chezmoi_env[@]}" chezmoi apply --source=/z/rf-dotfiles --force || true
        elif [[ "$script_count" -gt 0 ]]; then
          # Sin drift real, pero los run_* deben seguir ejecutándose (son los
          # que reinyectan statuslines y garantizan servicios). No cuentan
          # como cambios porque son idempotentes.
          sudo -u "$du" -H env "${chezmoi_env[@]}" chezmoi apply --include=scripts --source=/z/rf-dotfiles --force || true
        else
          log_ok "[✓] ya los dotfiles de '$du' están sincronizados con /z/rf-dotfiles."
        fi
      fi
    fi
  fi
done

CLAVIS_POST_USERS=()
should_manage_user "niri" && CLAVIS_POST_USERS+=(niri)
should_manage_user "niri-test" && CLAVIS_POST_USERS+=(niri-test)
for clavis_u in "${CLAVIS_POST_USERS[@]}"; do
  if id "$clavis_u" >/dev/null 2>&1; then
    u_home="$(getent passwd "$clavis_u" | cut -d: -f6)"
    u_uid="$(id -u "$clavis_u")"

    # Garantizar paleta Matugen (colors.json) según el modo ("light") y fondo configurado
    if [[ ! -f "$u_home/.local/share/clavis/profiles/default/generated/clavis/colors.json" && -f "$u_home/.config/clavis/config.json" && -x /etc/xdg/quickshell/clavis/scripts/theme/generate_matugen_colors.sh ]]; then
      log_change "[CAMBIO] Generando paleta de tema Matugen (colors.json) para '$clavis_u'..."
      CHANGES=$((CHANGES + 1))
      if [[ "$DRY_RUN" == false ]]; then
        wp_path="$(grep -oP '"path":\s*"\K[^"]+' "$u_home/.config/clavis/config.json" | head -n1 || echo "")"
        wp_mode="$(grep -oP '"mode":\s*"\K[^"]+' "$u_home/.config/clavis/config.json" | head -n1 || echo "light")"
        if [[ -f "$wp_path" ]]; then
          sudo -u "$clavis_u" env HOME="$u_home" /etc/xdg/quickshell/clavis/scripts/theme/generate_matugen_colors.sh \
            --image "$wp_path" --mode "$wp_mode" \
            --templates fcitx5_theme,fcitx5_panel,fcitx5_highlight,fcitx5_radio,fcitx5_arrow,clavis_fish,niri_focus_ring,btop,cava,kitty,yazi >/dev/null 2>&1 || true
        fi
      fi
    else
      log_ok "[✓] ya la paleta Matugen (colors.json) está generada para '$clavis_u'."
    fi

    # Generación y migración de outputs de pantalla para Clavis (clavis/outputs.kdl)
    # Clavis solo permite editar pantallas definidas en clavis/outputs.kdl.
    # outputs.kdl se reserva para anulaciones manuales estáticas sin gestión gráfica.
    if [[ "$DRY_RUN" == false ]]; then
      mkdir -p "$u_home/.config/niri/clavis"
    fi
    active_conn="$(for p in /sys/class/drm/card*-*/status; do if [[ "$(cat "$p" 2>/dev/null)" == "connected" ]]; then basename "$(dirname "$p")" | sed 's/^card[0-9]*-//'; break; fi; done)"

    # Migrar bloque heredado si existe en outputs.kdl y clavis/outputs.kdl carece de él
    if [[ -f "$u_home/.config/niri/outputs.kdl" ]] && grep -q 'output "' "$u_home/.config/niri/outputs.kdl"; then
      if [[ ! -f "$u_home/.config/niri/clavis/outputs.kdl" ]] || ! grep -q 'output "' "$u_home/.config/niri/clavis/outputs.kdl"; then
        log_change "[CAMBIO] Migrando configuración de salida de outputs.kdl a clavis/outputs.kdl para '$clavis_u'..."
        CHANGES=$((CHANGES + 1))
        if [[ "$DRY_RUN" == false ]]; then
          printf '// Managed by Clavis.\n' > "$u_home/.config/niri/clavis/outputs.kdl"
          grep -A 10 'output "' "$u_home/.config/niri/outputs.kdl" >> "$u_home/.config/niri/clavis/outputs.kdl"
          cat << 'EOF' > "$u_home/.config/niri/outputs.kdl"
// Machine-specific manual outputs override (opcional).
// Las pantallas gestionadas por la interfaz de Clavis residen en clavis/outputs.kdl.
EOF
          chown "$clavis_u:$clavis_u" "$u_home/.config/niri/clavis/outputs.kdl" "$u_home/.config/niri/outputs.kdl"
        fi
      else
        log_change "[CAMBIO] Limpiando bloques duplicados en outputs.kdl para habilitar gestión de Clavis en '$clavis_u'..."
        CHANGES=$((CHANGES + 1))
        if [[ "$DRY_RUN" == false ]]; then
          cat << 'EOF' > "$u_home/.config/niri/outputs.kdl"
// Machine-specific manual outputs override (opcional).
// Las pantallas gestionadas por la interfaz de Clavis residen en clavis/outputs.kdl.
EOF
          chown "$clavis_u:$clavis_u" "$u_home/.config/niri/outputs.kdl"
        fi
      fi
    fi

    # Inicialización de salida por defecto en clavis/outputs.kdl si no existe
    if [[ ! -f "$u_home/.config/niri/clavis/outputs.kdl" ]] || ! grep -q 'output "' "$u_home/.config/niri/clavis/outputs.kdl"; then
      if [[ -n "$active_conn" ]]; then
        log_change "[CAMBIO] Generando clavis/outputs.kdl ($active_conn) para '$clavis_u'..."
        CHANGES=$((CHANGES + 1))
        if [[ "$DRY_RUN" == false ]]; then
          cat << EOF > "$u_home/.config/niri/clavis/outputs.kdl"
// Managed by Clavis.
output "$active_conn" {
    mode "1920x1080@60.000"
    scale 1.0
}
EOF
          chown "$clavis_u:$clavis_u" "$u_home/.config/niri/clavis/outputs.kdl"
        fi
      fi
    else
      log_ok "[✓] ya clavis/outputs.kdl cuenta con configuración de salida para '$clavis_u'."
    fi

    if [[ ! -f "$u_home/.config/niri/outputs.kdl" ]]; then
      if [[ "$DRY_RUN" == false ]]; then
        cat << 'EOF' > "$u_home/.config/niri/outputs.kdl"
// Machine-specific manual outputs override (opcional).
// Las pantallas gestionadas por la interfaz de Clavis residen en clavis/outputs.kdl.
EOF
        chown "$clavis_u:$clavis_u" "$u_home/.config/niri/outputs.kdl"
      fi
    fi

    # Garantizar que config.kdl incluya clavis/outputs.kdl para que Clavis pueda gestionarlo
    if [[ -f "$u_home/.config/niri/config.kdl" ]] && ! grep -q 'clavis/outputs.kdl' "$u_home/.config/niri/config.kdl"; then
      log_change "[CAMBIO] Añadiendo include 'clavis/outputs.kdl' a config.kdl para '$clavis_u'..."
      CHANGES=$((CHANGES + 1))
      if [[ "$DRY_RUN" == false ]]; then
        printf '\ninclude "clavis/outputs.kdl";\n' >> "$u_home/.config/niri/config.kdl"
        chown "$clavis_u:$clavis_u" "$u_home/.config/niri/config.kdl"
      fi
    fi

    # Aplicar gsettings (color-scheme, tema GTK y cursor)
    if [[ "$DRY_RUN" == false ]]; then
      if [[ -S "/run/user/$u_uid/bus" ]]; then
        sudo -u "$clavis_u" env DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$u_uid/bus" gsettings set org.gnome.desktop.interface color-scheme 'prefer-light' 2>/dev/null || true
        sudo -u "$clavis_u" env DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$u_uid/bus" gsettings set org.gnome.desktop.interface gtk-theme 'MacTahoe-Dark' 2>/dev/null || true
        sudo -u "$clavis_u" env DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$u_uid/bus" gsettings set org.gnome.desktop.interface icon-theme 'MacTahoe-dark' 2>/dev/null || true
        sudo -u "$clavis_u" env DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$u_uid/bus" gsettings set org.gnome.desktop.interface cursor-theme 'MacTahoe-dark' 2>/dev/null || true
      elif command -v dbus-run-session >/dev/null 2>&1; then
        sudo -u "$clavis_u" dbus-run-session gsettings set org.gnome.desktop.interface color-scheme 'prefer-light' 2>/dev/null || true
        sudo -u "$clavis_u" dbus-run-session gsettings set org.gnome.desktop.interface gtk-theme 'MacTahoe-Dark' 2>/dev/null || true
        sudo -u "$clavis_u" dbus-run-session gsettings set org.gnome.desktop.interface icon-theme 'MacTahoe-dark' 2>/dev/null || true
        sudo -u "$clavis_u" dbus-run-session gsettings set org.gnome.desktop.interface cursor-theme 'MacTahoe-dark' 2>/dev/null || true
      fi
    fi
  fi
done

for nyx_u in nyxuri; do
  should_manage_user "$nyx_u" || continue
  if id "$nyx_u" >/dev/null 2>&1; then
    u_home="$(getent passwd "$nyx_u" | cut -d: -f6)"
    if [[ ! -f "$u_home/.config/niri/config.kdl" && -x /usr/local/bin/nyxuri ]]; then
      log_change "[CAMBIO] Inicializando unidades de Nyxuri Edge en '$nyx_u'..."
      CHANGES=$((CHANGES + 1))
      if [[ "$DRY_RUN" == false ]]; then
        sudo -u "$nyx_u" -H bash -c '
          mkdir -p "$HOME/.config/noctalia"
          ln -sfn /z/wallpaper-collection "$HOME/.config/noctalia/wallpapers"
          # Solo unidades vanilla de upstream (`nyxuri install full`); las
          # opcionales (greeter/mango/obsidian-theme/shell.*) se activan a mano.
          for unit in niri noctalia kitty fastfetch fish starship theme wallpapers \
                      xdg-desktop-portal zed fcitx5-rime; do
            /usr/local/bin/nyxuri on "$unit" || true
          done
          python3 -c "import sys; sys.path.insert(0, \"'"$BUILD_DIR"'/nyxuri\"); from nyxuri.deploy.templates import _phase_render_templates; _phase_render_templates()" || true
        ' || true
      fi
    else
      log_ok "[✓] ya el usuario '$nyx_u' cuenta con su configuración de Nyxuri."
    fi

    # Garantizar symlinks de wallpapers compartidos y video en noctalia y Pictures
    if [[ -d "$u_home/.config/noctalia" && ! -e "$u_home/.config/noctalia/wallpapers" ]]; then
      log_change "[CAMBIO] Vinculando /z/wallpaper-collection en noctalia para '$nyx_u'..."
      CHANGES=$((CHANGES + 1))
      run ln -sfn /z/wallpaper-collection "$u_home/.config/noctalia/wallpapers"
      run chown -h "$nyx_u:$nyx_u" "$u_home/.config/noctalia/wallpapers"
    fi
    if [[ -d "$u_home/Pictures/Wallpapers" ]]; then
      if [[ ! -e "$u_home/Pictures/Wallpapers/collection" ]]; then
        run ln -sfn /z/wallpaper-collection "$u_home/Pictures/Wallpapers/collection"
        run chown -h "$nyx_u:$nyx_u" "$u_home/Pictures/Wallpapers/collection"
      fi
      if [[ ! -e "$u_home/Pictures/Wallpapers/video" ]]; then
        run ln -sfn /z/wallpaper-collection/video "$u_home/Pictures/Wallpapers/video"
        run chown -h "$nyx_u:$nyx_u" "$u_home/Pictures/Wallpapers/video"
      fi
    fi

    # Garantizar symlink de efectos Niri y noctalia.kdl
    if [[ -f "$u_home/.config/niri/effects_normal.kdl" && ! -e "$u_home/.config/niri/effects.kdl" ]]; then
      run ln -sfn "$u_home/.config/niri/effects_normal.kdl" "$u_home/.config/niri/effects.kdl"
      run chown -h "$nyx_u:$nyx_u" "$u_home/.config/niri/effects.kdl"
    fi
    if [[ -f "$u_home/.config/niri/colors.kdl" && ! -e "$u_home/.config/niri/noctalia.kdl" ]]; then
      run ln -sfn colors.kdl "$u_home/.config/niri/noctalia.kdl"
      run chown -h "$nyx_u:$nyx_u" "$u_home/.config/niri/noctalia.kdl"
    fi

    # Sembrar paleta inicial Matugen si falta colors.json
    if [[ ! -f "$u_home/.local/state/quickshell/user/generated/nyxuri/colors.json" && -f "$BUILD_DIR/nyxuri/shell/scripts/theme/generate-matugen-colors.sh" ]]; then
      log_change "[CAMBIO] Generando paleta Matugen inicial para '$nyx_u'..."
      CHANGES=$((CHANGES + 1))
      if [[ "$DRY_RUN" == false ]]; then
        wp_img="/z/wallpaper-collection/anime_car_sunset.webp"
        [[ -f "$u_home/Pictures/Wallpapers/fuji_evening.webp" ]] && wp_img="$u_home/Pictures/Wallpapers/fuji_evening.webp"
        sudo -u "$nyx_u" env HOME="$u_home" bash "$BUILD_DIR/nyxuri/shell/scripts/theme/generate-matugen-colors.sh" \
          --image "$wp_img" \
          --mode light \
          --generated-home "$u_home/.local/state/quickshell/user/generated" || true
      fi
    fi
  fi
done

# 4.7 Perfil aislado 'alexsh' (robert-flo/quickshell-dots rama personal sobre Hyprland)
# Delegado a install-alexsh.sh (SSoT compartido con `make install-alexsh`)
if should_manage_user "alexsh" && [[ -x "${SCRIPT_DIR}/install-alexsh.sh" ]]; then
  alex_args=(--embedded)
  [[ "$DRY_RUN" == true ]] && alex_args+=(--dry-run)
  [[ "$SKIP_BUILDS" == true ]] && alex_args+=(--skip-builds)
  INVOKING_USER="$INVOKING_USER" bash "${SCRIPT_DIR}/install-alexsh.sh" "${alex_args[@]}"
fi

if should_manage_user "omarchy-test" && id omarchy-test >/dev/null 2>&1; then
  ot_home="$(getent passwd omarchy-test | cut -d: -f6)"
  if [[ ! -f "$ot_home/.config/hypr/hyprland.lua" && ! -f "$ot_home/.config/hypr/hyprland.conf" ]]; then
    log_change "[CAMBIO] Sembrando entorno default Omarchy Hyprland en 'omarchy-test'..."
    CHANGES=$((CHANGES + 1))
    if [[ "$DRY_RUN" == false ]]; then
      mkdir -p "$ot_home/.config"
      omarchy_src="${OMARCHY_PATH:-/z/fo-omarchy}"
      if [[ -d "$omarchy_src/config/hypr" ]]; then
        cp -r "$omarchy_src/config/hypr" "$ot_home/.config/"
      elif [[ -d "/home/$INVOKING_USER/.config/hypr" ]]; then
        cp -r "/home/$INVOKING_USER/.config/hypr" "$ot_home/.config/"
      fi
      chown -R omarchy-test:omarchy-test "$ot_home"
    fi
  else
    log_ok "[✓] ya el usuario 'omarchy-test' cuenta con su configuración de Hyprland."
  fi
fi

# ==============================================================================
# CAPA 05 y CAPA 07: Suite Neovim Dual (/z/nvims) y forkhub
# ==============================================================================
echo ""
log_info "=== [Capas 05 y 07] Suite Neovim Dual (/z/nvims) y Automatización forkhub ==="

# Sembrar distribuciones Neovim en /z/nvims (rvim, dotfiles-craftzdog:personal -> cvim, nvim2k -> 2kvim)
if [[ ! -d /z/nvims/rvim/.git ]]; then
  log_change "[CAMBIO] Clonando robert-flo/rvim en /z/nvims/rvim..."
  CHANGES=$((CHANGES + 1))
  if [[ "$DRY_RUN" == false ]]; then
    sudo -u "$INVOKING_USER" git clone https://github.com/robert-flo/rvim.git /z/nvims/rvim
    chmod -R g+rwX /z/nvims/rvim
  fi
fi
if [[ ! -d /z/nvims/dotfiles-craftzdog/.git ]]; then
  log_change "[CAMBIO] Clonando robert-flo/dotfiles-craftzdog (personal) en /z/nvims/dotfiles-craftzdog..."
  CHANGES=$((CHANGES + 1))
  if [[ "$DRY_RUN" == false ]]; then
    sudo -u "$INVOKING_USER" git clone -b personal https://github.com/robert-flo/dotfiles-craftzdog.git /z/nvims/dotfiles-craftzdog
    sudo -u "$INVOKING_USER" git -C /z/nvims/dotfiles-craftzdog remote add upstream https://github.com/craftzdog/dotfiles.git || true
    sudo -u "$INVOKING_USER" git -C /z/nvims/dotfiles-craftzdog remote set-url --push upstream DISABLE || true
    chmod -R g+rwX /z/nvims/dotfiles-craftzdog
  fi
fi
if [[ ! -d /z/nvims/nvim2k/.git ]]; then
  log_change "[CAMBIO] Clonando 2KAbhishek/nvim2k en /z/nvims/nvim2k..."
  CHANGES=$((CHANGES + 1))
  if [[ "$DRY_RUN" == false ]]; then
    sudo -u "$INVOKING_USER" git clone https://github.com/2KAbhishek/nvim2k.git /z/nvims/nvim2k
    chmod -R g+rwX /z/nvims/nvim2k
  fi
fi

if [[ -d /z/nvims ]]; then
  if [[ -d /z/nvims/dotfiles-craftzdog/dot_config/nvim && ! -L /z/nvims/cvim ]]; then
    log_change "[CAMBIO] Enlazando /z/nvims/cvim -> dotfiles-craftzdog/dot_config/nvim..."
    CHANGES=$((CHANGES + 1))
    run ln -sfn dotfiles-craftzdog/dot_config/nvim /z/nvims/cvim
  elif [[ -d /z/nvims/dotfiles-craftzdog/.config/nvim && ! -L /z/nvims/cvim ]]; then
    log_change "[CAMBIO] Enlazando /z/nvims/cvim -> dotfiles-craftzdog/.config/nvim..."
    CHANGES=$((CHANGES + 1))
    run ln -sfn dotfiles-craftzdog/.config/nvim /z/nvims/cvim
  fi
  if [[ -d /z/nvims/nvim2k && ! -L /z/nvims/2kvim ]]; then
    log_change "[CAMBIO] Enlazando /z/nvims/2kvim -> nvim2k..."
    CHANGES=$((CHANGES + 1))
    run ln -sfn nvim2k /z/nvims/2kvim
  fi
  if [[ -d /z/nvims/rvim && ! -L /z/nvims/nvim ]]; then
    log_change "[CAMBIO] Enlazando /z/nvims/nvim -> rvim..."
    CHANGES=$((CHANGES + 1))
    run ln -sfn rvim /z/nvims/nvim
  fi
fi

for nv_bin in nvim rvim cvim 2kvim; do
  install_sys_file "/usr/local/bin/${nv_bin}" "0755" "root:root"
done
install_sys_file "/usr/local/bin/craftvim"

install_sys_file "/usr/local/bin/forkhub" "0755" "root:root"
install_sys_file "/etc/systemd/system/forkhub.service" "0644" "root:root"
install_sys_file "/etc/systemd/system/forkhub.timer" "0644" "root:root"

for fk_conf in "$REPO_ROOT"/scripts/forkhub/repos.d/*.conf; do
  [[ -f "$fk_conf" ]] || continue
  install_sys_file "/etc/forkhub/repos.d/$(basename "$fk_conf")" "0664" "root:wheel"
done

# Definición retirada: el fork de wallpapers de Clavis ya no existe y no tiene
# consumidores. Se borra de la flota para que la auditoría no falle al compararlo.
if [[ -e /etc/forkhub/repos.d/wallpaper-clavis.conf ]]; then
  log_change "[CAMBIO] Retirando definición obsoleta /etc/forkhub/repos.d/wallpaper-clavis.conf..."
  CHANGES=$((CHANGES + 1))
  run rm -f /etc/forkhub/repos.d/wallpaper-clavis.conf
fi

# CLI global para onboarding y convergencia
if [[ ! -e /usr/local/bin/omarchy-onboard ]]; then
  log_change "[CAMBIO] Vinculando CLI global omarchy-onboard -> $REPO_ROOT/scripts/omarchy-onboarding/onboard-machine.sh..."
  CHANGES=$((CHANGES + 1))
  run ln -sfn "$REPO_ROOT/scripts/omarchy-onboarding/onboard-machine.sh" /usr/local/bin/omarchy-onboard
fi

if [[ "$DRY_RUN" == false ]]; then
  systemctl daemon-reload
  SYSTEMD_UNITS=(
    forkhub.timer niri-update.timer
    z-perms.service z-perms.timer
    zt-perms.service zt-perms.timer
    z-drive-perms.service z-drive-perms.timer
    z-home-repos-perms.service z-home-repos-perms.timer
    android-sdk-perms.service android-sdk-perms.timer
    android-projects-perms.service android-projects-perms.timer
    rclone-gdrive-mount.service sync-tries-watcher.service
    sync-tries.timer sync-vaughan.timer sync-idalia.timer sync-uploads-gracie.timer
  )
  # vpn-update.timer deshabilitado a propósito hasta configurar una suscripción
  # (`vpn sub add URL`); sin ella el servicio falla cada 6 h. Descomentar al configurarla.
  # should_manage_user "alexsh" && SYSTEMD_UNITS+=(vpn-update.timer)
  should_manage_user "sandbox" && SYSTEMD_UNITS+=(sandbox-btrfs-boot-reset.service)
  for unit_en in "${SYSTEMD_UNITS[@]}"; do
    if ! systemctl is-enabled --quiet "$unit_en" 2>/dev/null; then
      log_change "[CAMBIO] Habilitando unidad systemd $unit_en..."
      CHANGES=$((CHANGES + 1))
      systemctl enable --now "$unit_en" 2>/dev/null || systemctl enable "$unit_en" 2>/dev/null || true
    fi
  done
  if [[ -f /etc/rclone/rclone.conf ]] && ! systemctl is-active --quiet rclone-gdrive-mount.service 2>/dev/null; then
    log_change "[CAMBIO] Iniciando rclone-gdrive-mount.service para FUSE Cloud..."
    CHANGES=$((CHANGES + 1))
    systemctl start rclone-gdrive-mount.service 2>/dev/null || true
  fi
  udevadm control --reload-rules 2>/dev/null || true
fi

echo ""
echo "=========================================================================="
if [[ "$DRY_RUN" == true ]]; then
  echo "Cambios previstos en capas 01-07: $CHANGES"
  log_ok "[✓] Simulación de convergencia de capas completada exitosamente."
else
  echo "Cambios aplicados en capas 01-07: $CHANGES"
  log_ok "[✓] Convergencia integral de la estación de trabajo completada exitosamente."
  echo ""
  echo -e "\033[1;36m┌─────────────────────────────────────────────────────────────────────────┐\033[0m"
  echo -e "\033[1;36m│\033[0m  \033[1;32m🎉 ESTACIÓN CONVERGIDA Y LISTA PARA USAR\033[0m                               \033[1;36m│\033[0m"
  echo -e "\033[1;36m│\033[0m                                                                         \033[1;36m│\033[0m"
  echo -e "\033[1;36m│\033[0m  • \033[1mAcceso Instantáneo Cloud:\033[0m ~/Cloud (FUSE activo, 0 bytes en disco)    \033[1;36m│\033[0m"
  echo -e "\033[1;36m│\033[0m  • \033[1mRéplicas Offline Locales:\033[0m Para sembrar y sincronizar con seguridad:   \033[1;36m│\033[0m"
  echo -e "\033[1;36m│\033[0m    ➔  \033[1;33mmake sync\033[0m                                                          \033[1;36m│\033[0m"
  echo -e "\033[1;36m└─────────────────────────────────────────────────────────────────────────┘\033[0m"
fi
echo "=========================================================================="
