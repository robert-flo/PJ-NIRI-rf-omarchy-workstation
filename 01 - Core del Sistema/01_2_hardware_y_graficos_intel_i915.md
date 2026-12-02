---
title: "Corrección de Parpadeo de Pantalla en Gráficas Intel i915 (FIFO Underrun y SAGV)"
tags:
  - capa-01-core
aliases:
  - Fix Parpadeo Intel i915
  - Intel FIFO Underrun
  - 01.2 Hardware Intel i915
  - 01_2 Hardware y Gráficos Intel i915
date: 2026-12-01
---

# 🔧 Corrección de Parpadeo de Pantalla en Gráficas Intel i915 (FIFO Underrun / SAGV)

> [!NOTE]
> **Navegación de Capa:**
> * Anterior: [[01_1_sudo_sin_contrasena]]
> * Siguiente: [[01.3 - Creacion de Usuarios y Cuentas de Sistema]]
> * Subir al Hub: [[01.0 - Core del Sistema (MOC)|📑 Hub de Capa]]

Acá queda documentado cómo diagnosticar y quitar de raíz esos pantallazos negros de fracción de segundo (*flickering*) que dan las gráficas integradas Intel (sobre todo Skylake / HD Graphics 530) cuando corrés compositores Wayland como **Niri** o **Hyprland**.

> [!IMPORTANT]
> **¿De dónde viene cada pieza? (Sistema vs. Chezmoi)**
> Para no confundirse a la hora de tocar o depurar esto:
> * **Fix del kernel (`/etc/modprobe.d/i915.conf` + regeneración de initramfs/UKI):** **NO viene por Chezmoi** (Chezmoi solo toca `$HOME`, nunca `/etc/` ni el initramfs). Su fuente canónica vive en este mismo repo en `assets/system/etc/modprobe.d/i915.conf` (`options i915 enable_sagv=0`) y lo aplica automáticamente `scripts/omarchy-onboarding/converge-workstation.sh` (detecta GPU Intel con `lspci`, copia el archivo con permisos `0644` y regenera el initramfs/UKI).
> * **Ajustes del compositor (`~/.config/niri/...` y `~/.config/hypr/...`):** **SÍ viven en Chezmoi** (`robert-flo/rf-dotfiles`):
>   * **Hyprland:** `dot_config/hypr/monitors.lua` y `dot_config/hypr/looknfeel.lua`.
>   * **Niri:** `dot_config/niri/output.kdl.tmpl` — esta plantilla solo genera `output.kdl` para `niri-upstream`; en `niri` y `niri-classic` queda vacía a propósito para que Clavis maneje `~/.config/niri/clavis/outputs.kdl` desde su interfaz gráfica.

---

## 🩺 Diagnóstico y Causa Raíz

### Qué pasa
La pantalla se va a negro un parpadeo cuando movés el cursor, abrís una ventana o la máquina sale de un ratito sin actividad.

### Confirmalo en el log del kernel
```bash
journalctl -k | grep -i "fifo underrun"
# Salida típica de error:
# i915 0000:00:02.0: [drm] *ERROR* CPU pipe A FIFO underrun
```

### Por qué pasa
En arquitecturas Intel, **SAGV** (*System Agent Geyserville*) sube y baja dinámicamente el voltaje y la frecuencia de la RAM para ahorrar energía. En cada cambio mete un pico chiquito de latencia que alcanza a vaciar el búfer de línea de la GPU (*FIFO underrun*), y ahí es cuando el monitor pierde la sincronización un instante.

Para revisar si lo tenés prendido:
```bash
sudo cat /sys/module/i915/parameters/enable_sagv   # Y = Habilitado (causante del fallo)
modinfo -p i915 | grep sagv                         # Comprueba si el driver soporta el parámetro
```

---

## ⚠️ Caso Crítico: Initramfs y Early KMS (UKI)

En Arch Linux y Omarchy, el módulo `i915` se carga bien temprano dentro del **initramfs** por el hook `kms` de `/etc/mkinitcpio.conf`.
* Si solo creás `/etc/modprobe.d/i915.conf` y reiniciás, **no va a pasar nada**: el kernel cargó el driver antes de leer `/etc`.
* Hay que regenerar la imagen unificada de kernel (UKI) para que el archivo quede metido adentro del `initrd`.
* En **Omarchy con Limine**, el comando directo recomendado es `sudo limine-mkinitcpio` (o `sudo limine-update`).

---

## 🛠️ Ejecución de la Solución

Con esto desactivás SAGV a nivel de kernel y regenerás el UKI de Limine de un solo:

```bash
set -euo pipefail

# 1. Crear directiva de parámetros del módulo del kernel
echo "options i915 enable_sagv=0" | sudo tee /etc/modprobe.d/i915.conf

# 2. Regenerar imágenes de arranque (Early KMS y UKI en Omarchy + Limine)
sudo limine-mkinitcpio
# Alternativa equivalente en Omarchy con Limine: sudo limine-update

echo "✅ Parámetro configurado. Reiniciá el equipo para que agarre el cambio."
```

> [!NOTE]
> **¿Y qué pasa si corrés `sudo mkinitcpio -P` en Omarchy + Limine?**
> Con Limine + UKI no existen presets en `/etc/mkinitcpio.d/`, así que `sudo mkinitcpio -P` tira `ERROR: No presets found in /etc/mkinitcpio.d` y te pregunta interactivamente si querés correr `limine-mkinitcpio`. Por eso en Omarchy con Limine es mejor ir directo con `sudo limine-mkinitcpio` (o `sudo limine-update`) y evitar ese paso extra.
>
> Si querés confirmar que el UKI ya lleva tu `i915.conf` adentro antes de reiniciar:
> ```bash
> t=$(mktemp -d) && cd "$t"
> sudo objcopy -O binary --only-section=.initrd /boot/EFI/Linux/omarchy_linux-omarchy.efi initrd.img
> sudo chown "$USER" initrd.img
> lsinitcpio initrd.img | grep 'modprobe.d/i915' && lsinitcpio -x initrd.img etc/modprobe.d/i915.conf && cat etc/modprobe.d/i915.conf
> cd - && rm -rf "$t"
> # Salida esperada: etc/modprobe.d/i915.conf  /  options i915 enable_sagv=0
> ```

---

## 🪟 Configuración Específica por Compositor

### 1. Salida en Niri (`clavis/outputs.kdl` y `outputs.kdl`)

Clavis maneja sus propios fragmentos en `~/.config/niri/clavis/`, incluidos los monitores en `clavis/outputs.kdl`. Por diseño, Clavis **solo te deja editar desde su Centro de Control las pantallas que están en `clavis/outputs.kdl`**. Si ponés un bloque `output` en `outputs.kdl` (o en otro archivo externo), la GUI de Clavis lo detecta como no gestionado y te lo deja `read-only`.

> [!IMPORTANT]
> **Cómo se reparten los archivos en Niri:**
> 1. **`~/.config/niri/clavis/outputs.kdl` (Recomendado en `niri` / `niri-classic`):** lleva la salida inicial de la máquina (`1920x1080@60.000`, escala 1) con el encabezado `// Managed by Clavis.`. Así fijás el modo para evitar parpadeos de i915 sin perder la edición desde la GUI.
> 2. **`~/.config/niri/outputs.kdl` (Solo manual / depuración):** se reserva para directivas de hardware globales o overrides que no querés tocar desde la GUI (por ejemplo `debug { disable-cursor-plane }`). Recordá que en `robert-flo/rf-dotfiles`, `dot_config/niri/output.kdl.tmpl` solo llena `output.kdl` para `niri-upstream` y lo deja vacío en `niri` / `niri-classic`.

1. **Identificá el nombre exacto de tu salida y el modo:**
   ```bash
   niri msg outputs
   # Muestra el conector (ej. DP-2 o HDMI-A-1), resolución y frecuencia de refresco
   ```
   > [!TIP]
   > `niri msg outputs` solo sirve dentro de una sesión de Niri. Si estás aplicando el fix desde Omarchy/Hyprland, usá `hyprctl monitors` (el nombre del conector es el mismo; en la máquina de referencia es `DP-2`, `1920x1080@60`).

2. **Creá la regla fija en Clavis (`clavis/outputs.kdl`):**
   ```bash
   OUTPUT_NAME="DP-2"  # Cambialo por el conector que te salió (ej. DP-2 o HDMI-A-1)

   mkdir -p "$HOME/.config/niri/clavis"
   cat > "$HOME/.config/niri/clavis/outputs.kdl" <<EOF
// Managed by Clavis.
output "$OUTPUT_NAME" {
    mode "1920x1080@60.000"
    scale 1.0
}
EOF

   # Dejá outputs.kdl sin bloques duplicados para que Clavis no marque el monitor como read-only:
   cat > "$HOME/.config/niri/outputs.kdl" <<'EOF'
// Machine-specific manual outputs override (opcional).
// Las pantallas gestionadas por la interfaz de Clavis residen en clavis/outputs.kdl.
EOF

   niri validate -c "$HOME/.config/niri/config.kdl"
   ```

3. **Si todavía parpadea (desactivar plano de cursor por hardware):**
   Agregá este bloque en `~/.config/niri/outputs.kdl`:
   ```kdl
   debug {
       disable-cursor-plane
   }
   ```

---

### 2. Configuración en Hyprland (vía `robert-flo/rf-dotfiles`)

Estos dos archivos vienen de Chezmoi (`dot_config/hypr/monitors.lua` y `dot_config/hypr/looknfeel.lua` en `robert-flo/rf-dotfiles`).

Para fijar el monitor en `~/.config/hypr/monitors.lua`:
```lua
hl.monitor({ output = "HDMI-A-1", mode = "1920x1080@60", position = "0x0", scale = 1 })
```

Si el cursor te da glitches o parpadeos, desactivá los cursores por hardware en `~/.config/hypr/looknfeel.lua`:
```lua
hl.config({ cursor = { no_hardware_cursors = 1 } })
```

---

## 🔍 Pasos de Verificación Post-Reinicio

Cuando ya reiniciaste la máquina, comprobá estas tres cosas:

1. **Que SAGV haya quedado apagado:**
   ```bash
   sudo cat /sys/module/i915/parameters/enable_sagv
   # Salida esperada: N
   ```

2. **Que el kernel ya no esté escupiendo underruns en este arranque:**
   ```bash
   journalctl -k -b | grep -i "fifo underrun"
   # Salida esperada: Vacía (sin nuevos eventos de underrun)
   ```
   Un **único** underrun justo al arrancar o al cambiar de sesión en SDDM (por el cambio de modo de pantalla) no pasa nada. Lo que corrige esta nota son los underruns **repetidos** mientras estás trabajando normal.

3. **Que Niri reporte bien tus salidas:**
   ```bash
   niri msg outputs
   ```

---

## 🧯 Si el Parpadeo Persiste con SAGV Desactivado

Si aún con `enable_sagv=0` ves parpadeos, StatIndet usa en su configuración una directiva de depuración que obliga a esperar a que la GPU termine cada frame antes de mandarlo al monitor.

Agregala en `~/.config/niri/outputs.kdl`:
```kdl
debug {
    wait-for-frame-completion-before-queueing
}
```
Después validá la sintaxis con `niri validate`.

> [!WARNING]
> Niri solo permite **un bloque `debug`** en todo el árbol de configuración (`duplicate node 'debug', single node expected`). Si ya tenías puesto `disable-cursor-plane`, meté esta línea dentro de ese mismo bloque.

---

## ↩️ Procedimiento para Revertir

Si querés volver a los valores de fábrica:
```bash
sudo rm -f /etc/modprobe.d/i915.conf
sudo limine-mkinitcpio   # En otros bootloaders sin Limine: sudo mkinitcpio -P
rm -f ~/.config/niri/outputs.kdl
```

---

## 🔗 Navegación de Capa

- [[01_1_sudo_sin_contrasena|⬅️ Nota Anterior]]
- [[01.3 - Creacion de Usuarios y Cuentas de Sistema|➡️ Siguiente Nota]]
- [[01.0 - Core del Sistema (MOC)|📑 Volver al Hub de Capa]]
