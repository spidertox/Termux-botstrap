# Intelli Termux Bootstrap

Automated bootstrap builder for [Intelli](https://github.com/spidertox/Intelli), producing ready-to-install Termux rootfs archives (`bootstrap-<arch>.zip`) configured for Intelli's companion apps ([Termux:API](https://github.com/spidertox/Termux-api) and [Termux:X12](https://github.com/spidertox/Termux-x12)).

## Why Two Modes Are Supported

Intelli ships two Android application IDs:

| Intelli Variant | `package_name` | Prefix Path | Build Strategy |
| :--- | :--- | :--- | :--- |
| **`termux` / `termuxShared`** *(recommended)* | `com.termux` | `/data/data/com.termux/files/usr` | Uses upstream Termux APT packages (so `pkg install` works natively at full speed), plus a custom-compiled `termux-api` package targeting `com.intelli.api` and pre-enabled `x11-repo`. Output: `bootstrap-<arch>.zip`. |
| **`standard`** *(experimental custom prefix)* | `com.intelli` | `/data/data/com.intelli/files/usr` | Compiles bootstrap packages from source against `/data/data/com.intelli/files/usr` via `termux/termux-packages`. Output: `bootstrap-com.intelli-<arch>.zip`. *(Note: upstream `termux.dev` APT `.deb` binaries require `/data/data/com.termux/files/usr`.)* |

## What Is Included (`full` default)

- **Core Termux System**: `apt`, `dpkg`, `bash`, `dash`, `coreutils`, `findutils`, `diffutils`, `gawk`, `grep`, `sed`, `tar`, `gzip`, `bzip2`, `xz-utils`, `unzip`, `curl`, `ca-certificates`, `termux-tools`, `termux-exec`, `termux-am`, `termux-core`, `termux-keyring`.
- **Intelli Companion Integration**:
  - **`termux-api`** compiled against `com.intelli.api` (`com.intelli.api://listen`, `com.intelli.api/.TermuxApiReceiver`, `com.intelli.api/.KeepAliveService`) for [spidertox/Termux-api](https://github.com/spidertox/Termux-api).
  - **`x11-repo`** pre-configured so `intelli-termux-x12` from [spidertox/Termux-x12](https://github.com/spidertox/Termux-x12) and desktop environments (`xfce4`, `lxqt`, `dbus`) install cleanly.
- **Extras**: `git`, `zsh` (customizable via `ADDITIONAL_PACKAGES`).

## Building via GitHub Actions

1. Open [Actions → Build Intelli Termux Bootstrap](https://github.com/spidertox/Termux-botstrap/actions/workflows/build-bootstrap.yml).
2. Click **Run workflow** and select:
   - **`package_name`**: `com.termux` (default) or `com.intelli`
   - **`target_arch`**: `aarch64` (default), `arm`, `x86_64`, or `i686`
   - **`bootstrap_type`**: `full` or `minimal`
   - **`additional_packages`**: space-separated packages (default `git zsh`)
   - **`include_termux_api`**: build/bundle `termux-api` for `com.intelli.api`
   - **`include_x11_repo`**: bundle `x11-repo`
   - **`create_release`**: publish `.zip` and `SHA256SUMS.txt` to [Releases](https://github.com/spidertox/Termux-botstrap/releases)

## Intelli Integration

Intelli's `LocalEnvironmentManager` checks [spidertox/Termux-botstrap Releases](https://github.com/spidertox/Termux-botstrap/releases/latest) first when installing the base minimum Termux environment (with upstream `termux/termux-packages` as fallback).
