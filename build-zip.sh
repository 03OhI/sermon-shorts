#!/bin/bash
# 스킬 파일을 고친 뒤 설치용 zip 을 다시 만든다: bash build-zip.sh
set -e
cd "$(dirname "$0")"
rm -f sermon-shorts.zip
(cd plugins/sermon-shorts/skills && zip -qr ../../../sermon-shorts.zip sermon-shorts)
unzip -l sermon-shorts.zip
