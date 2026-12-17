#!/usr/bin/env bash
#
# test-entrega-inventario-keys.sh: pruebas de entrega y retiro por usuario del
# inventario haku-keys al desbloquear (Spec #237, Issues #239 y #240).
#
# Prueba únicamente la interfaz pública (desbloquear-secretos.sh descifrando un
# paquete falso creado con cifrar-secretos.sh) usando homes falsos y stubs en
# PATH. No toca /home/*, /etc/skel, /etc/rclone ni secretos reales.
#
#   bash tests/secrets/test-entrega-inventario-keys.sh

set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
S="$REPO/scripts/secrets"
export AGE_PASSPHRASE="frase-de-prueba-no-real"
export XDG_CACHE_HOME
export USER="rollo"
unset SUDO_USER || true

contar_shm() {
    local count=0 p
    for p in /dev/shm/secrets-*; do
        [[ -e "$p" ]] && count=$((count + 1))
    done
    echo "$count"
}

W="$(mktemp -d)"
trap 'rm -rf "$W"' EXIT
XDG_CACHE_HOME="$W/cache"
SHM_ANTES="$(contar_shm)"
FALLOS=0

ok()    { echo "  [OK]    $*"; }
fallo() { echo "  [FALLO] $*"; FALLOS=$((FALLOS + 1)); }

# Entorno aislado con stubs en PATH y homes/skel falsos
STUB_BIN="$W/bin"
STATE_DIR="$W/state"
HOME_ROOT="$W/home"
CUSTOM_HOME="$W/custom-homes/customuser"
ROOT_HOME="$W/root-home"
SKEL_DIR="$W/skel"
PASSWD_DB="$STATE_DIR/passwd.txt"
SUDO_LOG="$STATE_DIR/sudo.log"

mkdir -p "$STUB_BIN" "$STATE_DIR" "$HOME_ROOT"/{niri,niri-classic,nyxuri,rollo} "$CUSTOM_HOME" "$ROOT_HOME" "$SKEL_DIR"
: > "$SUDO_LOG"

cat > "$PASSWD_DB" <<EOF
root:x:0:0:root:${ROOT_HOME}:/bin/bash
daemon:x:2:2:daemon:/sbin:/usr/bin/nologin
rollo:x:1000:1000:Admin:${HOME_ROOT}/rollo:/bin/bash
niri:x:1002:1002:Niri:${HOME_ROOT}/niri:/bin/bash
niri-classic:x:1003:1003:Niri Classic:${HOME_ROOT}/niri-classic:/bin/bash
nyxuri:x:1005:1005:Nyxuri:${HOME_ROOT}/nyxuri:/bin/bash
customuser:x:1010:1010:Custom User:${CUSTOM_HOME}:/bin/bash
nobody:x:65534:65534:Nobody:/:/usr/bin/nologin
EOF

# --- Stubs ---
cat > "$STUB_BIN/getent" <<'EOF'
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

cat > "$STUB_BIN/id" <<'EOF'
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
    target="${USER:-rollo}"
fi
line="$(awk -F: -v u="$target" '$1 == u { print; found=1; exit } END { exit !found }' "${TEST_PASSWD_DB}")" || exit 1
IFS=: read -r uname _ uid gid _ _ _ <<< "$line"
case "$flag" in
    -u)  printf '%s\n' "$uid" ;;
    -g)  printf '%s\n' "$gid" ;;
    -un) printf '%s\n' "$uname" ;;
    -gn) printf '%s\n' "$uname" ;;
    -nG) printf '%s wheel\n' "$uname" ;;
    "")  printf 'uid=%s(%s) gid=%s(%s)\n' "$uid" "$uname" "$gid" "$uname" ;;
esac
EOF

cat > "$STUB_BIN/rclone" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF

cat > "$STUB_BIN/gh" <<'EOF'
#!/usr/bin/env bash
echo "Logged in to github.com account test-user"
exit 0
EOF

cat > "$STUB_BIN/sudo" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" >> "${TEST_SUDO_LOG}"
cmd="$1"
shift

# Salvaguarda estricta: nunca tocar rutas reales del host fuera del sandbox
for arg in "$@"; do
    case "$arg" in
        /*)
            if [[ "$arg" == "${TEST_SANDBOX_ROOT}"* || "$arg" == /dev/shm/secrets-* ]]; then
                continue
            fi
            if [[ "$cmd" == "ln" && "$arg" == "/etc/rclone/rclone.conf" ]]; then
                continue
            fi
            echo "ERROR: sudo stub bloqueó ruta fuera del sandbox: $cmd $*" >&2
            exit 99
            ;;
    esac
done

case "$cmd" in
    chown)
        exit 0
        ;;
    test)
        test "$@"
        exit $?
        ;;
    install)
        args=()
        while [[ $# -gt 0 ]]; do
            case "$1" in
                -o|-g)
                    shift 2
                    ;;
                --owner=*|--group=*)
                    shift
                    ;;
                *)
                    args+=("$1")
                    shift
                    ;;
            esac
        done
        exec /usr/bin/install "${args[@]}"
        ;;
    mkdir|ln|cp|chmod|rm|bash)
        exec "$cmd" "$@"
        ;;
    *)
        echo "ERROR: sudo stub comando no esperado: $cmd $*" >&2
        exit 98
        ;;
esac
EOF

chmod +x "$STUB_BIN"/*

export PATH="${STUB_BIN}:${PATH}"
export TEST_PASSWD_DB="$PASSWD_DB"
export TEST_SUDO_LOG="$SUDO_LOG"
export TEST_SANDBOX_ROOT="$W"
export SECRETS_HOME_ROOT="$HOME_ROOT"
export SECRETS_SKEL_DIR="$SKEL_DIR"

KEY_NIRI="sk-prueba-niri-trabajo-1111"
KEY_CLASSIC="sk-prueba-classic-personal-2222"
KEY_FANTASMA="sk-prueba-fantasma-inexistente-3333"
KEY_CUSTOM="sk-prueba-custom-home-4444"

# Staging falso con secretos existentes + haku-keys (niri, niri-classic, customuser, fantasma)
SRC="$W/src"
mkdir -p "$SRC"/{.ssh,gh,honcho,haku-keys}
echo "ssh-key-prueba" > "$SRC/.ssh/id_ed25519"
echo "gh-hosts-prueba" > "$SRC/gh/hosts.yml"
echo "honcho-key-prueba" > "$SRC/honcho/api-key"

cat > "$SRC/haku-keys/niri.json" <<JSON
{
  "infinitary-niri": {
    "usuario": "niri",
    "harness": "infinitary",
    "apiKey": "$KEY_NIRI",
    "cuentaFacturacion": "cuenta-trabajo",
    "rotadaEl": "2026-12-16"
  }
}
JSON

cat > "$SRC/haku-keys/niri-classic.json" <<JSON
{
  "infinitary-niri-classic": {
    "usuario": "niri-classic",
    "harness": "infinitary",
    "apiKey": "$KEY_CLASSIC",
    "cuentaFacturacion": "cuenta-personal",
    "rotadaEl": "2026-12-16"
  }
}
JSON

cat > "$SRC/haku-keys/fantasma.json" <<JSON
{
  "infinitary-fantasma": {
    "usuario": "fantasma",
    "harness": "infinitary",
    "apiKey": "$KEY_FANTASMA",
    "cuentaFacturacion": "cuenta-fantasma",
    "rotadaEl": "2026-12-16"
  }
}
JSON

cat > "$SRC/haku-keys/customuser.json" <<JSON
{
  "infinitary-customuser": {
    "usuario": "customuser",
    "harness": "infinitary",
    "apiKey": "$KEY_CUSTOM",
    "cuentaFacturacion": "cuenta-custom",
    "rotadaEl": "2026-12-16"
  }
}
JSON

AGEF="$W/secrets.tar.gz.age"
bash "$S/cifrar-secretos.sh" "$SRC" "$AGEF" </dev/null >"$W/cifrar.log" 2>&1

echo "[1] Desbloqueo entrega solo su archivo a cada usuario con 600/700, dueño correcto, y nunca a skel ni a otros usuarios"
LOG1="$W/desbloquear-1.log"
if bash "$S/desbloquear-secretos.sh" "$AGEF" </dev/null >"$LOG1" 2>&1; then
    ok "desbloquear-secretos.sh terminó con éxito"
else
    fallo "desbloquear-secretos.sh falló"
    cat "$LOG1"
fi

verificar_entrega_usuario() {
    local u="$1" otro="$2" src_file="$3" user_home="${4:-$HOME_ROOT/$1}"
    local dir="$user_home/.config/haku-keys"
    local dst="$dir/$u.json"

    if [[ -d "$dir" ]]; then
        local dmode
        dmode="$(stat -c '%a' "$dir")"
        if [[ "$dmode" == "700" ]]; then
            ok "$u: directorio .config/haku-keys tiene modo 700"
        else
            fallo "$u: directorio .config/haku-keys tiene modo $dmode (esperado 700)"
        fi
    else
        fallo "$u: falta directorio $dir"
        return
    fi

    if [[ -f "$dst" ]]; then
        local fmode
        fmode="$(stat -c '%a' "$dst")"
        if [[ "$fmode" == "600" ]]; then
            ok "$u: archivo $u.json tiene modo 600"
        else
            fallo "$u: archivo $u.json tiene modo $fmode (esperado 600)"
        fi
        if cmp -s "$src_file" "$dst"; then
            ok "$u: contenido de $u.json coincide exactamente"
        else
            fallo "$u: contenido de $u.json no coincide con el staging"
        fi
    else
        fallo "$u: falta archivo $dst"
    fi

    if [[ ! -e "$dir/$otro.json" ]]; then
        ok "$u: no recibió $otro.json"
    else
        fallo "$u: recibió indebidamente $otro.json"
    fi

    local count
    count="$(find "$dir" -maxdepth 1 -mindepth 1 | wc -l)"
    if [[ "$count" -eq 1 ]]; then
        ok "$u: solo existe 1 archivo en .config/haku-keys"
    else
        fallo "$u: se esperaban 1 archivo en .config/haku-keys, hay $count"
    fi

    if grep -Eq "install -d -m 700 -o ${u} -g ${u} ${dir}" "$SUDO_LOG" \
        && grep -Eq "chown ${u}:${u} ${dir}" "$SUDO_LOG" \
        && grep -Eq "install -m 600 -o ${u} -g ${u} .* ${dst}" "$SUDO_LOG"; then
        ok "$u: propiedad ${u}:${u} solicitada en directorio y archivo"
    else
        fallo "$u: no se solicitó propiedad ${u}:${u} correctamente en sudo"
    fi
}

verificar_entrega_usuario "niri" "niri-classic" "$SRC/haku-keys/niri.json"
verificar_entrega_usuario "niri-classic" "niri" "$SRC/haku-keys/niri-classic.json"
verificar_entrega_usuario "customuser" "niri" "$SRC/haku-keys/customuser.json" "$CUSTOM_HOME"

for sin_keys in "$HOME_ROOT/nyxuri" "$HOME_ROOT/rollo" "$SKEL_DIR"; do
    if [[ ! -e "$sin_keys/.config/haku-keys" ]]; then
        ok "$(basename "$sin_keys"): no recibió .config/haku-keys"
    else
        fallo "$(basename "$sin_keys"): recibió indebidamente .config/haku-keys"
    fi
done

echo "[2] Secretos existentes (Rclone, SSH, GitHub CLI, Honcho) siguen aprovisionándose igual"
for target in "$HOME_ROOT/niri" "$HOME_ROOT/niri-classic" "$HOME_ROOT/nyxuri" "$HOME_ROOT/rollo" "$SKEL_DIR"; do
    name="$(basename "$target")"
    if [[ -L "$target/.config/rclone/rclone.conf" ]] \
        && [[ "$(readlink "$target/.config/rclone/rclone.conf")" == "/etc/rclone/rclone.conf" ]]; then
        ok "$name: enlace Rclone apunta a /etc/rclone/rclone.conf"
    else
        fallo "$name: enlace Rclone no apunta a /etc/rclone/rclone.conf"
    fi
    if cmp -s "$SRC/.ssh/id_ed25519" "$target/.ssh/id_ed25519" \
        && [[ "$(stat -c '%a' "$target/.ssh/id_ed25519")" == "600" ]]; then
        ok "$name: SSH aprovisionado (600)"
    else
        fallo "$name: SSH no aprovisionado correctamente"
    fi
    if cmp -s "$SRC/gh/hosts.yml" "$target/.config/gh/hosts.yml" \
        && [[ "$(stat -c '%a' "$target/.config/gh/hosts.yml")" == "600" ]]; then
        ok "$name: GitHub CLI aprovisionado (600)"
    else
        fallo "$name: GitHub CLI no aprovisionado correctamente"
    fi
done

for u_honcho in niri niri-classic; do
    if cmp -s "$SRC/honcho/api-key" "$HOME_ROOT/$u_honcho/.config/honcho/api-key" \
        && [[ "$(stat -c '%a' "$HOME_ROOT/$u_honcho/.config/honcho/api-key")" == "600" ]]; then
        ok "$u_honcho: Honcho aprovisionado (600)"
    else
        fallo "$u_honcho: Honcho no aprovisionado correctamente"
    fi
done

for sin_honcho in "$HOME_ROOT/nyxuri" "$HOME_ROOT/rollo" "$SKEL_DIR"; do
    if [[ ! -e "$sin_honcho/.config/honcho/api-key" ]]; then
        ok "$(basename "$sin_honcho"): no recibió Honcho"
    else
        fallo "$(basename "$sin_honcho"): recibió indebidamente Honcho"
    fi
done

echo "[3] Usuario inexistente (fantasma) emite aviso sin fallar y no filtra keys"
if grep -Fq "fantasma" "$LOG1"; then
    ok "salida de desbloqueo emite aviso nombrando a 'fantasma'"
else
    fallo "salida de desbloqueo no nombró a 'fantasma'"
    cat "$LOG1"
fi

if [[ -z "$(find "$HOME_ROOT" "$SKEL_DIR" -name 'fantasma.json' 2>/dev/null)" && ! -e "$HOME_ROOT/fantasma" ]]; then
    ok "no se creó ningún archivo ni carpeta para 'fantasma'"
else
    fallo "se creó archivo o carpeta inesperada para 'fantasma'"
fi

for key_prohibida in "$KEY_NIRI" "$KEY_CLASSIC" "$KEY_FANTASMA" "$KEY_CUSTOM"; do
    if grep -Fq "$key_prohibida" "$LOG1"; then
        fallo "la salida de desbloqueo filtró el valor de key '$key_prohibida'"
    else
        ok "salida de desbloqueo no filtra valor de key"
    fi
done

snapshot_arbol() {
    local root="$1"
    (
        cd "$root"
        find . -mindepth 1 | LC_ALL=C sort | while IFS= read -r p; do
            if [[ -L "$p" ]]; then
                printf 'L %s -> %s\n' "$p" "$(readlink "$p")"
            elif [[ -d "$p" ]]; then
                printf 'D %s %s\n' "$(stat -c '%a' "$p")" "$p"
            elif [[ -f "$p" ]]; then
                printf 'F %s %s %s\n' "$(stat -c '%a' "$p")" "$(sha256sum "$p" | awk '{print $1}')" "$p"
            fi
        done
    )
}

echo "[4] Idempotencia: segunda corrida deja archivos, hashes y permisos (600/700) idénticos"
SNAP_HOME_1="$(snapshot_arbol "$HOME_ROOT")"
SNAP_CUSTOM_1="$(snapshot_arbol "$CUSTOM_HOME")"
SNAP_SKEL_1="$(snapshot_arbol "$SKEL_DIR")"
LOG2="$W/desbloquear-2.log"
: > "$SUDO_LOG"
if bash "$S/desbloquear-secretos.sh" "$AGEF" </dev/null >"$LOG2" 2>&1; then
    ok "segunda corrida de desbloquear-secretos.sh terminó con éxito"
else
    fallo "segunda corrida de desbloquear-secretos.sh falló"
    cat "$LOG2"
fi

SNAP_HOME_2="$(snapshot_arbol "$HOME_ROOT")"
SNAP_CUSTOM_2="$(snapshot_arbol "$CUSTOM_HOME")"
SNAP_SKEL_2="$(snapshot_arbol "$SKEL_DIR")"
if [[ "$SNAP_HOME_1" == "$SNAP_HOME_2" && "$SNAP_CUSTOM_1" == "$SNAP_CUSTOM_2" && "$SNAP_SKEL_1" == "$SNAP_SKEL_2" ]]; then
    ok "estado completo (archivos, hashes y permisos) idéntico tras segunda corrida"
else
    fallo "el estado cambió tras la segunda corrida"
    diff -u <(printf '%s\n' "$SNAP_HOME_1") <(printf '%s\n' "$SNAP_HOME_2") || true
    diff -u <(printf '%s\n' "$SNAP_CUSTOM_1") <(printf '%s\n' "$SNAP_CUSTOM_2") || true
    diff -u <(printf '%s\n' "$SNAP_SKEL_1") <(printf '%s\n' "$SNAP_SKEL_2") || true
fi

verificar_entrega_usuario "niri" "niri-classic" "$SRC/haku-keys/niri.json"
verificar_entrega_usuario "niri-classic" "niri" "$SRC/haku-keys/niri-classic.json"
verificar_entrega_usuario "customuser" "niri" "$SRC/haku-keys/customuser.json" "$CUSTOM_HOME"

for key_prohibida in "$KEY_NIRI" "$KEY_CLASSIC" "$KEY_FANTASMA" "$KEY_CUSTOM"; do
    if grep -Fq "$key_prohibida" "$LOG2"; then
        fallo "segunda corrida filtró el valor de key '$key_prohibida'"
    else
        ok "segunda corrida no filtra valor de key"
    fi
done

echo "[5] Paquete sin haku-keys/ desbloquea limpiamente sin crear .config/haku-keys"
HOME_ROOT2="$W/home-sin-keys"
SKEL_DIR2="$W/skel-sin-keys"
PASSWD_DB2="$STATE_DIR/passwd-sin-keys.txt"
mkdir -p "$HOME_ROOT2"/{niri,niri-classic,nyxuri,rollo} "$SKEL_DIR2"
cat > "$PASSWD_DB2" <<EOF
root:x:0:0:root:${ROOT_HOME}:/bin/bash
daemon:x:2:2:daemon:/sbin:/usr/bin/nologin
rollo:x:1000:1000:Admin:${HOME_ROOT2}/rollo:/bin/bash
niri:x:1002:1002:Niri:${HOME_ROOT2}/niri:/bin/bash
niri-classic:x:1003:1003:Niri Classic:${HOME_ROOT2}/niri-classic:/bin/bash
nyxuri:x:1005:1005:Nyxuri:${HOME_ROOT2}/nyxuri:/bin/bash
nobody:x:65534:65534:Nobody:/:/usr/bin/nologin
EOF

SRC_SIN="$W/src-sin-keys"
mkdir -p "$SRC_SIN"/{.ssh,gh,honcho}
echo "ssh-key-sin" > "$SRC_SIN/.ssh/id_ed25519"
echo "gh-hosts-sin" > "$SRC_SIN/gh/hosts.yml"
echo "honcho-key-sin" > "$SRC_SIN/honcho/api-key"
AGEF_SIN="$W/sin-keys.tar.gz.age"
bash "$S/cifrar-secretos.sh" "$SRC_SIN" "$AGEF_SIN" </dev/null >"$W/cifrar-sin.log" 2>&1

LOG_SIN="$W/desbloquear-sin.log"
if TEST_PASSWD_DB="$PASSWD_DB2" SECRETS_HOME_ROOT="$HOME_ROOT2" SECRETS_SKEL_DIR="$SKEL_DIR2" \
    bash "$S/desbloquear-secretos.sh" "$AGEF_SIN" </dev/null >"$LOG_SIN" 2>&1; then
    ok "desbloqueo sin haku-keys/ terminó con éxito"
else
    fallo "desbloqueo sin haku-keys/ falló"
    cat "$LOG_SIN"
fi

if [[ -z "$(find "$HOME_ROOT2" "$SKEL_DIR2" -name 'haku-keys' 2>/dev/null)" ]]; then
    ok "sin haku-keys/: no se creó .config/haku-keys en ningún usuario ni skel"
else
    fallo "sin haku-keys/: se creó .config/haku-keys indebidamente"
fi

if cmp -s "$SRC_SIN/.ssh/id_ed25519" "$HOME_ROOT2/niri/.ssh/id_ed25519" \
    && cmp -s "$SRC_SIN/honcho/api-key" "$HOME_ROOT2/niri/.config/honcho/api-key"; then
    ok "sin haku-keys/: SSH y Honcho siguen aprovisionándose"
else
    fallo "sin haku-keys/: falló provisión de SSH o Honcho"
fi

echo "[6] Paquete con directorio haku-keys/ vacío no falla en el glob *.json"
SRC_VACIO="$W/src-keys-vacio"
mkdir -p "$SRC_VACIO"/{.ssh,gh,honcho,haku-keys}
echo "ssh-key-vacio" > "$SRC_VACIO/.ssh/id_ed25519"
echo "gh-hosts-vacio" > "$SRC_VACIO/gh/hosts.yml"
echo "honcho-key-vacio" > "$SRC_VACIO/honcho/api-key"
AGEF_VACIO="$W/keys-vacio.tar.gz.age"
bash "$S/cifrar-secretos.sh" "$SRC_VACIO" "$AGEF_VACIO" </dev/null >"$W/cifrar-vacio.log" 2>&1

LOG_VACIO="$W/desbloquear-vacio.log"
if TEST_PASSWD_DB="$PASSWD_DB2" SECRETS_HOME_ROOT="$HOME_ROOT2" SECRETS_SKEL_DIR="$SKEL_DIR2" \
    bash "$S/desbloquear-secretos.sh" "$AGEF_VACIO" </dev/null >"$LOG_VACIO" 2>&1; then
    ok "desbloqueo con haku-keys/ vacío terminó con éxito"
else
    fallo "desbloqueo con haku-keys/ vacío falló"
    cat "$LOG_VACIO"
fi

if [[ -z "$(find "$HOME_ROOT2" "$SKEL_DIR2" -name 'haku-keys' 2>/dev/null)" ]]; then
    ok "haku-keys/ vacío: no se creó .config/haku-keys en ningún usuario ni skel"
else
    fallo "haku-keys/ vacío: se creó .config/haku-keys indebidamente"
fi

echo "[7] Retiro parcial: al quitar niri-classic.json del paquete y volver a desbloquear, solo se borra su copia instalada"
NOTA_CLASSIC="$HOME_ROOT/niri-classic/.config/haku-keys/nota.txt"
echo "archivo ajeno que debe sobrevivir" > "$NOTA_CLASSIC"
STAGING_RETIRO="$W/staging-retiro-1"
bash "$S/desbloquear-secretos.sh" --export-staging "$STAGING_RETIRO" "$AGEF" </dev/null >"$W/export-retiro-1.log" 2>&1
rm -f "$STAGING_RETIRO/haku-keys/niri-classic.json"
RECIFRAR_PERMITIR_PERDIDA=1 bash "$S/recifrar-interactivo.sh" "$STAGING_RETIRO" "$AGEF" </dev/null >"$W/recifrar-retiro-1.log" 2>&1

LOG_RET1="$W/desbloquear-retiro-1.log"
: > "$SUDO_LOG"
if bash "$S/desbloquear-secretos.sh" "$AGEF" </dev/null >"$LOG_RET1" 2>&1; then
    ok "desbloqueo tras retirar niri-classic.json terminó con éxito"
else
    fallo "desbloqueo tras retirar niri-classic.json falló"
    cat "$LOG_RET1"
fi

if [[ ! -e "$HOME_ROOT/niri-classic/.config/haku-keys/niri-classic.json" ]]; then
    ok "niri-classic: copia instalada niri-classic.json fue eliminada"
else
    fallo "niri-classic: copia instalada niri-classic.json sigue existiendo"
fi

if [[ -d "$HOME_ROOT/niri-classic/.config/haku-keys" && -f "$NOTA_CLASSIC" ]] \
    && grep -Fxq "archivo ajeno que debe sobrevivir" "$NOTA_CLASSIC"; then
    ok "niri-classic: directorio .config/haku-keys y archivo hermano nota.txt siguen intactos"
else
    fallo "niri-classic: se alteró el directorio .config/haku-keys o el archivo hermano nota.txt"
fi

verificar_entrega_usuario "niri" "niri-classic" "$SRC/haku-keys/niri.json"
verificar_entrega_usuario "customuser" "niri" "$SRC/haku-keys/customuser.json" "$CUSTOM_HOME"

echo "[8] Idempotencia tras retiro: segundo desbloqueo no falla ni altera nada"
SNAP_RET_1="$(snapshot_arbol "$HOME_ROOT")"
LOG_RET2="$W/desbloquear-retiro-2.log"
if bash "$S/desbloquear-secretos.sh" "$AGEF" </dev/null >"$LOG_RET2" 2>&1; then
    ok "segundo desbloqueo tras retiro terminó con éxito"
else
    fallo "segundo desbloqueo tras retiro falló"
    cat "$LOG_RET2"
fi
SNAP_RET_2="$(snapshot_arbol "$HOME_ROOT")"
if [[ "$SNAP_RET_1" == "$SNAP_RET_2" ]]; then
    ok "estado tras segundo desbloqueo post-retiro es idéntico"
else
    fallo "el estado cambió en el segundo desbloqueo post-retiro"
    diff -u <(printf '%s\n' "$SNAP_RET_1") <(printf '%s\n' "$SNAP_RET_2") || true
fi

echo "[9] Retiro total: al eliminar toda la carpeta haku-keys/ del paquete, se borra también la copia instalada de niri y customuser"
NOTA_CUSTOM="$CUSTOM_HOME/.config/haku-keys/nota-custom.txt"
echo "archivo ajeno en custom home" > "$NOTA_CUSTOM"
STAGING_RETIRO_TOTAL="$W/staging-retiro-total"
bash "$S/desbloquear-secretos.sh" --export-staging "$STAGING_RETIRO_TOTAL" "$AGEF" </dev/null >"$W/export-retiro-total.log" 2>&1
rm -rf "$STAGING_RETIRO_TOTAL/haku-keys"
RECIFRAR_PERMITIR_PERDIDA=1 bash "$S/recifrar-interactivo.sh" "$STAGING_RETIRO_TOTAL" "$AGEF" </dev/null >"$W/recifrar-retiro-total.log" 2>&1

LOG_RET_TOTAL="$W/desbloquear-retiro-total.log"
if bash "$S/desbloquear-secretos.sh" "$AGEF" </dev/null >"$LOG_RET_TOTAL" 2>&1; then
    ok "desbloqueo tras eliminar haku-keys/ del paquete terminó con éxito"
else
    fallo "desbloqueo tras eliminar haku-keys/ del paquete falló"
    cat "$LOG_RET_TOTAL"
fi

if [[ ! -e "$HOME_ROOT/niri/.config/haku-keys/niri.json" ]]; then
    ok "niri: copia instalada niri.json fue eliminada al retirar haku-keys/"
else
    fallo "niri: copia instalada niri.json sigue existiendo tras retirar haku-keys/"
fi

if [[ ! -e "$CUSTOM_HOME/.config/haku-keys/customuser.json" ]]; then
    ok "customuser: copia instalada customuser.json en home personalizado fue eliminada al retirar haku-keys/"
else
    fallo "customuser: copia instalada customuser.json en home personalizado sigue existiendo tras retirar haku-keys/"
fi

if [[ -d "$HOME_ROOT/niri/.config/haku-keys" && -f "$NOTA_CLASSIC" && -d "$CUSTOM_HOME/.config/haku-keys" && -f "$NOTA_CUSTOM" ]]; then
    ok "directorios .config/haku-keys y archivos hermanos (nota.txt, nota-custom.txt) permanecen intactos"
else
    fallo "se eliminó inesperadamente algún directorio .config/haku-keys o archivo hermano"
fi

for key_prohibida in "$KEY_NIRI" "$KEY_CLASSIC" "$KEY_FANTASMA" "$KEY_CUSTOM"; do
    if grep -Fq "$key_prohibida" "$LOG_RET1" "$LOG_RET2" "$LOG_RET_TOTAL"; then
        fallo "salida de retiro filtró el valor de key '$key_prohibida'"
    else
        ok "salidas de retiro no filtran valor de key"
    fi
done

SHM_DESPUES="$(contar_shm)"
if [[ "$SHM_DESPUES" -le "$SHM_ANTES" ]]; then
    ok "sin temporales en /dev/shm"
else
    fallo "quedaron temporales en /dev/shm"
fi

echo ""
if [[ $FALLOS -eq 0 ]]; then echo "RESULTADO: OK"; else echo "RESULTADO: $FALLOS fallo(s)"; exit 1; fi
