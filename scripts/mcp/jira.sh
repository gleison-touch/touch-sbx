#!/usr/bin/env bash
# Jira para os sandboxes. Uso: jira.sh [completo]
#
# Sem "completo", só leitura. Fora: set_custom_field, add_comment, add_worklogs,
# transition_* e upload_attachment.
#
# download_attachment grava o anexo no host e devolve só o caminho. O filtro
# descarta a pasta pedida pelo agente, e o TMPDIR fixa a única usada. Ela é
# montada só para leitura, no mesmo caminho, nos sandboxes do touch-sbx.sh.
#
# upload_attachment e set_custom_field leem um arquivo do host. O filtro só
# aceita os da pasta de envio, montada com escrita nos sandboxes do modo completo.
export TMPDIR="$HOME/.cache/touch-sbx/jira-mcp-files"
envio="$HOME/.cache/touch-sbx/jira-mcp-envio"
mkdir -p -m 700 "$TMPDIR" "$envio"
# Os arquivos são temporários: ao iniciar, apaga os de mais de um dia.
find "$TMPDIR" "$envio" -type f -mmin +1440 -delete 2>/dev/null
dir="$(dirname "$0")"
exec python3 -I "$dir/_filtro-arquivos.py" "$envio" "$dir/_inicia.sh" "${1:-}" touchhealth-jira-mcp JIRA_MCP_ALLOWED_TOOLS \
  get_issue,list_related_issues,search_issues,list_attachments,download_attachment,list_worklog_types
