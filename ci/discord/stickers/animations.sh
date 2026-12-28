#!/bin/zsh
# The moving emojis: packs frames (<name>-00.png and on, 128 x 128) into GIFs below Discord's 256 KB.   animations.sh <folder of frames> <folder for the GIFs>
# Frames come from this folder's renderer: r <motion><face> 128 110 "frames/<name>-%d.png" <this folder>; motions: 1 spin, 2 jump, 3 shake, 4 dance, 5 pop, 6 no, 7 nod, faces 8 to 26, so 10008 is a spin.
set -eu
in=$1; out=$2; mkdir -p $out
for n in $(ls $in | sed 's/-[0-9]*\.png//' | sort -u); do for c in 200 96 48; do
  ffmpeg -v error -y -framerate 20 -i "$in/$n-%02d.png" -filter_complex "split[a][b];[a]palettegen=max_colors=${c}:reserve_transparent=1:stats_mode=full[p];[b][p]paletteuse=dither=none:alpha_threshold=120" -loop 0 $out/$n.gif
  [ $(stat -f%z $out/$n.gif) -lt 250000 ] && break
done; done
