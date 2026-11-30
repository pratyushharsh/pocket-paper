#!/usr/bin/env python3
"""Sends a realistic cafe receipt (text styles, barcode, QR code, cut).

Usage:
  python3 tools/send_demo_receipt.py [host] [port]
"""
import socket
import sys

ESC = b'\x1b'
GS = b'\x1d'

host = sys.argv[1] if len(sys.argv) > 1 else '127.0.0.1'
port = int(sys.argv[2]) if len(sys.argv) > 2 else 9100


def line(left, right='', width=32):
    return (left + right.rjust(width - len(left)) + '\n').encode('ascii')


def qr(payload):
    body = payload.encode('ascii')
    size = len(body) + 3
    out = GS + b'(k\x04\x00\x31\x41\x32\x00'            # model 2
    out += GS + b'(k\x03\x00\x31\x43\x05'                # module size 5
    out += GS + b'(k\x03\x00\x31\x45\x31'                # error correction M
    out += GS + b'(k' + bytes([size & 0xFF, size >> 8]) + b'\x31\x50\x30' + body
    out += GS + b'(k\x03\x00\x31\x51\x30'                # print
    return out


data = bytearray()
data += ESC + b'@'
data += ESC + b'a\x01'                    # centre
data += GS + b'!\x11' + b'CAFE AURORA\n'  # double width + height
data += GS + b'!\x00'
data += b'12 Harbour Lane\n'
data += b'Tel 555 0142\n\n'
data += ESC + b'a\x00'                    # left
data += line('Order #1042', '30 Nov 10:24')
data += b'--------------------------------\n'
data += line('2 x Flat White', '9.00')
data += line('1 x Almond Croissant', '4.25')
data += line('1 x Avocado Toast', '8.50')
data += line('1 x Fresh Orange Juice', '5.00')
data += b'--------------------------------\n'
data += line('Subtotal', '26.75')
data += line('Tax 8%', '2.14')
data += ESC + b'E\x01'
data += GS + b'!\x01' + line('TOTAL', '28.89')
data += GS + b'!\x00'
data += ESC + b'E\x00'
data += line('Card ending 4821', '28.89')
data += b'\n'
data += ESC + b'a\x01'
data += GS + b'h\x50' + GS + b'w\x02' + GS + b'H\x02'   # height, width, HRI below
data += GS + b'k\x49\x0a' + b'{B00001042'               # CODE128
data += b'\n'
data += qr('https://example.com/r/1042')
data += b'\nScan for your digital receipt\n'
data += ESC + b'E\x01' + b'Thank you!\n' + ESC + b'E\x00'
data += b'\n\n'
data += GS + b'V\x00'

with socket.create_connection((host, port)) as sock:
    sock.sendall(data)
print(f'Sent demo receipt ({len(data)} bytes) to {host}:{port}')
