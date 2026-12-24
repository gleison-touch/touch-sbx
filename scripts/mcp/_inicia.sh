#!/usr/bin/env bash
# Base comum dos MCPs que o gateway do sbx roda NO HOST para os sandboxes.
#
# Uso (pelos wrappers ao lado): _inicia.sh MODO SERVIDOR VAR_ALLOWLIST TOOLS
#
#   MODO   "completo" libera todas as tools do servidor. Qualquer outro valor,
#          inclusive vazio, libera só TOOLS, as de leitura.
#
# O processo roda na sua máquina: a senha sai do keyring do host (pelo wrapper
# ~/.local/bin/<servidor>-wrapper) e nunca entra no sandbox. A allowlist é
# aplicada pelo próprio servidor MCP, tanto na listagem quanto na chamada, e
# o agente do sandbox não alcança este ambiente para mudá-la.
set -euo pipefail

modo="$1" servidor="$2" var="$3" tools="$4"
wrapper="${TOUCHHEALTH_MCP_BIN:-$HOME/.local/bin}/${servidor}-wrapper"
[ -x "$wrapper" ] || { echo "wrapper não encontrado: $wrapper" >&2; exit 1; }

if [ "$modo" = completo ]; then
  unset "$var"
else
  export "$var=$tools"
fi
exec "$wrapper"
