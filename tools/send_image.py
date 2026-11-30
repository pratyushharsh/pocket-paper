#!/usr/bin/env python3
"""Sends a test ESC/POS receipt with raster images to the virtual printer."""
import socket
import sys
import struct

data = bytearray()

# ESC @ - Initialize
data += b'\x1b\x40'

# Center align
data += b'\x1b\x61\x01'

# Bold title
data += b'\x1b\x45\x01'
data += b'IMAGE TEST\n'
data += b'\x1b\x45\x00'
data += b'================================\n\n'

# --- Smiley face raster image (48x48) ---
width_bytes = 6  # 48 pixels / 8
height = 48

rows = []
for y in range(height):
    row = [0] * width_bytes
    for x in range(48):
        bx = x // 8
        bit = 7 - (x % 8)
        dx = x - 24
        dy = y - 24
        dist = (dx*dx + dy*dy) ** 0.5

        # Outer circle
        if 19 <= dist <= 22:
            row[bx] |= (1 << bit)
        # Left eye
        if 8 <= x <= 12 and 14 <= y <= 20:
            row[bx] |= (1 << bit)
        # Right eye
        if 36 <= x <= 40 and 14 <= y <= 20:
            row[bx] |= (1 << bit)
        # Smile arc
        if 30 <= y <= 36:
            smile_dx = x - 24
            smile_dy = y - 28
            smile_dist = (smile_dx*smile_dx + smile_dy*smile_dy) ** 0.5
            if 12 <= smile_dist <= 14 and y >= 28:
                row[bx] |= (1 << bit)

    rows.append(bytes(row))

image_data = b''.join(rows)

# GS v 0 m xL xH yL yH [data]
data += b'\x1d\x76\x30\x00'
data += struct.pack('<HH', width_bytes, height)
data += image_data

data += b'\n'
data += b'Smiley face rendered!\n\n'

# --- Checkerboard raster image (32x32) ---
data += b'Checkerboard:\n'
cb_w = 4  # 32 pixels
cb_h = 32
cb_data = bytearray()
for y in range(cb_h):
    for bx in range(cb_w):
        if (y // 4) % 2 == 0:
            cb_data.append(0xF0 if (bx % 2 == 0) else 0x0F)
        else:
            cb_data.append(0x0F if (bx % 2 == 0) else 0xF0)

data += b'\x1d\x76\x30\x00'
data += struct.pack('<HH', cb_w, cb_h)
data += bytes(cb_data)

data += b'\n\n'

# Paper cut
data += b'\x1d\x56\x00'

# Send via TCP
sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
host = sys.argv[1] if len(sys.argv) > 1 else '127.0.0.1'
port = int(sys.argv[2]) if len(sys.argv) > 2 else 9100
sock.connect((host, port))
sock.sendall(data)
sock.close()
print(f'Sent {len(data)} bytes with 2 raster images')
