#!/usr/bin/env bash
# Abre um sandbox de desenvolvimento da Touch: um "sbx run claude" com o kit
# touch-sbx e as opções de que ele precisa.
# O uso está na função ajuda.
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
registro=ghcr.io/gleison-touch/
if [ -f "$repo/VERSAO" ]; then
  eu=touch-sbx
  kit="${registro}touch-sbx:$(cat "$repo/VERSAO")"
else
  eu=scripts/touch-sbx.sh
  kit="${repo}/kit/touch-sbx"
fi
kit="${TOUCH_SBX_KIT:-$kit}"
# Onde os MCPs, que rodam na sua máquina, gravam os arquivos que o agente lê.
gerrit_files="$HOME/.cache/touch-sbx/gerrit-mcp-files"
jira_files="$HOME/.cache/touch-sbx/jira-mcp-files"
# Onde o agente põe o que quer enviar ao Jira. O MCP não lê de outra pasta.
jira_envio="$HOME/.cache/touch-sbx/jira-mcp-envio"
# O ~/.m2/repository de todos os sandboxes. É separado do da sua máquina.
m2="$HOME/.cache/touch-sbx/m2-repository"

erro() { echo "erro: $*" >&2; exit 1; }

ajuda() {
  cat <<AJUDA
touch-sbx: abre um sandbox de desenvolvimento da Touch, com o Claude.

Uso:
  $eu [PASTA] [OUTRAS_PASTAS...] [opções]
  $eu --novo
  $eu --configurar

Na primeira vez cria o sandbox da pasta; depois só reconecta. Antes de criar,
confere a configuração da máquina (MCPs e senhas) e faz só o que faltar.

  PASTA            pasta do projeto, onde o Claude começa (padrão: a atual)
  OUTRAS_PASTAS    no formato PASTA[:DESTINO][:ro]; só valem na criação

Opções:
  --name NOME      nome do sandbox (padrão: touch-<pasta>)
  --novo           pergunta as pastas, o modo dos MCPs e o nome, e cria o
                   sandbox
  --mcp-read-only  só leitura no Jira, no Gerrit e no Confluence. Sem ela, o
                   agente também escreve: comentários, campos, transições,
                   anexos. Só vale na criação
  --configurar     refaz a configuração da máquina; use ao trocar uma senha
  --rm             rascunho: remove o sandbox ao sair. O nome ganha o sufixo
                   -rm, para nunca remover o sandbox normal do projeto
  -h, --help       mostra esta ajuda

As demais opções vão para o "sbx run", como --memory (veja: sbx run --help).

Variáveis:
  TOUCH_SBX_KIT    kit a usar (padrão: ${kit})

Exemplos:
  $eu ~/projetos/api
  $eu ~/projetos/api ~/projetos/documentacao:ro
  $eu ~/projetos/api --name api-teste
  $eu ~/projetos/api --mcp-read-only
  $eu ~/projetos/api --rm
AJUDA
}

# valida_nome NOME
valida_nome() { [[ "$1" =~ ^[a-zA-Z0-9][a-zA-Z0-9.-]*$ ]]; }

# Antes de tudo, para não mexer em nada: a ajuda, e as opções que o script
# precisa conhecer, como o --name, para saber se o sandbox já existe. O que vem
# depois de "--" é do Claude.
SBX_NAME="${SBX_NAME:-}"
nomeado='' rascunho='' leitura=''
args=()
while [ $# -gt 0 ]; do
  case "$1" in
    -h|--help) ajuda; exit ;;
    --name) [ $# -gt 1 ] || erro "falta o nome depois de --name"; SBX_NAME="$2"; nomeado=sim; shift 2 ;;
    --name=*) SBX_NAME="${1#--name=}"; nomeado=sim; shift ;;
    --mcp-read-only) leitura=sim; shift ;;
    --rm) rascunho=sim; args+=("$1"); shift ;;
    --) args+=("$@"); break ;;
    *) args+=("$1"); shift ;;
  esac
done
set -- ${args[@]+"${args[@]}"}
if [ -n "$nomeado" ] && ! valida_nome "$SBX_NAME"; then
  erro "nome inválido: '$SBX_NAME'. Use só letras, números, ponto e hífen"
fi

# --- Configuração da máquina ------------------------------------------------
# As senhas ficam no keyring da máquina, e o script as copia para o cofre do sbx,
# uma vez para cada sandbox da Touch. Uma secret global chegaria também aos
# sandboxes de outros projetos. Elas nunca entram no sandbox: o proxy as coloca
# nas requisições.

mcp_bin="${TOUCHHEALTH_MCP_BIN:-$HOME/.local/bin}"
credentials="$HOME/.config/sbx/credentials.yaml"
gerrit_host=git.touchtec.com.br
nexus_host=nexus3.touchtec.com.br
# Só a porta de pull. As de push são bloqueadas pelo kit.
nexus_docker="${nexus_host}:5000"

# confirma PERGUNTA PADRAO: s ou n, sendo PADRAO a resposta do Enter.
confirma() {
  local r opcoes="[s/N]"
  [ -t 0 ] || erro "preciso de um terminal para perguntar: $1"
  if [ "$2" = s ]; then opcoes="[S/n]"; fi
  while true; do
    read -r -p "$1 $opcoes " r || erro "cancelado"
    case "${r:-$2}" in
      [sSyY]|[sS]im) return 0 ;;
      [nN]|[nN]ão|[nN]ao) return 1 ;;
    esac
  done
}

# confere_senha NOME USUARIO SENHA URL: testa a senha antes de guardá-la. O curl
# a lê da entrada padrão, para não expô-la na linha de comando.
confere_senha() {
  local u=${2//\\/\\\\} s=${3//\\/\\\\} status
  status=$(printf 'user = "%s:%s"\n' "${u//\"/\\\"}" "${s//\"/\\\"}" \
    | curl -s -m 20 -o /dev/null -w '%{http_code}' -K - "$4") || status=000
  case "$status" in
    200) ;;
    000) erro "o $1 não respondeu; confira a VPN" ;;
    401) erro "o $1 recusou o usuário ou a senha; nada foi guardado" ;;
    *)   erro "o $1 respondeu HTTP ${status}; nada foi guardado" ;;
  esac
}

# guarda_segredo SANDBOX SERVICO USUARIO SENHA: vai em "Authorization: Basic".
guarda_segredo() {
  local saida
  # O sbx escreve "Enter secret:" mesmo lendo da entrada padrão; só mostra se falhar.
  saida=$(printf '%s:%s' "$3" "$4" | base64 | tr -d '\n' | sbx secret set "$2" --sandbox "$1" --force 2>&1) || erro "$saida"
}

# guarda_segredos SANDBOX: dá as senhas só a esse sandbox, que pode ainda não
# existir. Depende de configura_gerrit e configura_nexus.
guarda_segredos() {
  local saida
  guarda_segredo "$1" touch-gerrit "$gerrit_usuario" "$gerrit_senha"
  guarda_segredo "$1" touch-nexus "$nexus_usuario" "$nexus_senha"
  saida=$(printf '%s' "$nexus_senha" | sbx secret set --sandbox "$1" --force \
    --registry "$nexus_docker" --username "$nexus_usuario" --password-stdin 2>&1) || erro "$saida"
}

# descarta_segredos SANDBOX: se o sandbox não existe, por falha na criação ou
# pelo --rm, apaga as senhas dele. Senão, iriam para outro com o mesmo nome.
descarta_segredos() {
  local nomes
  # Na dúvida, não apaga.
  nomes=$(sbx ls --quiet 2>/dev/null) || return 0
  if grep -qxF -- "$1" <<<"$nomes"; then return 0; fi
  sbx secret rm touch-gerrit --sandbox "$1" --force >/dev/null 2>&1 || true
  sbx secret rm touch-nexus --sandbox "$1" --force >/dev/null 2>&1 || true
  sbx secret rm --registry "$nexus_docker" --sandbox "$1" --force >/dev/null 2>&1 || true
}

# autoriza SERVICO HOST: permite usar o segredo nesse host.
autoriza() {
  mkdir -p "$(dirname "$credentials")"
  [ -s "$credentials" ] || printf 'bindings:\n' > "$credentials"
  if grep -qE "^[[:space:]]+$1:" "$credentials"; then return; fi
  grep -qE '^bindings:[[:space:]]*$' "$credentials" \
    || erro "não reconheci o formato de ${credentials}. Inclua em 'bindings:' a entrada $1, com apiKey.domains: [$2]"
  cp "$credentials" "${credentials}.bak"
  awk -v svc="$1" -v host="$2" '
    { print }
    /^bindings:[[:space:]]*$/ && !feito {
      print "  " svc ":"; print "    apiKey:"; print "      domains: [" host "]"; feito = 1
    }' "${credentials}.bak" > "$credentials"
}

# Registra os MCPs do modo escolhido e põe os nomes em $mcps. Refaz se este
# repositório mudou de lugar. O registro no sbx vale para a máquina toda, e o
# modo, para cada sandbox. Por isso cada modo tem os seus nomes: o somente
# leitura ganha o sufixo -ro.
configura_mcps() {
  local s servidor nome comando saida modo='somente leitura' sufixo=-ro args=()
  if [ -z "$leitura" ]; then modo='com escrita' sufixo='' args=(--args completo); fi
  mcps=''
  command -v python3 >/dev/null || erro "falta o python3, usado pelo MCP do Jira"
  for s in jira gerrit confluence; do
    servidor="touchhealth-${s}-mcp" comando="${repo}/scripts/mcp/${s}.sh"
    nome="${servidor}${sufixo}"
    mcps+="${mcps:+,}${nome}"
    [ -x "${mcp_bin}/${servidor}-wrapper" ] \
      || erro "falta ${mcp_bin}/${servidor}-wrapper; instale os MCPs da Touch com o touchhealth-mcp-setup"
    # A linha inteira: o argumento "completo" também precisa conferir.
    saida=$(sbx mcp inspect "$nome" 2>/dev/null | sed -n 's/^ *Command: *//p' || true)
    if [ "$saida" = "${comando}${args[1]+ ${args[1]}}" ]; then continue; fi
    sbx mcp rm --force "$nome" >/dev/null 2>&1 || true
    saida=$(sbx mcp add "$nome" --command "$comando" ${args[@]+"${args[@]}"} --dir "$HOME" 2>&1) || erro "$saida"
    echo "✓ ${nome} registrado, ${modo}"
  done
}

# Lê a senha que o MCP do Gerrit já tem no keyring. O kit baixa o idd com ela.
configura_gerrit() {
  gerrit_usuario=$(sed -n 's/^export GERRIT_USERNAME=//p' "${mcp_bin}/touchhealth-gerrit-mcp-wrapper" | tr -d "\"'")
  [ -n "$gerrit_usuario" ] || erro "não achei o usuário do Gerrit em ${mcp_bin}/touchhealth-gerrit-mcp-wrapper"
  gerrit_senha=$("${mcp_bin}/keyring" get touch-gerrit-http "$gerrit_usuario") \
    || erro "não achei no keyring a senha do Gerrit de ${gerrit_usuario}; rode o touchhealth-mcp-setup"
  # Na criação sem a VPN, segue sem testar: quem decidiu isso foi o confere_vpn.
  if [ -n "$refazer" ] || [ -n "$gerrit_responde" ]; then
    confere_senha Gerrit "$gerrit_usuario" "$gerrit_senha" "https://${gerrit_host}/gerrit/a/projects/touch-ai-tools"
  fi
  autoriza touch-gerrit "$gerrit_host"
}

# Lê do keyring a senha do Nexus. Na primeira vez, pede e a guarda lá: a do
# ~/.m2/settings.xml está criptografada, e o cofre do sbx não a devolve.
configura_nexus() {
  local conta saida
  autoriza touch-nexus "$nexus_host"
  # O usuário vai junto da senha, para não ser preciso guardá-lo em outro lugar.
  if [ -z "$refazer" ] && conta=$("${mcp_bin}/keyring" get touch-sbx-nexus conta 2>/dev/null) && [[ "$conta" == *:* ]]; then
    nexus_usuario="${conta%%:*}" nexus_senha="${conta#*:}"
    return
  fi
  [ -t 0 ] || erro "falta a senha do Nexus; rode num terminal: $eu --configurar"
  read -r -p "Usuário do Nexus (${nexus_host}): " nexus_usuario
  read -r -s -p "Senha do Nexus: " nexus_senha
  echo
  [ -n "$nexus_usuario" ] && [ -n "$nexus_senha" ] || erro "usuário e senha são obrigatórios"
  confere_senha Nexus "$nexus_usuario" "$nexus_senha" "https://${nexus_host}/repository/maven-public/junit/junit/4.12/junit-4.12.pom"
  saida=$(printf '%s:%s' "$nexus_usuario" "$nexus_senha" | "${mcp_bin}/keyring" set touch-sbx-nexus conta 2>&1) || erro "$saida"
  echo "✓ senha do Nexus guardada no keyring, para Maven, npm e Docker"
}

# O sbx só aceita kits do Docker Hub. Libera os deste dono, com a sua confirmação.
libera_registro() {
  [[ "$kit" == "$registro"* ]] || return 0
  local atual nova
  atual=$(sbx settings get kit.allowedSources) || erro "não consegui ler kit.allowedSources do sbx"
  nova=$(python3 -c '
import json, sys
lista, registro = json.loads(sys.argv[1]), sys.argv[2]
if not any(registro.startswith(p) for p in lista):
    print(json.dumps(lista + [registro]))' "$atual" "$registro") \
    || erro "não entendi o valor de kit.allowedSources: $atual"
  [ -n "$nova" ] || return 0
  echo "O sbx só aceita kits de origens liberadas, e o touch-sbx vem de ${registro}"
  confirma "Liberar kits de ${registro} no sbx?" s \
    || erro "sem isso o sbx não baixa o kit"
  sbx settings set kit.allowedSources "$nova" >/dev/null
  echo "✓ kits de ${registro} liberados"
}

configura() {
  libera_registro
  configura_mcps
  configura_gerrit
  configura_nexus
  mkdir -p -m 700 "$gerrit_files" "$jira_files" "$jira_envio" "$m2"
}

# confere_vpn ARGUMENTOS...: o kit só baixa o idd na criação. Sem a VPN, o
# sandbox abriria sem ele, e seria preciso recriar. Qualquer resposta do Gerrit
# serve: a senha é testada depois, no configura_gerrit, se $gerrit_responde.
confere_vpn() {
  local a status
  for a in "$@"; do
    # Com as skills montadas da sua máquina, nada é baixado.
    case "$a" in *:/opt/touch-skills|*:/opt/touch-skills:ro) return 0 ;; esac
  done
  status=$(curl -s --connect-timeout 5 -m 10 -o /dev/null -w '%{http_code}' "https://${gerrit_host}/gerrit/") || status=000
  case "$status" in 000|5??) ;; *) gerrit_responde=sim; return 0 ;; esac
  cat >&2 <<AVISO
aviso: o Gerrit (${gerrit_host}) não respondeu; a VPN está ligada?
       Sem ele, o sandbox abre sem o /idd e as outras skills da Touch, que só
       são baixadas na criação. Para tê-las depois, é preciso recriar o sandbox.
AVISO
  # Sem terminal não há a quem perguntar: segue só com o aviso.
  [ -t 0 ] || return 0
  confirma "Criar mesmo assim, sem as skills?" n \
    || { echo "Nada foi criado. Ligue a VPN e rode de novo."; exit 0; }
}

# Só avisa: a opção vale para todos os sandboxes, inclusive os de outros
# projetos, e exige reiniciar o serviço do sbx.
avisa_ssh() {
  [ "$(sbx settings get ssh.agentForwardingEnabled 2>/dev/null)" = true ] || return 0
  cat >&2 <<'AVISO'
aviso: os sandboxes podem usar as chaves SSH desta máquina, e este projeto não
       precisa delas. Para bloquear em todos os sandboxes, feche os abertos e rode:
         sbx settings set ssh.agentForwardingEnabled false
         sbx daemon restart
AVISO
}

# --- Sandbox ----------------------------------------------------------------

command -v sbx >/dev/null || erro "sbx não encontrado no PATH"
avisa_ssh

refazer='' gerrit_responde=''
if [ "${1:-}" = --configurar ]; then
  refazer=sim
  configura
  echo "✓ máquina configurada"
  exit
fi

# nome_padrao PASTA
nome_padrao() {
  echo "touch-$(basename "$1" | tr '[:upper:]' '[:lower:]' | tr -c 'a-z0-9\n' '-' | sed 's/--*/-/g; s/^-//; s/-$//')"
}

# le_pasta PERGUNTA PADRAO: põe em $pasta o caminho completo, ou vazio.
le_pasta() {
  while true; do
    read -e -r -p "$1" pasta || erro "cancelado"
    pasta="${pasta:-$2}"
    pasta="${pasta%"${pasta##*[![:space:]]}"}"
    [ -n "$pasta" ] || return 0
    case "$pasta" in "~"|"~/"*) pasta="$HOME${pasta#\~}" ;; esac
    if ! pasta=$(cd "$pasta" 2>/dev/null && pwd -P); then
      echo "  essa pasta não existe"
    # Daria ao agente as suas senhas e chaves.
    elif [[ "$(cd "$HOME" && pwd -P)/" == "${pasta%/}/"* ]]; then
      echo "  essa pasta contém a sua pasta pessoal inteira; escolha uma mais específica"
    else
      return 0
    fi
  done
}

# Pergunta o que montar e põe em $escolhas os argumentos da criação. Também
# define $leitura, se o --mcp-read-only não foi usado.
pergunta() {
  [ -t 0 ] || erro "o --novo faz perguntas; rode num terminal"
  local pasta padrao='' extras=() a
  if [ "$PWD" != "$HOME" ] && [ "$PWD" != / ]; then padrao="$PWD"; fi
  echo "Vamos criar um sandbox. Enter aceita o valor entre colchetes."
  echo
  while true; do
    le_pasta "Pasta do projeto${padrao:+ [$padrao]}: " "$padrao"
    [ -z "$pasta" ] || break
  done
  escolhas=("$pasta")
  while true; do
    le_pasta "Outra pasta para montar (Enter para seguir): " ""
    [ -n "$pasta" ] || break
    if confirma "  O agente pode alterar os arquivos dela?" n; then
      extras+=("$pasta")
    else
      extras+=("$pasta:ro")
    fi
  done
  if [ -z "$leitura" ] && ! confirma "O agente pode escrever no Jira e no Gerrit, com o seu usuário?" s; then
    leitura=sim
  fi
  escolhas+=(${extras[@]+"${extras[@]}"})
  padrao="${SBX_NAME:-$(nome_padrao "${escolhas[0]}")}"
  while true; do
    read -r -p "Nome do sandbox [$padrao]: " SBX_NAME || erro "cancelado"
    SBX_NAME="${SBX_NAME:-$padrao}"
    if ! valida_nome "$SBX_NAME"; then
      echo "  use só letras, números, ponto e hífen"
    elif sbx inspect "$SBX_NAME" >/dev/null 2>&1; then
      echo "  já existe um sandbox com esse nome; para abri-lo: $eu --name $SBX_NAME"
    else
      break
    fi
  done
  echo
  echo "Sandbox: $SBX_NAME"
  for a in "${escolhas[@]}"; do
    case "$a" in
      *:ro) echo "  ${a%:ro} (só leitura)" ;;
      *)    echo "  $a" ;;
    esac
  done
  if [ -n "$leitura" ]; then
    echo "  Jira, Gerrit e Confluence: só leitura"
  else
    echo "  Jira, Gerrit e Confluence: leitura e escrita"
  fi
  confirma "Criar agora?" s || { echo "Nada foi criado. Para recomeçar: $eu --novo"; exit 0; }
  echo
}

if [ "${1:-}" = --novo ]; then
  shift
  pergunta
  set -- "${escolhas[@]}" "$@"
fi

projeto="$PWD"
if [ $# -gt 0 ] && [[ "$1" != -* ]]; then
  projeto="$(cd "$1" && pwd)"
  shift
fi
nome=$(nome_padrao "$projeto")
if [ -n "$rascunho" ]; then nome="${nome}-rm"; fi
nome="${SBX_NAME:-$nome}"

# so_leitura NOME: diz se um sandbox existente só tem os MCPs somente leitura.
so_leitura() {
  sbx inspect "$1" --json | python3 -c '
import json, sys
s = json.load(sys.stdin)
leitura = {f"touchhealth-{n}-mcp-ro" for n in ("jira", "gerrit", "confluence")}
sys.exit(not (s.get("mcp_mode") == "static" and set(s.get("mcp_servers") or []) <= leitura))'
}

# O sbx constrói o kit local no próprio builder, e não no Docker da máquina.
export SBX_KIT_BUILDER=sandbox

if sbx inspect "$nome" >/dev/null 2>&1; then
  if [ -n "$rascunho" ] && [ -n "$SBX_NAME" ]; then
    erro "o sandbox $nome já existe e seria removido ao sair; use outro nome com --rm"
  fi
  # O sbx fixa os MCPs na criação. Sem este erro, a opção pareceria ter valido.
  if [ -n "$leitura" ] && ! so_leitura "$nome"; then
    erro "o sandbox $nome já existe e não é somente leitura, e isso só se define na criação. Remova-o com 'sbx rm $nome' ou use outro --name"
  fi
  exec sbx run --name "$nome" "$@"
fi

# Um --name digitado errado, rodado da pasta pessoal, montaria tudo no sandbox.
if [[ "$(cd "$HOME" && pwd -P)/" == "$(cd "$projeto" && pwd -P | sed 's,/$,,')/"* ]]; then
  erro "o sandbox $nome não existe, e $projeto contém a sua pasta pessoal inteira; informe a pasta do projeto"
fi

confere_vpn "$@"
configura

pastas=("${gerrit_files}:ro" "${jira_files}:ro" "${m2}:/home/agent/.m2/repository")
if [ -z "$leitura" ]; then pastas+=("$jira_envio"); fi

# --skills off: libera ~/.claude/skills, onde o kit instala o idd.
# --static-mcp: só estes MCPs; o agente não acha nem adiciona outros.
# Sem exec, para limpar as senhas se o sandbox não for criado ou for um rascunho.
trap 'descarta_segredos "$nome"' EXIT
guarda_segredos "$nome"
sbx run claude --name "$nome" --kit "$kit" --skills off --static-mcp "$mcps" \
  "$projeto" "${pastas[@]}" "$@"
