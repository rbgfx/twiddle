# Changelog

## [Unreleased]

- Draw windows after the first one, which were clipped to the body of the first window.
- Stop hidden windows, collapsed window bodies, and windows behind another window from taking clicks and scrolling.
- Report `wants_mouse?` anywhere over a window.
- Draw tooltips above all windows and size them with the font.
- Render text inside windows about three times faster by compositing only the area of each text.

## [0.1.2] - 2026-09-26

- Reject non-finite UI scales and frame durations.

## [0.1.1] - 2026-09-25

- Prevent installation with unsupported major versions of Tessel or Glyphic.

## [0.1.0] - 2026-09-23

- Initial release.
