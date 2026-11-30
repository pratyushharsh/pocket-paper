<p align="center">
  <img src="assets/images/app_icon.png" width="96" alt="Pocket Paper icon">
</p>

<h1 align="center">Pocket Paper</h1>

<p align="center">
  A receipt printer that lives on your phone.<br>
  Point your POS at it and see every receipt on screen, with no hardware and no wasted paper.
</p>

<p align="center">
  <a href="https://github.com/pratyushharsh/pocket-paper/actions/workflows/ci.yml"><img src="https://github.com/pratyushharsh/pocket-paper/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue.svg" alt="MIT license"></a>
  <img src="https://img.shields.io/badge/Flutter-Android%20%7C%20iOS%20%7C%20macOS%20%7C%20Windows%20%7C%20Linux-02569B" alt="Platforms">
</p>

<p align="center">
  <img src="docs/screenshots/receipt-top.png" width="300" alt="A receipt rendered in Pocket Paper">
  <img src="docs/screenshots/receipt-bottom.png" width="300" alt="Barcode, QR code and paper cut rendered in Pocket Paper">
</p>

## What it is

Pocket Paper is a virtual ESC/POS network printer.
It listens on your local network the same way a real thermal receipt printer does, decodes the bytes your POS sends, and draws the receipt on a paper roll on screen.

Use it to:

- build and debug receipt templates without a printer on your desk
- demo a POS on a phone or laptop
- test printing in CI or on a device farm
- inspect exactly which bytes a POS sends, with the built-in hex view

## Features

- **Raw TCP printing on port 9100**, the standard port for network receipt printers.
- **Several printers at once**, each with its own name, port and colour.
  Wide screens show them side by side, phones show one per tab.
- **Automatic discovery** over Bonjour / mDNS (`_pdl-datastream._tcp`), so POS apps that scan the network can find it.
- **Epson discovery (ENPC over UDP)**, so Epson SDKs and JavaPOS drivers that search for TM printers can find it.
- **Optional SNMP responder** for tools that probe the Printer MIB.
- **Status replies** for `DLE EOT`, `GS r`, `GS a` and `GS I`, so drivers that wait for "printer online" do not hang.
- **Hex view** of every byte received, colour coded by command type.
- **Offline and private.**
  The app never contacts the internet, has no analytics and no account.

### ESC/POS support

| Area | Commands |
|---|---|
| Text | bold, underline, alignment, font A/B, width and height scaling (`GS !`, `ESC !`), reverse, upside down, 90 degree rotation, character spacing, two colour (`ESC r`) |
| Layout | line feeds, dot feeds, line spacing, tab stops, absolute and relative position |
| Code pages | PC437, PC850, PC852, PC858, PC860, PC866, WPC1252, UTF-8 |
| Images | raster (`GS v 0`), column bit image (`ESC *`), downloaded and NV graphics (`GS ( L`, `GS 8 L`, `FS p`, `FS q`) |
| 1D barcodes | UPC-A, UPC-E, EAN13, EAN8, CODE39, ITF, CODABAR, CODE93, CODE128, with HRI text |
| 2D symbols | QR code, PDF417, DataMatrix |
| Paper | full and partial cut, feed and cut |
| Other | user defined characters (`ESC &`), cash drawer pulse (accepted and ignored) |

Rendering is an approximation of an 80 mm printer, not a dot-exact simulation.
PDF417 and DataMatrix are drawn as labelled placeholders.

### Not working yet

- The **Laser / A4 printer** type is experimental.
  It advertises an IPP service, but the IPP server in `lib/server/ipp_server.dart` is not wired in, so AirPrint jobs are not accepted yet.
- **Web** is not supported, because browsers cannot open listening sockets.

## Try it in one minute

1. Run the app (see [Build from source](#build-from-source)).
   It starts a printer on port `9100` and shows its address, for example `192.168.1.20:9100`.
2. From any computer on the same Wi-Fi, send the demo receipt:

   ```bash
   python3 tools/send_demo_receipt.py 192.168.1.20 9100
   ```

3. Or point your POS at that IP address and port as a "network / LAN / Ethernet" ESC/POS printer.

The `tools/` folder has more samples:

| Script | Sends |
|---|---|
| `send_demo_receipt.py` | a realistic cafe receipt with barcode and QR code |
| `send_two_receipts.py` | two receipts separated by a cut |
| `send_image.py` | raster images |
| `send_all_commands.py` | a tour of every supported command |

All of them take `[host] [port]` and use only the Python standard library.

## Build from source

You need [Flutter](https://docs.flutter.dev/get-started/install) 3.47 (the version CI is pinned to; Dart 3.11 or newer).

```bash
git clone https://github.com/pratyushharsh/pocket-paper.git
cd pocket-paper
flutter pub get
flutter run            # pick a device, or add -d macos / -d windows / -d linux
```

Checks that CI runs:

```bash
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
```

## Network notes

- The phone and the POS must be on the same network, and the network must allow devices to talk to each other.
  Guest Wi-Fi with "client isolation" will block it.
- iOS asks for **Local Network** permission on first launch.
  Without it the app cannot receive print jobs.
- Phones suspend apps in the background.
  Keep Pocket Paper in the foreground while printing.
- Port 9100 is unauthenticated, exactly like a real receipt printer.
  Anyone on the same network can send a job, so use it on networks you trust.

## How it works

```
POS  --TCP 9100-->  PrintServer  -->  EscPosDecoder  -->  PrintElement list  -->  PaperRollView
                       |
                       +-- BonjourAdvertiser (mDNS)
                       +-- EpsonUdpResponder (ENPC)
                       +-- SnmpResponder
```

| Path | Role |
|---|---|
| `lib/server/` | TCP server and the discovery responders |
| `lib/decoder/` | ESC/POS byte stream to `PrintElement` objects, code pages |
| `lib/models/` | `PrintElement` types and printer configuration |
| `lib/controller/` | printer lifecycle, persistence, per-printer job state |
| `lib/ui/` | paper roll, element widgets, hex view, printer dialogs |

A new protocol (Star, ZPL, PCL) plugs in by implementing `PrintDecoder` in `lib/decoder/print_decoder.dart`.

## Contributing

Bug reports and pull requests are welcome.
See [CONTRIBUTING.md](CONTRIBUTING.md).
The most useful bug report is a hex dump of the bytes that rendered wrongly, which you can copy from the hex view.

## Privacy

Pocket Paper collects nothing and sends nothing.
See [PRIVACY.md](PRIVACY.md).

## License and trademarks

[MIT](LICENSE).
The bundled Inter and Roboto Mono fonts are under the SIL Open Font License 1.1 (see `assets/fonts/`).

Pocket Paper is an independent project.
ESC/POS and EPSON are trademarks of Seiko Epson Corporation.
Printer model names appear only so that drivers which look for those models can connect.
This project is not affiliated with, or endorsed by, any printer manufacturer.
