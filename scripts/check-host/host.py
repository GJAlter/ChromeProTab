#!/usr/bin/python3 -I
import json
import struct
import sys

MAX_SIZE = 65536


def read():
    head = sys.stdin.buffer.read(4)
    if len(head) < 4:
        return None
    size = struct.unpack('<I', head)[0]
    if size > MAX_SIZE:
        return None
    return json.loads(sys.stdin.buffer.read(size))


def write(message):
    data = json.dumps(message).encode()
    sys.stdout.buffer.write(struct.pack('<I', len(data)) + data)
    sys.stdout.buffer.flush()


origin = sys.argv[1] if len(sys.argv) > 1 else ''
while (message := read()) is not None:
    is_ping = isinstance(message, dict) and message.get('type') == 'ping'
    write({'type': 'pong', 'origin': origin} if is_ping else {'type': 'error'})
