#!/usr/bin/env bash
# ==============================================================================
# regen-user.sh — Regeneración explícita y segura de directorios personales
#                 sin /etc/skel, preservando UID/GID y re-aprovisionando
# ==============================================================================
# Punto de entrada invocado por:
#   - make regen-user USER=<u> [FORCE=1] [DRY_RUN=1]
#   - make regen-test-users [DRY_RUN=1]
#
# Garantías (delegadas en lib-user-provisioning.sh):
#   - Bloqueo incondicional sobre `root` y la cuenta administradora invocadora.
#   - Aborto inmediato ante sesiones interactivas activas (ignorando `manager`).
#   - Confirmación `[s/N]` obligatoria en cuentas persistentes (bypass FORCE=1).
#   - Parada ordenada de `user@<uid>.service` + espera acotada hasta 0 procesos.
#   - Preservación absoluta de la cuenta y su UID/GID (nunca `userdel`).
#   - Recreación de `/home/<u>` vacío 0700 sin `/etc/skel` + re-aprovisionamiento
#     canónico (`alexsh` -> `install-alexsh.sh`; resto -> `converge-workstation.sh`).
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=lib-user-provisioning.sh
source "${SCRIPT_DIR}/lib-user-provisioning.sh"

CONVERGE_BIN="${UP_CONVERGE_SCRIPT:-${SCRIPT_DIR}/converge-workstation.sh}"
ALEXSH_BIN="${UP_ALEXSH_SCRIPT:-${SCRIPT_DIR}/install-alexsh.sh}"

DRY_RUN=false
FORCE_REGEN=false
SKIP_BUILDS=false
BATCH_TEST_USERS=false
TARGET_USER=""

if [[ "${FORCE:-0}" == "1" || "${FORCE:-false}" == "true" ]]; then
  FORCE_REGEN=true
fi

show_help() {
  cat <<'EOF'
Uso:
  sudo ./scripts/omarchy-onboarding/regen-user.sh [opciones] <usuario>
  sudo ./scripts/omarchy-onboarding/regen-user.sh --test-users [opciones]

Opciones:
  --test-users     Regenera el lote completo de cuentas desechables:
                   (niri-test, niri-upstream, nyxuri, nyxuri-test, nyxuri-legacy, omarchy-test)
  -f, --force      Omite la confirmación interactiva [s/N] en cuentas persistentes (equivalente a FORCE=1)
  -n, --dry-run    Simula todas las comprobaciones y acciones sin modificar el sistema
  --skip-builds    Reenvía --skip-builds al re-aprovisionamiento
  -h, --help       Muestra esta ayuda
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --test-users)
      BATCH_TEST_USERS=true
      shift
      ;;
    -f|--force)
      FORCE_REGEN=true
      shift
      ;;
    -n|--dry-run)
      DRY_RUN=true
      shift
      ;;
    --skip-builds)
      SKIP_BUILDS=true
      shift
      ;;
    -h|--help)
      show_help
      exit 0
      ;;
    --)
      shift
      break
      ;;
    -*)
      echo "[ERROR] Opción desconocida: $1" >&2
      show_help >&2
      exit 2
      ;;
    *)
      if [[ -n "$TARGET_USER" ]]; then
        echo "[ERROR] Se recibió más de un usuario posicional: '${TARGET_USER}' y '$1'." >&2
        exit 2
      fi
      TARGET_USER="$1"
      shift
      ;;
  esac
done

if [[ $# -gt 0 ]]; then
  if [[ -n "$TARGET_USER" || $# -gt 1 ]]; then
    echo "[ERROR] Se recibió más de un usuario posicional." >&2
    exit 2
  fi
  TARGET_USER="$1"
fi

if [[ "$BATCH_TEST_USERS" == true && -n "$TARGET_USER" ]]; then
  echo "[ERROR] No combinés --test-users con un usuario puntual ('${TARGET_USER}')." >&2
  exit 2
fi

if [[ "$BATCH_TEST_USERS" == false && -z "$TARGET_USER" ]]; then
  echo "[ERROR] Debes especificar un usuario o --test-users." >&2
  show_help >&2
  exit 2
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

log_info() { echo -e "${C_INFO}[INFO]${C_RESET} $*"; }
log_ok()   { echo -e "${C_OK}[✓]${C_RESET} $*"; }
log_warn() { echo -e "${C_WARN}[WARN]${C_RESET} $*" >&2; }
log_err()  { echo -e "${C_ERR}[ERROR]${C_RESET} $*" >&2; }

if [[ "$DRY_RUN" == false && $EUID -ne 0 && "${UP_ALLOW_NON_ROOT:-0}" != "1" ]]; then
  log_err "Ejecuta este script con sudo: sudo $0 $*"
  exit 1
fi

INVOKING_USER="$(up_resolve_admin_user "${INVOKING_USER:-}")"

run_convergence() {
  local -a conv_args=(--non-interactive)
  [[ "$DRY_RUN" == true ]] && conv_args+=(--dry-run)
  [[ "$SKIP_BUILDS" == true ]] && conv_args+=(--skip-builds)
  log_info "Ejecutando re-aprovisionamiento canónico vía $(basename "$CONVERGE_BIN") (${conv_args[*]})..."
  INVOKING_USER="$INVOKING_USER" bash "$CONVERGE_BIN" "${conv_args[@]}"
}

run_alexsh_reprovision() {
  local -a alex_args=()
  [[ "$DRY_RUN" == true ]] && alex_args+=(--dry-run)
  [[ "$SKIP_BUILDS" == true ]] && alex_args+=(--skip-builds)
  log_info "Ejecutando re-aprovisionamiento canónico de 'alexsh' vía $(basename "$ALEXSH_BIN")..."
  INVOKING_USER="$INVOKING_USER" bash "$ALEXSH_BIN" "${alex_args[@]}"
}

if [[ "$BATCH_TEST_USERS" == true ]]; then
  log_info "Iniciando regeneración segura del lote desechable: ${UP_DISPOSABLE_USERS[*]} (dry-run=${DRY_RUN})..."

  # Fase 1: Preflight atómico — verificar sesiones activas en todo el lote ANTES de tocar ningún home
  existing_batch=()
  active_users=()
  for u in "${UP_DISPOSABLE_USERS[@]}"; do
    if ! id "$u" >/dev/null 2>&1; then
      log_warn "La cuenta desechable '${u}' aún no existe; será creada por la convergencia final sin /etc/skel."
      continue
    fi
    if up_is_protected_user "$u" "$INVOKING_USER"; then
      log_err "BLOQUEADO: '${u}' está marcada como protegida; abortando lote."
      exit 1
    fi
    sess_rc=0
    up_has_active_interactive_session "$u" || sess_rc=$?
    if [[ "$sess_rc" -eq 0 ]]; then
      active_users+=("$u")
    elif [[ "$sess_rc" -ne 1 ]]; then
      log_err "ABORTAR: no se pudo verificar sesiones activas para '${u}'."
      exit 1
    fi
    existing_batch+=("$u")
  done

  if [[ ${#active_users[@]} -gt 0 ]]; then
    log_err "ABORTAR: existen sesiones interactivas activas en el lote desechable (${active_users[*]}). No se borró ningún directorio personal ni se cerró ninguna sesión."
    exit 1
  fi

  # Fase 2: Limpieza segura y recreación vacía 0700 preservando UID/GID de cada cuenta existente
  for u in "${existing_batch[@]}"; do
    log_info "Regenerando directorio personal de '${u}' (preservando UID/GID, sin /etc/skel)..."
    wipe_args=(--disposable --admin "$INVOKING_USER")
    [[ "$DRY_RUN" == true ]] && wipe_args+=(--dry-run)
    up_wipe_and_recreate_home "${wipe_args[@]}" "$u"
  done

  # Fase 3: Convergencia completa una sola vez al final
  run_convergence
  log_ok "Regeneración del lote desechable completada (dry-run=${DRY_RUN})."
  exit 0
fi

# Modo usuario puntual
log_info "Iniciando regeneración segura de '${TARGET_USER}' (dry-run=${DRY_RUN}, force=${FORCE_REGEN})..."
wipe_args=(--admin "$INVOKING_USER")
[[ "$DRY_RUN" == true ]] && wipe_args+=(--dry-run)
[[ "$FORCE_REGEN" == true ]] && wipe_args+=(--force)
up_wipe_and_recreate_home "${wipe_args[@]}" "$TARGET_USER"

if [[ "$TARGET_USER" == "alexsh" ]]; then
  run_alexsh_reprovision
else
  run_convergence
fi

log_ok "Regeneración de '${TARGET_USER}' completada (dry-run=${DRY_RUN})."
