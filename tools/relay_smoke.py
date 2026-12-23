#!/usr/bin/env python3
"""Asks a relay for room codes, as a hosting game does (#1428).

    python3 tools/relay_smoke.py wss://pickfight-relay.fly.dev --rooms 10 --max-seconds 3

Opens a WebSocket, sends {"t":"host"} and requires a room code back, --rooms times
in a row, each within --max-seconds. Exits 1 if any is missing or late. --wait
allows that many seconds first for a relay that is still starting. Each room is
closed cleanly, so the relay drops it at once. Standard library only.
"""
import argparse
import base64
import json
import os
import socket
import ssl
import struct
import sys
import time
from urllib.parse import urlsplit


class Socket:
    """The few parts of a WebSocket client this needs, with one overall deadline."""

    def __init__(self, url, deadline):
        self.deadline = deadline
        parts = urlsplit(url)
        if parts.scheme not in ("ws", "wss") or not parts.hostname:
            raise ValueError("not a ws:// or wss:// address: %s" % url)
        tls = parts.scheme == "wss"
        port = parts.port or (443 if tls else 80)
        self.sock = socket.create_connection((parts.hostname, port), timeout=self._left())
        if tls:
            self.sock = ssl.create_default_context().wrap_socket(self.sock, server_hostname=parts.hostname)
        key = base64.b64encode(os.urandom(16)).decode()
        self._sendall((
            "GET / HTTP/1.1\r\nHost: %s\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
            "Sec-WebSocket-Key: %s\r\nSec-WebSocket-Version: 13\r\n\r\n" % (parts.netloc, key)).encode())
        head = b""
        while not head.endswith(b"\r\n\r\n"):
            head += self._read(1)
        status = head.split(b"\r\n")[0].decode("latin-1")
        if " 101 " not in status + " ":
            raise ConnectionError("no WebSocket upgrade: %s" % status)

    def _left(self):
        left = self.deadline - time.monotonic()
        if left <= 0:
            raise TimeoutError("too slow")
        return left

    def _sendall(self, data):
        self.sock.settimeout(self._left())
        self.sock.sendall(data)

    def _read(self, count):
        data = b""
        while len(data) < count:
            self.sock.settimeout(self._left())
            part = self.sock.recv(count - len(data))
            if not part:
                raise ConnectionError("the relay closed the connection")
            data += part
        return data

    def send(self, opcode, payload):
        assert len(payload) < 126
        mask = os.urandom(4)
        self._sendall(bytes([0x80 | opcode, 0x80 | len(payload)]) + mask
                      + bytes(b ^ mask[i % 4] for i, b in enumerate(payload)))

    def next_text(self):
        while True:
            first, second = self._read(2)
            size = second & 0x7F
            if size == 126:
                size = struct.unpack(">H", self._read(2))[0]
            elif size == 127:
                size = struct.unpack(">Q", self._read(8))[0]
            payload = self._read(size)
            opcode = first & 0x0F
            if opcode == 9:  # ping
                self.send(10, payload)
            elif opcode == 8:
                raise ConnectionError("the relay closed the connection")
            elif opcode == 1:
                return payload.decode("utf-8")

    def close(self):
        """Hangs up with code 1000, on which the relay drops the room at once."""
        try:
            self.send(8, struct.pack(">H", 1000))
        except OSError:
            pass
        self.sock.close()


def ask_for_room(url, max_seconds):
    """Returns how long one room code took, in seconds, or raises."""
    start = time.monotonic()
    ws = Socket(url, start + max_seconds)
    try:
        ws.send(1, json.dumps({"t": "host"}).encode())
        reply = json.loads(ws.next_text())
        if reply.get("t") != "room" or not reply.get("code"):
            raise ConnectionError("no room code in the answer")
        return time.monotonic() - start
    finally:
        ws.close()


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("url")
    parser.add_argument("--rooms", type=int, default=10)
    parser.add_argument("--max-seconds", type=float, default=3.0)
    parser.add_argument("--wait", type=float, default=0.0)
    args = parser.parse_args()

    ready_by = time.monotonic() + args.wait
    while time.monotonic() < ready_by:
        try:
            ask_for_room(args.url, args.max_seconds)
            break
        except (OSError, ValueError) as error:
            print("not ready yet: %s" % error, flush=True)
            time.sleep(2)

    failed = 0
    for number in range(1, args.rooms + 1):
        try:
            print("room %d: %.2f s" % (number, ask_for_room(args.url, args.max_seconds)), flush=True)
        except (OSError, ValueError) as error:
            failed += 1
            print("room %d: FAILED: %s" % (number, error), flush=True)
    print("%d of %d room codes within %g s" % (args.rooms - failed, args.rooms, args.max_seconds))
    return 1 if failed or args.rooms < 1 else 0


if __name__ == "__main__":
    sys.exit(main())
