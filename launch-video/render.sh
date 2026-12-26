#!/usr/bin/env bash
# Makes Twin-Launch.mp4 and checks it.
#   ./render.sh         the picture, in four parts at the same time, and the sound
#   ./render.sh sound   only the sound; the picture comes from the film that is here
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p work proof
python=.venv/bin/python
ffmpeg="$($python -c 'import imageio_ffmpeg; print(imageio_ffmpeg.get_ffmpeg_exe())')"
encode() { "$ffmpeg" -hide_banner -loglevel error -y "$@"; }

$python score.py & jobs=($!)
if [ "${1:-}" = sound ]; then
  encode -i Twin-Launch.mp4 -map 0:v -c copy work/picture.mp4
else
  read -r fps frames < <(node -p 'const c = require("./cues.json"); `${c.fps} ${c.fps * c.seconds}`')
  parts=4
  : > work/parts.txt
  for ((i = 0; i < parts; i++)); do
    echo "file 'part-$i.mp4'" >> work/parts.txt
    node film.js frames $((frames * i / parts)) $((frames * (i + 1) / parts)) |
      encode -f rawvideo -pix_fmt rgba -video_size 1920x1080 -framerate "$fps" -i pipe:0 \
        -vf 'scale=out_color_matrix=bt709,format=yuv420p' -colorspace bt709 -color_primaries bt709 -color_trc bt709 \
        -c:v libx264 -threads 2 -preset medium -crf 16 "work/part-$i.mp4" & jobs+=($!)
  done
fi
for job in "${jobs[@]}"; do wait "$job"; done
[ "${1:-}" = sound ] || encode -f concat -i work/parts.txt -c copy work/picture.mp4

encode -i work/picture.mp4 -i work/score.wav -map 0:v -map 1:a -c:v copy -c:a aac -b:a 256k \
  -movflags +faststart -metadata title=Twin Twin-Launch.mp4
$python check.py
