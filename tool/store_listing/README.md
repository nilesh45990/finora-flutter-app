# Play Store artwork

The four PNGs in `store_listing/` are 1080 × 1920 promotional renders of the existing Flutter pages, using synthetic API responses. They are not device captures. The frame and captions are added by the capture harness. The renderer uses temporary SDK Roboto fonts in place of the app's runtime Google Fonts and removes them after rendering.

On macOS, with Flutter dependencies already available, run `tool/store_listing/render.sh` from the repository. Set `FLUTTER_COMMAND` to the Flutter executable if it is not on PATH. The Flutter test runner needs localhost socket access. The harness uses the macOS Arial font for the artwork captions.

Review the PNGs before uploading them to the Play Console phone screenshots section.
