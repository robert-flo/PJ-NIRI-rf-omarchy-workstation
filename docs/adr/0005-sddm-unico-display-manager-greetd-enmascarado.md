---
title: "ADR 0005: SDDM como Único Display Manager Activo y greetd Enmascarado"
tags:
  - adr
  - arquitectura
  - display-manager
  - sddm
  - greetd
  - systemd
aliases:
  - ADR 0005
  - SDDM canónico y greetd enmascarado
date: 2026-12-03
---

# 🏛️ ADR 0005: SDDM como Único Display Manager Activo y greetd Enmascarado

> [!NOTE]
> **Navegación y Metadatos:**
> * **Estado:** Aceptado (Vigente).
> * **Fecha:** 2026-12-03.
> * **Decisor:** Roberto Flores.
> * **Vault de Referencia:** [[00_0_mapa_general_del_sistema|MOC]], [[01.4 - Display Manager y Sesiones SDDM (Herald OS)|01.4 SDDM y Sesiones]], [[04.5 - Desktop Flavor Nyxuri (Noctalia Shell y mpvpaper)|04.5 Nyxuri]], [[07.4 - Archivos de Sistema de Referencia (assets-system)|07.4 assets-system]], [[docs/adr/0003-chezmoi-unificacion-dotfiles-y-paquetes|ADR 0003]].

---

## 1. Estado

**Aceptado**. SDDM (tema Rice) es el único display manager activo de la estación. `greetd` permanece instalado, pero **enmascarado** (`systemctl mask greetd`) para que ningún instalador, actualización o plugin pueda habilitarlo por sorpresa.

---

## 2. Contexto

El 2026-12-03, después de configurar SDDM con el tema Rice, la activación del plugin `greeter` de nyxuri (`nyxuri on greeter`) instaló `noctalia-greeter` y ejecutó, en su hook:

```text
systemctl disable sddm
systemctl enable greetd
```

El resultado fue que el siguiente arranque mostró el greeter de Noctalia (sesión niri) en lugar de SDDM. SDDM seguía instalado; solo había perdido el alias `display-manager.service`. El plugin guarda el DM anterior en `/etc/greetd/nyxuri-display-manager` precisamente para poder restaurarlo, pero nada impedía que volviera a activarse en el futuro.

---

## 3. Decisión

1. **SDDM es canónico.** `sddm` se declara en `.chezmoidata/packages.json` y se fuerza como `display-manager.service`.
2. **greetd queda enmascarado.** `greetd.service → /dev/null` en `/etc/systemd/system/`. Un `systemctl enable greetd` falla; si un hook lo intenta, su propio rollback lo reporta.
3. **Convergencia idempotente en Chezmoi.** `run_onchange_after_70-display-manager-sddm.sh.tmpl` en `rf-dotfiles` enmascara greetd, deshabilita competidores habilitados (`gdm`, `lightdm`, `ly`) y habilita SDDM en cada apply. Sin sudo avisa y sale; con `RF_APPLY_FULL=1` falla.
4. **Diagnóstico visible.** `make doctor` marca error si SDDM no está habilitado o greetd no está enmascarado.
5. **Cambio intencional permitido.** Para probar greetd a propósito se desenmascara y se habilita a mano (ver nota 01.4); al terminar se vuelve a enmascarar.

---

## 4. Consecuencias

- ✅ Un `nyxuri on greeter` (o cualquier otro instalador) ya no puede secuestrar el arranque gráfico.
- ✅ El estado deseado se repara solo en el siguiente `chezmoi apply` y se detecta en `make doctor`.
- ⚠️ Usar Noctalia Greeter exige un paso explícito de desenmascarado; ya no es un efecto colateral.
- ⚠️ `greetd`/`noctalia-greeter` siguen instalados y actualizándose, sin ejecutarse.
