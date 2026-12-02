#!/usr/bin/env bash
# ==============================================================================
# lib-user-provisioning.sh — Helper compartido de provisión sin /etc/skel y
#                            regeneración/wipe seguro preservando UID/GID
# ==============================================================================
# Fuente única de verdad invocada por:
#   - scripts/omarchy-onboarding/converge-workstation.sh
#   - scripts/omarchy-onboarding/install-alexsh.sh
#   - scripts/omarchy-onboarding/regen-user.sh
#
# Garantías:
#   1. Toda cuenta nueva nace con `useradd -M` + directorio personal vacío 0700
#      sin copiar jamás /etc/skel.
#   2. Todo wipe de un home existente bloquea incondicionalmente a `root` y a la
#      cuenta administradora invocadora, aborta ante sesiones interactivas
#      activas (ignorando sesiones `manager` de systemd linger), solicita
#      confirmación `[s/N]` en perfiles persistentes (saltable con FORCE=1 /
#      --force), detiene ordenadamente `user@<uid>.service` esperando hasta 0
#      procesos vivos del UID, y preserva estrictamente la cuenta y su UID/GID
#      (prohibido invocar `userdel`).
# ==============================================================================

set -euo pipefail

if [[ -n "${_LIB_USER_PROVISIONING_LOADED:-}" ]]; then
  return 0
fi
_LIB_USER_PROVISIONING_LOADED=1

# Lote canónico de cuentas desechables / de prueba
readonly UP_DISPOSABLE_USERS=(
  "niri-test"
  "niri-upstream"
  "nyxuri"
  "nyxuri-test"
  "nyxuri-legacy"
  "omarchy-test"
)

# Variables configurables (útiles también como costuras de prueba)
UP_HOME_ROOT="${UP_HOME_ROOT:-/home}"
UP_STOP_TIMEOUT="${UP_STOP_TIMEOUT:-15}"
UP_POLL_INTERVAL="${UP_POLL_INTERVAL:-0.2}"

_up_log_info() {
  if declare -F log_info >/dev/null 2>&1; then
    log_info "$@"
  else
    printf '[INFO] %s\n' "$*"
  fi
}

_up_log_err() {
  if declare -F log_err >/dev/null 2>&1; then
    log_err "$@"
  else
    printf '[ERROR] %s\n' "$*" >&2
  fi
}

_up_validate_username() {
  local user="$1"
  if [[ -z "$user" || "$user" == "." || "$user" == ".." || "$user" == */* ]]; then
    _up_log_err "Nombre de usuario inválido: '${user}'."
    return 1
  fi
  if [[ ! "$user" =~ ^[a-zA-Z0-9._-]+$ ]]; then
    _up_log_err "Nombre de usuario con caracteres no permitidos: '${user}'."
    return 1
  fi
  return 0
}

# Devuelve 0 si el usuario pertenece al lote desechable canónico; 1 en caso contrario.
up_is_disposable_user() {
  local target="$1"
  local u
  for u in "${UP_DISPOSABLE_USERS[@]}"; do
    if [[ "$u" == "$target" ]]; then
      return 0
    fi
  done
  return 1
}

# Resuelve el nombre de la cuenta administradora invocadora.
up_resolve_admin_user() {
  local explicit_admin="${1:-}"
  if [[ -n "$explicit_admin" ]]; then
    printf '%s\n' "$explicit_admin"
    return 0
  fi
  if [[ -n "${UP_ADMIN_USER:-}" ]]; then
    printf '%s\n' "${UP_ADMIN_USER}"
    return 0
  fi
  if [[ -n "${SUDO_USER:-}" && "${SUDO_USER}" != "root" ]]; then
    printf '%s\n' "${SUDO_USER}"
    return 0
  fi
  if [[ -n "${INVOKING_USER:-}" && "${INVOKING_USER}" != "root" ]]; then
    printf '%s\n' "${INVOKING_USER}"
    return 0
  fi
  local cur_user
  cur_user="$(id -un 2>/dev/null || true)"
  if [[ -n "$cur_user" && "$cur_user" != "root" ]]; then
    printf '%s\n' "$cur_user"
    return 0
  fi
  local cand
  while IFS= read -r cand; do
    [[ -n "$cand" ]] || continue
    if ! up_is_disposable_user "$cand"; then
      printf '%s\n' "$cand"
      return 0
    fi
  done < <(getent passwd 2>/dev/null | awk -F: '$3 >= 1000 && $3 < 60000 { print $1 }' || true)
}

# Devuelve 0 si la cuenta está protegida (bloqueo incondicional), 1 si puede operarse.
up_is_protected_user() {
  local target="$1"
  local explicit_admin="${2:-}"

  if [[ -z "$target" || "$target" == "root" ]]; then
    return 0
  fi

  local resolved_admin
  resolved_admin="$(up_resolve_admin_user "$explicit_admin")"
  if [[ -n "$resolved_admin" && "$target" == "$resolved_admin" ]]; then
    return 0
  fi
  if [[ -n "${SUDO_USER:-}" && "$target" == "${SUDO_USER}" ]]; then
    return 0
  fi
  if [[ -n "${INVOKING_USER:-}" && "$target" == "${INVOKING_USER}" ]]; then
    return 0
  fi

  local target_uid
  target_uid="$(id -u "$target" 2>/dev/null || true)"
  if [[ "$target_uid" == "0" ]]; then
    return 0
  fi

  return 1
}

# Verifica si existen sesiones interactivas activas vía loginctl.
# Ignora sesiones de clase `manager` / `manager-early` (propias de systemd linger).
# Códigos de salida:
#   0 = existe sesión interactiva activa (debe abortar)
#   1 = no existe sesión interactiva activa (seguro continuar)
#   2 = error al consultar loginctl (fallar seguro)
up_has_active_interactive_session() {
  local user="$1"
  local sessions_out

  if ! command -v loginctl >/dev/null 2>&1; then
    _up_log_err "No se encontró 'loginctl' para verificar sesiones activas de '${user}'."
    return 2
  fi

  if ! sessions_out="$(loginctl list-sessions --no-legend 2>/dev/null)"; then
    _up_log_err "No se pudo consultar 'loginctl list-sessions' para '${user}'."
    return 2
  fi

  local line sid suser sclass nf
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    read -r sid _ suser _ _ sclass _ <<< "$line"
    [[ "$suser" == "$user" ]] || continue

    nf="$(printf '%s\n' "$line" | awk '{ print NF }')"
    if (( nf < 6 )); then
      sclass="$(loginctl show-session "$sid" -p Class --value 2>/dev/null || true)"
    fi
    if [[ "$sclass" != "manager" && "$sclass" != "manager-early" ]]; then
      return 0
    fi
  done <<< "$sessions_out"

  return 1
}

# Crea un directorio personal vacío con permisos 0700 sin copiar /etc/skel.
# Uso: up_ensure_empty_home [--dry-run] [--owner <o>] [--group <g>] <home_dir>
up_ensure_empty_home() {
  local dry_run=false
  local owner=""
  local group=""
  local home_dir=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -n|--dry-run)
        dry_run=true
        shift
        ;;
      --owner)
        [[ $# -ge 2 ]] || { _up_log_err "up_ensure_empty_home: --owner requiere un valor."; return 2; }
        owner="$2"
        shift 2
        ;;
      --group)
        [[ $# -ge 2 ]] || { _up_log_err "up_ensure_empty_home: --group requiere un valor."; return 2; }
        group="$2"
        shift 2
        ;;
      --)
        shift
        break
        ;;
      -*)
        _up_log_err "up_ensure_empty_home: opción desconocida '$1'."
        return 2
        ;;
      *)
        home_dir="$1"
        shift
        ;;
    esac
  done

  if [[ -z "$home_dir" && $# -gt 0 ]]; then
    home_dir="$1"
  fi
  if [[ -z "$home_dir" || -z "$owner" || -z "$group" ]]; then
    _up_log_err "up_ensure_empty_home: requiere --owner, --group y <home_dir>."
    return 2
  fi

  if [[ "$dry_run" == true ]]; then
    printf '[DRY-RUN] install -d -m 0700 -o %s -g %s %s\n' "$owner" "$group" "$home_dir"
    return 0
  fi

  install -d -m 0700 -o "$owner" -g "$group" "$home_dir"
}

# Crea una cuenta nueva con `useradd -M` y directorio personal vacío 0700 sin /etc/skel.
# Idempotente: si la cuenta ya existe, no invoca useradd y solo crea el home si falta.
# Uso: up_create_user_no_skel [--dry-run] [--uid <uid>] [--shell <shell>] [--groups <csv>] [--home <dir>] <user>
up_create_user_no_skel() {
  local dry_run=false
  local uid=""
  local shell="/bin/bash"
  local groups=""
  local home_dir=""
  local user=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -n|--dry-run)
        dry_run=true
        shift
        ;;
      --uid)
        [[ $# -ge 2 ]] || { _up_log_err "up_create_user_no_skel: --uid requiere un valor."; return 2; }
        uid="$2"
        shift 2
        ;;
      --shell)
        [[ $# -ge 2 ]] || { _up_log_err "up_create_user_no_skel: --shell requiere un valor."; return 2; }
        shell="$2"
        shift 2
        ;;
      --groups)
        [[ $# -ge 2 ]] || { _up_log_err "up_create_user_no_skel: --groups requiere un valor."; return 2; }
        groups="$2"
        shift 2
        ;;
      --home)
        [[ $# -ge 2 ]] || { _up_log_err "up_create_user_no_skel: --home requiere un valor."; return 2; }
        home_dir="$2"
        shift 2
        ;;
      --)
        shift
        break
        ;;
      -*)
        _up_log_err "up_create_user_no_skel: opción desconocida '$1'."
        return 2
        ;;
      *)
        user="$1"
        shift
        ;;
    esac
  done

  if [[ -z "$user" && $# -gt 0 ]]; then
    user="$1"
  fi
  _up_validate_username "$user" || return 1

  if [[ -z "$home_dir" ]]; then
    home_dir="${UP_HOME_ROOT%/}/${user}"
  fi

  if id "$user" >/dev/null 2>&1; then
    local existing_home
    existing_home="$(getent passwd "$user" 2>/dev/null | cut -d: -f6 || true)"
    existing_home="${existing_home:-$home_dir}"
    if [[ ! -d "$existing_home" ]]; then
      if [[ "$dry_run" == true ]]; then
        up_ensure_empty_home --dry-run --owner "$user" --group "$user" "$existing_home"
      else
        up_ensure_empty_home --owner "$user" --group "$user" "$existing_home"
      fi
    fi
    return 0
  fi

  local -a cmd=(useradd -M)
  if [[ -n "$uid" ]]; then
    cmd+=(-u "$uid")
  fi
  if [[ -n "$shell" ]]; then
    cmd+=(-s "$shell")
  fi
  if [[ -n "$groups" ]]; then
    cmd+=(-G "$groups")
  fi
  cmd+=(-d "$home_dir" "$user")

  if [[ "$dry_run" == true ]]; then
    printf '[DRY-RUN] %s\n' "${cmd[*]}"
    up_ensure_empty_home --dry-run --owner "$user" --group "$user" "$home_dir"
    return 0
  fi

  "${cmd[@]}"
  up_ensure_empty_home --owner "$user" --group "$user" "$home_dir"
}

# Detiene ordenadamente user@<uid>.service y espera acotadamente hasta 0 procesos vivos del UID.
# Uso: up_stop_user_manager_and_wait [--dry-run] <uid>
up_stop_user_manager_and_wait() {
  local dry_run=false
  local uid=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -n|--dry-run)
        dry_run=true
        shift
        ;;
      -*)
        _up_log_err "up_stop_user_manager_and_wait: opción desconocida '$1'."
        return 2
        ;;
      *)
        uid="$1"
        shift
        ;;
    esac
  done

  if [[ -z "$uid" || ! "$uid" =~ ^[0-9]+$ || "$uid" == "0" ]]; then
    _up_log_err "UID inválido para detención de user@.service: '${uid}'."
    return 1
  fi

  if [[ "$dry_run" == true ]]; then
    printf '[DRY-RUN] systemctl stop user@%s.service\n' "$uid"
    printf '[DRY-RUN] Esperaría hasta confirmar 0 procesos vivos para UID %s (timeout=%ss)\n' "$uid" "${UP_STOP_TIMEOUT}"
    return 0
  fi

  systemctl stop "user@${uid}.service" 2>/dev/null || true

  local max_attempts attempt=0
  max_attempts="$(awk -v t="${UP_STOP_TIMEOUT}" -v i="${UP_POLL_INTERVAL}" '
    BEGIN {
      if (i <= 0) i = 0.2
      n = int(t / i)
      if (n < 1) n = 1
      print n
    }
  ')"

  while pgrep -u "$uid" >/dev/null 2>&1; do
    if (( attempt >= max_attempts )); then
      local remaining
      remaining="$(pgrep -u "$uid" 2>/dev/null | tr '\n' ' ' || true)"
      _up_log_err "ABORTAR: persisten procesos vivos del UID ${uid} tras detener user@${uid}.service (PIDs: ${remaining}). No se borró el directorio personal."
      return 1
    fi
    sleep "${UP_POLL_INTERVAL}"
    attempt=$((attempt + 1))
  done

  return 0
}

# Ejecuta wipe y recreación segura del directorio personal preservando estrictamente la cuenta y su UID/GID.
# Uso: up_wipe_and_recreate_home [--dry-run] [--force] [--persistent|--disposable] [--admin <admin>] <user>
up_wipe_and_recreate_home() {
  local dry_run=false
  local force=false
  local profile_kind=""
  local explicit_admin=""
  local user=""

  if [[ "${FORCE:-0}" == "1" || "${FORCE:-false}" == "true" ]]; then
    force=true
  fi

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -n|--dry-run)
        dry_run=true
        shift
        ;;
      -f|--force)
        force=true
        shift
        ;;
      --persistent)
        profile_kind="persistent"
        shift
        ;;
      --disposable)
        profile_kind="disposable"
        shift
        ;;
      --admin)
        [[ $# -ge 2 ]] || { _up_log_err "up_wipe_and_recreate_home: --admin requiere un valor."; return 2; }
        explicit_admin="$2"
        shift 2
        ;;
      --)
        shift
        break
        ;;
      -*)
        _up_log_err "up_wipe_and_recreate_home: opción desconocida '$1'."
        return 2
        ;;
      *)
        user="$1"
        shift
        ;;
    esac
  done

  if [[ -z "$user" && $# -gt 0 ]]; then
    user="$1"
  fi
  _up_validate_username "$user" || return 1

  # 1. Bloqueo incondicional sobre root y la cuenta administradora invocadora
  if up_is_protected_user "$user" "$explicit_admin"; then
    _up_log_err "BLOQUEADO: no se permite regenerar ni borrar el directorio personal de '${user}' (cuenta protegida: root o administrador invocador)."
    return 1
  fi

  # 2. Verificar existencia de la cuenta y resolver UID, GID y home (preservación estricta, nunca userdel)
  local passwd_entry uid gid home_dir
  if ! passwd_entry="$(getent passwd "$user" 2>/dev/null)" || [[ -z "$passwd_entry" ]]; then
    _up_log_err "La cuenta '${user}' no existe en el sistema."
    return 1
  fi

  uid="$(id -u "$user")"
  gid="$(id -g "$user")"
  home_dir="$(printf '%s\n' "$passwd_entry" | cut -d: -f6)"

  if [[ -z "$uid" || "$uid" == "0" ]]; then
    _up_log_err "BLOQUEADO: UID inválido o privilegiado (${uid}) para '${user}'."
    return 1
  fi

  local safe_root="${UP_HOME_ROOT%/}"
  if [[ -z "$home_dir" || "$home_dir" == "/" || "$home_dir" == "/root" || "$home_dir" == "$safe_root" || "$home_dir" != "${safe_root}/"* ]]; then
    _up_log_err "BLOQUEADO: directorio personal '${home_dir}' fuera de la raíz segura '${safe_root}/' para '${user}'."
    return 1
  fi

  # 3. Verificación de sesiones interactivas activas (ignorando sesiones `manager` de linger)
  local sess_rc=0
  up_has_active_interactive_session "$user" || sess_rc=$?
  if [[ "$sess_rc" -eq 0 ]]; then
    _up_log_err "ABORTAR: hay una sesión interactiva activa de '${user}'. Cerrá su sesión antes de regenerar su directorio personal."
    return 1
  elif [[ "$sess_rc" -ne 1 ]]; then
    _up_log_err "ABORTAR: no se pudo confirmar ausencia de sesiones activas para '${user}'."
    return 1
  fi

  # 4. Confirmación interactiva [s/N] obligatoria para perfiles persistentes (saltable solo con FORCE=1 / --force)
  local is_persistent=true
  if [[ "$profile_kind" == "disposable" ]]; then
    is_persistent=false
  elif [[ "$profile_kind" == "persistent" ]]; then
    is_persistent=true
  elif up_is_disposable_user "$user"; then
    is_persistent=false
  fi

  if [[ "$is_persistent" == true && "$force" == false ]]; then
    if [[ "$dry_run" == true ]]; then
      _up_log_info "[DRY-RUN] Requeriría confirmación interactiva [s/N] (o FORCE=1) para perfil persistente '${user}'."
    else
      local reply=""
      read -r -p "¿Confirmás borrar y recrear vacío ${home_dir} del perfil persistente '${user}' (UID ${uid}:${gid}, preservando cuenta)? [s/N]: " reply || reply=""
      if [[ ! "$reply" =~ ^([sS]|[sS][iI]|[yY]|[yY][eE][sS])$ ]]; then
        _up_log_err "Regeneración cancelada por el usuario para el perfil persistente '${user}'."
        return 1
      fi
    fi
  fi

  # 5. Detención ordenada de user@<uid>.service y espera acotada hasta 0 procesos vivos del UID
  if [[ "$dry_run" == true ]]; then
    up_stop_user_manager_and_wait --dry-run "$uid"
    printf '[DRY-RUN] rm -rf -- %s\n' "$home_dir"
    up_ensure_empty_home --dry-run --owner "$uid" --group "$gid" "$home_dir"
    return 0
  fi

  up_stop_user_manager_and_wait "$uid" || return 1

  # 6. Borrar únicamente /home/<u> y recrear vacío 0700 dueño uid:gid sin /etc/skel (nunca userdel)
  rm -rf -- "$home_dir"
  up_ensure_empty_home --owner "$uid" --group "$gid" "$home_dir"
}
