---
title: "Configuración Permanente de Sudo sin Contraseña (Passwordless Sudo)"
tags:
  - capa-01-core
aliases:
  - Passwordless Sudo
  - Sudo sin password
  - 01.1 Sudo sin Contrasena
  - 01_1 Sudo sin Contraseña
date: 2026-12-01
---

# 🛡️ Configuración Permanente de Sudo sin Contraseña

> [!NOTE]
> **Navegación de Capa:**
> * Siguiente: [[01.2 - Hardware y Graficos (Fix Parpadeo Intel i915)]]
> * Subir al Hub: [[01.0 - Core del Sistema (MOC)|📑 Hub de Capa]]

Acá queda documentado cómo darle `sudo` completo y permanente a las cuentas de trabajo sin que te esté pidiendo la contraseña a cada rato. Sin esto, los aprovisionamientos desatendidos, las compilaciones en segundo plano y la sincronización de dotfiles se quedan trabados esperando que alguien escriba la clave.

---

## 🎯 Objetivo

Que las cuentas fijas de la estación (`omarchy`, `niri`, `niri-classic`, `niri-upstream`, `nyxuri` y `alexsh`) puedan usar `sudo` sin fricción. `alexsh` entra ahora como cuenta permanente, igual que las demás; las cuentas de prueba ya no viven fijas en la máquina y se crean bajo demanda (ver [[00_1_topologia_de_usuarios_y_perfiles|00.1]]).

Lo que buscamos es:
1. Quitarnos de encima los temporizadores que te quitan el privilegio a los 15 minutos.
2. Arreglar de raíz los bloqueos de las herramientas que llaman a `sudo -v` (como `omarchy-update`, los timers de systemd y los scripts de mantenimiento).

---

## ⚠️ Diagnóstico: El Caso Borde de `sudo -v` y `verifypw`

En Arch y Omarchy la configuración normal de `sudo` da dos dolores de cabeza:

1. **Reglas que se vencen solas:** algunas utilidades meten directivas temporales amarradas a timers de `systemd` que caducan al rato.
2. **El trabón de `sudo -v` (`verifypw`):**
   - Aunque pongás `USUARIO ALL=(ALL) NOPASSWD: ALL`, si en `/etc/sudoers.d/` hay otros archivos con reglas más estrictas (por ejemplo `50-asdcontrol`), `sudo` se queda con su valor por defecto, que suele ser `verifypw = all`.
   - Entonces, cuando un script valida credenciales con `sudo -v` (como `omarchy-update-stay-awake`), `sudo` revisa la contraseña contra todas las reglas que coinciden, te la pide y el proceso desatendido se queda parado.

> [!IMPORTANT]
> **La solución que sí funciona:**
> En el archivo de sudoers hay que declarar las dos cosas: el bypass de contraseña y la verificación flexible.
> ```sudoers
> <USUARIO> ALL=(ALL) NOPASSWD: ALL
> Defaults:<USUARIO> verifypw = any
> ```

---

## 🤖 Directiva para Agentes de Automatización

Si le vas a pasar esta tarea a un agente o asistente de terminal en una máquina nueva, dale esto tal cual:

```text
Configura el usuario objetivo para que cuente con privilegios permanentes de sudo sin contraseña (passwordless sudo).
Pautas obligatorias:
1. Detecta dinámicamente el usuario con ${TARGET_USER:-${SUDO_USER:-$USER}}.
2. Escribe el archivo en /etc/sudoers.d/04_${TARGET_USER}.
3. Incluye las dos directivas indispensables para evitar bloqueos con 'sudo -v':
   <USUARIO> ALL=(ALL) NOPASSWD: ALL
   Defaults:<USUARIO> verifypw = any
4. Fija permisos estrictos 0440 en el archivo.
5. Valida la integridad sintáctica con 'visudo -c'.
6. Comprueba que 'sudo -k && sudo -n whoami' y 'sudo -n -v' retornen código de salida 0.
```

---

## 🛠️ Ejecución Automatizada (Script Idempotente)

Este script sirve para cualquier usuario y es seguro: valida con `visudo` antes de tocar nada, así que si algo viene mal no sobrescribe el archivo.

```bash
sudo bash -c '
set -euo pipefail

# Variable parametrizada: Toma el primer argumento, o el usuario que invocó sudo, o el usuario actual
TARGET_USER="${1:-${SUDO_USER:-$USER}}"
FILE="/etc/sudoers.d/04_${TARGET_USER}"

echo "==> Configurando passwordless sudo para: ${TARGET_USER}"

tmp=$(mktemp)
printf "%s\n" "${TARGET_USER} ALL=(ALL) NOPASSWD: ALL" "Defaults:${TARGET_USER} verifypw = any" > "$tmp"

# Validar sintaxis antes de instalar
visudo -cf "$tmp"
install -o root -g root -m 0440 "$tmp" "$FILE"
rm -f "$tmp"

echo "==> Verificando ejecución no interactiva..."
sudo -u "$TARGET_USER" -k
sudo -u "$TARGET_USER" -n whoami > /dev/null
sudo -u "$TARGET_USER" -n -v > /dev/null

echo "✅ Configuración completada exitosamente para ${TARGET_USER}."
' -- "${1:-$USER}"
```

> [!WARNING]
> **Ojo: pegar scripts de varias líneas con sangría puede dañar sudoers.**
> Siempre escribí primero a un archivo temporal (`mktemp`), validalo con `visudo -cf "$tmp"` y hasta después instalalo con `install -m 0440`. Si `visudo` encuentra un error de sintaxis, no toca `/etc/sudoers.d/` y no te quedás sin acceso de administrador.

> [!TIP]
> Si querés dejar listas de un solo todas las cuentas fijas de la estación:
> ```bash
> for u in omarchy niri niri-classic niri-upstream nyxuri alexsh; do
>     if id "$u" &>/dev/null; then
>         sudo bash -c "printf '%s\n' '$u ALL=(ALL) NOPASSWD: ALL' 'Defaults:$u verifypw = any' > /tmp/s && visudo -cf /tmp/s && install -o root -g root -m 0440 /tmp/s /etc/sudoers.d/04_$u && rm -f /tmp/s"
>     fi
> done
> ```

---

## 🔍 Pasos de Verificación Manual

Para confirmar que todo quedó bien, corré esto:

1. **Prueba de validación no interactiva (`sudo -n -v`):**
   ```bash
   sudo -k && sudo -n -v
   ```
   *Tiene que salir de inmediato con código 0, sin pedirte la contraseña.*

2. **Ejecución como superusuario en modo no interactivo:**
   ```bash
   sudo -n whoami
   ```
   *Salida esperada:* `root`.

3. **Auditoría de sintaxis en `/etc/sudoers.d/`:**
   ```bash
   sudo visudo -c
   ```
   *Cada archivo tiene que responder `... parsed OK`.*

---

## 🔗 Navegación de Capa

- [[01.2 - Hardware y Graficos (Fix Parpadeo Intel i915)|➡️ Siguiente Nota]]
- [[01.0 - Core del Sistema (MOC)|📑 Volver al Hub de Capa]]

