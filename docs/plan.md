---
title: "Plan: perfil dev-hija y unificación del onboarding"
tags:
  - plan
  - onboarding
  - perfiles
  - chezmoi
  - clavis
aliases:
  - Plan dev-hija
  - Perfiles de instalación
date: 2026-12-03
---

# 🗺️ Plan: perfil `dev-hija` y unificación del onboarding

> [!NOTE]
> **Estado:** Plan aprobado en sus decisiones de fondo; pendiente de implementación.
> **Objetivo:** una sola ruta de instalación donde lo único que cambia es el conjunto de usuarios, con perfiles declarativos en lugar de scripts sueltos.

## 1. Contexto y motivación

El onboarding actual es un "oneshot": `make install` converge toda la flota de usuarios, y los recortes se hacen con `--only-user <uno>`. Eso no permite expresar un perfil como "escritorio completo con estos 3 usuarios + amnésicos, sin el resto", y el trabajo de Chezmoi se repite en cuentas descartables que se regeneran en cada login.

La instalación es una sola: la misma para cualquier máquina. Lo único que varía es qué usuarios y qué componentes se materializan. Por eso el diseño correcto es un **manifiesto de perfil** consumido por una única ruta de código.

## 2. Decisiones acordadas

1. `dev-hija` corre como `--padre --full` (paridad con lo ya probado).
2. Se conserva la sincronización de forks (no se usa `--skip-fork-sync`).
3. El `$HOME` del usuario invocador queda vainilla: no recibe archivos de Chezmoi. Sí se mantiene el repositorio personal de pacman para paquetes como `ravn-webapps`.
4. Se corrige el cableado de Clavis Classic en esta misma tarea.
5. El perfil incluye 3 usuarios de escritorio: `niri`, `niri-classic` y `alexsh`, más los amnésicos `guest` y `sandbox`.
6. `make install-clavis` y `make install-alexsh` se jubilan como targets; los scripts quedan como módulos internos de la convergencia.

## 3. Auditoría del estado actual

### 3.1 Paridad de los targets

| Target | Cadena real | Veredicto |
|---|---|---|
| `make install` | `onboard --padre --full` → `converge` completo | referencia |
| `make install-clavis` | `onboard --padre --full --only-user niri` → `converge --only-user niri` | paridad alta, **no 100%** |
| `make install-alexsh` | `install-alexsh.sh` directo (sin onboard ni converge) | **no es paridad**: instalador de perfil |

Gaps concretos de `--only-user niri`:

- Se omite todo el bloque amnésico (`converge-workstation.sh:379`): PAM, ufw, skel, polkit, slices/drop-ins y usuarios `guest`/`sandbox`.
- Sudoers parcial (`:188-198`): no instala `99_guest-deny` ni `vpn`.
- Unidades systemd por usuario no se habilitan (`:1522-1523`): `vpn-update.timer`, `sandbox-btrfs-boot-reset.service`.
- `PASSWD_CHECK_USERS` queda reducido a un usuario (`:256-258`).
- Chezmoi sigue aplicándose al invocador además del usuario elegido (`:1102-1105`).
- La ayuda del Makefile (`make/install.mk:20`) y `07.7` afirman "paridad 100%", mientras `07.7:333` admite que se omiten amnésicos.

### 3.2 Qué hace `/z/rf-dotfiles` por perfil

Resolución en `.chezmoiignore.tmpl:27-39`:

| Usuario | Perfil | Archivos gestionados |
|---|---|---|
| `niri` | `clavis` | 649 |
| `niri-classic` | `clavis` | 649 (idénticos a `niri`) |
| `niri-upstream` | `clavis-upstream` | 183 |
| `alexsh` (si se aplicara) | `omarchy` | 401 |

- `niri` y `niri-classic` comparten exactamente los mismos dotfiles. La diferencia es el binario de Clavis Shell: `/usr` (rama `personal`) vs `/opt/clavis-classic` (rama `personal-classic`).
- `niri-classic` **no tiene cableado** hacia `/opt/clavis-classic`: faltan el `environment.d` y el drop-in de systemd análogos a los de `niri-upstream`
  (`.upstream/environment.d/10-clavis-upstream.conf` y `.upstream/systemd/10-upstream.conf`).
- `alexsh` está excluido del loop de Chezmoi (`converge-workstation.sh:1102-1105`) y `install-alexsh.sh` nunca invoca Chezmoi. Pero un `chezmoi apply` manual como `alexsh` resolvería al perfil `omarchy` y escribiría `.bashrc`, `.config/hypr/**`, `.config/omarchy/**`, `.config/kitty/**` y `.config/fastfetch/**`, en conflicto con los symlinks de `quickshell-dots`.

### 3.2.1 Matiz: Chezmoi del invocador no es solo dotfiles

Los `run_*` del invocador instalan herramientas de sistema (`opencode`, `spicetify`, `brief`, `helix`, `hunk`, `herdr`, contenedores de Zen). Si se saltea por completo, eso no corre. Propuesta: para el invocador usar `chezmoi apply --include=scripts` (home vainilla, scripts de sistema activos). El repo personal de pacman no depende de Chezmoi: se configura en la Etapa 1 del onboarding y los paquetes entran por Capa 03.

### 3.3 Completitud de `alexsh`

`install-alexsh.sh` cubre los tres extras del repo de dotfiles (`ai-config`, `sddm`, `vpn`) e instala siempre Codex + Claude, wallpapers y videos 1080p/4K, pixel-art, iconos, plugin de cursor, statuslines y pets. No hay flags opcionales apagados; el "arte ASCII" no tiene instalador aparte, viene en los dotfiles enlazados. Lo que falta en la ruta directa es la capa de estación, que resuelve `dev-hija`.

## 4. Perfil `dev-hija`

```yaml
users:          [niri, niri-classic, alexsh]
amnestic:       [guest, sandbox]
chezmoi_users:  [niri, niri-classic]
components:     todos los de sistema
skip:           [niri-upstream, niri-test, nyxuri, nyxuri-test, nyxuri-legacy, omarchy-test, hyde]
fork_sync:      true
```

Reglas:

- Los componentes de sistema se instalan siempre (PAM/ufw/skel/slices/drop-ins amnésicos, unidades, watchers, forkhub, synchub).
- Los usuarios solo afectan lo que es por usuario (creación, sudoers, Chezmoi, Clavis, alexsh).
- El invocador no recibe archivos en `$HOME`.
- Los usuarios descartables no se despliegan con Chezmoi: se regeneran en login.

## 5. Cambios por repositorio

### 5.1 Vault (`PJ-NIRI-rf-omarchy-workstation`)

1. `onboard-machine.sh`: `--profile <nombre>` y/o `--only-users u1,u2,...`; se propaga a `converge`.
2. `converge-workstation.sh`:
   - Reemplazar `ONLY_USER` por lista/perfil con helpers `user_selected()` y `component_selected()`.
   - Separar archivos de sistema amnésicos de la creación de sus usuarios.
   - Sudoers por loop sobre usuarios seleccionados.
   - Unidades systemd por componente/usuario existente.
   - Secciones Clavis/Nyxuri/alexsh/omarchy-test condicionadas al perfil.
   - Chezmoi: solo `chezmoi_users`; invocador con `--include=scripts`.
3. `make/install.mk`: `dev-hija` → `onboard --padre --full --profile dev-hija`; `install-clavis` e `install-alexsh` como alias o retirados.
4. Tests de dry-run e idempotencia.
5. Docs: `07.7`, README, ayuda del Makefile.

### 5.2 `rf-dotfiles`

1. Agregar `dot_config/environment.d/10-clavis-classic.conf.tmpl` (solo `niri-classic`):
   ```
   XDG_CONFIG_DIRS="/opt/clavis-classic/etc/xdg:/etc/xdg"
   QML2_IMPORT_PATH="/opt/clavis-classic/lib/qt6/qml:/usr/lib/qt6/qml"
   ```
2. Agregar `dot_config/systemd/user/clavis-shell.service.d/10-classic.conf.tmpl` con los mismos `Environment=`.
3. Guard para `alexsh`: que un `chezmoi apply` como ese usuario falle o no gestione nada.

## 6. Validación

- Dry-run de `dev-hija`: planifica `niri`, `niri-classic`, `alexsh`, `guest`, `sandbox`; instala unidades amnésicas; no toca usuarios omitidos.
- Dos corridas seguidas: la segunda con 0 cambios (idempotencia).
- `niri-classic` carga `/opt/clavis-classic` (verificar `XDG_CONFIG_DIRS`/`QML2_IMPORT_PATH` en su sesión).
- `niri` y `niri-classic` comparten el perfil `clavis` de Chezmoi salvo los 2 overrides classic.
- `alexsh` no recibe archivos de Chezmoi.
- `scripts/validate_vault.py` sin errores y tests de onboarding en verde.

## 7. Riesgos y pendientes

- El `--include=scripts` del invocador debe confirmarse (si se quiere home totalmente intacto, mover esos scripts al CLI empaquetado).
- La sincronización de forks se conserva, así que `dev-hija` seguirá mostrando el ruido de la auditoría de forks si algún fork falla.
- El retiro de targets debe conservar los scripts como módulos internos para no romper `converge`.
