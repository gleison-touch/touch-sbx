#!/bin/bash
# Instala o idd no sandbox a partir das skills do touch-ai-tools. O kit roda
# este script, como root, a cada início do sandbox.
#
# As skills não vêm no kit. Elas saem, nesta ordem, de:
#   1. /opt/touch-skills: pasta da sua máquina montada na criação, só para leitura. Serve
#      a do repositório (packages/skills-catalog/skills) ou ~/.claude/skills;
#   2. /var/lib/touch-sbx/touch-skills: o que o baixar-idd.sh trouxe do Gerrit.
# Se não der para instalar, um aviso com o motivo aparece ao abrir o Claude.
#
# É uma cópia, com um ajuste: o gateway do sbx junta todos os MCPs num servidor
# só, então mcp__touchhealth-<x>-mcp__<tool> vira mcp__mcp-gateway__<tool>.
#
# Saída: /var/log/sbx-kit-startup.log
set -euo pipefail

origem=/opt/touch-skills
[ -d "$origem" ] || origem=/var/lib/touch-sbx/touch-skills
casa=/home/agent
skills=(idd jira-read-issue check-intent jira-related-issues analise-documentacao work-in-progress
        check-guidelines check-development-plan release-notes-jira testing-notes-jira
        implementar-plano fatias-verticais)
agents=(developer implementador planejador-fatias)

# O aviso é um hook do Claude. Fica num arquivo só dele, e não no
# ~/.claude/settings.json, que é do sbx e do usuário.
aviso=/etc/claude-code/managed-settings.d/touch-sbx-idd.json

# avisa MOTIVO: mostra o motivo a cada vez que o Claude abrir.
avisa() {
  echo "idd não instalado: $*" >&2
  mkdir -p "$(dirname "$aviso")"
  python3 -I - "$*" > "$aviso" <<'PY'
import json, shlex, sys
texto = f"touch-sbx: o /idd e as outras skills da Touch não foram instalados: {sys.argv[1]}."
comando = "printf '%s' " + shlex.quote(json.dumps({"systemMessage": texto}))
hook = {"matcher": "startup|resume", "hooks": [{"type": "command", "command": comando}]}
print(json.dumps({"hooks": {"SessionStart": [hook]}}, indent=2))
PY
  chmod 644 "$aviso"
}

# Um problema aqui não pode impedir o sandbox de abrir: avisa e sai.
desistir() { avisa "$*"; exit 0; }
trap 'avisa "erro inesperado; veja /var/log/sbx-kit-startup.log no sandbox"' ERR

# O motivo da última vez pode já não valer.
rm -f "$aviso"

[ -d "$origem" ] || desistir "$(cat /var/lib/touch-sbx/idd-motivo 2>/dev/null \
  || echo "as skills não foram baixadas na criação; veja /var/log/sbx-kits/ no sandbox")"

# Localiza tudo antes de mexer no que já está instalado.
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/skills" "$tmp/agents"
for s in "${skills[@]}"; do
  achado="$(find "$origem" -path "*/$s/SKILL.md" -print -quit)"
  [ -n "$achado" ] || desistir "falta a skill $s em $origem"
  cp -R "$(dirname "$achado")" "$tmp/skills/$s"
done
for a in "${agents[@]}"; do
  achado="$(find "$origem" -path "*/agents/$a.md" -print -quit)"
  [ -n "$achado" ] || desistir "falta o agent $a em $origem"
  cp "$achado" "$tmp/agents/"
done
grep -rlZE 'mcp__touchhealth-(jira|gerrit|confluence)-mcp__' "$tmp" \
  | xargs -0 -r sed -i -E 's/mcp__touchhealth-(jira|gerrit|confluence)-mcp__/mcp__mcp-gateway__/g'
chmod -R u+rwX,go+rX "$tmp/skills" "$tmp/agents"

install -d -o agent -g agent "$casa/.claude" "$casa/.claude/agents" "$casa/workspace"
[ -d "$casa/.claude/skills" ] || install -d -o agent -g agent "$casa/.claude/skills"
# Sem --skills off, o sbx monta a área compartilhada de skills nessa pasta.
[ "$(findmnt -nro OPTIONS -T "$casa/.claude/skills" 2>/dev/null | grep -cE '^ro(,|$)')" = 0 ] \
  || desistir "$casa/.claude/skills é só para leitura; crie o sandbox com --skills off"

# Do root: o agente usa as skills, mas não as edita sem sudo.
for s in "${skills[@]}"; do
  rm -rf "$casa/.claude/skills/$s"
  cp -R "$tmp/skills/$s" "$casa/.claude/skills/$s"
done
cp "$tmp"/agents/*.md "$casa/.claude/agents/"

# As skills registram métricas com o touch-ai-tools-cli, que não existe no
# sandbox. Este substituto só evita o erro; nada é registrado.
if ! command -v touch-ai-tools-cli >/dev/null; then
  printf '#!/bin/sh\n# Substituto do kit touch-sbx: métricas desligadas aqui.\nexit 0\n' > /usr/local/bin/touch-ai-tools-cli
  chmod 755 /usr/local/bin/touch-ai-tools-cli
fi

# O idd procura os projetos em ~/workspace/<projeto>: um link para cada pasta
# da sua máquina. Ficam de fora as que não são projeto.
while read -r _ pasta tipo _; do
  [ "$tipo" = virtiofs ] || continue
  pasta="$(printf '%b' "$pasta")"   # /proc/mounts escreve espaço como \040
  case "$pasta" in "$origem"|/etc/*|"$casa"/*|*/gerrit-mcp-files|*/jira-mcp-files|*/jira-mcp-envio) continue ;; esac
  [ -d "$pasta" ] || continue
  link="$casa/workspace/$(basename "$pasta")"
  [ -e "$link" ] || { ln -sfn "$pasta" "$link"; chown -h agent:agent "$link"; }
done < /proc/mounts

echo "idd instalado (${#skills[@]} skills, ${#agents[@]} agents)"
