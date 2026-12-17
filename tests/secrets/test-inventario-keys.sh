#!/usr/bin/env bash
#
# test-inventario-keys.sh: pruebas de validación del inventario haku-keys
# antes de cifrar o recifrar (Spec #237, Issue #238).
#
# Prueba únicamente las interfaces públicas (cifrar-secretos.sh,
# recifrar-interactivo.sh y desbloquear-secretos.sh --export-staging)
# usando un paquete falso y una frase de prueba. No toca secretos reales.
#
#   bash tests/secrets/test-inventario-keys.sh

set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
S="$REPO/scripts/secrets"
export AGE_PASSPHRASE="frase-de-prueba-no-real"
export XDG_CACHE_HOME

contar_shm() {
    local count=0 p
    for p in /dev/shm/secrets-*; do
        [[ -e "$p" ]] && count=$((count+1))
    done
    echo "$count"
}

W="$(mktemp -d)"
trap 'rm -rf "$W"' EXIT
XDG_CACHE_HOME="$W/cache"
SHM_ANTES="$(contar_shm)"
FALLOS=0
CASO_N=0

ok()    { echo "  [OK]    $*"; }
fallo() { echo "  [FALLO] $*"; FALLOS=$((FALLOS+1)); }

# Crea un staging base válido con secretos de prueba (sin haku-keys).
crear_staging_base() {
    local dst="$1"
    rm -rf "$dst"
    mkdir -p "$dst"/{.ssh,rclone,gh,honcho}
    echo "id-prueba" > "$dst/.ssh/id_ed25519"
    echo "rclone-prueba" > "$dst/rclone/rclone.conf"
    echo "gh-prueba" > "$dst/gh/hosts.yml"
    echo "honcho-prueba" > "$dst/honcho/api-key"
}

# Crea un inventario válido en <staging>/haku-keys con dos usuarios y dos
# harnesses compartiendo la misma key dentro del archivo de niri.
agregar_inventario_valido() {
    local dst="$1"
    mkdir -p "$dst/haku-keys"
    cat > "$dst/haku-keys/niri.json" <<'JSON'
{
  "infinitary-niri": {
    "usuario": "niri",
    "harness": "infinitary",
    "apiKey": "sk-prueba-niri-trabajo-1111",
    "cuentaFacturacion": "cuenta-trabajo",
    "rotadaEl": "2026-12-16"
  },
  "codex-niri": {
    "usuario": "niri",
    "harness": "codex",
    "apiKey": "sk-prueba-niri-trabajo-1111",
    "cuentaFacturacion": "cuenta-trabajo",
    "rotadaEl": "2026-12-16"
  }
}
JSON
    cat > "$dst/haku-keys/niri-classic.json" <<'JSON'
{
  "infinitary-niri-classic": {
    "usuario": "niri-classic",
    "harness": "infinitary",
    "apiKey": "sk-prueba-classic-personal-2222",
    "cuentaFacturacion": "cuenta-personal",
    "rotadaEl": "2026-12-16"
  }
}
JSON
}

# Verifica que el comando rechaza el staging con exit 5, deja el paquete
# intacto, menciona las cadenas esperadas y nunca imprime valores de keys.
# Uso: esperar_rechazo <script> <staging> <bundle> <etiqueta> --esperado <pat>... --prohibido <pat>...
esperar_rechazo() {
    local script="$1" stg="$2" bundle="$3" etiqueta="$4"
    shift 4
    local esperados=() prohibidos=() modo="esp" arg
    for arg in "$@"; do
        if [[ "$arg" == "--esperado" ]]; then modo="esp"; continue; fi
        if [[ "$arg" == "--prohibido" ]]; then modo="pro"; continue; fi
        if [[ "$modo" == "esp" ]]; then esperados+=("$arg"); else prohibidos+=("$arg"); fi
    done

    CASO_N=$((CASO_N+1))
    local log="$W/rechazo-${CASO_N}.log"
    local sum_antes sum_despues rc
    sum_antes="$(sha256sum "$bundle")"
    set +e
    bash "$S/$script" "$stg" "$bundle" </dev/null >"$log" 2>&1
    rc=$?
    set -e
    sum_despues="$(sha256sum "$bundle")"

    if [[ $rc -eq 5 ]]; then
        ok "$etiqueta: rechazado con exit 5"
    else
        fallo "$etiqueta: exit $rc, se esperaba 5"
        cat "$log"
    fi

    if [[ "$sum_despues" == "$sum_antes" ]]; then
        ok "$etiqueta: paquete anterior intacto"
    else
        fallo "$etiqueta: el paquete anterior cambió"
    fi

    if grep -Fq "Traceback" "$log"; then
        fallo "$etiqueta: produjo un Traceback no controlado"
        cat "$log"
    fi

    local pat
    for pat in "${esperados[@]}"; do
        if grep -Fq "$pat" "$log"; then
            ok "$etiqueta: salida nombra '$pat'"
        else
            fallo "$etiqueta: la salida no nombra '$pat'"
            cat "$log"
        fi
    done

    for pat in "${prohibidos[@]}"; do
        if grep -Fq "$pat" "$log"; then
            fallo "$etiqueta: la salida filtró el valor de key '$pat'"
            cat "$log"
        else
            ok "$etiqueta: salida no filtra key"
        fi
    done
}

AGEF="$W/secrets.tar.gz.age"

echo "[1] Inventario válido (múltiples usuarios y key compartida entre harnesses del mismo usuario)"
SRC_OK="$W/src-valido"
crear_staging_base "$SRC_OK"
agregar_inventario_valido "$SRC_OK"

if bash "$S/cifrar-secretos.sh" "$SRC_OK" "$AGEF" </dev/null >"$W/ok-cifrar.log" 2>&1; then
    ok "cifrar-secretos.sh acepta inventario válido"
else
    fallo "cifrar-secretos.sh rechazó inventario válido"
    cat "$W/ok-cifrar.log"
fi

STG_EXP="$W/stg-exportado"
if bash "$S/desbloquear-secretos.sh" --export-staging "$STG_EXP" "$AGEF" </dev/null >"$W/ok-export.log" 2>&1; then
    ok "desbloquear-secretos.sh --export-staging funciona"
else
    fallo "desbloquear-secretos.sh --export-staging falló"
    cat "$W/ok-export.log"
fi

for f in haku-keys/niri.json haku-keys/niri-classic.json; do
    if [[ -f "$STG_EXP/$f" ]] && cmp -s "$SRC_OK/$f" "$STG_EXP/$f"; then
        ok "--export-staging conserva $f intacto"
    else
        fallo "--export-staging no conservó $f"
    fi
done

if bash "$S/recifrar-interactivo.sh" "$STG_EXP" "$AGEF" </dev/null >"$W/ok-recifrar.log" 2>&1; then
    ok "recifrar-interactivo.sh acepta inventario válido"
else
    fallo "recifrar-interactivo.sh rechazó inventario válido"
    cat "$W/ok-recifrar.log"
fi

echo "[2] Staging sin haku-keys/ cifra igual que hoy"
SRC_SIN="$W/src-sin-inventario"
crear_staging_base "$SRC_SIN"
AGEF_SIN="$W/sin-inventario.tar.gz.age"
if bash "$S/cifrar-secretos.sh" "$SRC_SIN" "$AGEF_SIN" </dev/null >"$W/sin-inv.log" 2>&1; then
    ok "cifrar-secretos.sh sin haku-keys/ pasa"
else
    fallo "cifrar-secretos.sh sin haku-keys/ falló"
    cat "$W/sin-inv.log"
fi

echo "[3] apiKey repetida entre archivos de dos usuarios distintos"
SRC_DUP="$W/src-dup"
crear_staging_base "$SRC_DUP"
mkdir -p "$SRC_DUP/haku-keys"
KEY_DUP="sk-prueba-colision-entre-usuarios-9999"
cat > "$SRC_DUP/haku-keys/niri.json" <<JSON
{
  "infinitary-niri": {
    "usuario": "niri",
    "harness": "infinitary",
    "apiKey": "$KEY_DUP",
    "cuentaFacturacion": "cuenta-trabajo",
    "rotadaEl": "2026-12-16"
  }
}
JSON
cat > "$SRC_DUP/haku-keys/niri-classic.json" <<JSON
{
  "infinitary-niri-classic": {
    "usuario": "niri-classic",
    "harness": "infinitary",
    "apiKey": "$KEY_DUP",
    "cuentaFacturacion": "cuenta-personal",
    "rotadaEl": "2026-12-16"
  }
}
JSON
esperar_rechazo "cifrar-secretos.sh" "$SRC_DUP" "$AGEF" "apiKey repetida entre usuarios" \
    --esperado "haku-keys/niri.json" "infinitary-niri" "haku-keys/niri-classic.json" "infinitary-niri-classic" \
    --prohibido "$KEY_DUP"

echo "[4] Campo usuario no coincide con el nombre de archivo"
SRC_USR="$W/src-usuario-mal"
crear_staging_base "$SRC_USR"
agregar_inventario_valido "$SRC_USR"
KEY_USR="sk-prueba-usuario-mismatch-3333"
cat > "$SRC_USR/haku-keys/niri.json" <<JSON
{
  "infinitary-niri": {
    "usuario": "niri-classic",
    "harness": "infinitary",
    "apiKey": "$KEY_USR",
    "cuentaFacturacion": "cuenta-trabajo",
    "rotadaEl": "2026-12-16"
  }
}
JSON
esperar_rechazo "cifrar-secretos.sh" "$SRC_USR" "$AGEF" "usuario no coincide con archivo" \
    --esperado "haku-keys/niri.json" "infinitary-niri" \
    --prohibido "$KEY_USR" "sk-prueba-classic-personal-2222"

echo "[5] Campo faltante o vacío/solo espacios (cada uno de los 5 campos)"
IDX_C=0
for campo in usuario harness apiKey cuentaFacturacion rotadaEl; do
    for variante in faltante vacio espacios; do
        IDX_C=$((IDX_C+1))
        SRC_C="$W/src-campo-${IDX_C}"
        crear_staging_base "$SRC_C"
        agregar_inventario_valido "$SRC_C"
        KEY_C="sk-prueba-campo-${IDX_C}-4444"
        python3 - "$SRC_C/haku-keys/niri.json" "$campo" "$variante" "$KEY_C" <<'PY'
import json, sys
ruta, campo, variante, key_val = sys.argv[1:5]
entrada = {
    "usuario": "niri",
    "harness": "infinitary",
    "apiKey": key_val,
    "cuentaFacturacion": "cuenta-trabajo",
    "rotadaEl": "2026-12-16",
}
if variante == "faltante":
    del entrada[campo]
elif variante == "vacio":
    entrada[campo] = ""
elif variante == "espacios":
    entrada[campo] = "   \t "
with open(ruta, "w", encoding="utf-8") as f:
    json.dump({"infinitary-niri": entrada}, f, indent=2)
PY
        esperar_rechazo "cifrar-secretos.sh" "$SRC_C" "$AGEF" "campo $campo ($variante)" \
            --esperado "haku-keys/niri.json" "infinitary-niri" "$campo" \
            --prohibido "$KEY_C" "sk-prueba-classic-personal-2222"
    done
done

echo "[6] rotadaEl mal formada (formato o fecha inexistente)"
for fecha_mala in "2026/12/16" "2026-02-30" "20261216"; do
    SRC_F="$W/src-fecha-${fecha_mala//\//-}"
    crear_staging_base "$SRC_F"
    agregar_inventario_valido "$SRC_F"
    KEY_F="sk-prueba-fecha-mala-${fecha_mala//\//-}-5555"
    cat > "$SRC_F/haku-keys/niri.json" <<JSON
{
  "infinitary-niri": {
    "usuario": "niri",
    "harness": "infinitary",
    "apiKey": "$KEY_F",
    "cuentaFacturacion": "cuenta-trabajo",
    "rotadaEl": "$fecha_mala"
  }
}
JSON
    esperar_rechazo "cifrar-secretos.sh" "$SRC_F" "$AGEF" "rotadaEl '$fecha_mala'" \
        --esperado "haku-keys/niri.json" "infinitary-niri" "rotadaEl" \
        --prohibido "$KEY_F" "sk-prueba-classic-personal-2222"
done

echo "[7] Nombre de entrada mal formado (distinto de <harness>-<usuario>)"
IDX_E=0
for entrada_mala in "otro-niri" "infinitary" "infinitary-niri-classic"; do
    IDX_E=$((IDX_E+1))
    SRC_E="$W/src-entrada-${IDX_E}"
    crear_staging_base "$SRC_E"
    agregar_inventario_valido "$SRC_E"
    KEY_E="sk-prueba-entrada-mala-${IDX_E}-6666"
    cat > "$SRC_E/haku-keys/niri.json" <<JSON
{
  "$entrada_mala": {
    "usuario": "niri",
    "harness": "infinitary",
    "apiKey": "$KEY_E",
    "cuentaFacturacion": "cuenta-trabajo",
    "rotadaEl": "2026-12-16"
  }
}
JSON
    esperar_rechazo "cifrar-secretos.sh" "$SRC_E" "$AGEF" "nombre de entrada '$entrada_mala'" \
        --esperado "haku-keys/niri.json" "$entrada_mala" \
        --prohibido "$KEY_E" "sk-prueba-classic-personal-2222"
done

echo "[8] JSON inválido, raíz no-objeto, entrada no-objeto, nombre vacío, entradas no-.json/subdirectorio y haku-keys no-directorio"
SRC_JSON_ROTO="$W/src-json-roto"
crear_staging_base "$SRC_JSON_ROTO"
agregar_inventario_valido "$SRC_JSON_ROTO"
KEY_ROTO="sk-prueba-json-roto-no-filtrar-7777"
cat > "$SRC_JSON_ROTO/haku-keys/niri.json" <<JSON
{
  "infinitary-niri": {
    "usuario": "niri",
    "apiKey": "$KEY_ROTO"
    "harness": "infinitary"
JSON
esperar_rechazo "cifrar-secretos.sh" "$SRC_JSON_ROTO" "$AGEF" "JSON inválido con key" \
    --esperado "haku-keys/niri.json" \
    --prohibido "$KEY_ROTO" "sk-prueba-classic-personal-2222"

SRC_ARRAY="$W/src-json-array"
crear_staging_base "$SRC_ARRAY"
agregar_inventario_valido "$SRC_ARRAY"
KEY_ARR="sk-prueba-json-array-no-filtrar-8881"
printf '[{"apiKey":"%s"}]\n' "$KEY_ARR" > "$SRC_ARRAY/haku-keys/niri.json"
esperar_rechazo "cifrar-secretos.sh" "$SRC_ARRAY" "$AGEF" "JSON raíz lista []" \
    --esperado "haku-keys/niri.json" \
    --prohibido "$KEY_ARR" "sk-prueba-classic-personal-2222"

SRC_NOOBJ="$W/src-entrada-noobj"
crear_staging_base "$SRC_NOOBJ"
agregar_inventario_valido "$SRC_NOOBJ"
KEY_NOOBJ="sk-prueba-entrada-noobj-8882"
printf '{"infinitary-niri": "%s"}\n' "$KEY_NOOBJ" > "$SRC_NOOBJ/haku-keys/niri.json"
esperar_rechazo "cifrar-secretos.sh" "$SRC_NOOBJ" "$AGEF" "entrada con valor no-objeto" \
    --esperado "haku-keys/niri.json" "infinitary-niri" \
    --prohibido "$KEY_NOOBJ" "sk-prueba-classic-personal-2222"

SRC_STEM="$W/src-stem-vacio"
crear_staging_base "$SRC_STEM"
agregar_inventario_valido "$SRC_STEM"
KEY_STEM="sk-prueba-stem-vacio-8883"
cat > "$SRC_STEM/haku-keys/.json" <<JSON
{
  "infinitary-": {
    "usuario": "",
    "harness": "infinitary",
    "apiKey": "$KEY_STEM",
    "cuentaFacturacion": "cuenta-trabajo",
    "rotadaEl": "2026-12-16"
  }
}
JSON
esperar_rechazo "cifrar-secretos.sh" "$SRC_STEM" "$AGEF" "archivo .json sin usuario" \
    --esperado "haku-keys/.json" \
    --prohibido "$KEY_STEM" "sk-prueba-classic-personal-2222"

SRC_NODIR="$W/src-haku-nodir"
crear_staging_base "$SRC_NODIR"
KEY_NODIR="sk-prueba-nodir-8884"
printf '{"apiKey": "%s"}\n' "$KEY_NODIR" > "$SRC_NODIR/haku-keys"
esperar_rechazo "cifrar-secretos.sh" "$SRC_NODIR" "$AGEF" "haku-keys no es directorio" \
    --esperado "haku-keys" \
    --prohibido "$KEY_NODIR"

SRC_NOJSON="$W/src-no-json"
crear_staging_base "$SRC_NOJSON"
agregar_inventario_valido "$SRC_NOJSON"
KEY_NOJSON="sk-prueba-typo-jsn-8885"
printf '{"infinitary-niri": {"apiKey": "%s"}}\n' "$KEY_NOJSON" > "$SRC_NOJSON/haku-keys/niri.jsn"
esperar_rechazo "cifrar-secretos.sh" "$SRC_NOJSON" "$AGEF" "archivo con extensión no-.json (niri.jsn)" \
    --esperado "haku-keys/niri.jsn" \
    --prohibido "$KEY_NOJSON" "sk-prueba-classic-personal-2222"

SRC_SUBDIR="$W/src-subdir-en-haku"
crear_staging_base "$SRC_SUBDIR"
agregar_inventario_valido "$SRC_SUBDIR"
KEY_SUBDIR="sk-prueba-subdir-8886"
mkdir -p "$SRC_SUBDIR/haku-keys/subcarpeta"
printf '{"apiKey": "%s"}\n' "$KEY_SUBDIR" > "$SRC_SUBDIR/haku-keys/subcarpeta/niri.json"
esperar_rechazo "cifrar-secretos.sh" "$SRC_SUBDIR" "$AGEF" "subdirectorio dentro de haku-keys/" \
    --esperado "haku-keys/subcarpeta" \
    --prohibido "$KEY_SUBDIR" "sk-prueba-classic-personal-2222"

echo "[9] Rechazo compartido también vía recifrar-interactivo.sh"
esperar_rechazo "recifrar-interactivo.sh" "$SRC_DUP" "$AGEF" "recifrar: apiKey repetida" \
    --esperado "haku-keys/niri.json" "infinitary-niri" "haku-keys/niri-classic.json" "infinitary-niri-classic" \
    --prohibido "$KEY_DUP"

esperar_rechazo "recifrar-interactivo.sh" "$SRC_JSON_ROTO" "$AGEF" "recifrar: JSON inválido" \
    --esperado "haku-keys/niri.json" \
    --prohibido "$KEY_ROTO" "sk-prueba-classic-personal-2222"

esperar_rechazo "recifrar-interactivo.sh" "$SRC_USR" "$AGEF" "recifrar: usuario no coincide" \
    --esperado "haku-keys/niri.json" "infinitary-niri" \
    --prohibido "$KEY_USR" "sk-prueba-classic-personal-2222"

SHM_DESPUES="$(contar_shm)"
if [[ "$SHM_DESPUES" -le "$SHM_ANTES" ]]; then
    ok "sin temporales en /dev/shm"
else
    fallo "quedaron temporales en /dev/shm"
fi

echo ""
if [[ $FALLOS -eq 0 ]]; then echo "RESULTADO: OK"; else echo "RESULTADO: $FALLOS fallo(s)"; exit 1; fi
