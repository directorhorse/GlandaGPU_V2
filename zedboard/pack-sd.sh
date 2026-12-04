#!/usr/bin/env bash
set -euo pipefail

if [[ $# != 6 ]]; then
    echo "usage: $0 STOCK_SD_IMG BOOT_BIN RESERVED_DTB DEMO MTOOLS_BIN OUT_IMG" >&2
    exit 2
fi
stock=$(realpath "$1")
boot=$(realpath "$2")
dtb=$(realpath "$3")
demo=$(realpath "$4")
mtools=$(realpath "$5")
output=$(realpath -m "$6")
project=$(cd -- "$(dirname -- "$0")/.." && pwd)
if [[ "$stock" == "$output" || -e "$output" && "$stock" -ef "$output" ]]; then
    echo 'The destination must differ from the source image' >&2
    exit 2
fi
offset=$(sfdisk --json "$stock" | python3 -c '
import json, sys
table = json.load(sys.stdin)["partitiontable"]
partitions = table["partitions"]
if table["label"] != "dos" or len(partitions) != 2:
    raise SystemExit("expected the original two-partition Buildroot image")
if partitions[0]["type"].lower() not in ("b", "c") or partitions[1]["type"] != "83":
    raise SystemExit("expected FAT32 followed by a Linux partition")
print(partitions[0]["start"] * table["sectorsize"])
')
mkdir -p "$(dirname "$output")"
tmp=$(mktemp "$output.partial.XXXXXXXX")
trap 'rm -f -- "$tmp"' EXIT
cp -- "$stock" "$tmp"
fat="$tmp@@$offset"
"$mtools/mcopy" -o -i "$fat" "$boot" ::/BOOT.BIN
"$mtools/mcopy" -o -i "$fat" "$dtb" ::/system.dtb
"$mtools/mcopy" -o -i "$fat" "$project/linux/extlinux.conf" ::/extlinux/extlinux.conf
"$mtools/mcopy" -o -i "$fat" "$demo" ::/glanda-demo
mv -- "$tmp" "$output"
trap - EXIT
sha256sum "$output"
