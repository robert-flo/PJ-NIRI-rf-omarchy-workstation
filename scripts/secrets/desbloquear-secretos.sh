#!/usr/bin/env bash
#
# desbloquear-secretos.sh: Descifra los secretos del sistema con 'age' y los
# aprovisiona en sus ubicaciones canónicas para todos los usuarios gestionados.
#
# Soporta tanto ejecución interactiva en terminal como variable AGE_PASSPHRASE.
#

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EXPORT_STAGING=""
ENCRYPTED_FILE="${SCRIPT_DIR}/secrets.tar.gz.age"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --export-staging)
            EXPORT_STAGING="${2:-/tmp/staging-secrets}"
            shift 2 || shift 1
            ;;
        -h|--help)
            echo "Uso: $0 [OPCIONES] [ARCHIVO_AGE]"
            echo "  --export-staging [DIR]  Descifra y exporta los secretos a una carpeta para modificarlos/añadir nuevos"
            exit 0
            ;;
        *)
            ENCRYPTED_FILE="$1"
            shift
            ;;
    esac
done

if ! command -v age >/dev/null 2>&1; then
    echo "[!] 'age' no está instalado. Instalándolo con pacman..."
    sudo pacman -S --needed --noconfirm age
fi

if [[ ! -f "$ENCRYPTED_FILE" ]]; then
    echo "ERROR: Archivo cifrado no encontrado: $ENCRYPTED_FILE"
    exit 1
fi

echo "=================================================================="
echo "        DESBLOQUEO Y APROVISIONAMIENTO DE SECRETOS (AGE)          "
echo "=================================================================="
echo "Archivo: $ENCRYPTED_FILE"
echo ""

# 1. Crear directorio temporal seguro en memoria RAM (/dev/shm)
TMP_DIR="$(mktemp -d --tmpdir=/dev/shm secrets-decrypted-XXXXXX)"
chmod 700 "$TMP_DIR"
# lib-frase.sh instala el trap EXIT común; registramos el directorio en claro.
# shellcheck source=lib-frase.sh
source "$SCRIPT_DIR/lib-frase.sh"
lf_registrar "$TMP_DIR"

echo "[1/6] Descifrando secretos en memoria segura (/dev/shm)..."
if [[ -n "${AGE_PASSPHRASE:-}" ]]; then
    age_descifrar "$AGE_PASSPHRASE" "$TMP_DIR/bundle.tar.gz" "$ENCRYPTED_FILE" || {
        echo "ERROR: AGE_PASSPHRASE no descifra '$ENCRYPTED_FILE'."; exit 1; }
else
    # Descifrar no ofrece autogenerar; el prompt de age es seguro aquí.
    # age pide la passphrase por TTY: así `make install` la solicita durante
    # su ejecución sin pasos manuales previos. Reintentamos en TTY interactiva.
    intentos=0
    max_intentos=3
    while true; do
        intentos=$((intentos + 1))
        if age -d -o "$TMP_DIR/bundle.tar.gz" "$ENCRYPTED_FILE"; then
            break
        fi
        rm -f "$TMP_DIR/bundle.tar.gz"
        if [[ ! -t 0 && ! -t 1 ]]; then
            echo "ERROR: No se pudo descifrar '$ENCRYPTED_FILE' (sin TTY para pedir passphrase)."
            exit 1
        fi
        if [[ $intentos -ge $max_intentos ]]; then
            echo "ERROR: No se pudo descifrar '$ENCRYPTED_FILE' tras $max_intentos intentos."
            exit 1
        fi
        echo ""
        echo "[!] Passphrase incorrecta (intento $intentos/$max_intentos). Intenta de nuevo."
    done
fi

tar -xzf "$TMP_DIR/bundle.tar.gz" -C "$TMP_DIR"
rm -f "$TMP_DIR/bundle.tar.gz"

echo "[✓] Descifrado completado en memoria."

# Modo Exportación para edición/mantenimiento
if [[ -n "$EXPORT_STAGING" ]]; then
    mkdir -p "$EXPORT_STAGING"
    # "dir/." copia también las entradas ocultas (.gnupg, .ssh);
    # un glob "dir/*" sin dotglob las omitiría (issue #78).
    cp -a "$TMP_DIR"/. "$EXPORT_STAGING"/
    chmod -R 700 "$EXPORT_STAGING"
    echo ""
    echo "=================================================================="
    echo " [✓] Secretos exportados exitosamente para mantenimiento en:"
    echo "     $EXPORT_STAGING"
    echo "=================================================================="
    echo "Puedes añadir, editar o eliminar los archivos que necesites."
    echo "Cuando finalices, vuelve a cifrar el paquete ejecutando:"
    echo "  ${SCRIPT_DIR}/recifrar-interactivo.sh $EXPORT_STAGING"
    echo "=================================================================="
    exit 0
fi

# 2. Desplegar Rclone Global (/etc/rclone/rclone.conf)
echo "[2/6] Configurando Rclone multi-usuario (/etc/rclone/rclone.conf)..."
if [[ -f "$TMP_DIR/rclone/rclone.conf" ]]; then
    sudo mkdir -p /etc/rclone
    sudo cp "$TMP_DIR/rclone/rclone.conf" /etc/rclone/rclone.conf
    sudo chown root:wheel /etc/rclone/rclone.conf
    sudo chmod 0660 /etc/rclone/rclone.conf

    # Variables de entorno globales
    sudo mkdir -p /etc/environment.d /etc/profile.d /etc/fish/conf.d
    sudo bash -c 'echo "RCLONE_CONFIG=/etc/rclone/rclone.conf" > /etc/environment.d/20-rclone.conf'
    sudo bash -c 'echo "export RCLONE_CONFIG=/etc/rclone/rclone.conf" > /etc/profile.d/20-rclone.sh'
    sudo bash -c 'echo "set -gx RCLONE_CONFIG /etc/rclone/rclone.conf" > /etc/fish/conf.d/rclone.fish'
    sudo chmod 644 /etc/environment.d/20-rclone.conf /etc/profile.d/20-rclone.sh /etc/fish/conf.d/rclone.fish
    echo "   [✓] /etc/rclone/rclone.conf desplegado (0660 root:wheel)."
fi

# 3. Desplegar SSH, GitHub CLI y Honcho a los usuarios gestionados y /etc/skel
echo "[3/6] Aprovisionando SSH, GitHub CLI y Honcho a usuarios y /etc/skel..."

SECRETS_HOME_ROOT="${SECRETS_HOME_ROOT:-/home}"
SECRETS_SKEL_DIR="${SECRETS_SKEL_DIR:-/etc/skel}"

USERS=("$SECRETS_HOME_ROOT"/* "$SECRETS_SKEL_DIR")

for target in "${USERS[@]}"; do
    [[ ! -d "$target" ]] && continue
    user_name="$(basename "$target")"

    # A. Enlace a Rclone
    sudo mkdir -p "$target/.config/rclone"
    sudo ln -sfn /etc/rclone/rclone.conf "$target/.config/rclone/rclone.conf"

    # B. Llaves SSH para commit signing y git push
    if [[ -d "$TMP_DIR/.ssh" ]]; then
        sudo mkdir -p "$target/.ssh"
        sudo cp -a "$TMP_DIR/.ssh/." "$target/.ssh/"
        sudo chmod 700 "$target/.ssh"
        [[ -f "$target/.ssh/id_ed25519" ]] && sudo chmod 600 "$target/.ssh/id_ed25519"
        [[ -f "$target/.ssh/id_ed25519.pub" ]] && sudo chmod 644 "$target/.ssh/id_ed25519.pub"
        [[ -f "$target/.ssh/config" ]] && sudo chmod 600 "$target/.ssh/config"
        [[ -f "$target/.ssh/known_hosts" ]] && sudo chmod 644 "$target/.ssh/known_hosts"
        
        # Configurar allowed_signers para verificación local de firmas SSH
        if [[ -f "$target/.ssh/id_ed25519.pub" ]]; then
            pub_content="$(cat "$target/.ssh/id_ed25519.pub")"
            sudo bash -c "echo '25asab015@ujmd.edu.sv namespaces=\"git\" $pub_content' > '$target/.ssh/allowed_signers'"
            sudo chmod 644 "$target/.ssh/allowed_signers"
        fi
    fi

    # C. GitHub CLI (autenticación instantánea)
    if [[ -d "$TMP_DIR/gh" ]]; then
        sudo mkdir -p "$target/.config/gh"
        sudo cp -a "$TMP_DIR/gh/." "$target/.config/gh/"
        sudo chmod 700 "$target/.config/gh"
        [[ -f "$target/.config/gh/hosts.yml" ]] && sudo chmod 600 "$target/.config/gh/hosts.yml"
        [[ -f "$target/.config/gh/config.yml" ]] && sudo chmod 600 "$target/.config/gh/config.yml"
    fi

    # D. Honcho MCP API key (solo niri y niri-classic, alineado con rf-dotfiles)
    if [[ -f "$TMP_DIR/honcho/api-key" && ( "$user_name" == "niri" || "$user_name" == "niri-classic" ) ]]; then
        sudo mkdir -p "$target/.config/honcho"
        sudo install -m 600 "$TMP_DIR/honcho/api-key" "$target/.config/honcho/api-key"
        sudo chmod 700 "$target/.config/honcho"
    fi

    # Ajustar propiedad del usuario
    if [[ "$target" != "$SECRETS_SKEL_DIR" ]]; then
        sudo chown -R "$user_name:$user_name" "$target/.config" "$target/.ssh" 2>/dev/null || true
    fi
    echo "   [✓] Configuración aplicada a: $target"
done

# 3b. Inventario de keys por usuario (haku-keys) — nunca en /etc/skel
if [[ -d "$TMP_DIR/haku-keys" ]]; then
    for key_file in "$TMP_DIR/haku-keys"/*.json; do
        [[ -f "$key_file" ]] || continue
        usuario="$(basename "$key_file" .json)"
        [[ -z "$usuario" ]] && continue
        user_home="$(getent passwd "$usuario" 2>/dev/null | cut -d: -f6 || true)"
        user_home="${user_home%/}"
        if [[ -z "$user_home" || ! -d "$user_home" || "$user_home" == "/etc/skel" || "$user_home" == "${SECRETS_SKEL_DIR%/}" ]]; then
            echo "   [!] Aviso: usuario '$usuario' no existe o no tiene home válido; se omite entrega de haku-keys." >&2
            continue
        fi
        user_group="$(id -gn "$usuario" 2>/dev/null || echo "$usuario")"
        if ! sudo test -d "$user_home/.config"; then
            sudo install -d -m 700 -o "$usuario" -g "$user_group" "$user_home/.config"
        fi
        sudo install -d -m 700 -o "$usuario" -g "$user_group" "$user_home/.config/haku-keys"
        sudo chmod 700 "$user_home/.config/haku-keys"
        sudo chown "$usuario:$user_group" "$user_home/.config/haku-keys"
        sudo install -m 600 -o "$usuario" -g "$user_group" "$key_file" "$user_home/.config/haku-keys/$usuario.json"
        echo "   [✓] Inventario haku-keys aplicado a: $usuario"
    done
fi

# Retirar copias instaladas de usuarios cuyo archivo ya no está en el paquete
while IFS=: read -r -u 3 u _ uid _ _ user_home _; do
    [[ "$uid" =~ ^[0-9]+$ ]] || continue
    if (( uid != 0 && (uid < 1000 || uid >= 60000) )); then
        continue
    fi
    user_home="${user_home%/}"
    if [[ -z "$u" || -z "$user_home" || ! -d "$user_home" || "$user_home" == "/etc/skel" || "$user_home" == "${SECRETS_SKEL_DIR%/}" ]]; then
        continue
    fi
    installed="$user_home/.config/haku-keys/$u.json"
    if [[ ! -f "$TMP_DIR/haku-keys/$u.json" ]] && sudo test -f "$installed"; then
        sudo rm -f "$installed"
        echo "   [✓] Inventario haku-keys retirado de: $installed"
    fi
done 3< <(getent passwd)

# 4. Restaurar llaves y datos personales del usuario administrador
PRIMARY_ADMIN="${SUDO_USER:-${USER:-rollo}}"
if [[ "$PRIMARY_ADMIN" == "root" ]]; then
    PRIMARY_ADMIN="$(awk -F: '$3 >= 1000 && $3 < 60000 {print $1; exit}' /etc/passwd || echo "rollo")"
fi
ADMIN_HOME="$(getent passwd "$PRIMARY_ADMIN" | cut -d: -f6)"
[[ -z "$ADMIN_HOME" ]] && ADMIN_HOME="/home/$PRIMARY_ADMIN"

echo "[4/6] Restaurando llaves personales avanzadas para '$PRIMARY_ADMIN'..."
if [[ -d "$TMP_DIR/.gnupg" && -d "$ADMIN_HOME" ]]; then
    cp -a "$TMP_DIR/.gnupg" "$ADMIN_HOME/"
    chown -R "$PRIMARY_ADMIN:$PRIMARY_ADMIN" "$ADMIN_HOME/.gnupg" 2>/dev/null || true
    chmod 700 "$ADMIN_HOME/.gnupg"
    find "$ADMIN_HOME/.gnupg" -type f -exec chmod 600 {} + 2>/dev/null || true
    find "$ADMIN_HOME/.gnupg" -type d -exec chmod 700 {} + 2>/dev/null || true
    echo "   [✓] GnuPG restaurado en $ADMIN_HOME/.gnupg."
fi

if [[ -d "$TMP_DIR/keyrings" && -d "$ADMIN_HOME" ]]; then
    mkdir -p "$ADMIN_HOME/.local/share/keyrings"
    cp -a "$TMP_DIR/keyrings/." "$ADMIN_HOME/.local/share/keyrings/"
    chown -R "$PRIMARY_ADMIN:$PRIMARY_ADMIN" "$ADMIN_HOME/.local/share/keyrings" 2>/dev/null || true
    chmod 700 "$ADMIN_HOME/.local/share/keyrings"
    chmod 600 "$ADMIN_HOME/.local/share/keyrings"/* 2>/dev/null || true
    echo "   [✓] Keyrings restaurados en $ADMIN_HOME/.local/share/keyrings."
fi

# 5. Verificación de salud (Smoke Tests)
echo "[5/6] Ejecutando pruebas de verificación (Smoke Tests)..."
echo "  • Rclone listremotes:"
rclone listremotes

echo "  • GitHub Auth Status:"
gh auth status 2>&1 | grep -E "(Logged in|Token scopes)" || true

echo "[6/6] Limpiando memoria..."
# trap garantiza la eliminación de TMP_DIR

echo ""
echo "=================================================================="
echo "    [✓] SECRETOS DESBLOQUEADOS Y APLICADOS EXITOSAMENTE           "
echo "=================================================================="
