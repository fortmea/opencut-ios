#!/bin/zsh
# Regenerates the pictures and videos of the user guide and the site (docs/assets) from the UI tests.
# Needs: Xcode, xcodegen, ffmpeg. Usage: scripts/docs-media.sh [simulator-udid]
set -e
cd "$(dirname "$0")/../app"
xcodegen -q
UDID=${1:-$(xcrun simctl list devices available | grep -m1 "iPhone 17 Pro (" | grep -o '[0-9A-F-]\{36\}')}
OUT=../docs/assets
TMP=/tmp/opencut-docshots
mkdir -p $TMP $OUT/shots $OUT/video
[ -n "$ONLY_VIDEOS" ] || rm -f $TMP/*.png
xcrun simctl boot $UDID 2>/dev/null || true
xcrun simctl bootstatus $UDID -b >/dev/null
run() { xcodebuild test -project OpenCut.xcodeproj -scheme OpenCutUI -destination "platform=iOS Simulator,id=$UDID" "$@" > /tmp/oc-docs.log 2>&1 || { tail -30 /tmp/oc-docs.log; exit 1 }; }

# Pictures, in Portuguese and then in English (ONLY_VIDEOS=1 skips them).
if [ -z "$ONLY_VIDEOS" ]; then
run -only-testing:OpenCutUITests/DocShotsTests
mkdir -p $TMP/en
run -only-testing:OpenCutUITests/DocShotsTests
# (the English run is detected by the "en" folder inside the media folder)
cp $TMP/*.png $OUT/shots/
fi

# Videos: record while each demo runs, then cut between the test's own time stamps.
rm -rf $TMP/en
for name in layers trim preview timeline; do
  case $name in layers) t=testLayersDemo;; trim) t=testTrimDemo;; preview) t=testPreviewDemo;; timeline) t=testTimelineAndMarkersDemo;; esac
  rm -f $TMP/raw.mp4
  xcrun simctl io $UDID recordVideo --codec=h264 --force $TMP/raw.mp4 & REC=$!
  RECSTART=$(python3 -c 'import time;print(time.time())')
  sleep 1
  run -only-testing:OpenCutUITests/DocVideosTests/$t
  kill -INT $REC; wait $REC 2>/dev/null || true
  read S E < $TMP/mark-$name.txt || true  # the mark has no trailing newline
  SS=$(python3 -c "print(max(0,$S-$RECSTART-0.3))"); DUR=$(python3 -c "print($E-$S+0.6)")
  ffmpeg -y -loglevel error -ss $SS -t $DUR -i $TMP/raw.mp4 -vf "scale=360:-2,fps=24" -an -c:v libx264 -pix_fmt yuv420p -crf 28 -movflags +faststart $OUT/video/$name.mp4
done
echo "done: $(ls $OUT/shots | wc -l) pictures, $(ls $OUT/video | wc -l) videos in docs/assets"
