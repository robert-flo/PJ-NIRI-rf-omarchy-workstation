---
title: "Topología de Usuarios y Perfiles del Sistema"
tags:
  - capa-00-topologia
aliases:
  - Topología de Usuarios
  - Matriz de Usuarios
  - 00_1 Usuarios y Perfiles
date: 2026-12-01
---

# 👥 Topología de Usuarios y Perfiles del Sistema

> [!NOTE]
> **Navegación:**
> * Siguiente: [[01.1 - Sudo sin Contrasena (Passwordless Sudo)|01.1 — Sudo sin Contraseña (Passwordless Sudo)]]
> * Volver a: [[00_0_mapa_general_del_sistema|Índice General (MOC)]]

Esta máquina trabaja con varias cuentas y perfiles separados a propósito: así podés tener tu escritorio diario tranquilo, probar otros entornos y combinar compositores distintos (Niri y Hyprland) sin que unos dotfiles se metan con los de otros ni te toque arreglar desórdenes a mano.

---

## 🏛️ Matriz de Cuentas y Responsabilidades

| Usuario | Rol Principal | Entorno de Escritorio | Dotfiles y Gestión | Ciclo de Vida |
|---|---|---|---|---|
| **`<admin>`** | Administración y mantenimiento del equipo | Omarchy / Hyprland base | `robert-flo/rf-dotfiles` vía Chezmoi | **Persistente**: Usuario principal por defecto de cada máquina (sin nombre fijo), con privilegios `wheel`. |
| **`niri`** | Producción Wayland con Clavis | `niri-edge` + Clavis Shell | `robert-flo/rf-dotfiles` (perfil Clavis) | **Persistente**: Cuenta de trabajo diario para la experiencia Niri + Clavis. |
| **`niri-classic`** | Entorno Clavis Classic | `niri-edge` + Clavis Shell Classic | `robert-flo/rf-dotfiles` + `/opt/clavis-classic` | **Persistente**: Clavis con barra clásica de pastillas (pills), `ProfileHeaderCard` y `Device Settings` restaurados. |
| **`niri-upstream`** | Referencia pura vanilla de StatIndet | `niri-edge` + Quickshell Upstream | `/z/rf-dotfiles/.upstream/` + `/opt/clavis-upstream` | **Desechable**: Se limpia y se vuelve a armar sola en cada login vía PAM (`disposable-session-manager.sh`). |
| **`nyxuri`** | Entorno Nyxuri sobre Niri | `niri-edge` + Nyxuri | [`robert-flo/PJ-NIRI-fo-nyxuri`](https://github.com/robert-flo/PJ-NIRI-fo-nyxuri/tree/personal) + Chezmoi común | **Desechable**: Se limpia y se regenera sola en cada login vía PAM (`disposable-session-manager.sh`). |
| **`alexsh`** | Personalizaciones propias sobre `quickshell-dots` | Hyprland + Quickshell | [`robert-flo/quickshell-dots`](https://github.com/robert-flo/quickshell-dots/tree/personal) en rama `personal` (vía `forkhub` / ADR 0024) | **Persistente**: Cuenta permanente para personalizar mi fork directamente en rama `personal`; **no pasa por Chezmoi (`rf-dotfiles`)**. |
| **`efimero_ram`** | Sesión amnésica en RAM | Hyprland / Niri minimal | `/etc/guest-skel` (independiente) | **Efímero**: Confinado en RAM volátil (`tmpfs` 8GB), cero sudo y sin acceso a `/z/`. Ver [[01.7 - Usuario Especial Amnesico y Sandbox (guest)\|01.7 — efimero_ram]]. |
| **`efimero_desechable`** | Sesión desechable con Btrfs CoW | Hyprland / Niri + Waybar | `/home/.sandbox-golden` | **Efímero**: Rollback instantáneo desde snapshot dorado en NVMe con aceleración GPU. Ver [[01.8 - Usuario Sandbox Btrfs Desechable (sandbox)\|01.8 — efimero_desechable]]. |

> [!TIP]
> **Sobre `<admin>` y los usuarios de prueba:**
> - **`<admin>` no tiene nombre fijo:** en cada PC es simplemente el usuario administrador principal con el que instalaste el sistema, sin hardcodear un nombre único.
> - **Sin cuentas de prueba fijas:** `niri-test` (antes `sura`), `nyxuri-test` y `omarchy-test` ya no viven permanentemente en la máquina para no desperdiciar disco. Cuando necesitás probar algo limpio, las creás al vuelo y las borrás al terminar (mirá la guía paso a paso abajo).

---

## 🧪 Usuarios de Prueba Bajo Demanda (Creación y Limpieza)

Antes manteníamos cuentas de testbench fijas (`niri-test`, `nyxuri-test`, `omarchy-test`), pero tener múltiples `$HOME`, cachés y plugins duplicados todo el tiempo solo come espacio en el SSD cuando ni siquiera estás probando nada. Ahora el trato es sencillo: **creás el usuario justo cuando toca validar, probás al cien y lo destruís al terminar**. Para detalles adicionales de provisión y listas de verificación podés apoyarte en [[01.3 - Creacion de Usuarios y Cuentas de Sistema|01.3]] y [[06.2 - Validacion en Usuario Limpio (Testbench sura y nyxuri-test)|06.2]].

### Paso 1 — Crear el usuario temporal

Elegí el perfil que vas a probar (`"niri-test"`, `"nyxuri-test"` o `"omarchy-test"`), creá la cuenta con los grupos del sistema, asignale contraseña para poder entrar por SDDM, habilitá `linger` y dejá lista su regla de `sudoers` validada con `visudo -cf`:

```bash
TEST_USER="niri-test" # También puede ser "nyxuri-test" o "omarchy-test"

# 1. Crear cuenta y asignar grupos de administración y hardware
sudo useradd -m -s /bin/bash -G wheel,audio,input,video,kvm,storage,adbusers "$TEST_USER"

# 2. Poner contraseña (sin esto la cuenta queda bloqueada en SDDM)
sudo passwd "$TEST_USER"

# 3. Habilitar servicios de usuario en segundo plano
sudo loginctl enable-linger "$TEST_USER"

# 4. Crear y validar regla sudoers en /etc/sudoers.d/
tmp=$(mktemp)
printf "%s ALL=(ALL) NOPASSWD: ALL\nDefaults:%s verifypw = any\n" "$TEST_USER" "$TEST_USER" > "$tmp"
sudo visudo -cf "$tmp" && sudo install -o root -g root -m 0440 "$tmp" "/etc/sudoers.d/04_${TEST_USER}"
rm -f "$tmp"
```

### Paso 2 — Sembrar la configuración limpia según el entorno

- **Base común — Clavis / Omarchy (y base compartida para Nyxuri vía Chezmoi SSoT):**
  ```bash
  sudo -u "$TEST_USER" -H chezmoi apply --source=/z/rf-dotfiles --force
  ```

- **Adicional solo para Nyxuri:** además del Chezmoi común (`/z/rf-dotfiles`) de arriba, desplegá el perfil de [`robert-flo/PJ-NIRI-fo-nyxuri`](https://github.com/robert-flo/PJ-NIRI-fo-nyxuri/tree/personal) sobre esa cuenta (detalle completo de unidades en [[06.2 - Validacion en Usuario Limpio (Testbench sura y nyxuri-test)|06.2]]):
  ```bash
  sudo -u "$TEST_USER" -H nyxuri install full
  ```

### Paso 3 — Validar en consola y en sesión gráfica

Primero chequeá que la configuración del compositor sea válida sin siquiera salir de tu terminal:

```bash
# Para entornos Niri (niri-test o nyxuri-test)
sudo -u "$TEST_USER" -H niri validate -c "/home/${TEST_USER}/.config/niri/config.kdl"

# Para entornos Hyprland (omarchy-test)
sudo -u "$TEST_USER" -H Hyprland --verify-config
```

Si eso pasa limpio, cerrá sesión o cambiá de usuario en **SDDM**, entrá con `"$TEST_USER"` y revisá que el escritorio, la barra, los atajos y las apps respondan como esperás.

### Paso 4 — Destruir al terminar y recuperar el disco

Una vez confirmaste tu prueba, volás la cuenta por completo para que no quede ni un megabyte huérfano:

```bash
sudo loginctl disable-linger "$TEST_USER"
sudo loginctl terminate-user "$TEST_USER" || true
sudo rm -f "/etc/sudoers.d/04_${TEST_USER}" "/etc/sudoers.d/zz_04_${TEST_USER}"
sudo userdel -r "$TEST_USER"
```

---

## 🏝️ Cuentas Efímeras Confinadas Fuera de la Flota: `efimero_ram` y `efimero_desechable`

A diferencia del resto de la flota, **`efimero_ram`** y **`efimero_desechable`** existen para sesiones aisladas donde nada debe sobrevivir ni tocar tus archivos personales:

1. **`efimero_ram` (RAM volátil `tmpfs` 8GB):**
   - Su `$HOME` vive completamente en RAM (`tmpfs` de 8GB), sin tocar el SSD. Al cerrar sesión, la memoria se desmonta y todo se borra en el acto. Ver [[01.7 - Usuario Especial Amnesico y Sandbox (guest)|01.7 — efimero_ram]].
2. **`efimero_desechable` (Btrfs CoW con rollback instantáneo):**
   - Su `$HOME` corre en un subvolumen Btrfs sobre el NVMe con aceleración GPU nativa. Al cerrar sesión o reiniciar, se destruye y se restaura un snapshot limpio desde `/home/.sandbox-golden` en cuestión de 1 ms. Ver [[01.8 - Usuario Sandbox Btrfs Desechable (sandbox)|01.8 — efimero_desechable]].

**Reglas que comparten ambas cuentas:**
- **Fuera de `wheel` y de la flota:** cero acceso a `/z/`, `/zt/`, `/z-home-repos/` ni a los `$HOME` de otros usuarios.
- **Sin escalada de privilegios:** bloqueo explícito de `sudo` (`!ALL`) y de acciones administrativas de Polkit.
- **Apagar y reiniciar sí está permitido:** Polkit deja apagar o reiniciar la máquina desde la sesión gráfica.
- **LAN Shield en UFW:** bloquea cualquier escaneo o acceso a la red local doméstica y al router (`192.168.0.0/16`).
- **Listas para navegar seguro:** traen `brave-origin`, lanzador `fuzzel`, controles multimedia y Waybar con volumen y menú de energía.

---

## 🔐 Matriz de Grupos y Privilegios de Sistema

Todas las cuentas principales de la flota (y las de prueba bajo demanda) comparten los grupos esenciales para administrar el equipo y usar el hardware sin trabas (más `optical`, `lp` y `scanner` en cuentas persistentes con periféricos):

```text
wheel, audio, video, input, storage, kvm, adbusers (+ optical, lp, scanner)
```

* **`wheel`**: Da acceso a `sudo` sin pedir contraseña a cada rato mediante reglas en `/etc/sudoers.d/04_<usuario>` (ver [[01.1 - Sudo sin Contrasena (Passwordless Sudo)|01.1 — Sudo sin Contraseña]]) y habilita el acceso a las carpetas compartidas multiusuario.
* **`video` y `input`**: Dejan que el compositor Wayland capture teclado y ratón directo, además de manejar brillo y aceleración por hardware (DRM/KMS).
* **`audio`**: Acceso directo a PipeWire / WirePlumber.
* **`kvm`**: Virtualización acelerada por CPU/GPU para el Android Emulator (AVD) sin necesitar root.
* **`adbusers`**: Conexión a teléfonos Android físicos por USB con `adb` sin pelearte con permisos.

---

## 🗄️ Modelo de Aislamiento vs. Almacenamiento Compartido

La idea acá es simple: **no duplicar archivos pesados entre usuarios**, pero mantener aislado el estado personal de cada cuenta en su `$HOME`. Todo lo compartido vive en exactamente tres raíces bajo el grupo `wheel`:

```mermaid
flowchart TD
    subgraph Shared["Almacenamiento Compartido (Grupo wheel)"]
        Z_ROOT["/z/ (Espacio compartido multiusuario: nvims/rvim, rf-dotfiles, wallpaper-collection, android-projects, nyxuri)"]
        ZT_ROOT["/zt/ (Zona compartida temporal/efímera — nada permanente)"]
        ZHR_ROOT["/z-home-repos/ (Home Repos, .bare/ y repos/ worktrees)"]
    end

    subgraph UserHome["Espacio Aislado por Usuario ($HOME)"]
        CONFIG["~/.config/ (Dotfiles y enlaces hacia lo compartido)"]
        DATA["~/.local/share/ (Plugins compilados, datos y shada)"]
        STATE["~/.local/state/ y ~/.cache/ (Historial, sesiones y cachés)"]
    end

    Shared -->|XDG, symlinks y permisos 2770 + ACLs| CONFIG
    CONFIG -->|Aislamiento por cuenta| DATA
    CONFIG -->|Aislamiento por cuenta| STATE
```

1. **Almacenamiento compartido (3 raíces):**
   - **`/z/`** — Espacio compartido multiusuario con permisos `2770` (setgid), grupo `wheel` y ACLs por defecto:
     - Configuración de Neovim centrada en `rvim` (`/z/nvims/rvim`).
     - Dotfiles SSoT con Chezmoi (`/z/rf-dotfiles`).
     - Colección de fondos de pantalla y videos animados (`/z/wallpaper-collection`).
     - Proyectos móviles compartidos (`/z/android-projects`).
     - Componentes y recursos de Nyxuri (`/z/nyxuri`).
   - **`/zt/`** — Zona compartida temporal y efímera para pruebas rápidas y archivos desechables. Nada permanente vive acá.
   - **`/z-home-repos/`** — Home Repos centrales del ecosistema, con los bare clones en `/z-home-repos/.bare/` y el árbol compartido de worktrees en `/z-home-repos/repos/`.
2. **Aislado en cada `$HOME`:**
   - Plugins descargados o compilados por usuario (`~/.local/share/rvim` o `~/.local/share/nvim`).
   - Estado de sesión, historiales y cachés (`~/.local/state` y `~/.cache`).
   - Ajustes locales, sesiones de navegador o credenciales propias de la cuenta.

---

## 🔗 Próximos Pasos

- [[01.1 - Sudo sin Contrasena (Passwordless Sudo)|➡️ Configuración de Privilegios: Sudo sin Contraseña]]
- [[01.3 - Creacion de Usuarios y Cuentas de Sistema|➡️ Procedimiento de Creación de Usuarios]]
- [[02.1 - Directorio Compartido (z) y Permisos ACL|➡️ Configuración del Pool Compartido /z/]]
- [[06.2 - Validacion en Usuario Limpio (Testbench sura y nyxuri-test)|➡️ Validación en Usuario Limpio (Testbench)]]
- [[00_0_mapa_general_del_sistema|🏠 Volver al Índice General]]
