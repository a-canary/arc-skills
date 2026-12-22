#!/usr/bin/env python3
"""Give a network-less sandbox exactly one TCP endpoint: the local LLM proxy.

host:     llm-bridge.py host <socket> <port>              unix socket -> 127.0.0.1:port
sandbox:  llm-bridge.py guest <socket> <port> <cmd...>    127.0.0.1:port -> unix socket, runs cmd
"""
import os, socket, subprocess, sys, threading


def pipe(a, b):
    try:
        while data := a.recv(65536):
            b.sendall(data)
        b.shutdown(socket.SHUT_WR)
    except OSError:
        pass


def serve(listener, family, address):
    while True:
        client, _ = listener.accept()
        upstream = socket.socket(family)
        try:
            upstream.connect(address)
        except OSError:
            client.close()
            continue
        for pair in ((client, upstream), (upstream, client)):
            threading.Thread(target=pipe, args=pair, daemon=True).start()


mode, path, port = sys.argv[1], sys.argv[2], int(sys.argv[3])
if mode == "host":
    listener = socket.socket(socket.AF_UNIX)
    listener.bind(path)
    listener.listen()
    serve(listener, socket.AF_INET, ("127.0.0.1", port))
else:
    listener = socket.create_server(("127.0.0.1", port))
    threading.Thread(target=serve, args=(listener, socket.AF_UNIX, path), daemon=True).start()
    os.environ.pop("SSH_AUTH_SOCK", None)
    sys.exit(subprocess.call(sys.argv[4:]))
