#!/bin/sh
# protoc-gen-mbt wrapper（按 protoc-gen-mbt README 的 POSIX 方式，用 moonx 按需运行）
exec moonx moonbitlang/protoc-gen-mbt@0.3.0 "$@"
