#!/usr/bin/env bash
# Confluence para os sandboxes: o servidor só tem tools de leitura, mas a
# allowlist fica explícita para que uma tool nova não entre sem revisão.
exec "$(dirname "$0")/_somente-leitura.sh" touchhealth-confluence-mcp CONFLUENCE_MCP_ALLOWED_TOOLS \
  list_child_pages,read_page,read_page_tree
