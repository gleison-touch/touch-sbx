#!/bin/bash
# Baixa do Gerrit as skills do touch-ai-tools. O kit roda este script uma vez,
# como root, na criação do sandbox; o instalar-idd.sh instala o resultado a
# cada início.
#
# Uso: baixar-idd.sh BRANCH
#
# A senha não passa por aqui: o proxy do sbx a coloca na requisição. O kit só
# libera o Gerrit durante a instalação, e só para GET neste repositório.
#
# Se /opt/touch-skills estiver montada, vale a montagem e nada é baixado.
#
# Saída: /var/log/sbx-kits/
set -euo pipefail

branch="$1"
destino=/var/lib/touch-sbx/touch-skills
url="https://git.touchtec.com.br/gerrit/a/plugins/gitiles/touch-ai-tools/+archive/refs/heads/${branch}/packages/skills-catalog/skills.tar.gz"

# Um problema aqui não pode impedir a criação do sandbox: avisa e sai.
desistir() { echo "idd não baixado: $*" >&2; exit 0; }

[ ! -d /opt/touch-skills ] || { echo "skills montadas em /opt/touch-skills; nada a baixar"; exit 0; }

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
http="$(curl -sS --connect-timeout 10 --max-time 60 -o "$tmp/skills.tar.gz" -w '%{http_code}' "$url")" || http=000
case "$http" in
  200) ;;
  401) desistir "o Gerrit recusou a credencial; rode touch-sbx --configurar na sua máquina e recrie o sandbox" ;;
  404) desistir "a branch $branch não existe no touch-ai-tools, ou sua conta não a lê" ;;
  *) desistir "o Gerrit respondeu HTTP $http; confira a VPN e recrie o sandbox" ;;
esac
mkdir "$tmp/skills"
tar -xzf "$tmp/skills.tar.gz" --no-same-owner -C "$tmp/skills" || desistir "o arquivo baixado está corrompido"

mkdir -p "$(dirname "$destino")"
rm -rf "$destino"
cp -R "$tmp/skills" "$destino"
chmod -R u+rwX,go+rX "$destino"
echo "skills do touch-ai-tools baixadas da branch $branch"
