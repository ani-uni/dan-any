#!/bin/sh
# CLI merge 子命令与 --seed 手工验收脚本。
# 覆盖：两批合并后记录数求和、重复导入确定性、异输入不同 ID、
#       冲突/非法输入报错、merge 少于两个文件时 usage 拒绝、--seed 覆盖。
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"

CLI="$ROOT/cli/dist/dan-any"
if [ ! -x "$CLI" ]; then
  ./scripts/build-cli.sh >&2 || exit 1
fi

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# 两个不同的 DPlayer JSON 样本（各 2 条弹幕）。
cat > "$TMP/a.json" <<'EOF'
{"code":0,"data":[[1.5,0,16777215,"author-a","hello one"],[2.25,1,16777215,"author-b","hello two"]]}
EOF
cat > "$TMP/b.json" <<'EOF'
{"code":0,"data":[[3.5,0,16777215,"author-c","hello three"],[4.25,1,16777215,"author-d","hello four"]]}
EOF
# 第三个样本与 a 内容相同但文件字节不同（多一个空格）。
cat > "$TMP/a2.json" <<'EOF'
{"code":0,"data":[[1.5,0,16777215,"author-a","hello one"],[2.25,1,16777215,"author-b","hello two"]]} 
EOF

ADAPTER=dan_any.adapter.dplayer-json
TRANSFORMER=dan_any.transformer.dplayer-json

# 注意：clap 的 positional 必须在选项之前，否则被当成 named 参数值。
"$CLI" import "$TMP/a.json" -a "$ADAPTER" -o "$TMP/a.batch" >/dev/null || exit 1
"$CLI" import "$TMP/b.json" -a "$ADAPTER" -o "$TMP/b.batch" >/dev/null || exit 1

# 统计 records：export 输出 hex 编码的 DPlayer JSON，data 数组长度即记录数。
count_records() {
  "$CLI" export "$1" -a "$TRANSFORMER" > "$TMP/export.hex" || return 1
  python3 - "$TMP/export.hex" <<'PY'
import json, sys
s = open(sys.argv[1]).read().strip()
print(len(json.loads(bytes.fromhex(s).decode())["data"]))
PY
}

na=$(count_records "$TMP/a.batch") || exit 1
nb=$(count_records "$TMP/b.batch") || exit 1
[ "$na" = 2 ] || { echo "FAIL: a.batch 记录数=$na，期望 2"; exit 1; }
[ "$nb" = 2 ] || { echo "FAIL: b.batch 记录数=$nb，期望 2"; exit 1; }

echo "== merge 两批 =="
"$CLI" merge "$TMP/a.batch" "$TMP/b.batch" -o "$TMP/merged.batch" || exit 1
nm=$(count_records "$TMP/merged.batch") || exit 1
[ "$nm" = 4 ] || { echo "FAIL: merged 记录数=$nm，期望 4 (2+2)"; exit 1; }
echo "PASS: merged 记录数=$nm = 2+2"

echo "== merge 少于两个文件应 usage 失败 =="
if "$CLI" merge "$TMP/a.batch" -o "$TMP/one.batch" > "$TMP/merge-one.out" 2>&1; then
  echo "FAIL: merge 单文件未报错"; exit 1
fi
echo "PASS: $(head -1 "$TMP/merge-one.out")"

echo "== merge 冲突（同 seed 不同内容 → 同 ID 不同 digest）应失败 =="
"$CLI" import "$TMP/a.json" -a "$ADAPTER" --seed 42 -o "$TMP/ca.batch" >/dev/null || exit 1
"$CLI" import "$TMP/b.json" -a "$ADAPTER" --seed 42 -o "$TMP/cb.batch" >/dev/null || exit 1
if "$CLI" merge "$TMP/ca.batch" "$TMP/cb.batch" -o "$TMP/collide.batch" > "$TMP/collide.out" 2>&1; then
  echo "FAIL: 冲突合并未报错"; exit 1
fi
grep -q "record id" "$TMP/collide.out" || { echo "FAIL: 冲突错误信息不明确: $(cat "$TMP/collide.out")"; exit 1; }
echo "PASS: $(head -1 "$TMP/collide.out")"

echo "== 同一文件两次 import 无 --seed：record ID 确定性 =="
"$CLI" import "$TMP/a.json" -a "$ADAPTER" > "$TMP/a1.hex" || exit 1
"$CLI" import "$TMP/a.json" -a "$ADAPTER" > "$TMP/a2.hex" || exit 1
cmp -s "$TMP/a1.hex" "$TMP/a2.hex" || { echo "FAIL: 同文件两次导入 ID 不同"; exit 1; }
echo "PASS: 同文件两次导入输出完全一致"

echo "== 不同文件 import：record ID 不同 =="
"$CLI" import "$TMP/a2.json" -a "$ADAPTER" > "$TMP/a2-import.hex" || exit 1
if cmp -s "$TMP/a1.hex" "$TMP/a2-import.hex"; then echo "FAIL: 不同文件导入 ID 相同"; exit 1; fi
echo "PASS: 不同文件导入 ID 不同"

# 从 hex 编码的 protobuf（ImportBatch 或 DanmakuBundle）中提取 record.id。
# 第二参数为 records 字段号：ImportBatch=1，DanmakuBundle=2。
record_ids() {
  python3 - "$1" "${2:-1}" <<'PY'
import sys
d = bytes.fromhex(open(sys.argv[1]).read().strip())
want = int(sys.argv[2])
i = 0
def rv(buf, pos):
    r = s = 0
    while True:
        b = buf[pos[0]]; pos[0] += 1
        r |= (b & 0x7f) << s
        if b < 0x80: return r
        s += 7
p = [i]
ids = []
while p[0] < len(d):
    key = rv(d, p); field, wire = key >> 3, key & 7
    if wire == 0:
        rv(d, p)
    elif wire == 2:
        n = rv(d, p)
        v = d[p[0]:p[0] + n]; p[0] += n
        if field == want:
            q = [0]
            rv(v, q)
            ln = rv(v, q)
            ids.append(v[q[0]:q[0] + ln].decode())
    elif wire == 1:
        p[0] += 8
    elif wire == 5:
        p[0] += 4
    else:
        raise SystemExit("unexpected wire type")
print(",".join(ids))
PY
}

echo "== --seed 覆盖：显式 seed 使不同输入得到相同 record ID =="
"$CLI" import "$TMP/a.json" -a "$ADAPTER" --seed 42 > "$TMP/a-seed42.hex" || exit 1
"$CLI" import "$TMP/b.json" -a "$ADAPTER" --seed 42 > "$TMP/b-seed42.hex" || exit 1
ida=$(record_ids "$TMP/a-seed42.hex")
idb=$(record_ids "$TMP/b-seed42.hex")
[ "$ida" = "$idb" ] || { echo "FAIL: 相同 seed 应产生相同 record ID ($ida != $idb)"; exit 1; }
echo "PASS: 相同显式 seed 产生相同 record ID ($ida)"

V3_T="dan_any.transformer.danuni-v3-bundle"
# convert 输出 DanmakuBundle（records 字段号为 2），直接提取其中 record.id。

echo "== convert --seed 覆盖：同输入不同 seed → 不同 record ID =="
"$CLI" convert "$TMP/a.json" -f "$ADAPTER" -t "$V3_T" --seed 7 > "$TMP/conv-s7.hex" || exit 1
"$CLI" convert "$TMP/a.json" -f "$ADAPTER" -t "$V3_T" --seed 8 > "$TMP/conv-s8.hex" || exit 1
c7=$(record_ids "$TMP/conv-s7.hex" 2)
c8=$(record_ids "$TMP/conv-s8.hex" 2)
[ "$c7" != "$c8" ] || { echo "FAIL: 同输入不同 seed 应产生不同 record ID ($c7 == $c8)"; exit 1; }
echo "PASS: --seed 7 与 --seed 8 record ID 不同 ($c7 != $c8)"

echo "== convert --seed 覆盖：同输入同 seed → 相同 record ID =="
"$CLI" convert "$TMP/a.json" -f "$ADAPTER" -t "$V3_T" --seed 7 > "$TMP/conv-s7b.hex" || exit 1
c7b=$(record_ids "$TMP/conv-s7b.hex" 2)
[ "$c7" = "$c7b" ] || { echo "FAIL: 同输入同 seed 应产生相同 record ID ($c7 != $c7b)"; exit 1; }
echo "PASS: 同输入同显式 seed record ID 相同 ($c7)"

echo "== convert 无 --seed：同文件 record ID 确定、异文件不同 =="
"$CLI" convert "$TMP/a.json" -f "$ADAPTER" -t "$V3_T" > "$TMP/conv-ns1.hex" || exit 1
"$CLI" convert "$TMP/a.json" -f "$ADAPTER" -t "$V3_T" > "$TMP/conv-ns2.hex" || exit 1
"$CLI" convert "$TMP/a2.json" -f "$ADAPTER" -t "$V3_T" > "$TMP/conv-ns3.hex" || exit 1
cn1=$(record_ids "$TMP/conv-ns1.hex" 2)
cn2=$(record_ids "$TMP/conv-ns2.hex" 2)
cn3=$(record_ids "$TMP/conv-ns3.hex" 2)
[ "$cn1" = "$cn2" ] || { echo "FAIL: 同文件无 --seed record ID 不同 ($cn1 != $cn2)"; exit 1; }
[ "$cn1" != "$cn3" ] || { echo "FAIL: 不同文件无 --seed record ID 相同 ($cn1 == $cn3)"; exit 1; }
echo "PASS: 无 --seed 同文件 ID 确定、异文件 ID 不同"

echo "== --seed 非法值应 usage 失败 =="
if "$CLI" import "$TMP/a.json" -a "$ADAPTER" --seed not-a-number > "$TMP/badseed.out" 2>&1; then
  echo "FAIL: 非法 seed 未报错"; exit 1
fi
grep -q "usage error" "$TMP/badseed.out" || { echo "FAIL: 非法 seed 非 usage 错误: $(cat "$TMP/badseed.out")"; exit 1; }
echo "PASS: $(head -1 "$TMP/badseed.out")"

echo "ALL PASS"
