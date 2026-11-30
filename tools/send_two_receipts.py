#!/usr/bin/env python3
"""Sends two separate receipts to show the cut separation effect."""
import socket
import sys

data = bytearray()

# ─── Receipt 1 ─────────────────────────────
data += b'\x1b\x40'  # Init
data += b'\x1b\x61\x01'  # Center
data += b'\x1b\x45\x01'  # Bold
data += b'RECEIPT #001\n'
data += b'\x1b\x45\x00'  # Bold off
data += b'================================\n'
data += b'\x1b\x61\x00'  # Left
data += b'Espresso                  3.50\n'
data += b'Croissant                 2.75\n'
data += b'--------------------------------\n'
data += b'\x1b\x45\x01'
data += b'TOTAL                     6.25\n'
data += b'\x1b\x45\x00\n'
data += b'\x1b\x61\x01'
data += b'Thank you!\n\n'
data += b'\x1d\x56\x00'  # Full cut

# ─── Receipt 2 ─────────────────────────────
data += b'\x1b\x40'
data += b'\x1b\x61\x01'
data += b'\x1b\x45\x01'
data += b'RECEIPT #002\n'
data += b'\x1b\x45\x00'
data += b'================================\n'
data += b'\x1b\x61\x00'
data += b'Latte                     4.50\n'
data += b'Muffin                    3.25\n'
data += b'Cookie                    2.00\n'
data += b'--------------------------------\n'
data += b'\x1b\x45\x01'
data += b'TOTAL                     9.75\n'
data += b'\x1b\x45\x00\n'
data += b'\x1b\x61\x01'
data += b'Have a great day!\n\n'
data += b'\x1d\x56\x00'  # Full cut

sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
host = sys.argv[1] if len(sys.argv) > 1 else '127.0.0.1'
port = int(sys.argv[2]) if len(sys.argv) > 2 else 9100
sock.connect((host, port))
sock.sendall(data)
sock.close()
print(f'Sent 2 receipts ({len(data)} bytes)')
