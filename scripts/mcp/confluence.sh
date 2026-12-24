#!/usr/bin/env bash
# Confluence para os sandboxes. Uso: confluence.sh [completo]
#
# Hoje o servidor só tem tools de leitura, então os dois modos são iguais. A
# lista fica explícita para que uma tool nova não entre no modo somente leitura
# sem revisão.
exec "$(dirname "$0")/_inicia.sh" "${1:-}" touchhealth-confluence-mcp CONFLUENCE_MCP_ALLOWED_TOOLS \
  list_child_pages,read_page,read_page_tree
