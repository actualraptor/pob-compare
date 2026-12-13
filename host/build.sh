#!/bin/sh
# Cross-compile the Windows launcher with zig (pip install ziglang). Output: engine/pobengine.exe
set -e
cd "$(dirname "$0")"
python3 -m ziglang cc -target x86_64-windows-gnu -O2 -municode -o ../engine/pobengine.exe pobengine.c
# Linux build for tests (loads a LuaJIT shared library given in POBENGINE_LUALIB)
gcc -O2 -o pobengine_linux pobengine.c -ldl
