"""Filtro entre o gateway do sbx e o MCP do Jira: limita os arquivos do host.

Uso: _filtro-arquivos.py PASTA_DE_ENVIO COMANDO [ARGS...]

O servidor roda fora do sandbox, e algumas tools recebem um caminho. Sem o
filtro, o agente alcançaria qualquer arquivo desta máquina:

- "dest_dir" (download_attachment), onde gravar: é descartado. O servidor usa
  então a pasta temporária, que o jira.sh fixa.
- "source_path" (upload_attachment e set_custom_field), o que ler: só vale um
  arquivo que esteja direto na PASTA_DE_ENVIO. O servidor recebe uma cópia, que
  o agente não altera. Assim ele não troca o arquivo por um link para outro
  lugar depois da conferência. Outro caminho é recusado, com a explicação.

Cada mensagem é lida e escrita de novo, para o servidor receber exatamente o que
foi conferido aqui. O que não for JSON válido é descartado.
"""
import json
import os
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import threading

envio = sys.argv[1]
saida = threading.Lock()


class Recusado(Exception):
    pass


def copia(caminho):
    pasta, nome = os.path.split(caminho.strip()) if isinstance(caminho, str) else ("", "")
    if pasta != envio or nome in ("", ".", ".."):
        raise Recusado(
            f"'source_path' recusado: este servidor roda fora do sandbox e só lê "
            f"arquivos que estejam direto em {envio}. Copie o arquivo para essa "
            f"pasta e repita a chamada com o novo caminho."
        )
    try:
        # O_NOFOLLOW recusa links; O_NONBLOCK não trava num FIFO.
        fd = os.open(caminho.strip(), os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
        with open(fd, "rb") as origem:
            if not stat.S_ISREG(os.fstat(fd).st_mode):
                raise Recusado(f"'source_path' recusado: {caminho} não é um arquivo comum.")
            destino = os.path.join(tempfile.mkdtemp(prefix="envio-"), nome)
            with open(destino, "wb") as arquivo:
                shutil.copyfileobj(origem, arquivo)
            return destino
    except (OSError, ValueError) as e:
        raise Recusado(f"Não foi possível ler {caminho}: {e}. Links não são aceitos.") from e


def limpa(msg):
    if isinstance(msg, dict) and isinstance(msg.get("params"), dict):
        args = msg["params"].get("arguments")
        if isinstance(args, dict):
            args.pop("dest_dir", None)
            if args.get("source_path"):
                args["source_path"] = copia(args["source_path"])
    return msg


def responde(linha):
    with saida:
        sys.stdout.buffer.write(linha)
        sys.stdout.buffer.flush()


def recusa(msg, motivo):
    if "id" in msg:
        resultado = {"content": [{"type": "text", "text": motivo}], "isError": True}
        resposta = {"jsonrpc": "2.0", "id": msg["id"], "result": resultado}
        responde(json.dumps(resposta).encode() + b"\n")


servidor = subprocess.Popen(sys.argv[2:], stdin=subprocess.PIPE, stdout=subprocess.PIPE)


def repassa():
    try:
        for linha in servidor.stdout:
            responde(linha)
    except BrokenPipeError:
        servidor.terminate()
    codigo = servidor.wait()
    os._exit(codigo if codigo >= 0 else 128 - codigo)


for s in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
    signal.signal(s, lambda n, _: servidor.send_signal(n))
fim = threading.Thread(target=repassa)
fim.start()

try:
    for linha in sys.stdin.buffer:
        if not linha.strip():
            continue
        try:
            msg = json.loads(linha)
        except (ValueError, RecursionError):
            print("mensagem descartada: não é JSON válido", file=sys.stderr)
            continue
        # Um lote (lista) é tratado mensagem a mensagem.
        for m in msg if isinstance(msg, list) else [msg]:
            try:
                m = limpa(m)
            except Recusado as e:
                recusa(m, str(e))
                continue
            servidor.stdin.write(json.dumps(m).encode() + b"\n")
            servidor.stdin.flush()
    servidor.stdin.close()
except BrokenPipeError:
    pass
fim.join()
