# ═══════════════════════════════════════════════════════════════════════════
# 🚀 INSTALL — Instalación, convergencia, auditoría e idempotencia
# ═══════════════════════════════════════════════════════════════════════════

.PHONY: install install-padre install-hija install-alexsh install-clavis converge audit test-idempotence

install: install-padre ## [Instalación] Instalación integral completa en Modo PADRE (Full 4 Etapas)

install-padre: ## [Instalación] Instalación integral completa en Modo PADRE (Full 4 Etapas)
	$(EXEC) sudo ./scripts/omarchy-onboarding/onboard-machine.sh --padre --full

install-hija: ## [Instalación] Instalación integral completa en Modo HIJA (Full 4 Etapas)
	$(EXEC) sudo ./scripts/omarchy-onboarding/onboard-machine.sh --hija --full

install-alexsh: ## [Instalación] Instala o converge únicamente el perfil alexsh (quickshell-dots completo)
	$(EXEC) sudo ./scripts/omarchy-onboarding/install-alexsh.sh

install-clavis: ## [Instalación] Instala o converge Clavis Shell + Niri para el usuario niri
	$(EXEC) sudo ./scripts/omarchy-onboarding/install-clavis.sh

converge: ## [Instalación] Aplica convergencia directa de capas 01-07 (Rápido / Idempotente)
	$(EXEC) sudo ./scripts/omarchy-onboarding/converge-workstation.sh

audit: ## [Instalación] Simula y audita todas las capas sin modificar nada (--dry-run)
	$(EXEC) sudo ./scripts/omarchy-onboarding/converge-workstation.sh --dry-run

test-idempotence: ## [Instalación] Valida inocuidad e idempotencia estricta en el sistema
	$(EXEC) sudo ./scripts/omarchy-onboarding/ci-idempotencia.sh
