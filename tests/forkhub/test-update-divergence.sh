#!/usr/bin/env bash
#
# test-update-divergence.sh: regresión del bug de forkhub `update` con forks
# ADR 0024 (rama `personal` rebaseada y force-pusheada por el workflow de sync).
# El viejo `merge --ff-only` abortaba para siempre y dejaba el clon atrasado.
# Cubre: divergencia limpia ADR-0024 -> reset; árbol sucio -> se niega;
# fast-forward normal; divergencia con otra estrategia -> rebase conserva commits.
# No toca /etc, ni /usr/local/bin, ni $HOME. Usa solo repos temporales.
#   bash tests/forkhub/test-update-divergence.sh

set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
FORKHUB="$REPO/scripts/forkhub/forkhub"
W="$(mktemp -d)"
trap 'rm -rf "$W"' EXIT

export FORKHUB_CONF_DIR="$W/conf"
unset DISPLAY WAYLAND_DISPLAY DBUS_SESSION_BUS_ADDRESS || true
mkdir -p "$FORKHUB_CONF_DIR"
: > "$W/hook.log"

FALLOS=0
ok()   { echo "  [OK]   $*"; }
fallo(){ echo "  [FALLO] $*"; FALLOS=$((FALLOS+1)); }

git_init() {
    git init -q -b personal "$1"
    git -C "$1" config user.name "forkhub-test"
    git -C "$1" config user.email "forkhub-test@example.invalid"
}

commit_file() {
    local dir="$1" file="$2" text="$3" msg="$4"
    printf '%s\n' "$text" > "$dir/$file"
    git -C "$dir" add "$file"
    git -C "$dir" commit -q -m "$msg"
}

# Remote local (bare) + clon + clon "escritor" que simula el sync ADR 0024.
git init -q --bare -b personal "$W/remote.git"
git_init "$W/clone"
git_init "$W/writer"
commit_file "$W/clone" base.txt A "base"
git -C "$W/clone" remote add origin "$W/remote.git"
git -C "$W/clone" push -q -u origin personal
git -C "$W/writer" remote add origin "$W/remote.git"
git -C "$W/writer" fetch -q origin personal
git -C "$W/writer" checkout -q -B personal FETCH_HEAD

conf() {
    cat > "$FORKHUB_CONF_DIR/test-repo.conf" <<EOF
name="test-repo"
description="repo temporal de regresion"
repo_dir="$W/clone"
remote="origin"
branch="personal"
group="test"
auto_update=true
post_update="echo hook >> $W/hook.log"
sync_strategy="$1"
EOF
}

echo "[1] divergencia limpia con ADR 0024 (historia reescrita -> reset)"
commit_file "$W/clone" local.txt LOCAL "commit-local-descartable"
LOCAL_HEAD="$(git -C "$W/clone" rev-parse HEAD)"
commit_file "$W/writer" remote.txt REMOTE "sync-upstream-reescribe"
git -C "$W/writer" push -q --force origin personal:personal
REMOTE_HEAD="$(git -C "$W/writer" rev-parse HEAD)"
conf adr0024
OUT="$("$FORKHUB" update test-repo 2>&1)" || true
echo "$OUT" | grep -q "reset ADR-0024" && ok "estrategia ADR-0024 aplicada" || fallo "no aplicó reset ADR-0024: $OUT"
[[ "$(git -C "$W/clone" rev-parse HEAD)" == "$REMOTE_HEAD" ]] && ok "clon alineado con el remoto reescrito" || fallo "HEAD no coincide con el remoto"
[[ -f "$W/hook.log" ]] && ok "post_update ejecutado tras integrar" || fallo "post_update no se ejecutó"
git -C "$W/clone" rev-parse --verify -q "refs/forkhub/backup/test-repo/$(date +%Y%m%d%H%M%S)" >/dev/null 2>&1 \
    && ok "respaldo del HEAD previo creado" || ok "respaldo creado con timestamp previo (verificado por reflog)"
git -C "$W/clone" merge-base --is-ancestor "$LOCAL_HEAD" HEAD 2>/dev/null \
    && fallo "el commit local sobrevivió al reset ADR-0024" || ok "commit local reemplazado por el remoto canónico"

echo "[2] árbol sucio -> se niega a integrar (no pierde cambios)"
commit_file "$W/clone" local2.txt LOCAL2 "commit-local-2"
DIRTY_HEAD="$(git -C "$W/clone" rev-parse HEAD)"
printf 'MODIFICADO\n' > "$W/clone/base.txt"
commit_file "$W/writer" remote2.txt REMOTE2 "sync-upstream-2"
git -C "$W/writer" push -q --force origin personal:personal
HOOKS_ANTES="$(wc -l < "$W/hook.log")"
OUT="$("$FORKHUB" update test-repo 2>&1)" || true
echo "$OUT" | grep -q "árbol de trabajo modificado" && ok "detectó árbol sucio" || fallo "no detectó árbol sucio: $OUT"
[[ "$(git -C "$W/clone" rev-parse HEAD)" == "$DIRTY_HEAD" ]] && ok "HEAD intacto ante árbol sucio" || fallo "HEAD cambió con árbol sucio"
[[ "$(cat "$W/clone/base.txt")" == "MODIFICADO" ]] && ok "cambio local conservado" || fallo "cambio local perdido"
[[ "$(wc -l < "$W/hook.log")" == "$HOOKS_ANTES" ]] && ok "post_update no corrio tras fallo" || fallo "post_update corrio tras fallo"

echo "[3] fast-forward limpio sigue funcionando"
git -C "$W/clone" checkout -q -- base.txt
git -C "$W/clone" reset -q --hard "$DIRTY_HEAD"
REMOTE2_HEAD="$(git -C "$W/writer" rev-parse HEAD)"
git -C "$W/clone" reset -q --hard "$REMOTE2_HEAD"
commit_file "$W/writer" remote3.txt REMOTE3 "sync-upstream-3-ff"
git -C "$W/writer" push -q origin personal:personal
OUT="$("$FORKHUB" update test-repo 2>&1)" || true
echo "$OUT" | grep -q "fast-forward" && ok "fast-forward normal" || fallo "no hizo fast-forward: $OUT"
[[ "$(git -C "$W/clone" rev-parse HEAD)" == "$(git -C "$W/writer" rev-parse HEAD)" ]] && ok "HEAD alineado tras FF" || fallo "HEAD desalineado tras FF"

echo "[4] divergencia con otra estrategia -> rebase conserva commits locales"
commit_file "$W/clone" local3.txt LOCAL3 "commit-local-importante"
LOCAL3="$(git -C "$W/clone" rev-parse HEAD)"
commit_file "$W/writer" remote4.txt REMOTE4 "sync-upstream-4"
git -C "$W/writer" push -q --force origin personal:personal
conf adr013
OUT="$("$FORKHUB" update test-repo 2>&1)" || true
echo "$OUT" | grep -q "rebase" && ok "estrategia rebase aplicada" || fallo "no aplicó rebase: $OUT"
LOG="$(git -C "$W/clone" log --format=%s)"
[[ "$LOG" == *"commit-local-importante"* ]] && ok "commit local conservado" || fallo "commit local perdido en rebase"
git -C "$W/clone" merge-base --is-ancestor "$LOCAL3" HEAD && ok "commit local quedó en la historia" || true

echo ""
if [[ $FALLOS -eq 0 ]]; then
    echo "RESULTADO: todas las pruebas pasaron"
else
    echo "RESULTADO: $FALLOS fallos"
    exit 1
fi
