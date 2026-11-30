#!/usr/bin/env bash
#
# test-nyxuri-hook.sh: regresión de `update-nyxuri-desktop.sh` (post_update de
# nyxuri en forkhub). Cubre: historia reescrita por ADR 0024 -> reset alineado
# con @{u}; árbol sucio -> no integra; y conjunto de unidades es solo vanilla
# (ni greeter/mango/obsidian-theme/shell.* ni `nyxuri shell set`).
# No toca /etc, /usr/local/bin, pacman ni $HOME: todo ocurre en un tempdir y
# las herramientas de sistema se sustituyen por stubs.
#   bash tests/forkhub/test-nyxuri-hook.sh

set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
HOOK="$REPO/assets/system/usr/local/bin/update-nyxuri-desktop.sh"
W="$(mktemp -d)"
trap 'rm -rf "$W"' EXIT
export W

FALLOS=0
ok()   { echo "  [OK]   $*"; }
fallo(){ echo "  [FALLO] $*"; FALLOS=$((FALLOS+1)); }

mkdir -p "$W/bin" "$W/src"
PATH="$W/bin:$PATH"
export PATH

# Stubs: el hook solo debe ejecutar git de verdad; el resto se registra.
cat > "$W/bin/runuser" <<'EOF'
#!/usr/bin/env bash
while [[ $# -gt 0 && "$1" != "--" ]]; do shift; done
shift || true
exec "$@"
EOF
cat > "$W/bin/sudo" <<'EOF'
#!/usr/bin/env bash
echo "$*" >> "$W/sudo.log"
exit 0
EOF
for stub in pacman install ln chmod python3; do
    cat > "$W/bin/$stub" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
done
chmod +x "$W/bin"/*

git init -q --bare -b personal "$W/remote.git"
git -C "$W/src/nyxuri" init -q -b personal 2>/dev/null || {
    mkdir -p "$W/src/nyxuri"
    git -C "$W/src/nyxuri" init -q -b personal
}
git -C "$W/src/nyxuri" config user.name forkhub-test
git -C "$W/src/nyxuri" config user.email forkhub-test@example.invalid
printf 'base\n' > "$W/src/nyxuri/base.txt"
git -C "$W/src/nyxuri" add base.txt
git -C "$W/src/nyxuri" commit -q -m base
git -C "$W/src/nyxuri" remote add origin "$W/remote.git"
git -C "$W/src/nyxuri" push -q -u origin personal

mkdir -p "$W/writer"
git -C "$W/writer" init -q -b personal
git -C "$W/writer" config user.name forkhub-test
git -C "$W/writer" config user.email forkhub-test@example.invalid
git -C "$W/writer" remote add origin "$W/remote.git"
git -C "$W/writer" fetch -q origin personal
git -C "$W/writer" checkout -q -B personal FETCH_HEAD

echo "[1] historia reescrita ADR 0024 -> reset a @{u}"
printf 'local\n' > "$W/src/nyxuri/local.txt"
git -C "$W/src/nyxuri" add local.txt
git -C "$W/src/nyxuri" commit -q -m commit-local-descartable
printf 'remote\n' > "$W/writer/remote.txt"
git -C "$W/writer" add remote.txt
git -C "$W/writer" commit -q -m sync-upstream-reescribe
git -C "$W/writer" push -q --force origin personal:personal
REMOTE_HEAD="$(git -C "$W/writer" rev-parse HEAD)"
OUT="$(SRC_DIR="$W/src" bash "$HOOK" 2>&1)" || true
echo "$OUT" | grep -q 'ADR 0024' && ok "detectó reescritura ADR-0024" || fallo "no detectó reescritura: $OUT"
[[ "$(git -C "$W/src/nyxuri" rev-parse HEAD)" == "$REMOTE_HEAD" ]] && ok "fuente alineada con @{u}" || fallo "HEAD no alineado"
LOG="$(git -C "$W/src/nyxuri" log --format=%s)"
[[ "$LOG" == *"commit-local-descartable"* ]] \
    && fallo "commit local sobrevivió" || ok "commit local reemplazado"
[[ -n "$(git -C "$W/src/nyxuri" for-each-ref --format='%(refname)' refs/forkhub/backup/nyxuri-source/)" ]] \
    && ok "HEAD previo respaldado" || fallo "sin ref de respaldo"

echo "[2] unidades aplicadas: solo vanilla"
for u in niri noctalia kitty fastfetch fish starship theme wallpapers xdg-desktop-portal zed fcitx5-rime; do
    grep -q "nyxuri on $u" "$W/sudo.log" && ok "unidad vanilla $u" || fallo "falta unidad $u"
done
for u in greeter mango obsidian-theme shell. 'shell set'; do
    grep -q "$u" "$W/sudo.log" && fallo "unidad no-vanilla presente: $u" || ok "sin $u"
done

echo "[3] árbol sucio -> no integra ni pierde cambios"
printf 'MODIFICADO\n' > "$W/src/nyxuri/base.txt"
DIRTY_HEAD="$(git -C "$W/src/nyxuri" rev-parse HEAD)"
printf 'remote2\n' > "$W/writer/remote2.txt"
git -C "$W/writer" add remote2.txt
git -C "$W/writer" commit -q -m sync-upstream-2
git -C "$W/writer" push -q --force origin personal:personal
OUT="$(SRC_DIR="$W/src" bash "$HOOK" 2>&1)" || true
echo "$OUT" | grep -q 'Árbol de .* modificado' && ok "detectó árbol sucio" || fallo "no detectó árbol sucio: $OUT"
[[ "$(git -C "$W/src/nyxuri" rev-parse HEAD)" == "$DIRTY_HEAD" ]] && ok "HEAD intacto" || fallo "HEAD cambió con árbol sucio"
[[ "$(cat "$W/src/nyxuri/base.txt")" == "MODIFICADO" ]] && ok "cambio local conservado" || fallo "cambio local perdido"

echo ""
if [[ $FALLOS -eq 0 ]]; then
    echo "RESULTADO: todas las pruebas pasaron"
else
    echo "RESULTADO: $FALLOS fallos"
    exit 1
fi
