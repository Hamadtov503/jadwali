#!/bin/bash
# اختبار فتح صفحات مدرستي واختيار «حضوري» على macOS، دون اتصال بمدرستي.
set -eu
cd "$(dirname "$0")/.."
python3 scripts/tests/server.py & server=$!
trap 'kill $server' EXIT
out="$(mktemp -d)/test"
swiftc -swift-version 5 -o "$out" Sources/Services/PageLoader.swift Sources/Services/SessionKeeper.swift scripts/tests/main.swift
"$out"
