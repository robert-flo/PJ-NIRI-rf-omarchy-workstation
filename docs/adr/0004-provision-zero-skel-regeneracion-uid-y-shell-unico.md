---
title: "ADR 0004: Provisión Zero-/etc/skel, Regeneración Segura Preservando UID/GID y Shell Único"
tags:
  - adr
  - arquitectura
  - usuarios
  - skel
  - idempotencia
  - chezmoi
  - shell
aliases:
  - ADR 0004
  - Provisión Zero-Skel y Regeneración Segura
date: 2026-12-02
---

# 🏛️ ADR 0004: Provisión Zero-`/etc/skel`, Regeneración Segura Preservando UID/GID y Shell Único

> [!NOTE]
> **Navegación y Metadatos:**
> * **Estado:** Aceptado (Vigente).
> * **Fecha:** 2026-12-02.
> * **Decisor:** Roberto Flores.
> * **Issues y Specs relacionados:** [HR-CLAVIS#32](https://github.com/robert-flo/HR-CLAVIS/issues/32) (salto seguro `exec fish` en sesiones interactivas), [HR-CLAVIS#282](https://github.com/robert-flo/HR-CLAVIS/issues/282) (provisión sin `/etc/skel` y regeneración segura en workstation), [HR-CLAVIS#283](https://github.com/robert-flo/HR-CLAVIS/issues/283) (spec hermano en `rf-dotfiles` para Chezmoi/shell).
> * **Vault de Referencia:** [[00_0_mapa_general_del_sistema|MOC]], [[01.3 - Creacion de Usuarios y Cuentas de Sistema|01.3 Creación de Usuarios]], [[07_7_mapa_de_scripts_del_repositorio|07_7 Mapa de Scripts]], [[docs/adr/0003-chezmoi-unificacion-dotfiles-y-paquetes|ADR 0003]].

---

## 1. Estado

**Aceptado**. Formaliza de manera vinculante tres pilares inseparables para el ciclo de vida de usuarios en `PJ-NIRI-rf-omarchy-workstation`: provisión inicial sin `/etc/skel`, separación estricta entre convergencia idempotente y regeneración explícita con preservación de UID/GID y parada ordenada de `linger`, y política única de login shell POSIX con transición interactiva a `fish` vía Chezmoi.

---

## 2. Contexto

Antes de esta decisión, el aprovisionamiento de cuentas en la estación presentaba tres fuentes recurrentes de contaminación y riesgo operativo:

1. **Contaminación cruzada por `useradd -m` y `/etc/skel`:** `/etc/skel` contiene la plantilla completa de Omarchy/Hyprland. Al crear perfiles distintos (`niri*`, `nyxuri*`, `*-test`, `omarchy-test`, `hyde` o cuentas futuras) con `useradd -m`, cada home nacía contaminado con archivos de Omarchy que colisionaban con sus dotfiles propios (solo `alexsh` contaba con una excepción aislada).
2. **Ausencia de regeneración segura y condiciones de carrera con `systemd linger`:** No existía un comando único y seguro para recrear un `$HOME` desde cero sin `userdel`. Los intentos manuales o `loginctl terminate-user` sin espera dejaban procesos de `user@<uid>.service` escribiendo en el directorio mientras se borraba, y borrar cuentas con `userdel` rompía la propiedad numérica de archivos compartidos en `/z`, `/z-home-repos` y `/z-drive`.
3. **Divergencia de shells y cobertura incompleta en Chezmoi:** Cambiar `/etc/passwd` a `/usr/bin/fish` rompía el parseo POSIX de `/etc/profile.d/*` en sesiones gráficas/TTY y tentaba a duplicar scripts en `/etc/fish/conf.d/`. Además, `nyxuri-legacy` quedaba fuera de `DOTFILES_USERS` en `converge-workstation.sh`.

---

## 3. Decisión

Se establecen tres directivas obligatorias centralizadas alrededor del helper compartido `scripts/omarchy-onboarding/lib-user-provisioning.sh`:

### 3.1. Aprovisionamiento Zero-`/etc/skel` (dejando `/etc/skel` intacto)

- El **100 % de las cuentas nuevas** creadas por la estación —incluidas todas las familias de escritorio (`niri*`, `nyxuri*`, `*-test`, `omarchy-test`, `alexsh`, `hyde`, cualquier perfil futuro) y las cuentas amnésicas (`guest`, `sandbox`)— nacen siempre mediante `up_create_user_no_skel`: `useradd -M` seguido de `install -d -m 0700 -o <user> -g <user> /home/<user>`, sin copiar jamás `/etc/skel`.
- Se elimina cualquier bifurcación por nombre de usuario en `converge-workstation.sh` y toda invocación a `useradd -m` en los flujos de provisión.
- **`/etc/skel` y su espejo en `assets/system/etc/skel` se conservan intactos**, sin borrar ni alterar archivos, para no romper dependencias del paquete de Omarchy ni herramientas externas.

### 3.2. Convergencia Idempotente vs. Regeneración Explícita Preservando UID/GID

- **Contrato no-destructivo por defecto:** `make install`, `make converge` y `make install-alexsh` (sin `--wipe`) son estrictamente idempotentes y **nunca** borran ni vacían directorios personales existentes; solo crean lo que falta o corrigen drift.
- **Regeneración explícita unificada:** Cualquier limpieza y recreación desde cero de un `$HOME` se dispara exclusivamente mediante targets/flags explícitos respaldados por `up_wipe_and_recreate_home` (`lib-user-provisioning.sh`):
  - `make regen-user USER=<u> [FORCE=1] [DRY_RUN=1]` (`scripts/omarchy-onboarding/regen-user.sh`): re-aprovisiona vía `install-alexsh.sh` si `USER=alexsh`, o vía `converge-workstation.sh --non-interactive` para el resto.
  - `make regen-test-users [DRY_RUN=1]` (`regen-user.sh --test-users`): verifica sesiones activas de todo el lote desechable (`niri-test`, `niri-upstream`, `nyxuri`, `nyxuri-test`, `nyxuri-legacy`, `omarchy-test`) antes de tocar ningún home, limpia y recrea cada cuenta existente y ejecuta `converge-workstation.sh` una sola vez al final.
  - `install-alexsh.sh --wipe [--force] [--dry-run]`: delega en el mismo helper compartido.
- **Invariantes de seguridad no negociables del helper:**
  1. Bloqueo incondicional sobre `root`, UID `0` y la cuenta administradora invocadora (`<admin>`).
  2. Comprobación vía `loginctl` de sesiones interactivas activas (ignorando sesiones `manager` / `manager-early` de `systemd linger`); si existe sesión interactiva, aborta sin cerrar ni matar la sesión.
  3. Confirmación interactiva `[s/N]` obligatoria en cuentas persistentes, saltable únicamente con `FORCE=1` o `--force`.
  4. Detención ordenada de `user@<uid>.service` y espera acotada (`pgrep -u <uid>`) hasta confirmar **0 procesos vivos** del UID; si persisten procesos, aborta sin borrar el home.
  5. **Prohibido `userdel`:** se conserva intacta la cuenta y su `uid:gid` numérico, borrando solo `/home/<u>` y recreándolo vacío `0700` con dueño `uid:gid` sin `/etc/skel`.
  6. Soporte completo de `--dry-run` / `DRY_RUN=1` sin efectos secundarios.

### 3.3. Login Shell POSIX Único (`/bin/bash`) + Salto Seguro `exec fish` vía Chezmoi

- Todas las cuentas gestionadas conservan `/bin/bash` como login shell POSIX en `/etc/passwd` (con la única excepción conocida de `hyde` usando `/usr/bin/zsh`), garantizando la carga estándar de `/etc/profile` y `/etc/profile.d/*` en SDDM, Wayland, TTY y SSH.
- **No se duplican** scripts de `/etc/profile.d/` en `/etc/fish/conf.d/`.
- La experiencia interactiva en `fish` para `niri*` y `nyxuri*` se delega exclusivamente en el mecanismo único y seguro `exec fish` gestionado declarativamente por Chezmoi en `rf-dotfiles` ([HR-CLAVIS#32](https://github.com/robert-flo/HR-CLAVIS/issues/32) y [HR-CLAVIS#283](https://github.com/robert-flo/HR-CLAVIS/issues/283)).
- Se incorpora `nyxuri-legacy` a `DOTFILES_USERS` en `converge-workstation.sh` para cerrar la brecha de cobertura de Chezmoi.

---

## 4. Alternativas Descartadas

1. **Vaciar o modificar `/etc/skel`:** Descartado porque Omarchy y herramientas externas esperan la presencia de la plantilla base; dejarlo intacto y usar `useradd -M` aísla los perfiles sin efectos colaterales.
2. **Recreación con `userdel -r` + `useradd`:** Descartado porque reasignar UID/GID dejaría archivos huérfanos o con propietario cruzado en `/z`, `/z-home-repos` y `/z-drive`.
3. **Poner `/usr/bin/fish` como login shell en `/etc/passwd` y reflejar `/etc/profile.d` en `/etc/fish/conf.d/`:** Descartado por incompatibilidad POSIX con hooks de entorno del sistema y alto costo de mantenimiento al duplicar variables en dos sintaxis.
4. **Resetear cuentas desechables dentro de `make converge`:** Descartado para preservar el principio de idempotencia no-destructiva; cualquier purga debe ser explícita (`make regen-user` / `make regen-test-users`).

---

## 5. Consecuencias

- **Perfiles 100 % limpios y deterministas:** Todo usuario nuevo o regenerado parte de un directorio vacío `0700` poblado únicamente por su fuente canónica (Chezmoi SSoT o `install-alexsh.sh`).
- **Seguridad verificable en CI y sin root:** La suite `tests/omarchy-onboarding/test-user-provisioning.sh` valida con stubs en `PATH` y `/home` temporal todos los invariantes de bloqueo, sesiones activas, `user@<uid>.service`, preservación de UID/GID, confirmación `[s/N]`/`FORCE=1` y `--dry-run`.
- **Preservación de almacenamiento compartido:** Ninguna regeneración altera UID/GID ni rompe permisos en `/z`, `/z-home-repos` o `/z-drive`.
- **Alineación entre repositorios:** Cierra la mitad de workstation ([HR-CLAVIS#282](https://github.com/robert-flo/HR-CLAVIS/issues/282)) en coordinación directa con la mitad de dotfiles en `rf-dotfiles` ([HR-CLAVIS#283](https://github.com/robert-flo/HR-CLAVIS/issues/283)).
