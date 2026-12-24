#!/bin/bash
# Instala o Chromium, para os testes do karma, e fontes, exigidas pelo build de
# imagens Docker dos módulos. O kit roda este script, como root, ao criar o
# sandbox.
set -euo pipefail

export DEBIAN_FRONTEND=noninteractive
pacotes=(chromium fontconfig fonts-dejavu-core)
debs=/usr/local/lib/touch-sbx/debs

# Só enxerga os pacotes da imagem do kit. O apt já conferiu as assinaturas
# deles no build, por isso o trusted.
da_imagem() {
  local tmp ok=0
  tmp="$(mktemp -d)"
  chmod 755 "$tmp"
  mkdir -p "$tmp/lists/partial"
  echo "deb [trusted=yes] file:$debs ./" > "$tmp/sources.list"
  local opcoes=(-o Dir::Etc::sourcelist="$tmp/sources.list" -o Dir::Etc::sourceparts=/dev/null
                -o Dir::State::lists="$tmp/lists")
  apt-get "${opcoes[@]}" update \
    && apt-get "${opcoes[@]}" install -y --no-install-recommends "${pacotes[@]}" || ok=1
  rm -rf "$tmp"
  return "$ok"
}

if da_imagem; then exit; fi

echo "os pacotes da imagem do kit não bastam; baixando os que faltam" >&2
mkdir -p "$debs/partial"
apt-get update
apt-get -o Dir::Cache::archives="$debs" install -y --no-install-recommends "${pacotes[@]}"
rm -rf /var/lib/apt/lists/*
