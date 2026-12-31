<p align="center">
  <img src="docs/icon.svg" width="112" alt="Matterhorn icon">
</p>

<h1 align="center">Matterhorn</h1>

<p align="center">
  A web browser for old iPhones, iPods and iPads<br>
  English | <a href="README.ru.md">Русский</a>
</p>

Safari on old iOS can no longer open many sites: its encryption and certificates are out of date, and it does not understand modern pages. Matterhorn does not use the system WebKit. It has its own engine, written in C++, with its own page layout, networking and TLS 1.3, so sites do not depend on how old the system is.

## Supported devices

| Processor | iOS | Examples | JavaScript |
| --- | --- | --- | --- |
| armv6 | 2.0 and later | iPhone 3G, iPod touch 2 | QuickJS |
| armv7 | 4.3 and later | iPhone 4 and 4S, iPad 2 | V8 |
| arm64 | 7.0 and later | iPhone 5s, iPad Air | V8 |

One IPA covers all of them.

## Features

- tabs, private tabs, bookmarks, history and downloads
- ad and pop-up blocking
- reader view, find on page, page zoom
- video, WebGL, WebP and AVIF images
- light and dark theme
- English, Russian and Ukrainian

Video depends on the iOS version. WebGL and AVIF are not available on armv6.

## Installing

Download the IPA from [Releases](../../releases) and install it on a jailbroken device, for example with AppSync Unified or ipainstaller.

This is version 0.1.0, an early one. Heavy sites load slowly, and on devices with 256 or 512 MB of memory a page may close because it runs out. If something breaks, open an issue and include the site, the device and the iOS version.

## Building

You need x86_64 Linux, [Theos](https://theos.dev) in `~/theos` with the iPhone toolchain and the 3.1.3, 6.1 and 10.3 SDKs, and also `clang`, `lld`, `cmake`, `ninja`, `python3` and `zip`.

```
make
```

The result is `build/Matterhorn.ipa`. The first build downloads LLVM and the V8 sources and takes a long time. If you are short on memory, use `make JOBS=4`.

## License

[MIT](LICENSE). The libraries in `third_party` have their own licenses. Ads are blocked with the AdAway and RU AdList lists, both under CC BY 3.0.
