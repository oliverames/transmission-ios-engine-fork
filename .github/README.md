<h1 align="center">Transmission engine for iOS</h1>

<p align="center">
  <a href="https://github.com/transmission/transmission"><img src="https://img.shields.io/badge/fork_of-transmission%2Ftransmission-f5a542?style=flat-square" alt="Fork of transmission/transmission"></a>
</p>

---

This is my fork of [Transmission](https://github.com/transmission/transmission), the open source BitTorrent client. It adds what Transmission's engine, `libtransmission`, needs to run on an iPhone or iPad, and my app [Transmission for iOS](https://github.com/oliverames/transmission-ios) builds from it.

## What's different here

- Web requests go through Apple's `NSURLSession` on iOS instead of libcurl. The new code is in [`web-nsurlsession.mm`](../libtransmission/web-nsurlsession.mm).
- The CMake build knows about iOS, so the engine and the libraries it bundles compile for it.
- Launching other programs is turned off on iOS, because apps there can't do that.
- An early copy of the app is in [`ios/`](../ios). Current app work happens in [transmission-ios](https://github.com/oliverames/transmission-ios).

## Which one to use

If you want the app, go to [transmission-ios](https://github.com/oliverames/transmission-ios). If you want Transmission for a Mac, Windows, Linux or a server, use the [original project](https://github.com/transmission/transmission).

## Credit and license

The original project and nearly all of the code belong to [transmission/transmission](https://github.com/transmission/transmission) and its contributors, and the original license applies here too. Their [full README](../README.md) covers how it works and how to build it.

---

<p align="center">
  <sub>
    Fork kept by <a href="https://ames.consulting">Oliver Ames</a> in Vermont
    &bull; <a href="https://github.com/oliverames">GitHub</a>
  </sub>
</p>
