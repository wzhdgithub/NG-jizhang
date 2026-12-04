#!/usr/bin/env bash
set -euo pipefail
abi="${1:-}"
apk="$RELEASE_DIR/ng-jizhang${abi:+-$abi}.apk"
zipalign -c -P 16 4 "$apk" >/dev/null
certs=$(apksigner verify --print-certs "$apk")
mapfile -t fingerprints < <(printf '%s\n' "$certs" | sed -nE 's/^Signer #[0-9]+ certificate SHA-256 digest: ([a-fA-F0-9]+)$/\1/p')
[[ "${#fingerprints[@]}" == 1 && "${fingerprints[0],,}" == "${RELEASE_CERT_SHA256,,}" ]]
cmp LICENSE <(unzip -p "$apk" assets/flutter_assets/LICENSE)
badging="$RELEASE_DIR/badging${abi:+-$abi}.txt"
aapt dump badging "$apk" > "$badging"
if [[ -n "$abi" ]]; then
  grep -Ex "native-code: '$abi' *" "$badging" >/dev/null
fi
node --input-type=module -e '
  import {readFileSync} from "node:fs";
  import {parseApk} from "./tool/release_manifest.mjs";
  parseApk(readFileSync(process.argv[1], "utf8"), process.env.TAG);
' "$badging"
