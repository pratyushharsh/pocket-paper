# Image Strip Gap — Debug Reference

## Problem Statement

The Virtual Network Printer renders images from ESC/POS print jobs with **visible gaps between horizontal strips**. A literal `.` (period/dot) character appears between each image strip.

## Observed Behavior (confirmed via debug logging)

When the POS app sends a full-page image, the decoder produces this element stream:

```
TextElement(".")       ← stray dot
ImageElement(568x100)  ← strip 1
TextElement(".")       ← stray dot  
ImageElement(568x100)  ← strip 2
TextElement(".")       ← stray dot
ImageElement(568x100)  ← strip 3
...
ImageElement(568x40)   ← last strip (shorter)
FeedElement(1)
FeedElement(1)
FeedElement(1)
FeedElement(1)
CutElement
```

- Image width is always **568px** (71 bytes × 8 bits)
- Strips are **100 dots tall** each, except the last which may be shorter
- The `.` is **ASCII 0x2E**

## Root Cause Hypothesis

The ESC/POS `GS v 0` raster image command format is:

```
0x1D 0x76 0x30 m xL xH yL yH [image data]
  GS   v   '0' mode
```

The **standard** sub-command byte is `0x30` (ASCII `'0'`).

Our decoder checks: `if (_buffer[pos + 2] != 0x30) return pos + 2;`

**Hypothesis:** The POS SDK is sending `0x2E` (ASCII `.`) as the sub-command byte instead of `0x30`. When the decoder sees `GS v 0x2E`, it doesn't recognize the raster image and bails out, consuming only `GS v` (2 bytes). The `0x2E` byte is left in the stream and gets decoded as printable text `.`.

Meanwhile, the NEXT bytes happen to look like a valid `GS v 0x30` raster image, which gets decoded correctly. This explains why images ARE rendering — just with a stray `.` before each one.

## Current Fix State

In `esc_pos_decoder.dart` → `_processRasterImage()`:

**Before (broken):**
```dart
if (_buffer[pos + 2] != kGsRasterImageSub) {
  return pos + 2; // Bails out, leaving 0x2E in stream
}
```

**After (current):**
```dart
final subCmd = _buffer[pos + 2];
final isValidRasterSub = (subCmd <= 0x03) ||
    (subCmd >= 0x2E && subCmd <= 0x33); // Accept 0x2E-0x33

if (!isValidRasterSub) return pos + 2;

// Dynamic header offset based on sub-command format
final int headerStart;
if (subCmd <= 0x03) {
  headerStart = pos + 3; // sub-byte IS the mode
} else {
  headerStart = pos + 4; // sub-byte is '0' variant, mode follows
}
```

> [!CAUTION]
> The current fix is a **guess**. The header parsing offset logic (whether `0x2E`
> means mode is at `pos+3` or `pos+4`) is unverified. If it's wrong, the image
> dimensions will be read from the wrong bytes, and the parser will consume the
> wrong number of bytes, corrupting everything downstream.

## What To Verify In POS Repo

When the user shares the POS repository, look for:

1. **The print image function** — search for `GS`, `0x1D`, `raster`, `bitImage`, `printImage`, or `escpos`.
2. **The exact byte sequence** emitted before image data:
   - Is it `[0x1D, 0x76, 0x30, m, xL, xH, yL, yH]` (standard)?
   - Is it `[0x1D, 0x76, 0x2E, m, xL, xH, yL, yH]` (non-standard variant)?
   - Is it `[0x1D, 0x76, 0x00, xL, xH, yL, yH]` (raw mode, no '0' sub-byte)?
3. **The mode byte value** — `0` = normal, `1` = double-width, `2` = double-height, `3` = both
4. **Any ESC/POS library being used** — if it's a named library (e.g., `esc_pos_utils`, `flutter_esc_pos_utils`, `escpos-js`, `jescpos`), look up that library's format.

## Key Files

| File | Purpose |
|------|---------|
| `lib/decoder/esc_pos_decoder.dart` | Main decoder; `_processRasterImage()` at line ~424 |
| `lib/decoder/esc_pos_commands.dart` | Protocol constants (`kGsRasterImage = 0x76`, `kGsRasterImageSub = 0x30`) |
| `lib/controller/print_job_controller.dart` | `addElements()` — merges images across TCP packet boundaries |

## Merge Logic (in case strips still aren't stitching)

Even after fixing the byte parsing, there are two merge layers:

1. **Decoder-level** (`_mergeConsecutiveImages`): Stitches consecutive `ImageElement`s (and absorbs `FeedElement`s between them) within a single `decode()` call.
2. **Controller-level** (`addElements`): Merges the last `ImageElement` in `_elements` with the first `ImageElement` of the incoming batch, handling image strips that span TCP packet boundaries.

If strips still have gaps after fixing the byte parsing, check whether `TextElement(".")` elements are still appearing between images in the debug log.

## Debug Logging

Two logs are currently active (can be removed once fixed):

```dart
// In print_job_controller.dart → addElements():
debugPrint('📋 Element: ...');  // Logs every incoming element type

// In esc_pos_decoder.dart → _processRasterImage():
// (removed in latest edit — was for hex dump after image data)
```

## Next Steps

1. Get exact byte format from POS repo → fix `_processRasterImage` header parsing
2. Verify `TextElement(".")` is gone from debug log after the fix
3. Remove debug `📋 Element` logging from `print_job_controller.dart`
4. Remove `package:flutter/foundation.dart` import from decoder if no longer needed
