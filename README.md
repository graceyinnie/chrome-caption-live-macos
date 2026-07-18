# Chrome Caption Bridge

A lightweight macOS menu bar app that turns Chrome Live Caption into a customizable bilingual caption overlay.

Chrome Caption Bridge reads the text already produced by Chrome through macOS Accessibility. It then translates that text on device with Apple's Translation framework. It does not capture microphone audio or run a second speech-recognition engine.

## Features

- Uses Chrome Live Caption as the caption source
- Automatic source-language detection or manual source selection
- 20 selectable on-device translation targets
- Optional hiding of Chrome's original caption window
- Movable and resizable always-on-top bilingual overlay
- Adjustable fonts, line count, background opacity, width, and height
- Timestamped bilingual meeting transcripts
- App interface available in English and Simplified Chinese
- English interface by default; the selected interface language is remembered

## Requirements

- macOS 15 or later
- Google Chrome with Live Caption enabled
- Accessibility permission for Chrome Caption Bridge
- On-device translation language packs as requested by macOS

## Build

```bash
./build_app.sh
```

The signed development build is created at:

```text
dist/Chrome Caption Bridge.app
```

Copy the app to `/Applications`, launch it, and allow it in **System Settings → Privacy & Security → Accessibility**.

## Usage

1. Enable Live Caption in Chrome.
2. Play audio in Chrome so its Live Caption window appears.
3. Launch Chrome Caption Bridge.
4. Use the menu bar icon to choose caption and translation languages.
5. Optionally enable **Hide Chrome's Caption Window** to show only the bilingual overlay.

Chrome Live Caption must remain enabled because it is the app's caption source. Hiding Chrome's caption window keeps recognition active; it does not turn Live Caption off.

## Privacy

- Chrome performs Live Caption recognition locally.
- Translation is performed on device by Apple's Translation framework.
- Meeting transcripts are saved only to the user's Documents folder.

## 中文简介

Chrome Caption Bridge 是一款 macOS 菜单栏应用。它读取 Chrome Live Caption 已生成的字幕，通过 Apple 本地翻译生成双语悬浮字幕，并支持隐藏 Chrome 原字幕窗口、调整外观以及保存会议记录。

应用界面默认使用 English，可在 **General → App Language** 中切换为简体中文。
