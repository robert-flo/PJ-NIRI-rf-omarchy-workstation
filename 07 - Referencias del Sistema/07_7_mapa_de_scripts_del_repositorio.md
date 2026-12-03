---
title: "Mapa de Scripts del Repositorio (Radiografía de scripts/)"
tags:
  - capa-07-referencias
  - scripts
  - inventario
  - automatizacion
  - arquitectura
aliases:
  - Mapa de Scripts del Repositorio
  - 07.7 Mapa de Scripts
  - 07_7 Mapa de Scripts del Repositorio
  - Radiografía de scripts
date: 2026-12-01
---

# 🗺️ Mapa de Scripts del Repositorio (`scripts/`)

> [!NOTE]
> **Navegación de Capa:**
> * Anterior: [[07.6 - Estandar de Duo Repositorios y Arbol de Decision (git-setup vs shared_dir)]]
> * Subir al Hub: [[07.0 - Referencias del Sistema (MOC)|📑 Hub de Capa 07]]
> * Índice Maestro: [[00_0_mapa_general_del_sistema|🏠 Inicio (MOC)]]
> * Catálogo CLI relacionado: [[07.5 - Catalogo y Manual de Herramientas CLI del Playbook]]

Acá tenés la radiografía completa y al día de todo lo que vive regado bajo `scripts/` en este repositorio: el árbol real por carpeta, cómo se conectan los scripts con el `Makefile`, `systemd`, `udev` y los hooks de PAM, qué llama a qué y cada flag, subcomando o variable de entorno verificada directo contra el código fuente.

> [!IMPORTANT]
> **Alcance de esta nota:**
> Este documento retrata estrictamente el estado actual del árbol `scripts/` (43 scripts ejecutables/librerías principales más pruebas auxiliares embebidas), sus puntos de entrada reales y los solapamientos o desfases visibles hoy en el código.

---

## 🌳 Árbol Completo de `scripts/`

```text
scripts/
├── README.md                                 (41 lín.)  Resumen operativo del directorio
├── validate_vault.py                         (133 lín.) Validador de frontmatter, wikilinks y fences del vault
│
├── omarchy-onboarding/                       Bootstrap de máquinas (PADRE/HIJA), convergencia y regeneración de usuarios
│   ├── README.md                             (49 lín.)
│   ├── onboard-machine.sh                    (1207 lín.) Onboarding en 4 etapas (sudoers, pacman, forkhub, rol)
│   ├── converge-workstation.sh               (1366 lín.) Convergencia idempotente de capas 01 a 07 (zero-/etc/skel vía helper, `--only-user`)
│   ├── lib-user-provisioning.sh              (532 lín.)  Helper compartido (`source`): `useradd -M` sin `/etc/skel` y wipe seguro preservando UID/GID
│   ├── regen-user.sh                         (213 lín.)  Regeneración explícita (`make regen-user` / `make regen-test-users`)
│   ├── install-clavis.sh                     (880 lín.)  Instalador modular de Clavis Shell + Niri (`niri`, zero-/etc/skel y `--wipe` vía helper)
│   ├── install-alexsh.sh                     (794 lín.)  Instalador integral e idempotente del perfil `alexsh` (`quickshell-dots`, `--wipe` vía helper)
│   ├── pkgbuilds/omarchy-hyprland-titlebars-git/PKGBUILD PKGBUILD parcheado para `hyprland-git`
│   └── ci-idempotencia.sh                    (150 lín.)  Suite de idempotencia e inocuidad (--dry-run)
│
├── forkhub/                                  Gestión declarativa de flota de forks y repos bare
│   ├── forkhub                               (1335 lín.) CLI principal de auditoría, sync upstream y update local
│   ├── repos.d/                              (20 archivos .conf: 11 clavis, 3 neovim, 2 nyxuri, 2 tools, 1 desktop, 1 omarchy)
│   └── systemd/
│       ├── forkhub.service                   (9 lín.)   Ejecuta /usr/local/bin/forkhub update --all
│       └── forkhub.timer                     (10 lín.)  Diario 04:30 con RandomizedDelaySec=1800
│
├── synchub/                                  Suite declarativa de sincronización (/z-drive -> Btrfs + Google Drive)
│   ├── synchub                               (527 lín.)  CLI declarativa con retención GFS en Btrfs
│   ├── targets.d/                            (4 .conf: boveda, idalia, tries, uploads-gracie)
│   └── systemd/
│       ├── synchub@.service                  (10 lín.)  Instancia parametrizada: /usr/local/bin/synchub sync %i
│       └── synchub@.timer                    (12 lín.)  OnBootSec=5min, OnUnitActiveSec=30min
│
├── sync-stack/                               Scripts individuales de respaldo /z-drive, watcher, barra QML y transferencias
│   ├── instalar.sh                           (172 lín.)  Instalador manual de la suite en /usr/local/bin y systemd
│   ├── sync-all                              (187 lín.)  Orquestador que encadena los 4 sync-* (con --poweroff y --replica)
│   ├── sync-tries                            (532 lín.)  Sync de /z-drive/tries + bóveda + GitHub SSoT + Btrfs
│   ├── sync-tries-watcher                    (48 lín.)   Demonio inotifywait con debounce de 5 min -> sync-tries
│   ├── sync-vaughan                          (252 lín.)  Sync híbrido de /z-drive/vaughan (Cloud SSoT + Btrfs)
│   ├── sync-idalia                           (188 lín.)  Sync Master/Hija de /z-drive/idalia <-> gdrive:Idalia
│   ├── sync-uploads-gracie                   (156 lín.)  Sync Master/Hija de /z-drive/uploads-gracie <-> gdrive:Uploads-Gracie
│   ├── sync-status                           (250 lín.)  Dashboard unificado en terminal del estado de /z-drive
│   ├── sync-hub-bar                          (148 lín.)  Salida JSON de estado para el widget de barra Quickshell
│   ├── sync-hub.qml                          (239 lín.)  Módulo QML para barra Omarchy (idéntico a sync-tries.qml)
│   ├── sync-tries.qml                        (239 lín.)  Módulo QML para barra Omarchy (idéntico a sync-hub.qml)
│   ├── exclusiones.txt                       (55 lín.)   Patrones de exclusión para rsync/rclone
│   ├── upload-moved-gdrive                   (66 lín.)   Subida dedicada de ~/MOVED_4 -> gdrive:MOVED_4
│   ├── upload-moved-shutdown-supervisor      (88 lín.)   Supervisor que vigila upload-moved3-gdrive.service y apaga al terminar
│   ├── watch-moved                           (9 lín.)    tail -f sobre /tmp/rclone-moved4.log
│   └── systemd/                              (10 unidades: rclone-gdrive-mount, sync-{tries,vaughan,idalia,uploads-gracie}.{service,timer}, sync-tries-watcher.service)
│
├── secrets/                                  Cifrado/descifrado seguro de secretos del sistema (age) y sync GPG CI
│   ├── lib-frase.sh                          (266 lín.)  Librería compartida (source) para manejo seguro de passphrase
│   ├── desbloquear-secretos.sh               (335 lín.)  Descifra en /dev/shm y aprovisiona SSH, rclone, gh, git y GPG
│   ├── cifrar-secretos.sh                    (50 lín.)   Empaqueta y cifra staging en secrets.tar.gz.age
│   ├── recifrar-interactivo.sh               (65 lín.)   Asistente interactivo de recifrado con limpieza opcional del staging
│   ├── probar-descifrado.sh                  (76 lín.)   Valida contraseña e integridad de secrets.tar.gz.age en RAM
│   ├── sync-arch-package-secrets.sh          (100 lín.)  Copia secrets GPG entre repos *-arch vía workflow efímero en GitHub Actions
│   └── secrets.tar.gz.age                    (paquete cifrado con age)
│
├── piloto-home/                              Suite reproducible de pruebas de $HOME por capas en usuarios *-test
│   ├── README.md                             (121 lín.)
│   ├── piloto-home.sh                        (717 lín.)  Orquestador wipe / deploy / snapshot / diff / checklist / run
│   ├── aislar-niri-test.sh                   (57 lín.)   Aísla /home/niri-test como subvolumen Btrfs dedicado
│   ├── test-piloto-home.sh                   (151 lín.)  Suite automatizada de pruebas en --dry-run + shellcheck
│   └── plugins/
│       ├── niri-actual.sh                    (55 lín.)   Plugin dotbare (niri-dotfiles + postinstall)
│       ├── niri-nuevo.sh                     (66 lín.)   Plugin pacman (ravn-home-*) + dotbare + ravn-home-sync
│       ├── hyprland-actual.sh                (29 lín.)   Plugin stub para Hyprland actual en omarchy-test
│       └── hyprland-nuevo.sh                 (29 lín.)   Plugin stub para Hyprland nuevo (ravn-home-hyprland)
│
├── guest-sandbox/                            Sesión amnésica volátil en RAM (tmpfs 8G)
│   └── guest-session-manager.sh              (124 lín.)  Monta tmpfs + /etc/amnesic-skel en login y destruye en logout
│
├── sandbox-btrfs/                            Sesión amnésica desechable sobre Btrfs CoW
│   └── sandbox-btrfs-manager.sh              (106 lín.)  Rollback instantáneo de /home/sandbox desde /home/.sandbox-golden
│
└── android-stack/                            Stack Google/Android + carpeta embebida pj-domina-rf-shared_dir
    ├── install_full_stack.sh                 (307 lín.)  Instalador one-shot de Antigravity, Android Studio, SDK, gcloud y firebase
    ├── nuevo-usuario.sh                      (170 lín.)  Aprovisiona Bash + Fish + agy/firebase + SDK compartido por usuario
    ├── setup_other_user.sh                   (61 lín.)   Variante anterior (solo Bash y ANDROID_HOME=$HOME/Android/Sdk)
    ├── guia_archivos_home_y_comparticion_multi_usuario.md (223 lín.)
    ├── prompt_agente_instalacion_antigravity_android_studio.md (292 lín.)
    └── pj-domina-rf-shared_dir/              (carpeta embebida versionada directo en git, sin .gitmodules)
        ├── shared_dir                        (62 lín.)   CLI instaladora de directorios compartidos 2770 + ACL + watcher + timer
        ├── helper/common.sh                  (106 lín.)  Librería compartida (validaciones, colores, dependencias)
        ├── scripts/
        │   ├── configure_shared_directory.sh (196 lín.)  Motor de creación de permisos, fix_shared_dir_perms.sh y systemd
        │   └── verify_shared_dir_monitoring.sh (161 lín.) Prueba en vivo del watcher con marcador temporal
        ├── Makefile + make/{git,docker,aliases}.mk
        ├── .git-hooks/pre-commit             (164 lín.)  Hook shfmt + shellcheck
        ├── .vscode/shellcheck.sh             (44 lín.)   Linter helper para el editor
        └── tests/{shared_dir,docker-make,git-make,changelog-automation}.sh
```

---

## 🔗 Diagrama de Relaciones (`Makefile`, `systemd`, PAM y Llamadas entre Scripts)

### 1. Puertas de Entrada del Sistema (`Makefile`, `systemd`, `udev` y PAM)

```mermaid
flowchart LR
    subgraph MAKE["Makefile raíz (make/*.mk)"]
        M_INST["install / install-padre / install-hija / install-clavis / install-clavis-fast / install-alexsh"]
        M_CONV["converge / audit"]
        M_REGEN["regen-user / regen-test-users"]
        M_IDEM["test-idempotence"]
        M_SEC["secrets / lock-secrets / test-secrets"]
        M_FORK["forks / forks-sync / forks-audit"]
        M_SYNC["sync / sync-replica / sync-status"]
        M_SAND["sandbox-status / sandbox-reset"]
        M_QUAL["vault-validate / lint"]
    end

    subgraph SYS["systemd, udev y PAM (assets/system/)"]
        PAM["PAM /etc/pam.d/system-login\n(pam_exec.so open/close_session)"]
        U1500["user@1500.service.d/cleanup.conf\n(ExecStopPost)"]
        U1501["user@1501.service.d/rollback.conf\n(ExecStopPost)"]
        S_BOOT["sandbox-btrfs-boot-reset.service"]
        S_FORK["forkhub.timer -> forkhub.service"]
        S_SHUB["synchub@.timer -> synchub@.service"]
        S_UDEV["99-almacen-btrfs.rules ->\nsynchub-btrfs-attach.service"]
        S_STACK["sync-{tries,vaughan,idalia,uploads-gracie}.timer\n+ sync-tries-watcher.service"]
        S_PERMS["{z,zt,z-drive,z-home-repos,\nandroid-sdk,android-projects}-perms.{service,timer}"]
    end

    subgraph CORE["Scripts principales en scripts/"]
        ONB["omarchy-onboarding/onboard-machine.sh"]
        CONV["omarchy-onboarding/converge-workstation.sh"]
        ALEX["omarchy-onboarding/install-alexsh.sh"]
        REGEN["omarchy-onboarding/regen-user.sh"]
        CI["omarchy-onboarding/ci-idempotencia.sh"]
        VAL["validate_vault.py"]
        DESB["secrets/desbloquear-secretos.sh"]
        CIF["secrets/cifrar-secretos.sh"]
        PROB["secrets/probar-descifrado.sh"]
        FK["forkhub/forkhub"]
        SHUB["synchub/synchub"]
        SALL["sync-stack/sync-all"]
        SSTAT["sync-stack/sync-status"]
        SIND["sync-stack/sync-{tries,vaughan,idalia,uploads-gracie}\n+ sync-tries-watcher"]
        GUEST["guest-sandbox/guest-session-manager.sh"]
        SAND["sandbox-btrfs/sandbox-btrfs-manager.sh"]
        SDIR["android-stack/pj-domina-rf-shared_dir/shared_dir"]
    end

    M_INST --> ONB
    M_INST -->|"install-alexsh"| ALEX
    M_CONV --> CONV
    M_REGEN --> REGEN
    M_IDEM --> CI
    M_SEC --> DESB
    M_SEC --> CIF
    M_SEC --> PROB
    M_FORK -->|"forks / forks-sync*"| FK
    M_SYNC --> SALL
    M_SYNC --> SSTAT
    M_SAND --> SAND
    M_QUAL --> VAL

    PAM --> GUEST
    PAM --> SAND
    U1500 --> GUEST
    U1501 --> SAND
    S_BOOT --> SAND
    S_FORK --> FK
    S_SHUB --> SHUB
    S_UDEV --> SHUB
    S_STACK --> SIND
    SDIR -.->|"genera watchers y unidades"| S_PERMS
```

> [!WARNING]
> **Desfases visibles hoy en `make/forks.mk`:**
> * `make forks-audit` intenta ejecutar `./scripts/forkhub/auditar-forks.sh`, pero ese archivo ya no existe en `scripts/forkhub/` (la auditoría contra upstream vive ahora en `forkhub upstream`).
> * `make forks-sync` llama a `forkhub sync`, pero el enrutador de `scripts/forkhub/forkhub` no reconoce `sync`: sus subcomandos reales son `sync-upstream` (forks contra upstream) y `update` (clones locales).

### 2. Llamadas Internas y `source` entre Scripts

```mermaid
flowchart TD
    subgraph ONBOARD["omarchy-onboarding/"]
        UPLIB["lib-user-provisioning.sh"]
        CI2["ci-idempotencia.sh"] -->|"--dry-run --padre / --hija"| ONB2["onboard-machine.sh"]
        ONB2 -->|"--full"| CONV2["converge-workstation.sh"]
        CONV2 -->|"source"| UPLIB
        CONV2 -->|"Capa 4.7 --embedded"| ALEX2["install-alexsh.sh"]
        ALEX2 -->|"source"| UPLIB
        REGEN2["regen-user.sh"] -->|"source"| UPLIB
        REGEN2 -->|"USER=alexsh"| ALEX2
        REGEN2 -->|"otros / --test-users"| CONV2
    end

    subgraph SECRETS["secrets/"]
        LIB["lib-frase.sh"]
        DESB2["desbloquear-secretos.sh"] -->|"source"| LIB
        CIF2["cifrar-secretos.sh"] -->|"source"| LIB
        RECIF2["recifrar-interactivo.sh"] -->|"source"| LIB
    end

    ONB2 -->|"sin gh auth"| DESB2
    ONB2 -->|"upstream / sync-upstream --all"| FK2["forkhub/forkhub"]
    CONV2 -->|"Capa 01 secretos"| DESB2

    subgraph SYNC["synchub/ y sync-stack/"]
        QML["sync-hub.qml / sync-tries.qml"] -->|"polling JSON"| BAR["sync-hub-bar"]
        QML -->|"clic"| SALL2["sync-all"]
        QML -->|"clic derecho"| SSTAT2["sync-status"]
        INST2["sync-stack/instalar.sh"] -->|"siembra inicial"| ST["sync-tries"]
        INST2 -->|"siembra inicial"| SI["sync-idalia"]
        INST2 -->|"siembra inicial"| SU["sync-uploads-gracie"]
        SALL2 --> ST
        SALL2 --> SV["sync-vaughan"]
        SALL2 --> SI
        SALL2 --> SU
        WT["sync-tries-watcher"] -->|"debounce 300s"| ST
        SHUB2["synchub/synchub"] -->|"status"| SSTAT2
        ST -.->|"status"| SSTAT2
        SV -.->|"status"| SSTAT2
        SI -.->|"status"| SSTAT2
        SU -.->|"status"| SSTAT2
    end

    subgraph PILOTO["piloto-home/"]
        TPIL["test-piloto-home.sh"] -->|"--dry-run"| PIL["piloto-home.sh"]
        PIL -->|"deploy"| PLUG["plugins/{niri,hyprland}-{actual,nuevo}.sh"]
    end

    subgraph ANDROID["android-stack/"]
        FULL["install_full_stack.sh"] -->|"sudo bash"| SDIR2["pj-domina-rf-shared_dir/shared_dir"]
        FULL -->|"bash"| NUEVO["nuevo-usuario.sh"]
        SDIR2 -->|"source"| COM["helper/common.sh"]
        SDIR2 -->|"source"| CONF["scripts/configure_shared_directory.sh"]
    end
```

---

## ⚠️ Solapamientos Visibles Hoy

Al revisar el código línea por línea saltan a la vista estos solapamientos activos dentro de `scripts/`:

| Par / Grupo solapado | Qué comparte hoy | Diferencia práctica real |
| :--- | :--- | :--- |
| **`scripts/synchub/synchub`** vs. **`scripts/sync-stack/sync-*`** | Sincronización de `/z-drive/{tries,idalia,uploads-gracie,boveda}` hacia Btrfs y Google Drive (`rclone` + `rsync` + escudo de carpeta vacía). | `synchub` es un único CLI declarativo (`/etc/synchub/targets.d/*.conf`, `synchub@.{service,timer}`, retención GFS en Btrfs y disparo `udev` en `synchub-btrfs-attach.service`), aunque delega `synchub status` a `sync-status`. `sync-stack/` trae un script por carpeta, `sync-all` (usado por `make sync`), `sync-vaughan` (que no tiene `.conf` en `synchub/targets.d/`), `sync-tries-watcher` (debounce 5 min), `sync-hub-bar` y los scripts legados `upload-moved-*` / `watch-moved`. |
| **`scripts/sync-stack/instalar.sh`** vs. **`scripts/omarchy-onboarding/converge-workstation.sh`** | Despliegue en `/usr/local/bin/`, `/etc/rclone/` y `/etc/systemd/system/` de la suite de `/z-drive`. | `converge-workstation.sh` copia desde `assets/system/` e incluye `sync-vaughan` y `synchub`; `instalar.sh` copia desde `scripts/sync-stack/` pero **omite `sync-vaughan` y `sync-vaughan.timer`** en sus arreglos de instalación. |
| **`scripts/sync-stack/sync-hub.qml`** vs. **`scripts/sync-stack/sync-tries.qml`** | Widget de Quickshell para la barra (239 líneas cada uno). | Son **archivos idénticos byte a byte** y ambos conservan rutas hardcodeadas `/home/tanjiro/.local/bin/sync-hub-bar` y `/home/tanjiro/.local/bin/sync-all`. |
| **`scripts/secrets/cifrar-secretos.sh`** vs. **`scripts/secrets/recifrar-interactivo.sh`** | Ambos hacen `source lib-frase.sh` y ejecutan `cifrar_paquete_seguro`. | `cifrar-secretos.sh` es el envoltorio directo que invoca `make lock-secrets`; `recifrar-interactivo.sh` añade pantalla limpia, listado previo del staging y pregunta final para borrar el directorio temporal. |
| **`scripts/android-stack/nuevo-usuario.sh`** vs. **`scripts/android-stack/setup_other_user.sh`** | Aprovisionamiento por usuario de `ANDROID_HOME`, `agy`, `firebase`, `google-chrome` y SDK Python `google-antigravity`. | `nuevo-usuario.sh` (invocado por `install_full_stack.sh`) apunta `ANDROID_HOME` a `/opt/android-sdk`, añade `/z/android-projects` y configura Bash + Fish. `setup_other_user.sh` es una versión anterior solo para Bash que sigue apuntando `ANDROID_HOME` a `$HOME/Android/Sdk`. |
| **`scripts/android-stack/install_full_stack.sh`** vs. **`scripts/omarchy-onboarding/converge-workstation.sh`** | Instalación de toolchain Android/Java/Kotlin/Gradle, paquetes AUR de Google y `/etc/profile.d/android.sh`. | `install_full_stack.sh` compila paquetes AUR con `makepkg` directo y llama a `pj-domina-rf-shared_dir/shared_dir`; `converge-workstation.sh` (Capa 03) instala vía `pacman` + `yay` leyendo `.chezmoidata/packages.json` y espejos de `assets/system/`. |
| **`scripts/piloto-home/aislar-niri-test.sh`** vs. **`scripts/piloto-home/piloto-home.sh wipe`** | Detener `user@uid` y convertir `/home/niri-test` en subvolumen Btrfs dedicado (`700`). | `aislar-niri-test.sh` es un helper puntual solo para `niri-test` (sin snapshot previo); `piloto-home.sh wipe` opera sobre cualquier `*-test` y toma snapshot de seguridad antes de recrear. |

---

## 📋 Fichas Completas por Dominio

> [!TIP]
> El conteo de líneas indicado en cada ficha corresponde al código real actual del repositorio (`wc -l`). Todos los subcomandos, flags y variables de entorno provienen directamente de los `case`, `getopts` y expansiones `${VAR:-...}` de cada archivo.

### 1. Raíz de `scripts/`

#### `scripts/validate_vault.py` (~133 líneas)
- **Qué hace:** Escanea todos los `.md` del vault (excluyendo `.git/`, `.obsidian/` y `scripts/`). Valida que cada nota (salvo `README.md` y `AGENTS.md`) tenga frontmatter YAML con `title`, `tags`, `aliases` y `date`, que los bloques de código cercados estén balanceados y que cada wikilink `[[...]]` (incluyendo los escapados con `\|` dentro de tablas) resuelva a una nota o recurso real en `assets/`.
- **Quién lo invoca:** `make vault-validate` (`make/quality.mk`) o ejecución manual (`python3 scripts/validate_vault.py`).
- **A quién llama:** Ningún otro script; solo librería estándar de Python (`os`, `re`, `sys`).
- **Flags / subcomandos / env vars:** Ninguno. Toma la raíz del vault relativa a `__file__` (`..`). Sale con código `0` si hay 0 errores críticos (las advertencias de frontmatter no fallan el comando) y `1` si hay errores.

---

### 2. `scripts/omarchy-onboarding/`

#### `scripts/omarchy-onboarding/onboard-machine.sh` (~1207 líneas)
- **Qué hace:** Asistente de incorporación de una máquina Arch/Omarchy en 4 etapas:
  - **Etapa 0 (Pre-Flight):** Normaliza reglas `%wheel` en `/etc/sudoers.d/00-omarchy-wheel`, crea `04_<user>` y `zz_04_<user>` con `NOPASSWD`, sincroniza `/etc/forkhub/repos.d/*.conf` y audita/sincroniza forks contra upstream si hay `gh` autenticado.
  - **Etapa 1:** Instala `acl` y `git`, asegura `$ZROOT` (`2770 root:wheel` + ACLs), agrega y firma la clave GPG de `[omarchy-personal]` (retirando la vieja), crea `/etc/pacman.d/omarchy-personal.conf`, el flag `omarchy-personal-dev.flag` (solo PADRE) y el hook `pre-refresh-pacman.d/10-omarchy-personal`, converge `pacman.conf` y corre `pacman -Sy`.
  - **Etapa 2 (bifurcación por rol):** En **PADRE** clona `/z/pj-omarchy`, inicializa con `./pj listo` (o parsea `proyecto.yml` / `clone-repos.sh`), reconcilia permisos/ACLs/`safe.directory`, crea symlinks `/z/fo-omarchy` y `/z/fork-docs` y activa Modo Live con `omarchy dev link --no-reboot`. En **HIJA** corre `omarchy update`, `omarchy provision user --force`, `omarchy reinstall pkgs` y `omarchy refresh herdr`.
  - **Etapa 3:** Verifica paquetes `omarchy*`, repo `[omarchy-personal]` y `omarchy dev status`. Si se pasó `--full`, encadena `converge-workstation.sh`.
- **Quién lo invoca:** `make install`, `make install-padre` (`--padre --full`), `make install-hija` (`--hija --full`), `make install-clavis` (`--padre --full --only-user niri`), `ci-idempotencia.sh`, symlink `/usr/local/bin/omarchy-onboard` o manual.
- **A quién llama:** `scripts/forkhub/forkhub` (`upstream`, `sync-upstream --all`), `scripts/secrets/desbloquear-secretos.sh` (si falta `gh auth` en terminal interactiva), `scripts/omarchy-onboarding/converge-workstation.sh` (con `--full`, propagando `--only-user`) y `$WORKSPACE_DIR/pj listo` o `clone-repos.sh`.
- **Flags y opciones:**
  - `--padre`, `--dev`: selecciona rol PADRE (si no se pasa rol, pregunta interactivamente `1` o `2`).
  - `--hija`, `--client`, `--hijas`: selecciona rol HIJA.
  - `--users "<u1 u2...>"`: usuarios adicionales a validar/aprovisionar.
  - `--only-user <user>`: con `--full`, converge todas las capas (01–07) con paridad 100 % creando y aprovisionando un único perfil de escritorio (ej. `niri`).
  - `--skip-fork-sync`: omite la auditoría y sincronización previa de forks.
  - `--full`: al terminar el onboarding ejecuta `converge-workstation.sh` (heredando `--dry-run` si aplica).
  - `-n`, `--dry-run`: simula sin modificar el sistema ni requerir `root`.
  - `-h`, `--help`: muestra ayuda.
- **Variables de entorno:** `ZROOT` (default `/z`), `OMARCHY_WORKSPACE_DIR` (default `$ZROOT/pj-omarchy`), `DEV_DIR` (default `$ZROOT/fo-omarchy`), `PACMAN_CONF` (`/etc/pacman.conf`), `PACMAN_D` (`/etc/pacman.d`), `SUDOERS_D` (`/etc/sudoers.d`), `FORKHUB_CONF_DIR` (`/etc/forkhub/repos.d`), `SKIP_FORK_SYNC` (`false`), `SUDO_USER`, `TMPDIR`.

#### `scripts/omarchy-onboarding/converge-workstation.sh` (~1417 líneas)
- **Qué hace:** Converge de forma idempotente y no-destructiva las capas 01 a 07 completas de la workstation leyendo espejos de `assets/system/` y paquetes de `/z/rf-dotfiles/.chezmoidata/packages.json`: sudoers + `zz_04_<admin>`, secretos `age`, fix `i915.conf` + `mkinitcpio -P`, `/etc/skel` intacto, provisión unificada sin `/etc/skel` (`up_create_user_no_skel`) para los 10 perfiles estándar (`niri`, `niri-classic`, `niri-upstream`, `niri-test`, `nyxuri`, `nyxuri-upstream`, `nyxuri-upstream`, `omarchy-test`, `hyde`, `alexsh`) y amnésicos (`guest`, `sandbox`), SDDM tema Rice, directorios `/z*` y `/opt/android-sdk`, clones `/z/rf-dotfiles` y `/z/wallpaper-collection`, watchers de permisos, `synchub` + `sync-stack` + `rclone`, paquetes oficiales/personales/AUR + SDK Android, compilación de `niri-edge`/`key-cli`/`quickshell` (Clavis, Classic, Upstream)/`clavis-fish-theme`/`my_zsh_prompt`, MacTahoe, Nyxuri (Edge + Stable), delegación de `alexsh` a `install-alexsh.sh --embedded`, `chezmoi apply` (incluyendo `nyxuri-upstream`), wrappers Neovim, `forkhub`, symlink `omarchy-onboard` y habilitación de timers `systemd`.
- **Quién lo invoca:** `make converge`, `make audit` (`--dry-run`), `onboard-machine.sh --full`, `regen-user.sh` (re-aprovisionamiento post-wipe) o manual con `sudo`.
- **A quién llama:** Hace `source` de `scripts/omarchy-onboarding/lib-user-provisioning.sh`; invoca `scripts/omarchy-onboarding/install-alexsh.sh` (`--embedded`), `scripts/secrets/desbloquear-secretos.sh` (si `--unlock-secrets` o faltan `/etc/rclone/rclone.conf` o `~/.ssh/id_ed25519`, fuera de `--dry-run`) y utilidades del sistema (`pacman`, `yay`, `chezmoi`, `cargo`, `cmake`, `systemctl`, `udevadm`, etc.).
- **Flags y opciones:**
  - `-n`, `--dry-run`: audita cambios previstos sin escribir ni requerir `root`.
  - `--skip-builds`: salta compilaciones pesadas de `niri-edge`, `key-cli` y las tres variantes de `quickshell`.
  - `--unlock-secrets`, `--secrets`: fuerza el desbloqueo del bundle `secrets.tar.gz.age`.
  - `--non-interactive`, `--batch`, `-y`: ejecución desatendida sin prompts de contraseñas (usa el hash del admin como respaldo).
  - `--only-user <user>`: converge todas las capas (01–07) con paridad 100 % pero creando y aprovisionando únicamente el usuario indicado (omite otros perfiles, amnésicos y builds de variantes no usadas).
  - `-h`, `--help`: muestra ayuda.
- **Variables de entorno:** `BUILD_DIR` (default `/opt/src`), `OMARCHY_PATH` (default `/z/fo-omarchy`), `SUDO_USER`, `USER`, `TMPDIR`.

#### `scripts/omarchy-onboarding/lib-user-provisioning.sh` (~532 líneas — librería `source`)
- **Qué hace:** Fuente única de verdad ([[docs/adr/0004-provision-zero-skel-regeneracion-uid-y-shell-unico|ADR 0004]]) para provisión sin `/etc/skel` y regeneración segura preservando UID/GID:
  - `up_create_user_no_skel`: crea cuentas nuevas con `useradd -M` + `install -d -m 0700 -o <u> -g <u> /home/<u>` (idempotente; soporta `--uid`, `--shell`, `--groups`, `--home`, `--dry-run`).
  - `up_ensure_empty_home`: crea un directorio personal vacío `0700` sin `/etc/skel`.
  - `up_is_protected_user` / `up_resolve_admin_user`: bloquea incondicionalmente `root`, UID `0` y la cuenta administradora invocadora (`<admin>`).
  - `up_has_active_interactive_session`: consulta `loginctl list-sessions` ignorando sesiones `manager` / `manager-early` de `systemd linger`.
  - `up_stop_user_manager_and_wait`: detiene `user@<uid>.service` y espera de forma acotada (`pgrep -u <uid>`) hasta confirmar 0 procesos vivos.
  - `up_wipe_and_recreate_home`: orquesta el flujo seguro completo (bloqueo `root`/`<admin>` → 0 sesiones activas → `[s/N]` en persistentes con bypass `FORCE=1`/`--force` → parada ordenada + 0 procesos → `rm -rf` + `install -d -m 0700 -o <uid> -g <gid>` sin invocar jamás `userdel`; soporta `--dry-run`).
  - `UP_DISPOSABLE_USERS`: lista canónica del lote desechable (`niri-test`, `niri-upstream`, `nyxuri`, `nyxuri-upstream`, `nyxuri-upstream`, `omarchy-test`).
- **Quién la carga (`source`):** `converge-workstation.sh`, `install-clavis.sh`, `install-alexsh.sh`, `regen-user.sh` y la suite automatizada `tests/omarchy-onboarding/test-user-provisioning.sh`.
- **Variables de entorno:** `UP_HOME_ROOT` (default `/home`), `UP_ADMIN_USER`, `UP_STOP_TIMEOUT` (default `15`), `UP_POLL_INTERVAL` (default `0.2`), `FORCE`, `SUDO_USER`, `INVOKING_USER`.

#### `scripts/omarchy-onboarding/regen-user.sh` (~213 líneas)
- **Qué hace:** Punto de entrada explícito para regenerar desde cero el `$HOME` de una cuenta existente (o del lote desechable completo) usando `lib-user-provisioning.sh`, preservando estrictamente la cuenta y su UID/GID y re-aprovisionando de forma canónica (`alexsh` → `install-alexsh.sh`; cualquier otro perfil o lote `--test-users` → `converge-workstation.sh --non-interactive` una sola vez al final). En modo `--test-users` realiza un preflight atómico de sesiones activas sobre los 6 perfiles desechables antes de tocar ningún directorio.
- **Quién lo invoca:** `make regen-user USER=<u> [FORCE=1] [DRY_RUN=1]`, `make regen-test-users [DRY_RUN=1]` (`make/install.mk`) o manual con `sudo`.
- **A quién llama:** Hace `source` de `lib-user-provisioning.sh`; invoca `install-alexsh.sh` (para `alexsh`) o `converge-workstation.sh` (para el resto y `--test-users`).
- **Flags y opciones:** `--test-users`, `-f`/`--force` (equivalente a `FORCE=1`), `-n`/`--dry-run`, `--skip-builds`, `-h`/`--help`, `<usuario>`.
- **Variables de entorno:** `FORCE`, `INVOKING_USER`, `UP_CONVERGE_SCRIPT`, `UP_ALEXSH_SCRIPT`, `UP_ALLOW_NON_ROOT` (costuras de prueba).

#### `scripts/omarchy-onboarding/install-clavis.sh`
- **Qué hace:** Instala y converge de forma idempotente el entorno gráfico de **Clavis Shell + Niri Edge** enfocado en el usuario `niri` (o `--user <nombre>`): usuario sin `/etc/skel` vía `up_create_user_no_skel`, wipe explícito opcional `--wipe` vía `up_wipe_and_recreate_home`, paquetes repo y AUR sin conflictos (`quickshell`/`quickshell-git`, `mpvpaper`), `/z/rf-dotfiles` y `/z/wallpaper-collection`, compilación e instalación de `niri-edge`, `key-cli`, Clavis Shell (`/usr`), `clavis-fish-theme`, `prompt`, tema MacTahoe + defaults de sistema, `chezmoi apply` (salvo `--skip-chezmoi`), paleta Matugen, `clavis/outputs.kdl`, `gsettings`, servicios de usuario Clavis, `niri-update.timer`, SDDM y definiciones `forkhub` de Clavis.
- **Quién lo invoca:** `make install-clavis-fast` (`make/install.mk`), `converge-workstation.sh` (Capa 4.1–4.4 con `--embedded --skip-chezmoi`, usado tanto por `make install` como por `make install-clavis`) o manual con `sudo`.
- **A quién llama:** Hace `source` de `lib-user-provisioning.sh`.
- **Flags y opciones:** `-n`/`--dry-run`, `--skip-builds`, `--skip-chezmoi`, `--wipe`, `-f`/`--force` (bypass `[s/N]` en `--wipe`, equivalente a `FORCE=1`), `--user <nombre>`, `--embedded`, `-h`/`--help`.

#### `scripts/omarchy-onboarding/install-alexsh.sh` (~794 líneas)
- **Qué hace:** Instala y converge de forma idempotente el perfil aislado `alexsh` (`robert-flo/quickshell-dots`, rama `personal`): creación de cuenta sin `/etc/skel` vía `up_create_user_no_skel`, wipe explícito opcional `--wipe` vía `up_wipe_and_recreate_home`, paquetes repo/AUR sin conflictos, migración en 2 etapas a `hyprland-git` + `hyprlock-git` + `omarchy-hyprland-titlebars-git`, compilación de `cursorshape.so`, 13 symlinks + `hardware.lua` con `TZ`, iconos `Suru++-Asprómauros`, releases `v1.0`, Codex/Claude (`mise` + `extras/ai-config/install.sh`), helper VPN (`vpn-update.timer`), SDDM Rice canónico y `forkhub`. Sin `--wipe` es 100 % no-destructivo.
- **Quién lo invoca:** `make install-alexsh` (`make/install.mk`), `converge-workstation.sh` (Capa 4.7 con `--embedded`), `regen-user.sh` (para `USER=alexsh`) o manual con `sudo`.
- **A quién llama:** Hace `source` de `lib-user-provisioning.sh`.
- **Flags y opciones:** `-n`/`--dry-run`, `--skip-builds`, `--wipe`, `-f`/`--force` (bypass `[s/N]` en `--wipe`, equivalente a `FORCE=1`), `--embedded`, `-h`/`--help`.
#### `scripts/omarchy-onboarding/ci-idempotencia.sh` (~150 líneas)
- **Qué hace:** Valida idempotencia e inocuidad de `onboard-machine.sh --dry-run`. Si corre como `root` (ej. contenedor Arch de CI), instala dependencias mínimas, crea el usuario `ci` y se re-ejecuta como `ci`. Corre dos veces `--dry-run --padre` y dos veces `--dry-run --hija` en un sandbox temporal, compara salidas normalizadas con `diff -u` y comprueba que el sandbox, `/etc/pacman.conf` y `git config --system` queden intactos.
- **Quién lo invoca:** `make test-idempotence` (`make/install.mk`), CI o manual.
- **A quién llama:** `scripts/omarchy-onboarding/onboard-machine.sh`.
- **Flags / subcomandos / env vars:** Sin flags CLI. Respeta `RUNNER_TEMP` y `TMPDIR`; exporta `ZROOT` y `OMARCHY_WORKSPACE_DIR` apuntando al sandbox aislado.

---

### 3. `scripts/forkhub/`

#### `scripts/forkhub/forkhub` (~1335 líneas)
- **Qué hace:** CLI declarativa para toda la flota de repositorios y forks (20 archivos `.conf` en `repos.d/` o `/etc/forkhub/repos.d/`): consulta el estado local (`status`), audita toda la topología de clones en disco buscando árboles sucios, commits sin push o repos en `/zt` (`audit`), supervisa/poda/sincroniza repos bare en `/z-home-repos/.bare` (`bare`), compara forks contra sus upstreams vía GitHub API (`upstream`), sincroniza forks respetando las estrategias `adr0024`, `rebase-branch`, `ff-only`, `adr013` o congelados `manual`/`frozen`/`none` (`sync-upstream`), actualiza clones locales protegiendo árboles sucios y creando refs de respaldo `refs/forkhub/backup/...` (`update`), y registra/retira definiciones `.conf` (`add`/`remove`).
- **Quién lo invoca:** `make forks` (`forkhub status`), `make forks-sync` (nota: llama `forkhub sync`, subcomando inexistente hoy), `forkhub.timer` → `forkhub.service` (`/usr/local/bin/forkhub update --all` diario a las 04:30), `onboard-machine.sh` (`upstream` y `sync-upstream --all`), o manual.
- **A quién llama:** Ejecuta `eval "$post_update"` si está definido en el `.conf` de cada repo tras actualizarlo; usa `git`, `gh`, `python3` y `notify-send`.
- **Subcomandos y flags:**
  - `status [--upstream|-u]`: dashboard local (o delega a `upstream`).
  - `audit [-d|--dirty-only]`: recorre `/z-home-repos`, `/z-home-repos/repos`, `/z/vaults`, `/z/pj-omarchy`, `/z/rf-dotfiles`, `/z/nvims`, `/z/wallpaper-collection`, `/z-drive/tries`, `/opt/src`, `/zt`, y al final incluye `bare audit --inline`.
  - `bare [audit|status|prune|sync|fetch]`: `audit` acepta `-d|--dirty-only` y `--inline`; `sync` acepta `-n|--dry-run`.
  - `upstream` / `check-upstream [target] [-g|--group <g>] [-a|--all]`: auditoría vía `gh api`.
  - `sync-upstream [fork|-a|--all] [-n|--dry-run] [-g|--group <g>]`: sincroniza forks en un directorio temporal según `sync_strategy`.
  - `update [repo|-a|--all] [-n|--dry-run] [-g|--group <g>] [-f|--force]`: actualiza clones locales (`-f` incluye repos con `auto_update=false`).
  - `add <nombre> <ruta_dir> [branch] [remote] [group]`: genera `<nombre>.conf`.
  - `remove` / `rm <nombre> [-f|--force]`: borra el `.conf` sin tocar el repo en disco.
  - `list` / `repos` / `targets`: lista las definiciones cargadas.
  - `-h`, `--help`, `help`: ayuda general o por subcomando.
- **Variables de entorno:** `FORKHUB_CONF_DIR` (prioridad sobre `/etc/forkhub/repos.d` y `${SCRIPT_DIR}/repos.d`), `RAVN_HOME_REPOS_ROOT` (para resolver `.bare` y `repos` en `bare`), `TMPDIR`, `WAYLAND_DISPLAY` / `DISPLAY`.

---

### 4. `scripts/synchub/`

#### `scripts/synchub/synchub` (~527 líneas)
- **Qué hace:** CLI declarativa para sincronizar objetivos definidos en `/etc/synchub/targets.d/*.conf` (`boveda`, `idalia`, `tries`, `uploads-gracie`) hacia el disco externo `ALMACEN_BTRFS` (con `rsync`, snapshots Btrfs read-only y poda GFS: 12 horarios, 7 diarios, 4 semanales, 3 mensuales) y hacia Google Drive con `rclone`. Incluye escudo de carpeta vacía, bloqueo por objetivo (`flock` en `/z-drive/.sync-state/<target>.lock`) y supervisor de apagado `--poweroff`.
- **Quién lo invoca:** `synchub@.timer` → `synchub@.service` (`/usr/local/bin/synchub sync %i` cada 30 min), regla `udev` `99-almacen-btrfs.rules` → `synchub-btrfs-attach.service` (`/usr/local/bin/synchub sync tries --local-only` al montar `ALMACEN_BTRFS`), o manual.
- **A quién llama:** `sync-status` (desde `synchub status`, si está en `PATH`), `rsync`, `rclone`, `btrfs`, `python3` (cálculo GFS), `systemctl` y `notify-send`.
- **Subcomandos y flags:**
  - `status`, `--status` (también es el subcomando por defecto si se corre sin argumentos).
  - `sync [target|--all|all]` (o pasando directamente el `<target>` como primer argumento): acepta `-n|--dry-run`, `-c|--copy`, `-l|--local-only`, `-r|--cloud-only`, `--pull`, `--force-delete`, `--poweroff|--shutdown`.
  - `add <nombre>`: crea `/z-drive/<nombre>` (`2770 root:wheel` + ACL), despliega symlinks en `/home/*` y `/etc/skel`, escribe el `.conf` y habilita `synchub@<nombre>.timer`.
  - `remove` / `rm <nombre>`: deshabilita el timer/servicio, retira symlinks y borra el `.conf` (conserva datos).
  - `prune-snapshots` / `prune [prefijo]`: ejecuta poda GFS sobre `.snapshots` en `ALMACEN_BTRFS` (prefijo por defecto `tries`).
  - `targets` / `list`: lista los `.conf` existentes.
  - `-h`, `--help`, `help`.
- **Variables de entorno:** No lee overrides externos para rutas (`CONF_DIR`, `STATE_DIR` y `EXCLUDE_FILE` son constantes); solo inspecciona `WAYLAND_DISPLAY` / `DISPLAY` para notificaciones.

---

### 5. `scripts/sync-stack/`

#### `scripts/sync-stack/instalar.sh` (~172 líneas)
- **Qué hace:** Despliega manualmente la suite de `/z-drive`: instala dependencias faltantes (`rsync`, `rclone`, `inotify-tools`, `fuse3`), habilita `user_allow_other` en `/etc/fuse.conf`, configura `ROLE` en `/etc/rclone/sync-{idalia,uploads-gracie}.conf`, copia 10 ejecutables a `/usr/local/bin/` (ver nota: no incluye `sync-vaughan`), instala `exclusiones-sync.txt` y los módulos QML en `/home/*` y `/etc/skel`, realiza siembra inicial si las carpetas locales están vacías y habilita unidades `systemd` + symlink `~/Cloud`.
- **Quién lo invoca:** Manual con `sudo`.
- **A quién llama:** `/usr/local/bin/sync-idalia --replica`, `/usr/local/bin/sync-uploads-gracie --replica` y `/usr/local/bin/sync-tries --pull` cuando detecta carpetas locales vacías.
- **Flags / env vars:** `--master` (default), `--replica` / `--hija`, `-h` / `--help`. Sin variables de entorno configurables.

#### `scripts/sync-stack/sync-all` (~187 líneas)
- **Qué hace:** Orquestador global de `/z-drive` que dispara en secuencia `sync-tries`, `sync-vaughan`, `sync-idalia` y `sync-uploads-gracie`. Si alguna carpeta local está vacía (o se pide `--replica`), cambia automáticamente a modo descarga (`--pull` / `--replica`) para sembrar sin riesgo. Con `--poweroff` espera 30 segundos y ejecuta `systemctl poweroff` solo si los 4 terminaron con 0 errores.
- **Quién lo invoca:** `make sync` (`sudo sync-all`), `make sync-replica` (`sudo sync-all --replica`), módulos QML (`sync-hub.qml` / `sync-tries.qml`) o manual.
- **A quién llama:** `sync-tries`, `sync-vaughan`, `sync-idalia`, `sync-uploads-gracie` (vía `PATH`).
- **Flags / env vars:** `-n` / `--dry-run`, `--replica` / `--bootstrap` / `-r`, `--poweroff` / `--shutdown`, `-h` / `--help`. Usa `WAYLAND_DISPLAY` / `DISPLAY` para notificaciones.

#### `scripts/sync-stack/sync-tries` (~532 líneas)
- **Qué hace:** Sincroniza `/z-drive/tries` (y `/z-drive/boveda` hacia `gdrive_boveda:`) aplicando 3 capas: (0) `git pull --rebase --autostash` en cada repo Git bajo `tries`, (1) `rsync` hacia `ALMACEN_BTRFS/gracie` con snapshots Btrfs CoW (`gracie_<stamp>`), y (2) `rclone sync/copy` hacia `gdrive:gracie` usando `/etc/rclone/exclusiones-sync.txt`. Incluye bloqueo `flock`, escudo de carpeta vacía (entra en `[REPOSO]` si no hay TTY) y auditoría previa de borrados en `/z-drive/.sync-state/sync-tries-deletions.log`.
- **Quién lo invoca:** `sync-tries.timer` → `sync-tries.service` (cada 30 min), `sync-tries-watcher` (tras 5 min de inactividad), `sync-all`, `instalar.sh` o manual.
- **A quién llama:** `sync-status` (en el subcomando `status`), `git`, `rsync`, `btrfs`, `rclone`, `notify-send`.
- **Subcomandos y flags:** `status` / `--status`, `deletions` / `--deletions` / `--show-deletions`, `pull` / `--pull`, `-n` / `--dry-run`, `-c` / `--copy`, `-l` / `--local-only`, `-r` / `--cloud-only`, `--all` (desactiva exclusiones), `--force-delete`, `-h` / `--help`.
- **Variables de entorno:** `RCLONE_CONFIG` (default `/etc/rclone/rclone.conf`), `Z_DRIVE_TRIES` (`/z-drive/tries`), `Z_DRIVE_BOVEDA` (`/z-drive/boveda`), `SUDO_USER`, `WAYLAND_DISPLAY` / `DISPLAY`.

#### `scripts/sync-stack/sync-tries-watcher` (~48 líneas)
- **Qué hace:** Demonio continuo basado en `inotifywait` sobre `/z-drive/tries` (ignorando `.git/`, `node_modules/`, `.venv/`, `target/`, `.cache/`, `.sync-state/`, etc.). Al detectar un evento inicia un temporizador de inactividad (*debounce*) de 300 segundos y, cuando se cumplen 5 minutos sin cambios nuevos, dispara `sync-tries`.
- **Quién lo invoca:** `sync-tries-watcher.service` (`Type=simple`, `Restart=on-failure`) o manual.
- **A quién llama:** `sync-tries`.
- **Flags / env vars:** Sin flags ni variables de entorno (constantes `WATCH_DIR=/z-drive/tries`, `DEBOUNCE_SECS=300`).

#### `scripts/sync-stack/sync-vaughan` (~252 líneas)
- **Qué hace:** Sincroniza `/z-drive/vaughan` tratando a `gdrive:vaughan` como SSoT: primero sube adiciones con `rclone copy` (sin borrar nunca en nube), luego reconcilia la réplica local con `rclone sync gdrive:vaughan -> /z-drive/vaughan`, y por último actualiza `ALMACEN_BTRFS/vaughan` con `rsync` y snapshot Btrfs `vaughan_<stamp>`. En modo `pull` restaura primero desde Btrfs (velocidad SSD) y luego descarga el delta de Google Drive.
- **Quién lo invoca:** `sync-vaughan.timer` → `sync-vaughan.service` (cada 30 min), `sync-all` o manual.
- **A quién llama:** `sync-status` (en `status`), `rsync`, `rclone`, `btrfs`, `notify-send`.
- **Subcomandos y flags:** `status` / `--status`, `pull` / `--pull` / `--replica` / `replica`, `-n` / `--dry-run`, `-l` / `--local-only`, `-r` / `--cloud-only`, `-h` / `--help`.
- **Variables de entorno:** `RCLONE_CONFIG` (`/etc/rclone/rclone.conf`), `Z_DRIVE_VAUGHAN` (`/z-drive/vaughan`), `WAYLAND_DISPLAY` / `DISPLAY`.

#### `scripts/sync-stack/sync-idalia` (~188 líneas)
- **Qué hace:** Sincroniza `/z-drive/idalia` con `gdrive:Idalia` según el rol configurado en `/etc/rclone/sync-idalia.conf` (o `~/.config/sync-idalia/config`): en **master** sube local → nube protegido por escudo de carpeta vacía; en **replica** restaura desde `ALMACEN_BTRFS/idalia` si está montado, descarga delta desde Drive y replica de vuelta a Btrfs.
- **Quién lo invoca:** `sync-idalia.timer` → `sync-idalia.service` (cada 30 min), `sync-all`, `instalar.sh` o manual.
- **A quién llama:** `sync-status` (en `status`), `rclone`, `rsync`, `notify-send`.
- **Subcomandos y flags:** `--master`, `--replica` / `--hija`, `-n` / `--dry-run`, `--force-delete`, `status` / `--status`, `-h` / `--help`.
- **Variables de entorno:** `RCLONE_CONFIG` (`/etc/rclone/rclone.conf`), `Z_DRIVE_IDALIA` (`/z-drive/idalia`), `WAYLAND_DISPLAY` / `DISPLAY`.

#### `scripts/sync-stack/sync-uploads-gracie` (~156 líneas)
- **Qué hace:** Sincroniza `/z-drive/uploads-gracie` con `gdrive:Uploads-Gracie` según rol `master` o `replica` leído de `/etc/rclone/sync-uploads-gracie.conf` (o `~/.config/sync-uploads-gracie/config`). Incluye `flock` y escudo de carpeta vacía.
  - *Nota del código actual:* en la línea 118 evalúa `[[ "$FORCE_DELETE" == false ]]`, pero la variable `FORCE_DELETE` no está inicializada ni tiene flag CLI en este script (al correr sin `set -u`, evalúa como vacía y no dispara el escudo en modo `master`).
- **Quién lo invoca:** `sync-uploads-gracie.timer` → `sync-uploads-gracie.service` (cada 30 min), `sync-all`, `instalar.sh` o manual.
- **A quién llama:** `sync-status` (en `status`), `rclone`, `notify-send`.
- **Subcomandos y flags:** `--master`, `--replica` / `--hija`, `-n` / `--dry-run`, `status` / `--status`, `-h` / `--help`.
- **Variables de entorno:** `RCLONE_CONFIG` (`/etc/rclone/rclone.conf`), `Z_DRIVE_UPLOADS` (`/z-drive/uploads-gracie`), `WAYLAND_DISPLAY` / `DISPLAY`.

#### `scripts/sync-stack/sync-status` (~250 líneas)
- **Qué hace:** Imprime un tablero unificado en terminal con estado del entorno (`/z-drive`, rol de Idalia, remotos `gdrive:` y `gdrive_boveda:`, montaje FUSE `/z-drive/cloud`, disco externo Btrfs), tabla Unicode formateada con Python para las 4 carpetas (`tries`, `vaughan`, `idalia`, `uploads-gracie`), estado de 6 unidades `systemd` y última línea de cada log en `/z-drive/.sync-state/`.
- **Quién lo invoca:** `make sync-status` (`sudo sync-status`), `synchub status`, `sync-{tries,vaughan,idalia,uploads-gracie} status`, widgets QML (`sync-hub.qml` / `sync-tries.qml`) o manual.
- **A quién llama:** `pgrep`, `rclone`, `systemctl`, `findmnt`, `python3`; lee `/etc/rclone/sync-{idalia,uploads-gracie}.conf` y `/z-drive/.sync-state/*.log`.
- **Flags / env vars:** Sin flags CLI. Respeta `RCLONE_CONFIG` (`/etc/rclone/rclone.conf`).

#### `scripts/sync-stack/sync-hub-bar` (~148 líneas)
- **Qué hace:** Emite un JSON en stdout (`text`, `class`, `tooltip`, `syncing_count`, `total_count`, `items`) que alimenta el widget de barra de Quickshell (`sync-hub.qml` / `sync-tries.qml`) monitoreando procesos activos y últimos logs de `tries`, `idalia` y `uploads-gracie` (no incluye `vaughan`).
- **Quién lo invoca:** `sync-hub.qml` / `sync-tries.qml` (polling desde Quickshell) o manual.
- **A quién llama:** `pgrep`, `findmnt`; lee `/etc/rclone/sync-{idalia,uploads-gracie}.conf` y `/z-drive/.sync-state/*.log`.
- **Flags / env vars:** Sin flags ni variables de entorno.

#### `scripts/sync-stack/upload-moved-gdrive` (~66 líneas)
- **Qué hace:** Script dedicado que copia `$HOME/MOVED_4` hacia `gdrive:MOVED_4` con `rclone copy` registrando en `/tmp/rclone-moved4.log` bajo `flock` (`/tmp/rclone-moved4.lock`). Si hay sesión gráfica, abre una terminal flotante (`omarchy launch tui`, `foot` o `xdg-terminal-exec`) mostrando el progreso en vivo y manda notificaciones con `omarchy notification send`.
- **Quién lo invoca:** Manual o servicio de usuario `upload-moved3-gdrive.service`.
- **A quién llama:** `/usr/bin/rclone`, `omarchy`, `foot` / `xdg-terminal-exec`.
- **Flags / env vars:** Sin flags CLI. Usa `HOME`, `WAYLAND_DISPLAY` / `DISPLAY`.

#### `scripts/sync-stack/upload-moved-shutdown-supervisor` (~88 líneas)
- **Qué hace:** Bucle supervisor que monitorea el servicio de usuario `upload-moved3-gdrive.service` y `/tmp/rclone-moved4.lock`. Cada 5 minutos registra progreso en `/tmp/upload-shutdown-supervisor.log`; si el servicio falla lo reintenta cada 30 s, y solo cuando termina con `ExecMainStatus=0`, `Result=success` y `EXIT:0` en `/tmp/rclone-moved4.log`, espera 15 s y apaga el equipo (`systemctl poweroff`).
- **Quién lo invoca:** Manual (en segundo plano durante cargas largas).
- **A quién llama:** `systemctl --user`, `flock`, `omarchy`, `systemctl poweroff` / `busctl`.
- **Flags / env vars:** Sin flags ni variables de entorno.

#### `scripts/sync-stack/watch-moved` (~9 líneas)
- **Qué hace:** Atajo simple que corre `tail -n 50 -f /tmp/rclone-moved4.log` (si el log aún no existe, avisa y sale con `0`).
- **Quién lo invoca:** Manual.
- **A quién llama:** `tail`.
- **Flags / env vars:** Ninguno.

---

### 6. `scripts/secrets/`

#### `scripts/secrets/lib-frase.sh` (~266 líneas — librería `source`)
- **Qué hace:** Centraliza el manejo seguro de la contraseña maestra de `age` para los scripts de secretos: nunca deja que `age -p` autogenere contraseñas, pasa la frase por pipe (`AGE_PASSPHRASE_FD=3` con `age-plugin-batchpass` o fallback vía pseudo-terminal `python3` `pty`), valida que la frase nueva coincida con la del paquete actual (salvo rotación explícita), impide perder archivos accidentalmente al recifrar (`comm -23`), verifica el archivo cifrado descifrándolo de vuelta, guarda respaldo en `~/.cache/ravn-piloto/secrets-backups` y hace `mv` atómico. Instala un `trap EXIT` común para limpiar temporales registrados con `lf_registrar`.
- **Quién lo invoca:** Cargada con `source` por `desbloquear-secretos.sh`, `cifrar-secretos.sh` y `recifrar-interactivo.sh`.
- **A quién llama:** `age`, `age-plugin-batchpass` (opcional), `python3`, `tar`.
- **Variables de entorno soportadas:**
  - `AGE_PASSPHRASE`: frase maestra no interactiva (vacía = error).
  - `AGE_PASSPHRASE_ACTUAL`: frase actual cuando se rota contraseña sin terminal.
  - `RECIFRAR_NUEVA_CLAVE=1`: autoriza rotación deliberada de contraseña.
  - `RECIFRAR_PERMITIR_PERDIDA=1`: permite que el nuevo paquete tenga menos entradas que el actual.
  - `LF_SIN_BATCHPASS=1`: fuerza el camino de respaldo con `python3 pty`.
  - `XDG_CACHE_HOME`: base para `ravn-piloto/secrets-backups`.

#### `scripts/secrets/desbloquear-secretos.sh` (~335 líneas)
- **Qué hace:** Descifra `secrets.tar.gz.age` en RAM (`/dev/shm`), aprovisiona `/etc/rclone/rclone.conf` + variables globales (`20-rclone.{conf,sh}`, `rclone.fish`), reparte `.ssh` (con `allowed_signers`), `~/.config/gh/`, `~/.config/git/` (generando `config` con firma SSH) y enlace de rclone a `/home/*` y `/etc/skel`, restaura `.gnupg`, `keyrings`, `ticktick-cli` y `.grokbot` en el usuario admin y corre smoke tests (`rclone listremotes`, `gh auth status`, `git config`). Con `--export-staging` extrae todo a un directorio para editarlo y salir sin tocar el sistema.
- **Quién lo invoca:** `make secrets` (`make/secrets.mk`), `onboard-machine.sh` (si falta `gh auth`), `converge-workstation.sh` (Capa 01) o manual.
- **A quién llama:** `source lib-frase.sh`, `age`, `tar`, `pacman` (si falta `age`), `rclone`, `gh`, `git`.
- **Flags / argumentos:**
  - `--export-staging [DIR]`: exporta el contenido descifrado a `DIR` (default `/tmp/staging-secrets`) para mantenimiento.
  - `[ARCHIVO_AGE]`: ruta opcional al paquete cifrado (default `scripts/secrets/secrets.tar.gz.age`).
  - `-h`, `--help`.
- **Variables de entorno:** `AGE_PASSPHRASE` (vía `lib-frase.sh`), `SUDO_USER`, `USER`.

#### `scripts/secrets/cifrar-secretos.sh` (~50 líneas)
- **Qué hace:** Empaqueta y cifra un directorio de staging en `secrets.tar.gz.age` delegando en `cifrar_paquete_seguro` de `lib-frase.sh` y asegurando permisos `600` sobre el archivo resultante.
- **Quién lo invoca:** `make lock-secrets` (`make/secrets.mk`) o manual.
- **A quién llama:** `source lib-frase.sh` (`cifrar_paquete_seguro`), `pacman` (si falta `age`).
- **Argumentos / env vars:** `[DIRECTORIO_SECRETOS]` (default `/tmp/staging-secrets`), `[SALIDA_AGE]` (default `scripts/secrets/secrets.tar.gz.age`). Hereda todas las env vars de `lib-frase.sh`.

#### `scripts/secrets/recifrar-interactivo.sh` (~65 líneas)
- **Qué hace:** Envoltorio interactivo de `cifrar_paquete_seguro`: lista los archivos detectados en el directorio de staging antes de cifrar y, al terminar con éxito, ofrece eliminar el directorio temporal de staging.
- **Quién lo invoca:** Manual (recomendado al final de `desbloquear-secretos.sh --export-staging`).
- **A quién llama:** `source lib-frase.sh` (`cifrar_paquete_seguro`).
- **Argumentos / env vars:** `[DIRECTORIO_SECRETOS]` (default `/tmp/staging-secrets`), `[SALIDA_AGE]` (default `scripts/secrets/secrets.tar.gz.age`). Env var propia: `RECIFRAR_BORRAR_STAGING` (`s`/`y` o `n`, default `n` sin terminal), más todas las de `lib-frase.sh`.

#### `scripts/secrets/probar-descifrado.sh` (~76 líneas)
- **Qué hace:** Verifica de forma interactiva y 100% en RAM (`/dev/shm`) que la contraseña maestra descifra `secrets.tar.gz.age`, que el `.tar.gz` es íntegro y lista si están presentes los 7 componentes clave (`rclone/rclone.conf`, `.ssh/id_ed25519`, `git/config`, `gh/hosts.yml`, `.gnupg`, `ticktick-cli`, `keyrings`) sin tocar el sistema.
- **Quién lo invoca:** `make test-secrets` (`make/secrets.mk`) o manual.
- **A quién llama:** `age -d`, `tar -tzf`.
- **Argumentos / env vars:** `[ARCHIVO_AGE]` (default `scripts/secrets/secrets.tar.gz.age`). Sin flags ni variables de entorno.

#### `scripts/secrets/sync-arch-package-secrets.sh` (~100 líneas)
- **Qué hace:** Sincroniza los secretos `GPG_PRIVATE_KEY` y `GPG_PASSPHRASE` de GitHub Actions desde `robert-flo/ravn-trio-arch` hacia un repositorio destino (default `robert-flo/ravn-git-bare-clone-arch`) publicando una rama efímera con un workflow temporal que los lee en Actions y los carga con `gh secret set`; al terminar (en `trap EXIT`) borra la rama remota y el clon temporal.
- **Quién lo invoca:** Manual.
- **A quién llama:** `gh` (`auth token`, `api`, `run list`, `run watch`, `secret list`), `git`.
- **Argumentos / env vars:** `[TARGET_REPO]` (default `robert-flo/ravn-git-bare-clone-arch`). Sin flags ni env vars propias (usa la sesión activa de `gh`).

---

### 7. `scripts/piloto-home/`

#### `scripts/piloto-home/piloto-home.sh` (~717 líneas)
- **Qué hace:** Suite reproducible para comparar despliegues de `$HOME` por capas en usuarios desechables. Impone un candado duro de seguridad: rechaza cualquier usuario cuyo nombre no termine en `-test` o cuyo home no sea `/home/<usuario>`. Permite hacer `wipe` (snapshot Btrfs previo de seguridad + detener `user@uid` + recrear subvolumen limpio), `deploy` vía plugins, `snapshot` read-only idempotente, `diff` estructurado en Markdown con exclusiones de archivos volátiles (`.cache`, `state`, `Trash`, historiales, logs, sockets, locks), `checklist` SDDM y `run` (encadena `wipe` → `deploy` → `snapshot`).
- **Quién lo invoca:** `test-piloto-home.sh` o manual.
- **A quién llama:** `scripts/piloto-home/plugins/<metodo>.sh` (en `deploy`), `btrfs`, `systemctl`, `diff`.
- **Subcomandos:** `wipe`, `deploy <metodo>`, `snapshot <etiqueta>`, `diff <a> <b>`, `checklist`, `run`, `help`.
- **Flags y opciones:** `-u|--user <usuario>`, `-m|--metodo <nombre>`, `-l|--etiqueta <nombre>`, `-s|--snap-dir <dir>` (default `/home/.<usuario>-snaps`), `--force-snapshot`, `--profile-repo <url>`, `--profile-branch <rama>`, `--dotfiles-repo <url>`, `--dotfiles-branch <rama>`, `--state-dir <dir>` (default `~/.local/state/piloto-home`), `--dry-run`, `-v|--verbose`, `-h|--help`.
- **Variables de entorno:** Lee `SUDO_USER` / `HOME`; exporta hacia los plugins `TARGET_USER`, `TARGET_HOME`, `TARGET_UID`, `PROFILE_REPO`, `PROFILE_BRANCH`, `DOTFILES_REPO`, `DOTFILES_BRANCH`, `DRY_RUN`, `VERBOSE`.

#### `scripts/piloto-home/aislar-niri-test.sh` (~57 líneas)
- **Qué hace:** Garantiza de forma idempotente que `/home/niri-test` sea un subvolumen Btrfs dedicado propiedad de `niri-test:niri-test` con permisos `700` (si era un directorio normal, detiene `user@uid`, lo mueve/borra y crea el subvolumen).
- **Quién lo invoca:** Manual con `sudo`.
- **A quién llama:** `btrfs`, `systemctl`.
- **Flags / env vars:** Ninguno (`TARGET_USER="niri-test"` fijo).

#### `scripts/piloto-home/test-piloto-home.sh` (~151 líneas)
- **Qué hace:** Suite de verificación automatizada para `piloto-home.sh` sin mutar el sistema: corre `shellcheck` sobre el orquestador y sus 4 plugins, prueba que rechace usuarios no `-test` (`omarchy`, `root`, `niri`, `test`, `niri-test-produccion`), valida todos los subcomandos en `--dry-run` y hace una prueba unitaria de `diff` con fixtures verificando que ignore volátiles y detecte cambios reales.
- **Quién lo invoca:** Manual.
- **A quién llama:** `scripts/piloto-home/piloto-home.sh`, `shellcheck`.
- **Flags / env vars:** Sin flags CLI. Usa `HOME` para fixtures temporales en `~/.local/state/piloto-home/test-suite`.

#### `scripts/piloto-home/plugins/niri-actual.sh` (~55 líneas)
- **Qué hace:** Plugin de despliegue del método actual para Niri en usuarios `*-test`: inicializa `dotbare finit` con `robert-flo/niri-dotfiles`, configura el repo bare `~/.cfg` y ejecuta `~/.local/bin/niri-dotfiles-postinstall`.
- **Quién lo invoca:** `piloto-home.sh deploy niri-actual`.
- **A quién llama:** `dotbare`, `git`, `~/.local/bin/niri-dotfiles-postinstall`.
- **Env vars:** `TARGET_USER` (obligatoria, debe terminar en `-test`), `TARGET_HOME`, `TARGET_UID`, `DOTFILES_REPO`, `DOTFILES_BRANCH`, `DRY_RUN`.

#### `scripts/piloto-home/plugins/niri-nuevo.sh` (~66 líneas)
- **Qué hace:** Plugin del método por capas para Niri en usuarios `*-test`: instala `ravn-home-common` y `ravn-home-niri` vía `pacman`, clona `robert-flo/ravn-home-profile-niri` con `dotbare finit` y ejecuta `ravn-home-sync`.
- **Quién lo invoca:** `piloto-home.sh deploy niri-nuevo`.
- **A quién llama:** `pacman`, `dotbare`, `git`, `ravn-home-sync`.
- **Env vars:** `TARGET_USER` (obligatoria, `*-test`), `TARGET_HOME`, `PROFILE_REPO`, `PROFILE_BRANCH`, `DRY_RUN`.

#### `scripts/piloto-home/plugins/hyprland-actual.sh` (~29 líneas) y `hyprland-nuevo.sh` (~29 líneas)
- **Qué hacen:** Plugins *stub* enchufables para pruebas en `omarchy-test` (`hyprland-actual` apunta a `/etc/skel` + Omarchy base; `hyprland-nuevo` deja el hueco para `ravn-home-common` + `ravn-home-hyprland`). Ambos validan `TARGET_USER` (`*-test`) y soportan `DRY_RUN=1`.
- **Quién los invoca:** `piloto-home.sh deploy hyprland-{actual,nuevo}` y `test-piloto-home.sh`.
- **Env vars:** `TARGET_USER`, `TARGET_HOME`, `DRY_RUN`.

---

### 8. `scripts/guest-sandbox/` y `scripts/sandbox-btrfs/`

#### `scripts/guest-sandbox/guest-session-manager.sh` (~124 líneas)
- **Qué hace:** Administra el home amnésico en RAM de `guest` (`/home/guest`). Al abrir sesión monta un `tmpfs` de `8G` con `mode=700,nosuid,nodev` y copia la plantilla `/etc/amnesic-skel`; al cerrar sesión (cuando no quedan otras sesiones activas en `loginctl`) mata procesos de `guest`, desmonta el `tmpfs` (borrando todo de RAM) y limpia el punto de montaje.
- **Quién lo invoca:** PAM `/etc/pam.d/system-login` (`pam_exec.so seteuid`), drop-in `user@1500.service.d/cleanup.conf` (`ExecStopPost` con `stop`) o manual con `sudo`.
- **A quién llama:** `mount`, `umount`, `pkill`, `loginctl`.
- **Subcomandos / env vars:** En modo CLI acepta `start` / `mount`, `stop` / `umount`, `reset`, `status`. En modo PAM actúa según `PAM_USER` (solo `guest`) y `PAM_TYPE` (`open_session` / `close_session`). Log en `/var/log/guest-session.log`.

#### `scripts/sandbox-btrfs/sandbox-btrfs-manager.sh` (~106 líneas)
- **Qué hace:** Administra el home desechable de `sandbox` (`/home/sandbox`) sobre Btrfs CoW. En cada rollback mata procesos residuales de `sandbox`, borra el subvolumen `/home/sandbox` y crea un snapshot instantáneo limpio desde `/home/.sandbox-golden` (`chmod 700`).
- **Quién lo invoca:** `make sandbox-status`, `make sandbox-reset` (`make/sandbox.mk`), `sandbox-btrfs-boot-reset.service` (al arrancar el sistema), PAM `/etc/pam.d/system-login` (`open_session` y `close_session`), drop-in `user@1501.service.d/rollback.conf` (`ExecStopPost` con `reset`) o manual con `sudo`.
- **A quién llama:** `btrfs`, `pkill`.
- **Subcomandos / env vars:** En modo CLI acepta `reset` / `rollback` / `start` / `stop` y `status`. En modo PAM actúa según `PAM_USER` (solo `sandbox`) y `PAM_TYPE` (`open_session` / `close_session`). Log en `/var/log/sandbox-btrfs.log`.

---

### 9. `scripts/android-stack/` (y carpeta embebida `pj-domina-rf-shared_dir/`)

#### `scripts/android-stack/install_full_stack.sh` (~307 líneas)
- **Qué hace:** Instalador one-shot (debe correr como usuario estándar, nunca `root`) del stack Google/Android: instala dependencias base y JDK 21/17 + Kotlin + Gradle + `android-tools` vía `pacman`, compila paquetes AUR faltantes en `~/.cache/google_dev_stack_build` (`google-chrome`, `antigravity`, `antigravity-ide`, `android-studio-canary`, `google-cloud-cli`, más `agy`/`firebase` vía `omarchy-mise-install`/`mise`/AUR), instala el SDK Python `google-antigravity`, configura permisos compartidos sobre `/z`, `/opt/android-sdk` y `/z/android-projects` con `shared_dir`, escribe `/etc/profile.d/android.sh`, enlaza `google-chrome` y corre `nuevo-usuario.sh`.
- **Quién lo invoca:** Manual.
- **A quién llama:** `scripts/android-stack/pj-domina-rf-shared_dir/shared_dir` (con `sudo bash`) y `scripts/android-stack/nuevo-usuario.sh`.
- **Flags / env vars:** Sin flags CLI. Usa `HOME` y `USER`; exporta `TMPDIR` hacia `$HOME/.cache/google_dev_stack_build/tmp`.

#### `scripts/android-stack/nuevo-usuario.sh` (~170 líneas)
- **Qué hace:** Aprovisiona el entorno Android/Google para el usuario actual: verifica grupos `kvm` y `wheel`, agrega `ANDROID_HOME=/opt/android-sdk`, `ANDROID_USER_HOME` y `ANDROID_PROJECTS_DIR=/z/android-projects` a `~/.bashrc` y `~/.config/fish/config.fish` (actualizando la ruta vieja `$HOME/Android/Sdk` si la encuentra), vincula `agy` y `firebase` vía `omarchy-mise-install` o `mise`, enlaza `google-chrome` en `~/.local/bin`, asegura `google-antigravity` en Python y verifica escritura en `/z`, `/opt/android-sdk` y `/z/android-projects`.
- **Quién lo invoca:** `install_full_stack.sh` o manual desde cada usuario nuevo.
- **A quién llama:** `omarchy-mise-install` / `mise`, `pip`.
- **Flags / env vars:** Sin flags CLI. Usa `HOME`.

#### `scripts/android-stack/setup_other_user.sh` (~61 líneas)
- **Qué hace:** Versión reducida y anterior a `nuevo-usuario.sh`: solo toca `~/.bashrc` (con `ANDROID_HOME="$HOME/Android/Sdk"` en vez de `/opt/android-sdk`), vincula `agy`, `firebase`, `google-chrome` y el SDK Python `google-antigravity`.
- **Quién lo invoca:** Manual (ningún otro script lo llama).
- **A quién llama:** `omarchy-mise-install` / `mise`, `pip`.
- **Flags / env vars:** Sin flags CLI. Usa `HOME`.

#### Carpeta embebida `scripts/android-stack/pj-domina-rf-shared_dir/`
Copia completa (versionada directamente en este repo, sin `.gitmodules`) de la herramienta que genera los directorios compartidos `2770` + ACLs + monitores `inotifywait` y timers de respaldo cada 30 s:

- **`shared_dir` (~62 líneas):** Punto de entrada CLI (requiere `root`). Hace `source` de `helper/common.sh` y `scripts/configure_shared_directory.sh`, normaliza rutas absolutas (default `/z`) y configura cada directorio pasado como argumento.
  - *Invocado por:* `install_full_stack.sh` (`sudo bash .../shared_dir /z /opt/android-sdk /z/android-projects`) o manual.
  - *Flags:* `-h` / `--help` / `-help`, `--` (fin de opciones), `[DIRECTORY ...]`.
- **`helper/common.sh` (~106 líneas — librería `source`):** Define constantes (`DEFAULT_DIR=/z`, `SHARE_GROUP=wheel`, `FIX_SCRIPT_NAME=fix_shared_dir_perms.sh`), ayuda, validaciones de root/grupo y autoinstalación de `acl` e `inotify-tools` vía `pacman`.
- **`scripts/configure_shared_directory.sh` (~196 líneas — librería `source`):** Motor que respalda ACLs previas en `/tmp/`, aplica `root:wheel` + `2770` + ACLs recursivas y por defecto, genera `/usr/local/bin/fix_shared_dir_perms.sh`, `/usr/local/bin/<nombre>-perms_watcher.sh`, `/etc/systemd/system/<nombre>-perms.{service,timer}`, recarga `systemd` y los habilita.
- **`scripts/verify_shared_dir_monitoring.sh` (~161 líneas):** Prueba en vivo (requiere `root`): crea un marcador temporal `root:root 0600` en cada directorio indicado y espera a que el watcher restaure `wheel` y `g+rwx`.
  - *Flags:* `--timeout <segundos>` (default `10`), `-h` / `--help` / `-help`, `--`, `DIRECTORY...`.
- **Scripts auxiliares de desarrollo propios de esa carpeta embebida:** `.git-hooks/pre-commit` (164 lín., acepta `SKIP_HOOKS=1`), `.vscode/shellcheck.sh` (44 lín., acepta modo opcional como primer argumento) y la suite de pruebas `tests/{shared_dir,docker-make,git-make,changelog-automation}.sh` (285 / 176 / 77 / 37 lín., usadas desde su propio `Makefile` y `make/{git,docker,aliases}.mk`).

---

## 📊 Resumen Rápido de Puertas de Entrada (`Makefile` raíz)

| Target en `Makefile` | Módulo `make/*.mk` | Script / comando invocado |
| :--- | :--- | :--- |
| `make install` / `install-padre` | `make/install.mk` | `sudo ./scripts/omarchy-onboarding/onboard-machine.sh --padre --full` |
| `make install-hija` | `make/install.mk` | `sudo ./scripts/omarchy-onboarding/onboard-machine.sh --hija --full` |
| `make install-alexsh` | `make/install.mk` | `sudo ./scripts/omarchy-onboarding/install-alexsh.sh` |
| `make converge` | `make/install.mk` | `sudo ./scripts/omarchy-onboarding/converge-workstation.sh` |
| `make regen-user USER=<u>` | `make/install.mk` | `sudo FORCE=<f> ./scripts/omarchy-onboarding/regen-user.sh [--force] -- <u>` (`DRY_RUN=1` ejecuta `--dry-run` sin `sudo`) |
| `make regen-test-users` | `make/install.mk` | `sudo ./scripts/omarchy-onboarding/regen-user.sh --test-users` (`DRY_RUN=1` ejecuta `--dry-run` sin `sudo`) |
| `make audit` | `make/install.mk` | `sudo ./scripts/omarchy-onboarding/converge-workstation.sh --dry-run` |
| `make test-idempotence` | `make/install.mk` | `sudo ./scripts/omarchy-onboarding/ci-idempotencia.sh` |
| `make secrets` | `make/secrets.mk` | `./scripts/secrets/desbloquear-secretos.sh` |
| `make lock-secrets` | `make/secrets.mk` | `./scripts/secrets/cifrar-secretos.sh` |
| `make test-secrets` | `make/secrets.mk` | `./scripts/secrets/probar-descifrado.sh` |
| `make forks` | `make/forks.mk` | `forkhub status` |
| `make forks-audit` | `make/forks.mk` | `./scripts/forkhub/auditar-forks.sh` *(archivo ausente hoy)* |
| `make forks-sync` | `make/forks.mk` | `forkhub sync` *(subcomando inexistente hoy; usar `sync-upstream` o `update`)* |
| `make sync` | `make/sync.mk` | `sudo sync-all` |
| `make sync-replica` | `make/sync.mk` | `sudo sync-all --replica` |
| `make sync-status` | `make/sync.mk` | `sudo sync-status` |
| `make sandbox-status` / `sandbox-reset` | `make/sandbox.mk` | `sudo sandbox-btrfs-manager.sh status` / `reset` |
| `make vault-validate` | `make/quality.mk` | `python3 scripts/validate_vault.py` |
| `make lint` | `make/quality.mk` | `shellcheck -S error -x` sobre `scripts/**/*.sh` |
| `make test-forkhub` | `make/quality.mk` | `tests/forkhub/test-{update-divergence,nyxuri-hook}.sh` |
| `make doctor` | `make/doctor.mk` | 7 comprobaciones inline (sin invocar archivos de `scripts/`) |

> [!NOTE]
> Todos los targets del `Makefile` raíz (salvo `help`) respetan `DRY_RUN=1` (ej. `make converge DRY_RUN=1`) para previsualizar el comando sin ejecutarlo.
