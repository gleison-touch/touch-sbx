#!/usr/bin/env bash
# Jira somente leitura para os sandboxes. Fora: set_custom_field, add_comment,
# add_worklogs, transition_* e upload_attachment.
#
# download_attachment grava o anexo no host e devolve só o caminho. O filtro
# descarta a pasta pedida pelo agente, e o TMPDIR fixa a única usada. Ela é
# montada só para leitura, no mesmo caminho, nos sandboxes do touch-sbx.sh.
export TMPDIR="$HOME/.cache/touch-sbx/jira-mcp-files"
mkdir -p -m 700 "$TMPDIR"
# Os anexos são temporários: ao iniciar, apaga os baixados há mais de um dia.
find "$TMPDIR" -type f -mmin +1440 -delete 2>/dev/null
dir="$(dirname "$0")"
exec python3 -I "$dir/_sem-dest-dir.py" "$dir/_somente-leitura.sh" touchhealth-jira-mcp JIRA_MCP_ALLOWED_TOOLS \
  get_issue,list_related_issues,search_issues,list_attachments,download_attachment,list_worklog_types
