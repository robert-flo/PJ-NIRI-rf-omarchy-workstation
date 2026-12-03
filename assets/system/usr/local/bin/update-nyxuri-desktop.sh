#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# Script de Actualización y Mantenimiento de Nyxuri (Noctalia Shell)
# Mantiene aislado el ecosistema Nyxuri sin interferir con Clavis Desktop.
# ==============================================================================

SRC_DIR="${SRC_DIR:-/opt/src}"
NYXURI_DIR="$SRC_DIR/nyxuri"

BUILD_USER="${BUILD_USER:-$(stat -c %U "$SRC_DIR")}"
BUILD_HOME="$(getent passwd "$BUILD_USER" | cut -d: -f6)"

as_builder() {
    runuser -u "$BUILD_USER" -- env -i \
        HOME="$BUILD_HOME" USER="$BUILD_USER" LOGNAME="$BUILD_USER" \
        PATH=/usr/local/bin:/usr/bin:/bin \
        bash -c "$1"
}

echo "================================================================"
echo "  Actualizando Nyxuri Desktop (Noctalia Shell) desde el fork    "
echo "================================================================"

# 1. Actualizar repositorio fuente desde origin (rama personal)
if [ -d "$NYXURI_DIR" ]; then
    echo ">> [1/3] Actualizando repositorio fuente de Nyxuri..."
    # ADR 0024: el workflow `sync-personal-fork` rebasea `personal` sobre el
    # espejo y hace push --force-with-lease a diario, así que @{u} reescribe
    # su historia. Un `merge --ff-only` fallaba para siempre y la fuente se
    # quedaba congelada en versión antigua (igual que le pasaba a forkhub).
    # El remoto es la única fuente válida: si hay commits locales se descartan
    # sobre un árbol limpio, guardando antes el HEAD previo en un ref.
    if [ -n "$(git -C "$NYXURI_DIR" status --porcelain 2>/dev/null)" ]; then
        echo "   [!] Árbol de $NYXURI_DIR modificado; se conserva la versión local para no perder cambios."
    else
        as_builder "cd '$NYXURI_DIR' && git fetch origin && { \
            if git merge --ff-only '@{u}' --quiet >/dev/null 2>&1; then \
                echo '   [✓] Fast-forward aplicado'; \
            else \
                git update-ref \"refs/forkhub/backup/nyxuri-source/\$(date +%Y%m%d%H%M%S)\" HEAD 2>/dev/null || true; \
                git reset --hard --quiet '@{u}' >/dev/null 2>&1 && echo '   [✓] Historia reescrita (ADR 0024): alineada con @{u}' || echo '   [!] No se pudo alinear con @{u}'; \
            fi; \
        }"
    fi

    # Asegurar enlaces globales de launchers
    install -d /usr/local/bin
    ln -sf "$NYXURI_DIR/nyxuri/launcher.sh" /usr/local/bin/nyxuri
    chmod +x "$NYXURI_DIR/nyxuri/launcher.sh"
    ln -sf "$NYXURI_DIR/shell/nyxuri-shell" /usr/local/bin/nyxuri-shell
    chmod +x "$NYXURI_DIR/shell/nyxuri-shell"
else
    echo "Error: $NYXURI_DIR no existe." >&2
    exit 1
fi

# 2. Desplegar sincronización de unidades en usuarios de Nyxuri
# Solo el conjunto vanilla que instala `nyxuri install full` desde upstream.
# `greeter`, `mango`, `obsidian-theme` y `shell.*` NO se activan aquí: eran
# añadidos locales del fork que el post_update reintroducía en cada sync y
# deshacían la instalación vanilla. Si se desean, se habilitan a mano con
# `sudo -u <usuario> -H nyxuri on <unidad>`.
echo ">> [2/3] Aplicando sincronización vanilla en usuarios de Nyxuri..."
UNITS="niri noctalia kitty fastfetch fish starship theme wallpapers xdg-desktop-portal zed fcitx5-rime"
for u in nyxuri nyxuri-upstream; do
    if id "$u" &>/dev/null; then
        cli="/usr/local/bin/nyxuri"
        src="$NYXURI_DIR"
        if [[ "$u" == "nyxuri-upstream" ]]; then
            cli="/opt/src/nyxuri-upstream/nyxuri/launcher.sh"
            src="/opt/src/nyxuri-upstream"
        fi
        echo "   -> Sincronizando unidades vanilla para $u..."
        for unit in $UNITS; do
            sudo -u "$u" -H "$cli" on "$unit" >/dev/null 2>&1 || true
        done
        # Renderizar plantillas de rutas dinámicas (Pictures/Wallpapers, screenshots, GTK CSS)
        sudo -u "$u" -H python3 -c "import sys; sys.path.insert(0, '$src'); from nyxuri.deploy.templates import _phase_render_templates; _phase_render_templates()" >/dev/null 2>&1 || true
        echo "      [✓] Unidades vanilla y plantillas de $u actualizadas."
    fi
done

# 3. Actualizar paquetes del sistema
echo ">> [3/3] Verificando dependencias del sistema..."
pacman -Syu --needed --noconfirm

echo "================================================================"
echo "  Actualización de Nyxuri completada exitosamente.              "
echo "================================================================"
