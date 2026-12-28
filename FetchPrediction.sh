#!/bin/bash
set -eu
cd "$(dirname "$0")"
expected=2a5a2b7c77f8f3d7c0836dfc8fd8b791ac2574d8bd93a3a2baaae1ee4861f5be
if [ -e predict.db ]; then
  echo "$expected  predict.db" | shasum -a 256 -c -
  exit
fi
temp=$(mktemp ./predict.db.XXXXXX)
trap 'rm -f "$temp"' EXIT
curl --fail --location --proto '=https' --proto-redir '=https' --max-time 100 'https://github.com/rime/librime-predict/releases/download/data-1.0/predict.db' -o "$temp"
echo "$expected  $temp" | shasum -a 256 -c -
mv -n "$temp" predict.db
