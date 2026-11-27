#!/bin/sh
# Export one still per major scene into out/frames/
cd "$(dirname "$0")"
mkdir -p out/frames
for p in 01-hook:110 02-grid-highlight:330 03-span:760 04-azcx-banner:1008 05-displays:1250 06-endcard:1420; do
  n=${p%%:*}; f=${p##*:}
  timeout 180 npx remotion still UltraW out/frames/$n.png --frame=$f
done
