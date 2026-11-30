# Contributing to Pocket Paper

Thanks for helping.
This guide is short on purpose.

## Reporting a rendering bug

The fastest route to a fix is the bytes.

1. Send the job to Pocket Paper.
2. Tap **Hex** and copy the dump, or capture the job with `nc -l 9100 > job.bin` and attach the file.
3. Open an issue with the dump, what you expected, and a photo of a real printer's output if you have one.
4. Remove any customer data from the receipt first.

## Development setup

```bash
flutter pub get
flutter run -d macos        # or any connected device
python3 tools/send_demo_receipt.py <ip> 9100
```

## Before you open a pull request

```bash
dart format lib test
flutter analyze
flutter test
```

CI runs the same three checks and fails on any formatting difference, analyzer message or test failure.

## Guidelines

- Decoder changes need a test in `test/decoder/`.
  Tests feed raw bytes to `EscPosDecoder` and assert on the resulting `PrintElement` list, so they are quick to write.
- Cite the command from the Epson ESC/POS reference in the code comment when you add or change one.
- The app must stay offline.
  Do not add dependencies that make network calls, collect analytics or need an account.
- Keep one topic per pull request.

## License

By contributing you agree that your contribution is licensed under the [MIT License](LICENSE).
