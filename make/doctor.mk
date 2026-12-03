# ═══════════════════════════════════════════════════════════════════════════
# 🩺 DOCTOR — Diagnóstico unificado integral (7 comprobaciones)
# ═══════════════════════════════════════════════════════════════════════════

.PHONY: doctor

define doctor_step
	@printf "\n$(CYAN)$(BOLD)==> [$(1)/7] $(2)...$(NC)\n"
	@printf "$(DIM)──────────────────────────────────────────────────────────────────────────$(NC)\n"
endef

doctor: ## [Diagnóstico] Diagnóstico unificado integral (Nyxuri, Clavis, Sudoers, Display)
ifeq ($(DRY_RUN),1)
	@echo "  ▶ [dry-run] Ejecutaría 7 comprobaciones de diagnóstico del sistema (Nyxuri, Clavis/Key-CLI, Display Manager, Java/Android, Sudoers//z, Dotfiles/Chezmoi, Timers)"
else
ifndef EMBEDDED
	@printf "\n$(CYAN)══════════════════════════════════════════════════════════════════════════$(NC)\n"
	@printf "$(CYAN)$(BOLD)  🩺 Diagnóstico Unificado — PJ-NIRI-rf-omarchy-workstation$(NC)\n"
	@printf "$(CYAN)══════════════════════════════════════════════════════════════════════════$(NC)\n"
endif
	$(call doctor_step,1,Diagnosticando Nyxuri Shell & Plugins)
	@sudo -u nyxuri nyxuri doctor 2>/dev/null || printf "  $(YELLOW)[!] nyxuri doctor no disponible o falló$(NC)\n"
	$(call doctor_step,2,Diagnosticando Clavis Shell & Key-CLI)
	@key doctor 2>/dev/null || sudo key doctor 2>/dev/null || printf "  $(YELLOW)[!] key doctor no disponible$(NC)\n"
	$(call doctor_step,3,Verificando Display Manager y Sesiones Wayland)
	@systemctl is-enabled --quiet sddm && printf "  $(GREEN)[✓] SDDM habilitado (display manager canónico, tema rice)$(NC)\n" || printf "  $(YELLOW)[!] SDDM no está habilitado$(NC)\n"
	@if [ "$$(systemctl is-enabled greetd 2>/dev/null)" = "masked" ]; then printf "  $(GREEN)[✓] greetd enmascarado (alternativa intencional)$(NC)\n"; else printf "  $(RED)[✗] greetd NO enmascarado: puede secuestrar el arranque$(NC)\n"; fi
	@printf "    display-manager -> %s\n" "$$(readlink -f /etc/systemd/system/display-manager.service 2>/dev/null || echo '(sin enlace)')"
	@printf "  Sesiones registradas en /usr/share/wayland-sessions:\n"
	@ls -1 /usr/share/wayland-sessions 2>/dev/null | sed 's/^/    - /' || true
	$(call doctor_step,4,Verificando Entorno Java y Android SDK)
	@printf "  Java default: %s\n" "$$(archlinux-java get 2>/dev/null || echo 'No detectado')"
	@printf "  ADB version:  %s\n" "$$(adb version 2>/dev/null | head -n1 || echo 'No detectado')"
	@printf "  ANDROID_HOME: %s\n" "$${ANDROID_HOME:-/opt/android-sdk}"
	$(call doctor_step,5,Verificando Integridad de Sudoers y Permisos /z)
	@sudo visudo -c >/dev/null 2>&1 && printf "  $(GREEN)[✓] Sudoers: Sintaxis íntegra (visudo -c OK)$(NC)\n" || printf "  $(RED)[✗] Error en sintaxis de sudoers$(NC)\n"
	@getfacl /z 2>/dev/null | grep -q "default:group:wheel:rwx" && printf "  $(GREEN)[✓] Directorio /z: ACLs 2770 y herencia wheel activas$(NC)\n" || printf "  $(YELLOW)[!] ACLs de /z incompletas$(NC)\n"
	$(call doctor_step,6,Verificando Dotfiles y Manifiesto de Paquetes SSoT (Chezmoi))
	@[[ -d /z/rf-dotfiles/.git ]] && printf "  $(GREEN)[✓] Repositorio central /z/rf-dotfiles: ACTIVO (%s)$(NC)\n" "$$(git -C /z/rf-dotfiles branch --show-current)" || printf "  $(RED)[✗] /z/rf-dotfiles no existe o no es repositorio git$(NC)\n"
	@[[ -f /z/rf-dotfiles/.chezmoidata/packages.json ]] && printf "  $(GREEN)[✓] Manifiesto SSoT de paquetes: PRESENTE (%s paquetes oficiales)$(NC)\n" "$$(jq '.packages.official | length' /z/rf-dotfiles/.chezmoidata/packages.json)" || printf "  $(RED)[✗] Manifiesto .chezmoidata/packages.json no encontrado$(NC)\n"
	@command -v chezmoi >/dev/null && printf "  $(GREEN)[✓] Chezmoi CLI: Instalado (%s)$(NC)\n" "$$(chezmoi --version | head -n1)" || printf "  $(RED)[✗] chezmoi CLI no encontrado$(NC)\n"
	$(call doctor_step,7,Verificando Timers del Sistema)
	@systemctl list-timers --no-pager | grep -E "forkhub|sync|niri|z-perms|android" || true
ifndef EMBEDDED
	@printf "\n$(YELLOW)📋 Quick Actions:$(NC)\n"
	@printf "  $(DIM)make audit$(NC)     Simular convergencia sin cambios (--dry-run)\n"
	@printf "  $(DIM)make converge$(NC)  Aplicar convergencia de capas 01-07\n"
	@printf "$(CYAN)══════════════════════════════════════════════════════════════════════════$(NC)\n\n"
endif
endif
