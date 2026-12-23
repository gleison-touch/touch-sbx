#!/usr/bin/env bash
# Instala o touch-sbx e cria o primeiro sandbox, perguntando o que configurar.
#
#   curl -fsSL https://github.com/gleison-touch/touch-sbx/releases/latest/download/install.sh | bash
#
# Instala os scripts em ~/.local/share/touch-sbx e o comando touch-sbx em
# ~/.local/bin. Rode de novo para atualizar. Não usa sudo.
#
#   TOUCH_SBX_VERSAO  versão a instalar, como 1.6.0 (padrão: a última)
set -euo pipefail

erro() { echo "erro: $*" >&2; exit 1; }

instala() {
  local c base url tmp versao
  local destino="$HOME/.local/share/touch-sbx" comando="$HOME/.local/bin/touch-sbx"

  for c in curl tar python3; do
    command -v "$c" >/dev/null || erro "falta o $c"
  done
  command -v sbx >/dev/null \
    || erro "falta o sbx; instale-o (https://docs.docker.com/ai/sandboxes/), rode 'sbx login' e tente de novo"
  # Não apaga nada que não tenha sido instalado por este script.
  if [ -e "$destino" ] && [ ! -f "$destino/VERSAO" ]; then
    erro "$destino já existe e não é uma instalação do touch-sbx"
  fi
  if [ -e "$comando" ] && ! grep -q 'touch-sbx/scripts/touch-sbx.sh' "$comando"; then
    erro "$comando já existe e não é o do touch-sbx"
  fi

  base="https://github.com/gleison-touch/touch-sbx/releases"
  if [ -n "${TOUCH_SBX_VERSAO:-}" ]; then
    url="$base/download/v${TOUCH_SBX_VERSAO#v}/touch-sbx.tar.gz"
  else
    url="$base/latest/download/touch-sbx.tar.gz"
  fi

  mkdir -p "$(dirname "$destino")" "$(dirname "$comando")"
  # Ao lado do destino, para a troca ser um simples mv.
  tmp=$(mktemp -d "${destino}.XXXXXX")
  trap 'rm -rf "${tmp:?}"' EXIT
  curl -fsSL "$url" -o "$tmp/touch-sbx.tar.gz" || erro "não consegui baixar $url"
  mkdir "$tmp/novo"
  tar -xzf "$tmp/touch-sbx.tar.gz" -C "$tmp/novo"
  [ -f "$tmp/novo/VERSAO" ] && [ -x "$tmp/novo/scripts/touch-sbx.sh" ] || erro "pacote inválido: $url"
  versao=$(cat "$tmp/novo/VERSAO")

  if [ -e "$destino" ]; then mv "$destino" "$tmp/antigo"; fi
  mv "$tmp/novo" "$destino"
  printf '#!/usr/bin/env bash\nexec "$HOME/.local/share/touch-sbx/scripts/touch-sbx.sh" "$@"\n' > "$comando"
  chmod +x "$comando"
  rm -rf "${tmp:?}"
  trap - EXIT
  echo "✓ touch-sbx $versao instalado"

  case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) echo "aviso: inclua ~/.local/bin no PATH para usar o comando touch-sbx" >&2 ;;
  esac

  # Com "curl | bash", a entrada padrão é o próprio script: as perguntas leem do terminal.
  if { : </dev/tty; } 2>/dev/null; then
    echo
    exec "$comando" --novo </dev/tty
  fi
  echo "Para criar um sandbox, rode num terminal: touch-sbx --novo"
}

# No fim, para um download cortado no meio não executar nada.
instala
