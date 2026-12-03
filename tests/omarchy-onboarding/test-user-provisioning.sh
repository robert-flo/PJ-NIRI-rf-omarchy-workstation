#!/usr/bin/env bash
# ==============================================================================
# test-user-provisioning.sh — Suite autocontenida con stubs para el helper
#                             compartido de provisión sin /etc/skel y wipe seguro
# ==============================================================================
# No requiere privilegios de root ni toca cuentas reales del host.
# Uso:
#   bash tests/omarchy-onboarding/test-user-provisioning.sh
# ==============================================================================

set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
HELPER="${REPO}/scripts/omarchy-onboarding/lib-user-provisioning.sh"

W="$(mktemp -d)"
trap 'rm -rf "$W"' EXIT

FALLOS=0
ok()    { echo "  [OK]   $*"; }
fallo() { echo "  [FALLO] $*"; FALLOS=$((FALLOS + 1)); }

# Preparar entorno aislado con stubs en PATH y /home temporal
STUB_BIN="${W}/bin"
STATE_DIR="${W}/state"
HOME_ROOT="${W}/home"
CALLS_LOG="${STATE_DIR}/calls.log"
PASSWD_DB="${STATE_DIR}/passwd.txt"
SESSIONS_DB="${STATE_DIR}/sessions.txt"
PGREP_STATE="${STATE_DIR}/pgrep_remaining.txt"

mkdir -p "$STUB_BIN" "$STATE_DIR" "$HOME_ROOT"

cat > "${PASSWD_DB}" <<EOF
root:x:0:0:root:/root:/bin/bash
rollo:x:1000:1000:Admin:${HOME_ROOT}/rollo:/bin/bash
niri:x:1002:1002:Niri:${HOME_ROOT}/niri:/bin/bash
niri-test:x:1003:1003:Niri Test:${HOME_ROOT}/niri-test:/bin/bash
niri-upstream:x:1004:1004:Niri Upstream:${HOME_ROOT}/niri-upstream:/bin/bash
nyxuri:x:1005:1005:Nyxuri:${HOME_ROOT}/nyxuri:/bin/bash
nyxuri-upstream:x:1006:1006:Nyxuri Test:${HOME_ROOT}/nyxuri-upstream:/bin/bash
alexsh:x:1010:1010:Alexsh:${HOME_ROOT}/alexsh:/bin/bash
omarchy-test:x:1011:1011:Omarchy Test:${HOME_ROOT}/omarchy-test:/bin/bash
EOF

# --- Stubs ---
cat > "${STUB_BIN}/useradd" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
echo "useradd $*" >> "${TEST_CALLS_LOG}"
exit 0
EOF

cat > "${STUB_BIN}/userdel" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
echo "userdel $*" >> "${TEST_CALLS_LOG}"
echo "ERROR: userdel nunca debe invocarse" >&2
exit 99
EOF

cat > "${STUB_BIN}/loginctl" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
echo "loginctl $*" >> "${TEST_CALLS_LOG}"
if [[ "${1:-}" == "list-sessions" ]]; then
  if [[ -f "${TEST_SESSIONS_DB}" ]]; then
    cat "${TEST_SESSIONS_DB}"
  fi
  exit 0
fi
exit 0
EOF

cat > "${STUB_BIN}/systemctl" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
echo "systemctl $*" >> "${TEST_CALLS_LOG}"
exit 0
EOF

cat > "${STUB_BIN}/pgrep" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
echo "pgrep $*" >> "${TEST_CALLS_LOG}"
if [[ ! -f "${TEST_PGREP_STATE}" ]]; then
  exit 1
fi
val="$(cat "${TEST_PGREP_STATE}")"
if [[ "$val" == "sticky" ]]; then
  echo "42424"
  exit 0
fi
if [[ "$val" =~ ^[0-9]+$ && "$val" -gt 0 ]]; then
  echo $((val - 1)) > "${TEST_PGREP_STATE}"
  echo "4200${val}"
  exit 0
fi
exit 1
EOF

cat > "${STUB_BIN}/getent" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
if [[ "${1:-}" == "passwd" ]]; then
  if [[ $# -eq 1 ]]; then
    cat "${TEST_PASSWD_DB}"
    exit 0
  fi
  user="$2"
  line="$(awk -F: -v u="$user" '$1 == u { print; found=1; exit } END { exit !found }' "${TEST_PASSWD_DB}")" || exit 2
  printf '%s\n' "$line"
  exit 0
fi
exec /usr/bin/getent "$@"
EOF

cat > "${STUB_BIN}/id" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
flag=""
target=""
case "${1:-}" in
  -u|-g|-un|-gn|-nG)
    flag="$1"
    target="${2:-}"
    ;;
  *)
    target="${1:-}"
    ;;
esac

if [[ -z "$target" ]]; then
  target="${TEST_CURRENT_USER:-rollo}"
fi

line="$(awk -F: -v u="$target" '$1 == u { print; found=1; exit } END { exit !found }' "${TEST_PASSWD_DB}")" || exit 1
IFS=: read -r uname _ uid gid _ _ _ <<< "$line"
case "$flag" in
  -u)  printf '%s\n' "$uid" ;;
  -g)  printf '%s\n' "$gid" ;;
  -un) printf '%s\n' "$uname" ;;
  -gn) printf '%s\n' "$uname" ;;
  -nG) printf '%s wheel audio video input storage kvm render adbusers\n' "$uname" ;;
  "")  printf 'uid=%s(%s) gid=%s(%s)\n' "$uid" "$uname" "$gid" "$uname" ;;
esac
EOF

cat > "${STUB_BIN}/install" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
echo "install $*" >> "${TEST_CALLS_LOG}"
# Reconstruir invocación para -d omitiendo -o/-g (no requiere root en pruebas)
is_dir=false
mode=""
args=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    -d) is_dir=true; shift ;;
    -m) mode="$2"; shift 2 ;;
    -o|-g) shift 2 ;;
    *) args+=("$1"); shift ;;
  esac
done
if [[ "$is_dir" == true ]]; then
  if [[ -n "$mode" ]]; then
    exec /usr/bin/install -d -m "$mode" "${args[@]}"
  else
    exec /usr/bin/install -d "${args[@]}"
  fi
fi
exec /usr/bin/install "$@"
EOF

chmod +x "${STUB_BIN}"/*

export PATH="${STUB_BIN}:${PATH}"
export TEST_CALLS_LOG="${CALLS_LOG}"
export TEST_PASSWD_DB="${PASSWD_DB}"
export TEST_SESSIONS_DB="${SESSIONS_DB}"
export TEST_PGREP_STATE="${PGREP_STATE}"
export TEST_CURRENT_USER="rollo"
export UP_HOME_ROOT="${HOME_ROOT}"
export UP_ADMIN_USER="rollo"
export UP_STOP_TIMEOUT="0.25"
export UP_POLL_INTERVAL="0.05"

reset_state() {
  : > "${CALLS_LOG}"
  : > "${SESSIONS_DB}"
  rm -f "${PGREP_STATE}"
}

assert_no_userdel() {
  if grep -q '^userdel ' "${CALLS_LOG}"; then
    fallo "se invocó userdel (prohibido): $(grep '^userdel ' "${CALLS_LOG}")"
  else
    ok "cero invocaciones a userdel"
  fi
}

if [[ ! -f "${HELPER}" ]]; then
  echo "ERROR: Helper no encontrado en ${HELPER}" >&2
  exit 1
fi

# shellcheck source=../../scripts/omarchy-onboarding/lib-user-provisioning.sh
source "${HELPER}"

echo "[1] Creación de usuario nuevo con useradd -M + home vacío 0700 sin /etc/skel"
reset_state
rm -rf "${HOME_ROOT}/perfil-nuevo"
up_create_user_no_skel --shell /bin/bash --groups "wheel,video" "perfil-nuevo"
if grep -q '^useradd -M ' "${CALLS_LOG}"; then
  ok "usó useradd -M"
else
  fallo "no usó useradd -M: $(cat "${CALLS_LOG}")"
fi
if grep -qE '^useradd .* -m( |$)' "${CALLS_LOG}"; then
  fallo "invocó useradd -m (prohibido)"
else
  ok "nunca invocó useradd -m"
fi
if grep -q "install -d -m 0700 -o perfil-nuevo -g perfil-nuevo ${HOME_ROOT}/perfil-nuevo" "${CALLS_LOG}"; then
  ok "invocó install -d -m 0700 -o perfil-nuevo -g perfil-nuevo"
else
  fallo "llamada install inesperada: $(cat "${CALLS_LOG}")"
fi
if [[ -d "${HOME_ROOT}/perfil-nuevo" ]]; then
  ok "home creado en disco"
else
  fallo "home no creado"
fi
if [[ "$(stat -c '%a' "${HOME_ROOT}/perfil-nuevo")" == "700" ]]; then
  ok "permisos exactos 0700"
else
  fallo "permisos inesperados: $(stat -c '%a' "${HOME_ROOT}/perfil-nuevo")"
fi
if [[ -z "$(ls -A "${HOME_ROOT}/perfil-nuevo")" ]]; then
  ok "home completamente vacío (sin /etc/skel)"
else
  fallo "home no está vacío"
fi

echo "[2] Creación con --uid explícito (amnésicos guest/sandbox) también usa useradd -M"
reset_state
rm -rf "${HOME_ROOT}/guest"
up_create_user_no_skel --uid 1500 --shell /bin/bash --groups "render,video" "guest"
if grep -q '^useradd -M -u 1500 -s /bin/bash -G render,video ' "${CALLS_LOG}"; then
  ok "usó useradd -M -u 1500"
else
  fallo "args inesperados: $(cat "${CALLS_LOG}")"
fi
if [[ -d "${HOME_ROOT}/guest" && -z "$(ls -A "${HOME_ROOT}/guest")" ]]; then
  ok "home de guest creado vacío 0700"
else
  fallo "home de guest incorrecto"
fi

echo "[3] Creación en modo --dry-run no muta el sistema"
reset_state
rm -rf "${HOME_ROOT}/simulado"
up_create_user_no_skel --dry-run --groups "wheel" "simulado" >/dev/null
if [[ ! -e "${HOME_ROOT}/simulado" ]]; then
  ok "--dry-run no creó directorio"
else
  fallo "--dry-run creó directorio"
fi
if [[ ! -s "${CALLS_LOG}" ]]; then
  ok "--dry-run no ejecutó useradd ni install"
else
  fallo "--dry-run ejecutó comandos: $(cat "${CALLS_LOG}")"
fi

echo "[4] Bloqueo incondicional sobre root (incluso con FORCE=1 y --dry-run)"
reset_state
set +e
FORCE=1 up_wipe_and_recreate_home --force "root" >/dev/null 2>&1; rc_root=$?
up_wipe_and_recreate_home --dry-run "root" >/dev/null 2>&1; rc_root_dry=$?
set -e
if [[ $rc_root -ne 0 ]]; then
  ok "root bloqueado (exit ${rc_root})"
else
  fallo "root NO fue bloqueado"
fi
if [[ $rc_root_dry -ne 0 ]]; then
  ok "root bloqueado también en --dry-run (exit ${rc_root_dry})"
else
  fallo "root no bloqueado en --dry-run"
fi
if [[ ! -s "${CALLS_LOG}" ]]; then
  ok "sin llamadas mutantes para root"
else
  fallo "llamadas inesperadas para root: $(cat "${CALLS_LOG}")"
fi

echo "[5] Bloqueo incondicional sobre cuenta administradora invocadora (<admin>)"
reset_state
mkdir -p "${HOME_ROOT}/rollo"
printf 'importante\n' > "${HOME_ROOT}/rollo/dato.txt"
set +e
FORCE=1 up_wipe_and_recreate_home --force "rollo" >/dev/null 2>&1; rc_admin=$?
SUDO_USER="rollo" FORCE=1 UP_ADMIN_USER="" up_wipe_and_recreate_home --force "rollo" >/dev/null 2>&1; rc_sudo=$?
set -e
if [[ $rc_admin -ne 0 ]]; then
  ok "admin bloqueado vía UP_ADMIN_USER (exit ${rc_admin})"
else
  fallo "admin NO bloqueado"
fi
if [[ $rc_sudo -ne 0 ]]; then
  ok "admin bloqueado vía SUDO_USER (exit ${rc_sudo})"
else
  fallo "admin NO bloqueado vía SUDO_USER"
fi
if [[ -f "${HOME_ROOT}/rollo/dato.txt" ]]; then
  ok "home de admin intacto"
else
  fallo "home de admin fue alterado"
fi
assert_no_userdel

echo "[6] Aborto limpio ante sesión interactiva activa (sin matar la sesión)"
reset_state
mkdir -p "${HOME_ROOT}/niri-test"
printf 'vivo\n' > "${HOME_ROOT}/niri-test/estado.txt"
cat > "${SESSIONS_DB}" <<'EOF'
3 1003 niri-test - 812 manager - no -
9 1003 niri-test seat0 1500 user tty3 no -
EOF
set +e
up_wipe_and_recreate_home --disposable "niri-test" >/dev/null 2>&1; rc_active=$?
set -e
if [[ $rc_active -ne 0 ]]; then
  ok "abortó ante sesión interactiva activa (exit ${rc_active})"
else
  fallo "no abortó con sesión activa"
fi
if [[ -f "${HOME_ROOT}/niri-test/estado.txt" ]]; then
  ok "home conservado intacto"
else
  fallo "home fue borrado con sesión activa"
fi
if grep -qE '^(systemctl stop|loginctl terminate-user)' "${CALLS_LOG}"; then
  fallo "intentó matar sesión activa: $(cat "${CALLS_LOG}")"
else
  ok "no mató ni detuvo la sesión activa"
fi

echo "[7] Paso limpio cuando solo existe sesión manager de linger + parada de user@<uid>.service + espera a 0 procesos + UID/GID preservado"
reset_state
mkdir -p "${HOME_ROOT}/niri-test/.config"
printf 'viejo\n' > "${HOME_ROOT}/niri-test/.bashrc"
printf 'residuo\n' > "${HOME_ROOT}/niri-test/.config/omarchy.conf"
cat > "${SESSIONS_DB}" <<'EOF'
3 1003 niri-test - 812 manager - no -
EOF
echo "2" > "${PGREP_STATE}"
up_wipe_and_recreate_home --disposable "niri-test" </dev/null >/dev/null
if grep -q '^systemctl stop user@1003\.service$' "${CALLS_LOG}"; then
  ok "detuvo user@1003.service"
else
  fallo "no detuvo user@1003.service: $(cat "${CALLS_LOG}")"
fi
pgrep_count="$(grep -c '^pgrep -u 1003$' "${CALLS_LOG}" || true)"
if [[ "$pgrep_count" -ge 3 ]]; then
  ok "esperó hasta confirmar 0 procesos (${pgrep_count} sondeos pgrep)"
else
  fallo "no esperó a 0 procesos (sondeos: ${pgrep_count})"
fi
if grep -q "install -d -m 0700 -o 1003 -g 1003 ${HOME_ROOT}/niri-test" "${CALLS_LOG}"; then
  ok "recreó home con UID:GID exacto (1003:1003) y 0700"
else
  fallo "install no preservó UID:GID: $(cat "${CALLS_LOG}")"
fi
if [[ -d "${HOME_ROOT}/niri-test" && -z "$(ls -A "${HOME_ROOT}/niri-test")" ]]; then
  ok "home recreado vacío sin /etc/skel"
else
  fallo "home no quedó vacío"
fi
if [[ "$(stat -c '%a' "${HOME_ROOT}/niri-test")" == "700" ]]; then
  ok "permisos 0700 verificados"
else
  fallo "permisos incorrectos"
fi
assert_no_userdel

echo "[8] Aborto seguro si persisten procesos vivos tras timeout (sin borrar home)"
reset_state
mkdir -p "${HOME_ROOT}/niri-test"
printf 'protegido\n' > "${HOME_ROOT}/niri-test/keep.txt"
echo "sticky" > "${PGREP_STATE}"
set +e
up_wipe_and_recreate_home --disposable "niri-test" </dev/null >/dev/null 2>&1; rc_stuck=$?
set -e
if [[ $rc_stuck -ne 0 ]]; then
  ok "abortó ante procesos persistentes (exit ${rc_stuck})"
else
  fallo "no abortó con procesos colgados"
fi
if [[ -f "${HOME_ROOT}/niri-test/keep.txt" ]]; then
  ok "home NO fue borrado al haber procesos colgados"
else
  fallo "borró el home con procesos vivos"
fi
assert_no_userdel

echo "[9] Confirmación [s/N] obligatoria en perfil persistente y bypass con FORCE=1"
reset_state
mkdir -p "${HOME_ROOT}/niri"
printf 'persistente\n' > "${HOME_ROOT}/niri/work.txt"
set +e
up_wipe_and_recreate_home --persistent "niri" <<< "n" >/dev/null 2>&1; rc_no=$?
up_wipe_and_recreate_home --persistent "niri" </dev/null >/dev/null 2>&1; rc_eof=$?
set -e
if [[ $rc_no -ne 0 ]]; then
  ok "rechazó con respuesta 'n' (exit ${rc_no})"
else
  fallo "no rechazó con 'n'"
fi
if [[ $rc_eof -ne 0 ]]; then
  ok "rechazó sin entrada interactiva/EOF (exit ${rc_eof})"
else
  fallo "no rechazó con EOF"
fi
if [[ -f "${HOME_ROOT}/niri/work.txt" ]]; then
  ok "home persistente intacto tras rechazo"
else
  fallo "home alterado tras rechazo"
fi

# Aceptación interactiva 's'
reset_state
up_wipe_and_recreate_home --persistent "niri" <<< "s" >/dev/null
if [[ -d "${HOME_ROOT}/niri" && -z "$(ls -A "${HOME_ROOT}/niri")" ]]; then
  ok "confirmación 's' completó wipe seguro"
else
  fallo "confirmación 's' falló"
fi

# Bypass con FORCE=1 sin stdin
reset_state
printf 'otro\n' > "${HOME_ROOT}/niri/work2.txt"
FORCE=1 up_wipe_and_recreate_home --persistent "niri" </dev/null >/dev/null
if [[ -d "${HOME_ROOT}/niri" && -z "$(ls -A "${HOME_ROOT}/niri")" ]]; then
  ok "FORCE=1 saltó confirmación y completó wipe seguro"
else
  fallo "FORCE=1 falló"
fi
assert_no_userdel

echo "[10] Modo --dry-run en wipe no modifica nada ni ejecuta comandos mutantes"
reset_state
mkdir -p "${HOME_ROOT}/alexsh"
printf 'intocable\n' > "${HOME_ROOT}/alexsh/config.lua"
out_dry="$(up_wipe_and_recreate_home --dry-run --persistent "alexsh" 2>&1)"
if [[ -f "${HOME_ROOT}/alexsh/config.lua" ]]; then
  ok "--dry-run preservó el home existente"
else
  fallo "--dry-run alteró el home"
fi
if grep -qE '^(systemctl |install |userdel )' "${CALLS_LOG}"; then
  fallo "--dry-run ejecutó comandos mutantes: $(cat "${CALLS_LOG}")"
else
  ok "--dry-run no ejecutó systemctl/install/userdel"
fi
if echo "${out_dry}" | grep -q 'systemctl stop user@1010\.service'; then
  ok "--dry-run reportó parada prevista de user@1010.service"
else
  fallo "--dry-run no reportó parada prevista: ${out_dry}"
fi
if echo "${out_dry}" | grep -q "install -d -m 0700 -o 1010 -g 1010 ${HOME_ROOT}/alexsh"; then
  ok "--dry-run reportó recreación prevista 0700 con UID:GID 1010:1010"
else
  fallo "--dry-run no reportó recreación prevista: ${out_dry}"
fi

echo "[11] Idempotencia de up_create_user_no_skel en cuenta existente y validación de flags sin valor"
reset_state
mkdir -p "${HOME_ROOT}/niri"
printf 'keep-idempotent\n' > "${HOME_ROOT}/niri/data.txt"
up_create_user_no_skel --groups "wheel" "niri"
if [[ ! -s "${CALLS_LOG}" ]]; then
  ok "cuenta existente con home: cero llamadas a useradd/install"
else
  fallo "cuenta existente invocó comandos innecesarios: $(cat "${CALLS_LOG}")"
fi
if [[ -f "${HOME_ROOT}/niri/data.txt" ]]; then
  ok "home existente preservado intacto"
else
  fallo "home existente fue alterado"
fi
set +e
up_create_user_no_skel --groups >/dev/null 2>&1; rc_missing_val=$?
set -e
if [[ $rc_missing_val -eq 2 ]]; then
  ok "flag sin argumento rechazado limpiamente (exit 2)"
else
  fallo "flag sin argumento devolvió exit ${rc_missing_val}, se esperaba 2"
fi

CONVERGE_SCRIPT="${REPO}/scripts/omarchy-onboarding/converge-workstation.sh"
ALEXSH_SCRIPT="${REPO}/scripts/omarchy-onboarding/install-alexsh.sh"

echo "[12] Convergencia unificada sin useradd -m + helper compartido + Chezmoi solo en persistentes"
if grep -qE '^[[:space:]]*(run[[:space:]]+)?useradd[[:space:]].*[[:space:]]-m([[:space:]]|$)' "${CONVERGE_SCRIPT}"; then
  fallo "converge-workstation.sh aún invoca useradd -m"
else
  ok "converge-workstation.sh no contiene invocaciones a useradd -m"
fi
if grep -q 'lib-user-provisioning\.sh' "${CONVERGE_SCRIPT}"; then
  ok "converge-workstation.sh carga lib-user-provisioning.sh"
else
  fallo "converge-workstation.sh no carga lib-user-provisioning.sh"
fi
if grep -q 'up_create_user_no_skel' "${CONVERGE_SCRIPT}"; then
  ok "converge-workstation.sh delega creación en up_create_user_no_skel"
else
  fallo "converge-workstation.sh no usa up_create_user_no_skel"
fi
if grep -qE 'wu.*==.*"alexsh"' "${CONVERGE_SCRIPT}"; then
  fallo "converge-workstation.sh aún mantiene bifurcación especial para alexsh"
else
  ok "converge-workstation.sh eliminó la bifurcación especial de alexsh"
fi
if grep -E '^[[:space:]]*DOTFILES_USERS=' "${CONVERGE_SCRIPT}" | grep -qw 'nyxuri-upstream'; then
  fallo "DOTFILES_USERS incluye el desechable nyxuri-upstream"
else
  ok "DOTFILES_USERS excluye los perfiles desechables"
fi
if grep -E '^[[:space:]]*DOTFILES_USERS=' "${CONVERGE_SCRIPT}" | grep -qw 'niri-classic'; then
  ok "DOTFILES_USERS incluye niri-classic (persistente)"
else
  fallo "DOTFILES_USERS no incluye niri-classic"
fi

CLAVIS_SCRIPT="${REPO}/scripts/omarchy-onboarding/install-clavis.sh"
echo "[13] install-alexsh.sh e install-clavis.sh integrados al helper compartido (sin useradd -m ni loginctl terminate-user)"
for inst_s in "${ALEXSH_SCRIPT}" "${CLAVIS_SCRIPT}"; do
  [[ -f "$inst_s" ]] || continue
  inst_name="$(basename "$inst_s")"
  if grep -qE '^[[:space:]]*(run[[:space:]]+)?useradd[[:space:]].*[[:space:]]-[a-zA-Z]*m([[:space:]]|$)' "$inst_s"; then
    fallo "${inst_name} invoca useradd -m"
  else
    ok "${inst_name} no invoca useradd -m"
  fi
  if grep -q 'loginctl terminate-user' "$inst_s"; then
    fallo "${inst_name} aún usa loginctl terminate-user sin espera"
  else
    ok "${inst_name} eliminó loginctl terminate-user"
  fi
  if grep -q 'up_create_user_no_skel' "$inst_s" && grep -q 'up_wipe_and_recreate_home' "$inst_s"; then
    ok "${inst_name} delega creación y --wipe en el helper compartido"
  else
    fallo "${inst_name} no delega creación y --wipe en el helper compartido"
  fi
done

# Stubs extra para ejecutar install-alexsh.sh en --dry-run completamente aislado
cat > "${STUB_BIN}/pacman" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
cat > "${STUB_BIN}/sudo" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
cat > "${STUB_BIN}/timedatectl" <<'EOF'
#!/usr/bin/env bash
echo "UTC"
EOF
cat > "${STUB_BIN}/getcap" <<'EOF'
#!/usr/bin/env bash
echo "/usr/bin/intel_gpu_top cap_perfmon=ep"
EOF
cat > "${STUB_BIN}/rsync" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
cat > "${STUB_BIN}/mise" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
chmod +x "${STUB_BIN}/pacman" "${STUB_BIN}/sudo" "${STUB_BIN}/timedatectl" "${STUB_BIN}/getcap" "${STUB_BIN}/rsync" "${STUB_BIN}/mise"

echo "[14] Funcional: install-alexsh.sh sin --wipe es inocuo y preserva home existente"
reset_state
mkdir -p "${HOME_ROOT}/alexsh"
printf 'keep-alexsh\n' > "${HOME_ROOT}/alexsh/important.lua"
out_alex_nowipe="$(INVOKING_USER="rollo" bash "${ALEXSH_SCRIPT}" --dry-run --skip-builds 2>&1)"
if [[ -f "${HOME_ROOT}/alexsh/important.lua" ]]; then
  ok "sin --wipe preservó /home/alexsh existente"
else
  fallo "sin --wipe alteró /home/alexsh"
fi
if printf '%s\n' "${out_alex_nowipe}" | grep -qE 'rm -rf|systemctl stop user@'; then
  fallo "sin --wipe planeó acciones destructivas: ${out_alex_nowipe}"
else
  ok "sin --wipe no ejecuta ni planea wipe/stop"
fi

echo "[15] Funcional: install-alexsh.sh --wipe delega al helper (sesión activa aborta; manager pasa en --dry-run)"
reset_state
cat > "${SESSIONS_DB}" <<'EOF'
12 1010 alexsh seat0 2040 user tty4 no -
EOF
set +e
out_alex_active="$(INVOKING_USER="rollo" bash "${ALEXSH_SCRIPT}" --wipe --dry-run --skip-builds 2>&1)"
rc_alex_active=$?
set -e
if [[ $rc_alex_active -ne 0 ]]; then
  ok "install-alexsh --wipe abortó ante sesión interactiva activa (exit ${rc_alex_active})"
else
  fallo "install-alexsh --wipe NO abortó con sesión activa: ${out_alex_active}"
fi
if [[ -f "${HOME_ROOT}/alexsh/important.lua" ]]; then
  ok "home de alexsh intacto tras aborto por sesión activa"
else
  fallo "home de alexsh fue modificado tras aborto"
fi

reset_state
cat > "${SESSIONS_DB}" <<'EOF'
11 1010 alexsh - 910 manager - no -
EOF
out_alex_wipe_dry="$(INVOKING_USER="rollo" bash "${ALEXSH_SCRIPT}" --wipe --dry-run --skip-builds 2>&1)"
if printf '%s\n' "${out_alex_wipe_dry}" | grep -q 'systemctl stop user@1010\.service'; then
  ok "install-alexsh --wipe delegó parada ordenada user@1010.service"
else
  fallo "install-alexsh --wipe no delegó parada ordenada: ${out_alex_wipe_dry}"
fi
if printf '%s\n' "${out_alex_wipe_dry}" | grep -q "install -d -m 0700 -o 1010 -g 1010 ${HOME_ROOT}/alexsh"; then
  ok "install-alexsh --wipe planeó recreación vacía 0700 preservando UID:GID 1010:1010"
else
  fallo "install-alexsh --wipe no planeó recreación 0700 UID:GID: ${out_alex_wipe_dry}"
fi
if [[ -f "${HOME_ROOT}/alexsh/important.lua" ]]; then
  ok "install-alexsh --wipe --dry-run no borró archivos reales"
else
  fallo "install-alexsh --wipe --dry-run borró archivos reales"
fi

# Caso cuenta nueva alexsh inexistente en passwd
reset_state
PASSWD_NO_ALEX="${W}/state/passwd_no_alex.txt"
grep -v '^alexsh:' "${PASSWD_DB}" > "${PASSWD_NO_ALEX}"
out_alex_new="$(TEST_PASSWD_DB="${PASSWD_NO_ALEX}" INVOKING_USER="rollo" bash "${ALEXSH_SCRIPT}" --dry-run --skip-builds 2>&1)"
if printf '%s\n' "${out_alex_new}" | grep -q '\[DRY-RUN\] useradd -M '; then
  ok "install-alexsh (cuenta nueva) usa helper con useradd -M"
else
  fallo "install-alexsh (cuenta nueva) no reportó useradd -M: ${out_alex_new}"
fi
if printf '%s\n' "${out_alex_new}" | grep -q 'useradd .*-m '; then
  fallo "install-alexsh (cuenta nueva) usó useradd -m"
else
  ok "install-alexsh (cuenta nueva) nunca usa useradd -m"
fi

REGEN_SCRIPT="${REPO}/scripts/omarchy-onboarding/regen-user.sh"
REPROV_LOG="${STATE_DIR}/reprov.log"
STUB_CONVERGE="${STATE_DIR}/stub-converge.sh"
STUB_ALEXSH="${STATE_DIR}/stub-alexsh.sh"

cat > "${STUB_CONVERGE}" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
echo "converge $*" >> "${TEST_REPROV_LOG}"
EOF
cat > "${STUB_ALEXSH}" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
echo "alexsh $*" >> "${TEST_REPROV_LOG}"
EOF
chmod +x "${STUB_CONVERGE}" "${STUB_ALEXSH}"

export TEST_REPROV_LOG="${REPROV_LOG}"
export UP_CONVERGE_SCRIPT="${STUB_CONVERGE}"
export UP_ALEXSH_SCRIPT="${STUB_ALEXSH}"
export UP_ALLOW_NON_ROOT="1"

reset_regen_state() {
  reset_state
  : > "${REPROV_LOG}"
}

echo "[16] regen-user.sh exige usuario y bloquea root y <admin> incondicionalmente"
reset_regen_state
set +e
bash "${REGEN_SCRIPT}" >/dev/null 2>&1; rc_empty=$?
FORCE=1 bash "${REGEN_SCRIPT}" --force root >/dev/null 2>&1; rc_r_root=$?
FORCE=1 INVOKING_USER="rollo" bash "${REGEN_SCRIPT}" --force rollo >/dev/null 2>&1; rc_r_admin=$?
set -e
if [[ $rc_empty -ne 0 ]]; then
  ok "rechazó invocación sin usuario (exit ${rc_empty})"
else
  fallo "aceptó invocación sin usuario"
fi
if [[ $rc_r_root -ne 0 ]]; then
  ok "bloqueó root incondicionalmente (exit ${rc_r_root})"
else
  fallo "NO bloqueó root"
fi
if [[ $rc_r_admin -ne 0 ]]; then
  ok "bloqueó <admin> incondicionalmente (exit ${rc_r_admin})"
else
  fallo "NO bloqueó <admin>"
fi
if [[ ! -s "${REPROV_LOG}" ]]; then
  ok "no disparó re-aprovisionamiento tras bloqueos"
else
  fallo "disparó re-aprovisionamiento indebido: $(cat "${REPROV_LOG}")"
fi

echo "[17] regen-user.sh aborta ante sesión interactiva activa sin borrar home ni re-aprovisionar"
reset_regen_state
mkdir -p "${HOME_ROOT}/niri-test"
printf 'activo\n' > "${HOME_ROOT}/niri-test/live.txt"
cat > "${SESSIONS_DB}" <<'EOF'
20 1003 niri-test seat0 3001 user tty2 no -
EOF
set +e
bash "${REGEN_SCRIPT}" niri-test >/dev/null 2>&1; rc_r_active=$?
set -e
if [[ $rc_r_active -ne 0 ]]; then
  ok "abortó ante sesión activa (exit ${rc_r_active})"
else
  fallo "no abortó ante sesión activa"
fi
if [[ -f "${HOME_ROOT}/niri-test/live.txt" && ! -s "${REPROV_LOG}" ]]; then
  ok "preservó home y no disparó convergencia"
else
  fallo "alteró home o disparó convergencia con sesión activa"
fi

echo "[18] regen-user.sh en perfil persistente (niri): confirmación [s/N], FORCE=1 y convergencia"
reset_regen_state
mkdir -p "${HOME_ROOT}/niri"
printf 'persist\n' > "${HOME_ROOT}/niri/old.txt"
set +e
bash "${REGEN_SCRIPT}" niri <<< "n" >/dev/null 2>&1; rc_niri_no=$?
set -e
if [[ $rc_niri_no -ne 0 && -f "${HOME_ROOT}/niri/old.txt" && ! -s "${REPROV_LOG}" ]]; then
  ok "rechazó regeneración de niri sin confirmación"
else
  fallo "falló protección interactiva en niri"
fi

reset_regen_state
FORCE=1 bash "${REGEN_SCRIPT}" niri </dev/null >/dev/null
if [[ -d "${HOME_ROOT}/niri" && -z "$(ls -A "${HOME_ROOT}/niri")" && "$(stat -c '%a' "${HOME_ROOT}/niri")" == "700" ]]; then
  ok "FORCE=1 recreó /home/niri vacío 0700"
else
  fallo "FORCE=1 no recreó /home/niri vacío 0700"
fi
if grep -q '^converge --non-interactive' "${REPROV_LOG}" && ! grep -q '^alexsh ' "${REPROV_LOG}"; then
  ok "disparó converge-workstation.sh --non-interactive (y no install-alexsh)"
else
  fallo "re-aprovisionamiento incorrecto para niri: $(cat "${REPROV_LOG}")"
fi
assert_no_userdel

# Perfil desechable puntual sin FORCE=1 no solicita confirmación [s/N]
reset_regen_state
mkdir -p "${HOME_ROOT}/niri-test"
printf 'desechable\n' > "${HOME_ROOT}/niri-test/tmp.txt"
bash "${REGEN_SCRIPT}" niri-test </dev/null >/dev/null
if [[ -d "${HOME_ROOT}/niri-test" && -z "$(ls -A "${HOME_ROOT}/niri-test")" && "$(stat -c '%a' "${HOME_ROOT}/niri-test")" == "700" ]] \
   && grep -q '^converge --non-interactive$' "${REPROV_LOG}"; then
  ok "regen-user.sh en desechable (niri-test) sin FORCE=1 recreó vacío 0700 y lanzó convergencia"
else
  fallo "regen-user.sh en desechable sin FORCE=1 falló: $(cat "${REPROV_LOG}")"
fi

echo "[19] regen-user.sh USER=alexsh delega re-aprovisionamiento a install-alexsh (sin --wipe)"
reset_regen_state
mkdir -p "${HOME_ROOT}/alexsh"
printf 'viejo\n' > "${HOME_ROOT}/alexsh/old.lua"
FORCE=1 bash "${REGEN_SCRIPT}" alexsh </dev/null >/dev/null
if [[ -d "${HOME_ROOT}/alexsh" && -z "$(ls -A "${HOME_ROOT}/alexsh")" && "$(stat -c '%a' "${HOME_ROOT}/alexsh")" == "700" ]]; then
  ok "recreó /home/alexsh vacío 0700 preservando UID/GID"
else
  fallo "no recreó /home/alexsh vacío 0700"
fi
if grep -q '^alexsh' "${REPROV_LOG}" && ! grep -q -- '--wipe' "${REPROV_LOG}" && ! grep -q '^converge ' "${REPROV_LOG}"; then
  ok "delegó en install-alexsh.sh sin --wipe y sin converge-workstation.sh"
else
  fallo "delegación incorrecta para alexsh: $(cat "${REPROV_LOG}")"
fi
assert_no_userdel

echo "[20] regen-user.sh --dry-run no borra el home y propaga --dry-run al re-aprovisionamiento"
reset_regen_state
mkdir -p "${HOME_ROOT}/niri-test"
printf 'keep\n' > "${HOME_ROOT}/niri-test/keep.txt"
bash "${REGEN_SCRIPT}" --dry-run niri-test >/dev/null
if [[ -f "${HOME_ROOT}/niri-test/keep.txt" ]]; then
  ok "--dry-run preservó home de niri-test"
else
  fallo "--dry-run borró home"
fi
if grep -q '^converge --non-interactive --dry-run' "${REPROV_LOG}"; then
  ok "--dry-run propagó --dry-run a converge-workstation.sh"
else
  fallo "--dry-run no propagó --dry-run: $(cat "${REPROV_LOG}")"
fi

echo "[21] regen-user.sh --test-users: aborto atómico si alguno tiene sesión activa, lote completo y convergencia única"
reset_regen_state
for du in niri-test niri-upstream nyxuri nyxuri-upstream omarchy-test; do
  mkdir -p "${HOME_ROOT}/${du}"
  printf 'dirty\n' > "${HOME_ROOT}/${du}/stale.txt"
done
# Sesión interactiva activa en nyxuri-upstream debe abortar TODO el lote antes de tocar ningún home
cat > "${SESSIONS_DB}" <<'EOF'
3 1003 niri-test - 812 manager - no -
21 1009 nyxuri-upstream seat0 3200 user tty5 no -
EOF
set +e
bash "${REGEN_SCRIPT}" --test-users >/dev/null 2>&1; rc_batch_active=$?
set -e
if [[ $rc_batch_active -ne 0 ]]; then
  ok "--test-users abortó cuando nyxuri-upstream tuvo sesión activa (exit ${rc_batch_active})"
else
  fallo "--test-users no abortó ante sesión activa"
fi
all_intact=true
for du in niri-test niri-upstream nyxuri nyxuri-upstream omarchy-test; do
  [[ -f "${HOME_ROOT}/${du}/stale.txt" ]] || all_intact=false
done
if [[ "$all_intact" == true && ! -s "${REPROV_LOG}" ]]; then
  ok "ningún home del lote fue tocado ni se lanzó convergencia tras aborto"
else
  fallo "algún home del lote fue tocado o se lanzó convergencia tras aborto"
fi

# Caso limpio con sesiones manager de linger únicamente
reset_regen_state
cat > "${SESSIONS_DB}" <<'EOF'
3 1003 niri-test - 812 manager - no -
4 1005 nyxuri - 813 manager - no -
5 1009 nyxuri-upstream - 814 manager - no -
EOF
bash "${REGEN_SCRIPT}" --test-users </dev/null >/dev/null
all_clean=true
for du in niri-test niri-upstream nyxuri nyxuri-upstream omarchy-test; do
  if [[ ! -d "${HOME_ROOT}/${du}" || -n "$(ls -A "${HOME_ROOT}/${du}")" || "$(stat -c '%a' "${HOME_ROOT}/${du}")" != "700" ]]; then
    all_clean=false
  fi
done
if [[ "$all_clean" == true ]]; then
  ok "los 6 homes desechables fueron recreados vacíos 0700"
else
  fallo "algún home desechable no quedó vacío 0700"
fi
conv_calls="$(grep -c '^converge --non-interactive$' "${REPROV_LOG}" || true)"
if [[ "$conv_calls" -eq 1 ]]; then
  ok "converge-workstation.sh se invocó exactamente 1 vez al final del lote"
else
  fallo "se esperaba 1 llamada a converge, hubo ${conv_calls}: $(cat "${REPROV_LOG}")"
fi
assert_no_userdel

# Modo --test-users --dry-run
reset_regen_state
printf 'preserve\n' > "${HOME_ROOT}/nyxuri/keep.txt"
bash "${REGEN_SCRIPT}" --test-users --dry-run >/dev/null
if [[ -f "${HOME_ROOT}/nyxuri/keep.txt" ]] && grep -q '^converge --non-interactive --dry-run$' "${REPROV_LOG}"; then
  ok "--test-users --dry-run preservó los homes y propagó --dry-run una vez"
else
  fallo "--test-users --dry-run falló: $(cat "${REPROV_LOG}")"
fi

echo "[22] Makefile expone regen-user y regen-test-users en make help y exige USER= explícito"
help_out="$(make -C "${REPO}" help 2>&1)"
if printf '%s\n' "${help_out}" | grep -q 'regen-user' && printf '%s\n' "${help_out}" | grep -q 'regen-test-users'; then
  ok "make help lista regen-user y regen-test-users"
else
  fallo "make help no lista los nuevos targets"
fi
set +e
make -C "${REPO}" regen-user >/dev/null 2>&1; rc_mk_empty=$?
set -e
if [[ $rc_mk_empty -ne 0 ]]; then
  ok "make regen-user sin USER= falla con exit ${rc_mk_empty} (no hereda \$USER del entorno)"
else
  fallo "make regen-user sin USER= no falló"
fi

echo ""
if [[ $FALLOS -eq 0 ]]; then
  echo "RESULTADO: OK (todas las pruebas pasaron)"
else
  echo "RESULTADO: ${FALLOS} fallo(s)"
  exit 1
fi
