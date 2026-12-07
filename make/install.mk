# ═══════════════════════════════════════════════════════════════════════════
# 🚀 INSTALL — Instalación, convergencia, auditoría e idempotencia
# ═══════════════════════════════════════════════════════════════════════════

.PHONY: install install-padre install-hija install-alexsh install-clavis install-clavis-fast install-haku converge audit test-idempotence regen-user regen-test-users

REGEN_TARGET_USER := $(if $(filter command line override,$(origin USER)),$(USER),)

install: install-padre ## [Instalación] Instalación integral completa en Modo PADRE (Full 4 Etapas)

install-padre: ## [Instalación] Instalación integral completa en Modo PADRE (Full 4 Etapas)
	$(EXEC) sudo ./scripts/omarchy-onboarding/onboard-machine.sh --padre --full

install-hija: ## [Instalación] Instalación integral completa en Modo HIJA (Full 4 Etapas)
	$(EXEC) sudo ./scripts/omarchy-onboarding/onboard-machine.sh --hija --full

install-alexsh: ## [Instalación] Instala o converge únicamente el perfil alexsh (quickshell-dots completo)
	$(EXEC) sudo ./scripts/omarchy-onboarding/install-alexsh.sh

install-clavis: ## [Instalación] Instalación integral completa (paridad 100% con make install) para el usuario único niri (Clavis)
	$(EXEC) sudo ./scripts/omarchy-onboarding/onboard-machine.sh --padre --full --only-user niri

install-clavis-fast: ## [Instalación] Instala o converge solo el escritorio gráfico Clavis + Niri para el usuario niri (rápido)
	$(EXEC) sudo ./scripts/omarchy-onboarding/install-clavis.sh

# TODO(niri-haku): caso transitorio; retirar cuando los dotfiles migren clavis-upstream a Haku.
install-haku: ## [Instalación] Instalación integral para el usuario niri-haku (Haku Shell en /opt/clavis-haku)
	$(EXEC) sudo ./scripts/omarchy-onboarding/onboard-machine.sh --padre --full --only-user niri-haku

converge: ## [Instalación] Aplica convergencia directa de capas 01-07 (Rápido / Idempotente)
	$(EXEC) sudo ./scripts/omarchy-onboarding/converge-workstation.sh

regen-user: ## [Instalación] Regenera en limpio el $HOME de USER=<u> sin /etc/skel (FORCE=1, DRY_RUN=1)
	@if [ -z "$(REGEN_TARGET_USER)" ]; then \
		echo "ERROR: Debes especificar USER=<usuario> (ej. make regen-user USER=niri-test [FORCE=1] [DRY_RUN=1])" >&2; \
		exit 2; \
	fi
ifeq ($(DRY_RUN),1)
	./scripts/omarchy-onboarding/regen-user.sh --dry-run $(if $(filter 1 true,$(FORCE)),--force,) -- "$(REGEN_TARGET_USER)"
else
	sudo FORCE="$(FORCE)" ./scripts/omarchy-onboarding/regen-user.sh $(if $(filter 1 true,$(FORCE)),--force,) -- "$(REGEN_TARGET_USER)"
endif

regen-test-users: ## [Instalación] Regenera en limpio el lote desechable (niri-test, niri-upstream, nyxuri*, omarchy-test; DRY_RUN=1)
ifeq ($(DRY_RUN),1)
	./scripts/omarchy-onboarding/regen-user.sh --test-users --dry-run
else
	sudo ./scripts/omarchy-onboarding/regen-user.sh --test-users
endif

audit: ## [Instalación] Simula y audita todas las capas sin modificar nada (--dry-run)
	$(EXEC) sudo ./scripts/omarchy-onboarding/converge-workstation.sh --dry-run

test-idempotence: ## [Instalación] Valida inocuidad e idempotencia estricta en el sistema
	$(EXEC) sudo ./scripts/omarchy-onboarding/ci-idempotencia.sh
