#!/usr/bin/env bash
# Gerrit para os sandboxes. Uso: gerrit.sh [completo]
#
# Sem "completo", só leitura. Fora: comment_on_line, reply_to_comment,
# resolve_comment e as versões draft_* delas.
#
# read_file (sempre) e search_code com to_file=true gravam no host e devolvem
# só o caminho. A pasta é montada só para leitura, no mesmo caminho, nos
# sandboxes do touch-sbx.sh, então o agente lê o arquivo de lá.
# O MCP recusa a pasta se ela não for 0700.
export GERRIT_MCP_FILES_ROOT="${GERRIT_MCP_FILES_ROOT:-$HOME/.cache/touch-sbx/gerrit-mcp-files}"
mkdir -p -m 700 "$GERRIT_MCP_FILES_ROOT"
chmod 700 "$GERRIT_MCP_FILES_ROOT"
exec "$(dirname "$0")/_inicia.sh" "${1:-}" touchhealth-gerrit-mcp GERRIT_MCP_ALLOWED_TOOLS \
  get_blame,get_change,get_change_comments,get_commit,get_review_context,list_branches,list_commits,list_repos,list_tags,list_tree,read_file,search_code,search_repos
