#!/usr/bin/python3
"""A stand-in greetd for `drift test greeter`: greetd's IPC on a Unix socket (a native-endian
u32 length, then JSON), with PAM played as: "anna" logs in with "right", "ben" with "right" and then
the code "4711"; anything else is an auth_error. A start_session is answered and logged with its
command and environment to the log file; nothing is started. Usage: fake_greetd.py <socket> <log>"""
import json
import os
import socket
import struct
import sys

PASSWORDS = {"anna": "right", "ben": "right"}
SECOND = {"ben": ("Code from the app:", "4711")}


def send(conn, obj):
    data = json.dumps(obj).encode()
    conn.sendall(struct.pack("=I", len(data)) + data)


def recv(conn):
    head = b""
    while len(head) < 4:
        part = conn.recv(4 - len(head))
        if not part:
            return None
        head += part
    (n,) = struct.unpack("=I", head)
    body = b""
    while len(body) < n:
        part = conn.recv(n - len(body))
        if not part:
            return None
        body += part
    return json.loads(body)


def serve(conn, log):
    user, step = None, 0
    while True:
        msg = recv(conn)
        if msg is None:
            return
        kind = msg.get("type")
        log.write(json.dumps({k: ("<secret>" if k == "response" else v) for k, v in msg.items()}) + "\n")
        log.flush()
        if kind == "create_session":
            user, step = msg["username"], 0
            send(conn, {"type": "auth_message", "auth_message_type": "secret", "auth_message": "Password:"})
        elif kind == "post_auth_message_response":
            answer = msg.get("response")
            if step == 0:
                if PASSWORDS.get(user) != answer:
                    send(conn, {"type": "error", "error_type": "auth_error", "description": "pam_authenticate: AUTH_ERR"})
                    user = None
                elif user in SECOND:
                    step = 1
                    send(conn, {"type": "auth_message", "auth_message_type": "visible", "auth_message": SECOND[user][0]})
                else:
                    send(conn, {"type": "success"})
            else:
                if SECOND[user][1] != answer:
                    send(conn, {"type": "error", "error_type": "auth_error", "description": "pam_authenticate: AUTH_ERR"})
                    user = None
                else:
                    send(conn, {"type": "success"})
        elif kind == "cancel_session":
            user = None
            send(conn, {"type": "success"})
        elif kind == "start_session":
            send(conn, {"type": "success"})
        else:
            send(conn, {"type": "error", "error_type": "error", "description": f"unknown request {kind}"})


def main():
    path, logfile = sys.argv[1], sys.argv[2]
    if os.path.exists(path):
        os.unlink(path)
    srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    srv.bind(path)
    srv.listen(4)
    with open(logfile, "a") as log:
        while True:
            conn, _ = srv.accept()
            with conn:
                serve(conn, log)


if __name__ == "__main__":
    main()
