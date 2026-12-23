"""Filtro entre o gateway do sbx e um servidor MCP: descarta "dest_dir".

Uso: _sem-dest-dir.py COMANDO [ARGS...]

O download_attachment do Jira aceita a pasta onde gravar. Como o servidor roda
fora do sandbox, o agente poderia gravar em qualquer pasta desta máquina. Sem
"dest_dir", o servidor usa a pasta temporária, que o jira.sh fixa.

Cada mensagem é lida e escrita de novo, para o servidor receber exatamente o que
foi conferido aqui. O que não for JSON válido é descartado. As respostas do
servidor passam direto.
"""
import json
import os
import signal
import subprocess
import sys
import threading


def limpa(msg):
    if isinstance(msg, list):
        return [limpa(m) for m in msg]
    if isinstance(msg, dict) and isinstance(msg.get("params"), dict):
        args = msg["params"].get("arguments")
        if isinstance(args, dict):
            args.pop("dest_dir", None)
    return msg


servidor = subprocess.Popen(sys.argv[1:], stdin=subprocess.PIPE)


def espera():
    codigo = servidor.wait()
    os._exit(codigo if codigo >= 0 else 128 - codigo)


for s in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
    signal.signal(s, lambda n, _: servidor.send_signal(n))
fim = threading.Thread(target=espera)
fim.start()

try:
    for linha in sys.stdin.buffer:
        if not linha.strip():
            continue
        try:
            msg = limpa(json.loads(linha))
        except (ValueError, RecursionError):
            print("mensagem descartada: não é JSON válido", file=sys.stderr)
            continue
        servidor.stdin.write(json.dumps(msg).encode() + b"\n")
        servidor.stdin.flush()
    servidor.stdin.close()
except BrokenPipeError:
    pass
fim.join()
