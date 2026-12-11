#!/usr/bin/env python3
"""Uso: console.py PORTA [comando...] — envia linhas ao console serial (telnet) e mostra a saída."""
import socket, sys, time
port = int(sys.argv[1]); lines = sys.argv[2:] or [""]
s = socket.create_connection(("127.0.0.1", port)); s.settimeout(0.5)
def drain(t):
    out = b""; end = time.time() + t
    while time.time() < end:
        try:
            d = s.recv(65536)
            if not d: break
            out += d
        except socket.timeout: pass
    return bytes(b for b in out if b < 0xf0 or b > 0xff).decode("utf-8", "replace")
drain(1)
for l in lines:
    wait = 4
    if l.startswith("@wait="): wait = float(l.split("=")[1]); continue
    s.sendall(l.encode() + b"\r"); print(drain(wait).replace("\r", ""), end="")
