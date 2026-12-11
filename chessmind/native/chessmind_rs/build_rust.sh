#!/usr/bin/env bash
set -euo pipefail

apt-get update -qq
apt-get install -y -qq clang lld gcc-mingw-w64-x86-64 >/dev/null

rustup target add aarch64-linux-android armv7-linux-androideabi x86_64-pc-windows-gnu

# 1. Run all Rust unit tests natively on Linux
cargo test --release

# 2. Create Android API-24 lld linker wrappers using official NDK 28 stubs
cat > /usr/local/bin/ld-arm64 << 'EOF'
#!/bin/sh
exec clang --target=aarch64-linux-android24 -fuse-ld=lld -nostdlib \
  -Wl,-z,max-page-size=16384 -Wl,-z,common-page-size=16384 \
  -L/stubs/arm64 /stubs/arm64/crtbegin_so.o "$@" \
  -lc -lm -ldl /stubs/arm64/libunwind.a /stubs/arm64/libclang_rt.builtins-aarch64-android.a /stubs/arm64/crtend_so.o
EOF

cat > /usr/local/bin/ld-armv7 << 'EOF'
#!/bin/sh
exec clang --target=armv7a-linux-androideabi24 -fuse-ld=lld -nostdlib \
  -L/stubs/armv7 /stubs/armv7/crtbegin_so.o "$@" \
  -lc -lm -ldl /stubs/armv7/libunwind.a /stubs/armv7/libclang_rt.builtins-arm-android.a /stubs/armv7/crtend_so.o
EOF
chmod +x /usr/local/bin/ld-arm64 /usr/local/bin/ld-armv7

# 3. Cross-compile Android ARM64, Android ARMv7, and Windows x64 DLL
CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER=/usr/local/bin/ld-arm64 \
  cargo build --release --target aarch64-linux-android

CARGO_TARGET_ARMV7_LINUX_ANDROIDEABI_LINKER=/usr/local/bin/ld-armv7 \
  cargo build --release --target armv7-linux-androideabi

cargo build --release --target x86_64-pc-windows-gnu

ls -lh \
  target/aarch64-linux-android/release/libchessmind_rs.so \
  target/armv7-linux-androideabi/release/libchessmind_rs.so \
  target/x86_64-pc-windows-gnu/release/chessmind_rs.dll
