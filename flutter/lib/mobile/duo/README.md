# iPhone Duo laptop mode

When the iPhone Duo is half folded with the hinge across the screen, the remote
screen goes above the fold and a Mac keyboard and trackpad below it.

| File | What it does |
|---|---|
| `laptop_mode.dart` | Follows the hinge, decides when the split is on, sizes the canvas, adds the Auto / On / Off menu items |
| `laptop_deck.dart` | Lays out the keyboard and trackpad |
| `mac_keyboard.dart` | MacBook US keyboard; tap latches a modifier, a double tap locks it, holding it makes a chord |
| `trackpad.dart` | Pointer, tap and two-finger tap clicks, tap-then-drag, two-finger scroll, three-finger swipes |
| `ios/Runner/DuoFoldBridge.swift` | Sends hinge status, angle and the division region over the `rustdesk/duo_fold` channel |

Hooks into existing files: `remote_page.dart`, `CanvasModel.getSize()` in
`model.dart`, `AppDelegate.swift`, and the Runner target in `project.pbxproj`
(bundle ID, team, per-SDK Rust library path, the bridge file).

Three-finger swipes send ⌃↑, ⌃↓, ⌃← and ⌃→. Turn those shortcuts on in the
Mac's System Settings → Keyboard → Keyboard Shortcuts → Mission Control.

## Build for the device

Flutter is 3.24.5 from fvm, with
`.github/patches/flutter_3.24.4_dropdown_menu_enableFilter.diff` applied to
`~/fvm/versions/3.24.5`. Use Homebrew's `pod`; `/usr/local/bin/pod` on this Mac
is broken.

```bash
export PATH=/opt/homebrew/bin:$HOME/fvm/versions/3.24.5/bin:$PATH
# Rust library, only after Rust changes:
VCPKG_ROOT=~/vcpkg cargo build --locked --features flutter,hwcodec --release --target aarch64-apple-ios --lib
cd flutter && flutter build ios --config-only --release
cd ios && xcodebuild -workspace Runner.xcworkspace -scheme Runner -configuration Release \
  -destination 'id=<device UDID>' -allowProvisioningUpdates build
```

Or open `ios/Runner.xcworkspace` and Run. `flutter build ios` alone does not
pass `-allowProvisioningUpdates`, so it cannot add a new device to the profile.

The generated bridge files (`src/bridge_generated*.rs`,
`flutter/lib/generated_bridge*.dart`, `*/Runner/bridge_generated.h`) are
gitignored. They were made with `flutter_rust_bridge_codegen` 1.80.1 and
Flutter 3.22.3 as in `.github/workflows/bridge.yml`, and only need making again
if `src/flutter_ffi.rs` changes.

## Build for the simulator

Only for testing on this Mac. `flutter run -d <simulator>` builds arm64 only,
which avoids Flutter 3.24.5's two-architecture `lipo -verify_arch` call that
Xcode 27's `lipo` rejects.

The simulator library skips `hwcodec`, because RustDesk's ffmpeg port builds
device objects only. It needs:

- `~/vcpkg/installed-sim`: `vcpkg install --triplet arm64-ios-simulator --x-install-root=$HOME/vcpkg/installed-sim`,
  with `libvpx.a` replaced by libvpx 1.15.2 built for the simulator with
  `--target=generic-gnu` (the overlay port builds device objects).
- `~/vcpkg-sim-root/installed/arm64-ios` linked to `~/vcpkg/installed-sim/arm64-ios-simulator`,
  because the build scripts map every aarch64 iOS target to `arm64-ios`.
- `~/vcpkg/installed-sodium/arm64-ios-simulator/lib/libsodium.a`: libsodium
  from the `libsodium-sys` crate, cross-compiled with `--host=arm-apple-darwin10`.

```bash
SOD=$HOME/vcpkg/installed-sodium/arm64-ios-simulator/lib
VCPKG_ROOT=~/vcpkg-sim-root \
BINDGEN_EXTRA_CLANG_ARGS="--target=arm64-apple-ios15.0-simulator -isysroot $(xcrun --sdk iphonesimulator --show-sdk-path)" \
cargo build --locked --features flutter --release --target aarch64-apple-ios-sim --lib \
  --config "target.aarch64-apple-ios-sim.sodium.rustc-link-search=[\"native=$SOD\"]" \
  --config 'target.aarch64-apple-ios-sim.sodium.rustc-link-lib=["static=sodium"]'
```

Hot restart does not work with RustDesk's Rust core; rebuild with `flutter run`.
