#!/usr/bin/env python3
"""
Test script for ESC/POS feature parity — Phases 1-5.

Sends raw ESC/POS bytes over TCP to exercise all newly implemented commands:
  Phase 1: Text formatting (reverse, upside-down, rotation, spacing, color),
           line spacing, tab stops
  Phase 2: Column bit-image (ESC *)
  Phase 3: PDF417 and DataMatrix 2D symbols
  Phase 5: Status queries (DLE EOT, GS r)

Usage:
  python3 send_all_commands.py [host] [port]
  PORT = int(sys.argv[2]) if len(sys.argv) > 2 else 9100


def send(sock, data):
    """Send bytes and pause to let the printer render."""
    sock.sendall(data)
    time.sleep(0.1)


def esc(cmd):
    return b'\x1b' + cmd


def gs(cmd):
    return b'\x1d' + cmd


def main():
    sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    sock.connect((HOST, PORT))
    print(f"Connected to {HOST}:{PORT}")

    # ═══════════════════════════════════════════════════════════════════
    # ESC @ — Initialize
    # ═══════════════════════════════════════════════════════════════════
    send(sock, esc(b'@'))

    # ═══════════════════════════════════════════════════════════════════
    # PHASE 1: Text Formatting
    # ═══════════════════════════════════════════════════════════════════

    # --- Header ---
    send(sock, esc(b'a\x01'))  # Center
    send(sock, gs(b'B\x01'))   # Reverse ON
    send(sock, esc(b'E\x01'))  # Bold ON
    send(sock, b' ESC/POS FEATURE TEST \n')
    send(sock, gs(b'B\x00'))   # Reverse OFF
    send(sock, esc(b'E\x00'))  # Bold OFF
    send(sock, esc(b'a\x00'))  # Left align
    send(sock, b'\n')

    # --- Reverse printing ---
    send(sock, b'Normal text\n')
    send(sock, gs(b'B\x01'))   # Reverse ON
    send(sock, b' REVERSE WHITE ON BLACK \n')
    send(sock, gs(b'B\x00'))   # Reverse OFF
    send(sock, b'\n')

    # --- Upside-down ---
    send(sock, esc(b'{\x01'))  # Upside-down ON
    send(sock, b'Upside-down text\n')
    send(sock, esc(b'{\x00'))  # Upside-down OFF
    send(sock, b'\n')

    # --- 90 degree rotation ---
    send(sock, esc(b'V\x01'))  # Rotate ON
    send(sock, b'Rotated 90\n')
    send(sock, esc(b'V\x00'))  # Rotate OFF
    send(sock, b'\n')

    # --- Character spacing ---
    send(sock, esc(b' \x00'))  # Default spacing
    send(sock, b'Normal spacing\n')
    send(sock, esc(b' \x08'))  # 8 dots extra spacing
    send(sock, b'Wide spacing\n')
    send(sock, esc(b' \x00'))  # Reset
    send(sock, b'\n')

    # --- Print color (red) ---
    send(sock, esc(b'r\x01'))  # Red
    send(sock, b'Red colored text\n')
    send(sock, esc(b'r\x00'))  # Back to black
    send(sock, b'\n')

    # ═══════════════════════════════════════════════════════════════════
    # Line spacing
    # ═══════════════════════════════════════════════════════════════════
    send(sock, b'--- Line Spacing ---\n')
    send(sock, esc(b'3\x10'))  # Set 16-dot line spacing (tight)
    send(sock, b'Tight line 1\n')
    send(sock, b'Tight line 2\n')
    send(sock, b'Tight line 3\n')
    send(sock, esc(b'3\x40'))  # Set 64-dot line spacing (wide)
    send(sock, b'Wide line 1\n')
    send(sock, b'Wide line 2\n')
    send(sock, esc(b'2'))      # Reset to default
    send(sock, b'Default spacing\n')
    send(sock, b'\n')

    # ═══════════════════════════════════════════════════════════════════
    # Tab stops
    # ═══════════════════════════════════════════════════════════════════
    send(sock, b'--- Tab Stops ---\n')
    send(sock, esc(b'D\x08\x10\x18\x00'))  # Set tabs at 8, 16, 24
    send(sock, b'Col1\tCol2\tCol3\tCol4\n')
    send(sock, b'A\tB\tC\tD\n')
    send(sock, esc(b'D\x00'))  # Clear tabs
    send(sock, b'\n')

    # ═══════════════════════════════════════════════════════════════════
    # ESC J — Feed N dots
    # ═══════════════════════════════════════════════════════════════════
    send(sock, b'Before dot feed\n')
    send(sock, esc(b'J\x30'))  # Feed 48 dots
    send(sock, b'After 48-dot feed\n')
    send(sock, b'\n')

    # ═══════════════════════════════════════════════════════════════════
    # PHASE 2: Column bit-image (ESC *)
    # ═══════════════════════════════════════════════════════════════════
    send(sock, b'--- Column Bit Image ---\n')

    # Create a simple 8-dot, 16-column checkerboard pattern
    # Mode 0: 8-dot single density, 1 byte per column
    num_cols = 16
    image_data = bytes([0xAA if i % 2 == 0 else 0x55 for i in range(num_cols)])
    send(sock, esc(b'*\x00' + bytes([num_cols & 0xFF, (num_cols >> 8) & 0xFF]) + image_data))
    send(sock, b'\n')

    # 24-dot mode (mode 33): 3 bytes per column, 8 columns
    num_cols_24 = 8
    # Simple gradient pattern
    col_data = []
    for c in range(num_cols_24):
        col_data.extend([0xFF, 0x00, 0xFF])  # Top 8 and bottom 8 dots ON, middle OFF
    send(sock, esc(b'*\x21' + bytes([num_cols_24 & 0xFF, (num_cols_24 >> 8) & 0xFF]) + bytes(col_data)))
    send(sock, b'\n\n')

    # ═══════════════════════════════════════════════════════════════════
    # PHASE 3: PDF417 (GS ( k with cn=48)
    # ═══════════════════════════════════════════════════════════════════
    send(sock, b'--- PDF417 ---\n')

    pdf417_data = b'Hello PDF417'

    # Set module width (fn=67)
    send(sock, gs(b'(k\x03\x00\x30\x43\x03'))  # cn=48, fn=67, moduleWidth=3

    # Set error correction (fn=69)
    send(sock, gs(b'(k\x03\x00\x30\x45\x02'))  # cn=48, fn=69, level=2

    # Store data (fn=80): pL pH cn fn m d1...dk
    data_len = len(pdf417_data) + 3  # cn + fn + m + data
    pL = data_len & 0xFF
    pH = (data_len >> 8) & 0xFF
    send(sock, gs(b'(k' + bytes([pL, pH]) + b'\x30\x50\x30' + pdf417_data))

    # Print (fn=81)
    send(sock, gs(b'(k\x03\x00\x30\x51\x30'))  # cn=48, fn=81
    send(sock, b'\n')

    # ═══════════════════════════════════════════════════════════════════
    # PHASE 3: DataMatrix (GS ( k with cn=54)
    # ═══════════════════════════════════════════════════════════════════
    send(sock, b'--- DataMatrix ---\n')

    dm_data = b'DataMatrix Test'

    # Set module size (fn=67)
    send(sock, gs(b'(k\x03\x00\x36\x43\x06'))  # cn=54, fn=67, moduleSize=6

    # Store data (fn=80)
    data_len = len(dm_data) + 3
    pL = data_len & 0xFF
    pH = (data_len >> 8) & 0xFF
    send(sock, gs(b'(k' + bytes([pL, pH]) + b'\x36\x50\x30' + dm_data))

    # Print (fn=81)
    send(sock, gs(b'(k\x03\x00\x36\x51\x30'))  # cn=54, fn=81
    send(sock, b'\n')

    # ═══════════════════════════════════════════════════════════════════
    # PHASE 5: Status queries (DLE EOT, GS r)
    # ═══════════════════════════════════════════════════════════════════
    send(sock, b'--- Status Query ---\n')

    # DLE EOT 1 — Printer status
    sock.sendall(b'\x10\x04\x01')
    time.sleep(0.2)
    try:
        response = sock.recv(16)
        print(f"DLE EOT 1 response: {response.hex()}")
    except socket.timeout:
        print("DLE EOT 1: no response (timeout)")

    # GS r 1 — Paper sensor status
    sock.sendall(b'\x1d\x72\x01')
    time.sleep(0.2)
    try:
        response = sock.recv(16)
        print(f"GS r 1 response: {response.hex()}")
    except socket.timeout:
        print("GS r 1: no response (timeout)")

    send(sock, b'Status queries sent!\n')

    # ═══════════════════════════════════════════════════════════════════
    # PHASE 6: Codepages & User-Defined Characters
    # ═══════════════════════════════════════════════════════════════════
    send(sock, b'\n--- Codepages ---\n')
    
    # Katakana (Page 1)
    send(sock, esc(b't\x01'))
    # Bytes 0xB1 - 0xB5 are Katakana ア-オ
    send(sock, b'Katakana: \xb1\xb2\xb3\xb4\xb5\n')
    
    # Cyrillic (Page 17 - CP866)
    send(sock, esc(b't\x11'))
    # Bytes 0x80 - 0x84 are Cyrillic АБВГД
    send(sock, b'Cyrillic: \x80\x81\x82\x83\x84\n')
    
    # Back to PC437
    send(sock, esc(b't\x00'))
    send(sock, b'\n--- User-Defined Chars ---\n')
    
    # Define a 12x24 'smiley' character at code 0x41 ('A')
    # y=3 (24 dots), c1=0x41, c2=0x41
    # For each col (12 cols): x=12, then 3 bytes of data per col
    # Simple smiley: dots at top/bottom and sides
    smiley_col = b'\x3C\x00\x00' # Top arc? No, vertical bytes.
    # Let's just do a solid block for testing visibility
    block_col = b'\xFF\xFF\xFF'
    smiley_data = b'\x41\x41\x0c' + (block_col * 12)
    send(sock, esc(b'&' + b'\x03' + smiley_data))
    
    # Enable user-defined chars
    send(sock, esc(b'%\x01'))
    send(sock, b'Custom A: AAAAA\n')
    
    # Disable user-defined chars
    send(sock, esc(b'%\x00'))
    send(sock, b'Normal A: AAAAA\n')

    # ═══════════════════════════════════════════════════════════════════
    # Footer + Cut
    # ═══════════════════════════════════════════════════════════════════
    send(sock, b'\n')
    send(sock, esc(b'a\x01'))  # Center
    send(sock, b'=== TEST COMPLETE ===\n')
    send(sock, esc(b'a\x00'))  # Left
    send(sock, b'\n\n\n')
    send(sock, gs(b'V\x42\x03'))  # Partial cut with feed

    time.sleep(0.5)
    sock.close()
    print("Test complete!")


if __name__ == '__main__':
    main()
