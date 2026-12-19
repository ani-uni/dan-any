#!/bin/sh
# 版本号唯一来源：moon.mod 的 version。其它发布位点由 bump-version.sh 同步。
set -e
cd "$(dirname "$0")/.."
sed -n 's/^version = "\(.*\)"$/\1/p' moon.mod | head -n1
