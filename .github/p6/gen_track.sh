#!/usr/bin/env bash
# Generates a 40 s CC0 test tone with tags (fork-only, never upstream).
set -eu
ffmpeg -y -loglevel error -f lavfi \
  -i "aevalsrc='0.2*sin(2*PI*277.18*t)*(1-mod(t,1))+0.15*sin(2*PI*415.3*t)*mod(t,2)/2':s=44100:d=40" \
  -ac 2 -b:a 192k -metadata title="Clair de Lune" -metadata artist="Debussy" \
  -metadata album="CC0 test tones" -metadata copyright="CC0 - generated for Musify tests" "$1"
ls -l "$1"
