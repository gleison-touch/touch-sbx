#!/usr/bin/env bash
# Base comum dos MCPs que o gateway do sbx roda NO HOST para os sandboxes.
#
# Uso (pelos wrappers ao lado): _somente-leitura.sh SERVIDOR VAR_ALLOWLIST TOOLS
#
# O processo roda na sua máquina: a senha sai do keyring do host (pelo wrapper
# ~/.local/bin/<servidor>-wrapper) e nunca entra no sandbox. A allowlist é
# aplicada pelo próprio servidor MCP, tanto na listagem quanto na chamada, e
# o agente do sandbox não alcança este ambiente para mudá-la.
set -euo pipefail

servidor="$1" var="$2" tools="$3"
wrapper="${TOUCHHEALTH_MCP_BIN:-$HOME/.local/bin}/${servidor}-wrapper"
[ -x "$wrapper" ] || { echo "wrapper não encontrado: $wrapper" >&2; exit 1; }

export "$var=$tools"
exec "$wrapper"
