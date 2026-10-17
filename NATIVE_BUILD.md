# Android native library build

## Supported build targets

The reproducible build currently supports `arm64-v8a` and `x86_64`. Whether to
remove the older `armeabi-v7a` and `x86` artifacts remains a product decision;
do not replace or delete them until that decision is made.

## Pinned inputs

- FluidSynth: `v2.5.4`, commit
  `57c19522838331da5aeae95433b0d776734907d8`, from
  `https://github.com/FluidSynth/fluidsynth.git`.
- FluidSynth `gcem` submodule: `012ae73c6d0a2cb09ffe86475f5c6fba3926e200`.
- Android NDK: `30.0.14904198`; Clang 21.0.0.
- Android API level: 24; C++ runtime: shared libc++.
- Conan: 2.28.1; recipe revisions are pinned in
  `tools/conan/android-arm64.lock`.
- CMake generator: Ninja; release build; shared FluidSynth.
- ELF maximum page size: 16 KiB (`-Wl,-z,max-page-size=16384`).

The locked static libsndfile graph is:

| Package | Version | License reported by Conan recipe |
| --- | --- | --- |
| libsndfile | 1.2.2 | LGPL-2.1 |
| FLAC | 1.4.2 | BSD-3-Clause; recipe also reports GPL/LGPL/GFDL components |
| Ogg | 1.3.5 | BSD-2-Clause |
| Vorbis | 1.3.7 | BSD-3-Clause |
| Opus | 1.6.1 | BSD-3-Clause |

Conan recipes come from `https://github.com/conan-io/conan-center-index` and
download upstream releases from the Xiph/codec projects recorded by those
locked recipe revisions.

FluidSynth is LGPL-2.1. License files from all binary dependencies must be
included in release notices before distribution.

## Build configuration

FluidSynth uses the C++11 OS abstraction, OpenSLES, threads, floating-point
samples, and libsndfile/SF3 support. Oboe, OpenMP, libinstpatch/DLS, networking,
desktop audio systems, and file rendering are disabled. libsndfile and its codec
dependencies are linked statically into `libfluidsynth.so`; the output's only
non-system runtime dependency is `libc++_shared.so`.

Run an isolated build from the plugin root:

```sh
CONAN_HOME=/tmp/flutter_midi_pro_conan_home \
  tools/build_fluidsynth_android_arm64.sh
```

Set `ANDROID_ABI=x86_64` for the emulator build. Outputs are staged beneath
`/tmp/flutter_midi_pro_fluidsynth_build/artifacts/<abi>` and do not modify the
repository. Only after ELF inspection and device validation should `--install`
be used to copy an artifact into the source tree.

Inspect all committed or staged libraries with:

```sh
tools/inspect_android_native_libs.sh
tools/inspect_android_native_libs.sh \
  /tmp/flutter_midi_pro_fluidsynth_build/artifacts
```

## Existing binary inventory

- Committed ARM64 FluidSynth identifies as 2.5.4, is AArch64, has 16 KiB LOAD
  alignment, and depends on Android system libraries plus `libc++_shared.so`.
- Committed x86_64 FluidSynth has the same high-level shape and version.
- Committed armeabi-v7a and x86 FluidSynth identify as 2.3.5, use 4 KiB LOAD
  alignment, and depend on the older bundled GLib, libinstpatch, libsndfile,
  codec, OpenMP, and Oboe libraries.
- Exact historical source/recipe provenance for committed binaries was not
  recorded and cannot be reconstructed from ELF metadata alone.

## 2026-10-17 isolated ARM64 result

- Build completed from the pinned inputs without modifying committed binaries.
- Rebuilt `libc++_shared.so` is byte-identical to the committed file:
  `62c39a431086f75659f304937f9eb17ae2c23f7696113a8ac4022a83ece21d79`.
- Rebuilt `libfluidsynth.so` SHA-256:
  `e54498028249c502d906e5d26ef62bbdf8a6a0c65a98a68cc88bf7bd626c517f`.
- Committed ARM64 `libfluidsynth.so` SHA-256:
  `6e0a4adaae70854d62f6f111e65cc910b3815a24c69c9d7006bbda01f3d3a9f4`.
- Both report FluidSynth 2.5.4, the same `DT_NEEDED` set, AArch64 architecture,
  and 16 KiB LOAD alignment. They are not byte-identical after removing debug
  information, so the rebuilt artifact must be device-tested as a replacement.
