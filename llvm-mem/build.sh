#!/bin/bash
set -euo pipefail

target=$1
toolchain=$(realpath "$2")
version=23.1.8
functions="memcpy memmove memcmp memset memchr"

patches=$(realpath "$(dirname "$0")/../patches/llvm/$version")
sysroot=$toolchain/$target/sysroot
libc=$sysroot/usr/lib64/libc.a
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

git clone -q --depth 1 --branch "llvmorg-$version" --filter=blob:none --no-checkout https://github.com/llvm/llvm-project "$work/llvm"
git -C "$work/llvm" sparse-checkout set libc/src/string libc/src/strings libc/src/__support libc/hdr libc/include
git -C "$work/llvm" checkout -q
git -C "$work/llvm" apply "$patches"/*.patch

chmod u+w "$(dirname "$libc")" "$libc"
for f in $functions; do
  clang++-23 \
    --target="${target%%-*}-linux-musl" \
    --sysroot="$sysroot" \
    -nostdinc++ \
    -isystem "$sysroot/usr/include" \
    -I"$work/llvm/libc" \
    -std=c++20 \
    -O3 \
    -fno-builtin \
    -fno-exceptions \
    -fno-rtti \
    -fno-stack-protector \
    -fno-pic \
    -DLIBC_NAMESPACE=__llvm_libc_musl_toolchains \
    -DLIBC_COPT_PUBLIC_PACKAGING \
    -DLIBC_COPT_FIND_FIRST_CHARACTER_IMPL=clang_vector \
    -c "$work/llvm/libc/src/string/$f.cpp" \
    -o "$work/$f.o"

  member=$("$toolchain/bin/$target-ar" t "$libc" | grep -xE "$f\.l?o")
  [ "$member" = "$f.o" ] || mv "$work/$f.o" "$work/$member"
  "$toolchain/bin/$target-ar" r "$libc" "$work/$member"
  "$toolchain/bin/$target-nm" "$libc" 2> /dev/null | grep "__llvm_libc_musl_toolchains.*$f" > /dev/null
done
chmod u-w "$(dirname "$libc")" "$libc"
