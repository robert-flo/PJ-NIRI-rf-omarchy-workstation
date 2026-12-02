# Onboarding de Máquinas — Omarchy Personal Fork

Script canónico de incorporación, aprovisionamiento y convergencia de máquinas al ecosistema del Fork Personal de Omarchy.

La fuente única de verdad es `scripts/omarchy-onboarding/onboard-machine.sh` (los tickets #18-#20 abordan el empaquetado formal del comando en el sistema).

## Instalación como comando global

Para enlazar este script en `/usr/local/bin/omarchy-onboard`:

```bash
sudo ln -sfn "$PWD/scripts/omarchy-onboarding/onboard-machine.sh" /usr/local/bin/omarchy-onboard
```

## Uso

```bash
# Modo PADRE (Estación de Desarrollo / Modo DEV)
sudo omarchy-onboard --padre

# Modo HIJA (Cliente de Producción)
sudo omarchy-onboard --hija

# Modo HIJA con aprovisionamiento de usuarios adicionales
sudo omarchy-onboard --hija --users "omarchy niri nyxuri"

# Simulación sin modificaciones (dry-run, no requiere root)
./scripts/omarchy-onboarding/onboard-machine.sh --padre --dry-run
./scripts/omarchy-onboarding/onboard-machine.sh --hija --dry-run
```

## Provisión sin `/etc/skel` y Regeneración Segura

- **`lib-user-provisioning.sh`**: Módulo helper compartido (`source`) con `up_create_user_no_skel` (`useradd -M` + home vacío `0700`) y `up_wipe_and_recreate_home` (bloqueo `root`/`<admin>`, verificación `loginctl` ignorando `manager`, confirmación `[s/N]` con bypass `FORCE=1`, parada ordenada de `user@<uid>.service` + espera a 0 procesos, preservación de UID/GID sin `userdel` y `--dry-run`).
- **`converge-workstation.sh`** e **`install-alexsh.sh`**: 100 % idempotentes y no-destructivos por defecto; toda cuenta nueva nace sin `/etc/skel` vía `lib-user-provisioning.sh` (dejando `/etc/skel` intacto).
- **`regen-user.sh`**: Regeneración explícita respaldada por el helper compartido:

```bash
# Usuario puntual (simulación o ejecución real; FORCE=1 salta [s/N] en persistentes)
make regen-user USER=niri-test DRY_RUN=1
make regen-user USER=niri FORCE=1

# Lote completo de usuarios desechables (preflight atómico + 1 convergencia final)
make regen-test-users DRY_RUN=1
make regen-test-users

# Suite automatizada con stubs (sin root ni cambios al host)
bash tests/omarchy-onboarding/test-user-provisioning.sh
```
