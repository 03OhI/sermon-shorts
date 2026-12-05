---
name: sermon-shorts
description: 설교 영상을 받으면 핵심 대목을 골라 한글 자막이 들어간 세로 쇼츠(9:16, 1분 이내)를 만들어 준다. "쇼츠 만들어줘", "설교 영상 잘라줘", "숏츠", 설교 영상 파일을 올리며 짧게 만들어 달라는 요청에 사용.
---

# 설교 쇼츠 만들기

이 스킬을 쓰시는 분은 목사님이시고, 컴퓨터 용어에 익숙하지 않으시다. 다음을 지킨다.

- 모든 대화는 쉽고 공손한 한국어로 한다. 파일 경로, 코드, 오류 원문, "ffmpeg"·"모델" 같은 말은 보여 드리지 않는다.
- 목사님께 여쭙는 것은 꼭 필요할 때 한 번에 하나만. 기본값으로 바로 진행하고, 다 만든 뒤에 바꾸고 싶은 점을 여쭙는다.
- 오래 걸리는 단계 앞에서는 "설교 받아쓰기 중입니다. 10분쯤 걸립니다."처럼 무엇을 하는지와 대략 시간을 말씀드린다.
- 문제가 생기면 기술 설명 대신 "영상 파일을 다시 한 번 올려 주시겠어요?"처럼 하실 일만 말씀드린다.

## 1. 영상 찾기

- 올려 주신 파일이나 연결된 폴더에서 동영상 파일(.mp4 .mov .mkv .avi .m4v .wmv 등)을 찾는다. 여러 개면 가장 최근 것을 쓰고, 어떤 영상으로 만드는지 제목만 한 줄 말씀드린다.
- 영상이 없으면: "설교 영상 파일을 이 대화창에 끌어다 놓아 주세요." 라고만 말씀드린다.
- 유튜브 주소만 주시면 `pip install -q yt-dlp` 후 `yt-dlp -f "bv*[height<=1080]+ba/b" --merge-output-format mp4 -o /tmp/shorts/source.mp4 <주소>` 로 받아 본다. 막히면 "유튜브에서 바로 받지 못했습니다. 영상 파일을 올려 주시겠어요?" 라고 말씀드린다.
- 파일이 너무 커서 올라가지 않는다고 하시면, Claude 데스크톱 앱에서 영상이 있는 폴더를 연결해 쓰시도록 한 문장으로 안내한다.

## 2. 도구 준비 (대화마다 처음 한 번)

`/tmp/shorts/setup.sh` 로 아래 내용을 저장하고 `bash /tmp/shorts/setup.sh` 를 실행한다. 이미 `/tmp/shorts/model/model.bin` 이 있으면 건너뛴다.

```bash
#!/bin/bash
# 쇼츠 도구 준비 (처음 한 번, 몇 분 걸림)
set -e
W=/tmp/shorts; mkdir -p $W/fonts $W/model $W/dl
python3 -c "import faster_whisper" 2>/dev/null || pip install -q faster-whisper 2>&1 | tail -1 || pip install -q --break-system-packages faster-whisper
which ffmpeg >/dev/null || (apt-get install -y -qq ffmpeg || pip install -q imageio-ffmpeg)
python3 -c "import PIL" 2>/dev/null || pip install -q pillow

# 한글 글꼴 (나눔고딕)
if [ ! -f $W/fonts/NanumGothicExtraBold.ttf ]; then
  cd $W/dl && pip download -q --no-deps koreanize-matplotlib -d kz
  python3 -m zipfile -e kz/*.whl kz/x && cp kz/x/koreanize_matplotlib/fonts/NanumGothic*.ttf $W/fonts/
fi

# 음성인식 모델 (Whisper small): 공식 Hugging Face 에서 먼저, 막히면 npm 사본(해시 확인)
if [ ! -f $W/model/model.bin ]; then
  if python3 -c "
from faster_whisper import download_model
download_model('small', output_dir='$W/model')" 2>/dev/null; then
    echo "모델: Hugging Face"
  else
    cd $W/dl
    for i in 0 1 2 3; do
      curl -sSf -O https://registry.npmjs.org/@skillninja/shortmovie-telop-model-p$i/-/shortmovie-telop-model-p$i-1.0.0.tgz
      mkdir -p p$i && tar xzf shortmovie-telop-model-p$i-1.0.0.tgz -C p$i
    done
    cp p0/package/{config.json,preprocessor_config.json,tokenizer.json,vocabulary.json} $W/model/
    cat p0/package/model.bin.part0 p1/package/model.bin.part1 p2/package/model.bin.part2 p3/package/model.bin.part3 > $W/model/model.bin
    echo "ca732cb1379efc49417d028465f543d83a39de2c61f3027678de103dc404ce73  $W/model/model.bin" | sha256sum -c - \
      || { rm -f $W/model/model.bin; echo "모델 파일 확인 실패"; exit 1; }
    echo "모델: npm 사본(해시 확인 완료)"
  fi
fi
echo "준비 완료"
```

모델 받기가 둘 다 막히면 목사님께 "처음 설정이 필요합니다. 컴퓨터를 도와주시는 분께 'Claude 설정 > 기능 > 코드 실행 네트워크 허용에 huggingface.co 추가'를 부탁드려 주세요." 라고 말씀드리고 멈춘다.

## 3. 받아쓰기

`/tmp/shorts/transcribe.py` 로 아래 내용을 저장한다.

```python
"""설교 영상 받아쓰기: python3 transcribe.py <영상파일> <작업폴더> [모델폴더]"""
import json, os, subprocess, sys

video, work = sys.argv[1], sys.argv[2]
model_dir = sys.argv[3] if len(sys.argv) > 3 else "small"
os.makedirs(work, exist_ok=True)
wav = os.path.join(work, "audio.wav")
subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", video, "-vn", "-ac", "1",
                "-ar", "16000", wav], check=True)

from faster_whisper import WhisperModel
model = WhisperModel(model_dir, device="cpu", compute_type="int8",
                     cpu_threads=os.cpu_count() or 4)
import wave, numpy as np
with wave.open(wav) as wf:
    audio = np.frombuffer(wf.readframes(wf.getnframes()), np.int16).astype(np.float32) / 32768.0
segments, info = model.transcribe(
    audio, language="ko", beam_size=1, word_timestamps=True, vad_filter=True,
    initial_prompt="설교 말씀입니다. 하나님, 예수님, 성령님, 성도 여러분, 아멘.")

out, lines = [], []
for s in segments:
    words = [{"start": round(w.start, 2), "end": round(w.end, 2), "word": w.word}
             for w in (s.words or [])]
    out.append({"start": round(s.start, 2), "end": round(s.end, 2),
                "text": s.text.strip(), "words": words})
    m, sec = divmod(s.start, 60)
    lines.append(f"[{int(m):02d}:{sec:05.2f} ~ {s.end:.1f}s] {s.text.strip()}")
    print(lines[-1], flush=True)

json.dump(out, open(os.path.join(work, "transcript.json"), "w", encoding="utf-8"),
          ensure_ascii=False, indent=1)
open(os.path.join(work, "transcript.txt"), "w", encoding="utf-8").write("\n".join(lines))
print(f"\n완료: 구간 {len(out)}개, 길이 {info.duration:.0f}초")
```

오래 걸리므로 백그라운드로 돌리고 진행을 확인한다 (1시간 설교면 보통 10~20분).

```bash
cd /tmp/shorts && nohup python3 transcribe.py "<영상 경로>" /tmp/shorts/job /tmp/shorts/model > /tmp/shorts/job.log 2>&1 &
```

1~2분마다 `tail -3 /tmp/shorts/job.log` 로 진행을 본다. 마지막 줄의 시간으로 몇 % 됐는지 목사님께 가끔 짧게 알려 드린다. "완료:" 가 나오면 다음으로.

## 4. 핵심 대목 고르기 (Claude가 직접)

`/tmp/shorts/job/transcript.txt` 를 끝까지 읽는다. 각 줄 맨 앞 [분:초 ~ 끝초] 가 시간이고, 줄 순서(0부터)가 구간 번호다.

기본 3개를 고른다 (목사님이 개수를 말씀하시면 그대로).

- 길이는 30~58초. 문장 처음에서 시작하고 문장 끝에서 끝낸다. 시작은 그 구간의 start, 끝은 마지막 구간의 end를 쓴다.
- 앞뒤 설명 없이 혼자 들어도 뜻이 통하고, 마음에 남는 한 문장으로 끝나는 대목을 고른다. 성경 말씀 + 삶에 적용 + 결론이 한 번에 들어 있으면 가장 좋다.
- 광고·공지, 헌금, 교인 이름이나 개인 사정, 기도 제목, 찬양 부분, 다른 대목과 겹치는 부분은 고르지 않는다.
- 제목은 15자 안팎으로 그 대목의 핵심 메시지를 짧게 (예: "무거운 짐, 혼자 지지 마세요"). 낚시성 표현은 쓰지 않는다.

받아쓰기는 틀린 글자가 있다. 고른 구간의 문장은 앞뒤 뜻, 성경 구절, 교회 용어를 보고 바르게 고쳐서 fixes 에 넣는다. 성경 구절은 개역개정 표현에 맞추고 장·절은 숫자로 쓴다. 확신이 없는 고유명사는 원래 글자를 둔다.

`/tmp/shorts/job/clips.json` 에 저장한다.

```json
{"layout": "card",
 "fixes": {"12": "고친 문장", "13": "고친 문장"},
 "clips": [{"title": "내가 [일어설 수밖에] 없는 이유", "start": 123.4, "end": 178.9}]}
```

layout 은 기본 "card"(파란 배경 카드형): 파란 바탕에 사선으로 기운 진한 남색 띠, 위쪽에 흰 제목(강조 낱말은 민트색), 가운데 설교 화면을 크게, 자막은 흰 둥근 상자 안에 진한 파란 글자로, 설교 화면 아래쪽 끝(파란 배경 바로 위)에 붙여 얼굴을 가리지 않게 한다. 다른 모양을 원하시면 "blur"(원본 화면 전체 + 위아래 흐린 배경) 또는 "crop"(가운데 확대, 원본이 세로 영상일 때도).

card 제목 쓰는 법: 핵심 낱말 한두 개를 [ ] 로 감싸면 민트색이 된다 (예: "내가 [일어설 수밖에] 없는 이유"). 두 줄로 나눌 곳을 정하고 싶으면 "/" 를 넣는다 (예: "내 인생은 / [누구의 손]에 있습니까"). 뜻이 붙은 말이 두 줄로 갈라지지 않게 "/" 를 넣는 편이 좋다. [ ] 와 / 는 화면과 파일 이름에 나오지 않는다.

교회 이름: clips.json 에 "church": "○○교회" 를 넣으면 화면 맨 위에 흰 글자로 나온다. 목사님이 교회 이름을 넣어 달라고 하시면 그 이름을 쓰고, 말씀이 없으면 넣지 않는다.

## 5. 쇼츠 만들기

`/tmp/shorts/make_shorts.py` 로 아래 내용을 저장하고 실행한다. 결과 폴더는 목사님이 받으실 수 있는 곳으로 한다: 연결된 폴더가 있으면 영상 옆의 "쇼츠" 폴더, 없으면 `/mnt/user-data/outputs`.

```python
"""쇼츠 만들기: python3 make_shorts.py <영상파일> <작업폴더> <결과폴더>
작업폴더/transcript.json 과 작업폴더/clips.json 을 읽는다.
clips.json 예:
{"layout": "card",            # card(파란 배경 카드형), blur(전체 화면 + 흐린 배경), crop(가운데 확대)
 "fixes": {"12": "고친 문장"},  # 받아쓰기 오타 고침 (구간 번호: 문장), 없어도 됨
 "clips": [{"title": "무거운 짐을 내려놓으세요", "start": 18.7, "end": 70.9}]}
"""
import json, os, re, subprocess, sys

video, work, outdir = sys.argv[1], sys.argv[2], sys.argv[3]
os.makedirs(outdir, exist_ok=True)
segs = json.load(open(os.path.join(work, "transcript.json"), encoding="utf-8"))
cfg = json.load(open(os.path.join(work, "clips.json"), encoding="utf-8"))
fixes = {int(k): v for k, v in cfg.get("fixes", {}).items()}
layout = cfg.get("layout", "card")
church = cfg.get("church", "").strip()   # 맨 위에 넣을 교회 이름 (없으면 빈칸)

FONT = None
for f in ["/tmp/shorts/fonts/NanumGothicExtraBold.ttf",
          "/usr/share/fonts/truetype/nanum/NanumGothicExtraBold.ttf",
          "/usr/share/fonts/truetype/nanum/NanumGothicBold.ttf"]:
    if os.path.exists(f):
        FONT = f; break
if not FONT:
    out = subprocess.run(["fc-list", ":lang=ko", "file"], capture_output=True, text=True).stdout
    cands = [l.split(":")[0] for l in out.splitlines() if l.strip()]
    FONT = cands[0] if cands else None
if not FONT:
    sys.exit("한글 글꼴이 없습니다. 준비 단계의 글꼴 설치를 다시 하세요.")
FONTDIR = os.path.dirname(FONT)
FAMILY = subprocess.run(["fc-query", "-f", "%{family[0]}", FONT],
                        capture_output=True, text=True).stdout.strip() or "NanumGothic"
if FONT.endswith("NanumGothicExtraBold.ttf"):
    FAMILY = "NanumGothicExtraBold"


def ts(t):
    t = max(t, 0); h = int(t // 3600); m = int(t % 3600 // 60); s = t % 60
    return f"{h}:{m:02d}:{s:05.2f}"


def chunks(text, limit=14):
    """한 줄 14자 안팎으로 끊고, 두 줄씩 묶는다."""
    words, lines, cur = text.split(), [], ""
    for w in words:
        if cur and len(cur) + 1 + len(w) > limit:
            lines.append(cur); cur = w
        else:
            cur = f"{cur} {w}".strip()
    if cur:
        lines.append(cur)
    return ["\\N".join(lines[i:i + 2]) for i in range(0, len(lines), 2)]


def esc(s):
    return s.replace("{", "(").replace("}", ")")


def wrap_title(t, limit=13):
    """제목이 길면 두 줄 길이가 비슷하도록 띄어쓰기에서 나눈다."""
    w = t.split()
    if len(t) <= limit or len(w) < 2:
        return t
    best = min(range(1, len(w)),
               key=lambda i: max(len(" ".join(w[:i])), len(" ".join(w[i:]))))
    return " ".join(w[:best]) + "\\N" + " ".join(w[best:])


GREEN = "&H0098FD00&"   # 제목 강조색 (민트)
BLUE_TXT = "&H00B35500&" # 자막 글자색 (진한 파랑)


def title_card(title):
    """[강조] 표시는 민트색, 나머지는 흰색. '/' 로 줄을 직접 나눌 수 있다."""
    if "/" in title:
        t = "\\N".join(x.strip() for x in title.split("/"))
    else:
        t = wrap_title(re.sub(r"[\[\]]", "", title))
        # 줄바꿈 위치를 강조 표시가 있는 원래 제목에 옮긴다
        plain, marked, out, j = t.replace("\\N", "\n"), title, "", 0
        for ch in plain:
            while j < len(marked) and marked[j] in "[]" :
                out += marked[j]; j += 1
            if ch == "\n":
                out += "\\N"
                if j < len(marked) and marked[j] == " ": j += 1
            else:
                out += marked[j]; j += 1
        out += marked[j:]
        t = out
    t = esc(t)
    t = t.replace("[", "{\\c" + GREEN + "}").replace("]", "{\\c&H00FFFFFF&}")
    return t


def rrect(w, h, r):
    return (f"m {r} 0 l {w-r} 0 b {w} 0 {w} 0 {w} {r} l {w} {h-r} b {w} {h} {w} {h} {w-r} {h} "
            f"l {r} {h} b 0 {h} 0 {h} 0 {h-r} l 0 {r} b 0 0 0 0 {r} 0")


_pil_font = None
def text_w(line, size):
    global _pil_font
    from PIL import ImageFont
    if _pil_font is None or _pil_font.size != size:
        _pil_font = ImageFont.truetype(FONT, size)
    return _pil_font.getlength(line)


def card_sub(t0, t1, part):
    """흰 둥근 상자 + 파란 글자, 한 줄에 상자 하나."""
    SIZE, LH, PADX, BOTTOM = 60, 84, 26, 605 + 930 - 18   # 자막 밑변: 설교 화면 아래쪽 끝(파란 배경 바로 위)
    lines = part.split("\\N")
    top = BOTTOM - LH * len(lines)
    out = []
    for k, ln in enumerate(lines):
        w = int(text_w(ln, SIZE) * 1.0) + PADX * 2
        x, y = 540 - w // 2, int(top + k * LH)
        out.append(f"Dialogue: 1,{t0},{t1},Box,,0,0,0,,{{\\an7\\pos({x},{y})\\p1}}{rrect(w, LH - 6, 18)}")
        out.append(f"Dialogue: 2,{t0},{t1},CardSub,,0,0,0,,{{\\an5\\pos(540,{y + (LH - 6) // 2})}}{esc(ln)}")
    return out


def build_ass(clip, path):
    st, en = clip["start"], clip["end"]
    ev = []
    title = clip.get("title", "").strip()
    if church:
        ev.append(f"Dialogue: 0,{ts(0)},{ts(en - st)},Church,,0,0,0,,{esc(church)}")
    if title and layout == "card":
        ev.append(f"Dialogue: 0,{ts(0)},{ts(en - st)},CardTitle,,0,0,0,,{title_card(title)}")
    elif title:
        ev.append(f"Dialogue: 0,{ts(0)},{ts(en - st)},Title,,0,0,0,,{esc(wrap_title(re.sub(r'[\\[\\]]', '', title).replace('/', ' ')))}")
    for i, s in enumerate(segs):
        if s["end"] <= st or s["start"] >= en:
            continue
        text = re.sub(r"\s+", " ", fixes.get(i, s["text"])).strip()
        if not text:
            continue
        a, b = max(s["start"], st), min(s["end"], en)
        parts = chunks(text, 13 if layout == "card" else 14)
        total = sum(len(p) for p in parts) or 1
        t = a
        for p in parts:
            d = (b - a) * len(p) / total
            if layout == "card":
                ev += card_sub(ts(t - st), ts(t + d - st), p)
            else:
                ev.append(f"Dialogue: 1,{ts(t - st)},{ts(t + d - st)},Sub,,0,0,0,,{esc(p)}")
            t += d
    head = f"""[Script Info]
ScriptType: v4.00+
PlayResX: 1080
PlayResY: 1920
WrapStyle: 2

[V4+ Styles]
Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
Style: Sub,{FAMILY},74,&H00FFFFFF,&H00FFFFFF,&H00000000,&H64000000,1,0,0,0,100,100,0,0,1,6,2,2,60,60,430,1
Style: Title,{FAMILY},86,&H0000E6FF,&H0000E6FF,&H00000000,&H64000000,1,0,0,0,100,100,0,0,1,7,2,8,60,60,190,1
Style: Church,{FAMILY},58,&H00FFFFFF,&H00FFFFFF,&H00000000,&H64000000,1,0,0,0,100,100,4,0,1,0,2,8,60,60,62,1
Style: CardTitle,{FAMILY},84,&H00FFFFFF,&H00FFFFFF,&H00000000,&H00000000,1,0,0,0,100,100,0,0,1,0,0,8,60,60,315,1
Style: CardSub,{FAMILY},60,{BLUE_TXT},{BLUE_TXT},&H00FFFFFF,&H00000000,1,0,0,0,100,100,0,0,1,0,0,5,0,0,0,1
Style: Box,{FAMILY},20,&H00FFFFFF,&H00FFFFFF,&H00FFFFFF,&H00000000,0,0,0,0,100,100,0,0,1,0,0,7,0,0,0,1

[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
"""
    open(path, "w", encoding="utf-8").write(head + "\n".join(ev) + "\n")


BG = os.path.join(work, "card_bg.png")
if layout == "card":
    from PIL import Image, ImageDraw
    import random
    bg = Image.new("RGB", (1080, 1920), (17, 80, 186))
    px = bg.load(); rnd = random.Random(1)
    for y in range(0, 1920, 2):          # 살짝 거친 질감
        for x in range(0, 1080, 2):
            d = rnd.randint(-7, 7)
            c = (17 + d, 80 + d, 186 + d)
            px[x, y] = c
    ImageDraw.Draw(bg).polygon([(0, 256), (1080, 152), (1080, 1695), (0, 1794)], fill=(0, 35, 123))
    bg = bg.convert("RGBA")
    ImageDraw.Draw(bg).rectangle([0, 605, 1079, 605 + 930 - 1], fill=(0, 0, 0, 0))  # 설교 화면 자리
    bg.save(BG)

if layout == "card":
    # 설교 화면을 바탕으로 깔고 배경 그림을 위에 얹는다 (첫 장면부터 얼굴이 보이도록)
    base = ("[0:v]scale=-2:930,crop=1080:930,setsar=1,pad=1080:1920:0:605[fg];"
            "[fg][1:v]overlay=0:0:shortest=1,format=yuv420p,setsar=1[v0]")
elif layout == "crop":
    base = "[0:v]scale=-2:1920,crop=1080:1920,setsar=1[v0]"
else:
    base = ("[0:v]split[a][b];"
            "[a]scale=1080:1920:force_original_aspect_ratio=increase,crop=1080:1920,"
            "boxblur=30:3,eq=brightness=-0.15[bg];"
            "[b]scale=1080:-2[fg];[bg][fg]overlay=(W-w)/2:(H-h)/2,setsar=1[v0]")

made = []
for n, clip in enumerate(cfg["clips"], 1):
    st, en = float(clip["start"]), float(clip["end"])
    if en - st > 59.5:
        en = st + 59.5
        clip["end"] = en
    ass = os.path.join(work, f"clip{n}.ass")
    build_ass(clip, ass)
    safe = re.sub(r'[\\/:*?"<>|\[\]]', "", clip.get("title", "").replace("/", " "))
    safe = re.sub(r"\s+", " ", safe).strip()[:30]
    out = os.path.join(outdir, f"쇼츠{n}_{safe}.mp4" if safe else f"쇼츠{n}.mp4")
    ass_arg = ass.replace("\\", "/").replace(":", "\\:").replace("'", "\\'")
    fc = f"{base};[v0]ass='{ass_arg}':fontsdir='{FONTDIR}'[v]"
    extra = ["-loop", "1", "-i", BG] if layout == "card" else []
    cmd = ["ffmpeg", "-v", "error", "-y", "-ss", f"{st:.2f}", "-t", f"{en - st:.2f}", "-i", video] + extra + ["-t", f"{en - st:.2f}",
           "-filter_complex", fc, "-map", "[v]", "-map", "0:a?",
           "-c:v", "libx264", "-preset", "veryfast", "-crf", "21", "-r", "30",
           "-c:a", "aac", "-b:a", "160k", "-af", "loudnorm=I=-14:TP=-1.5:LRA=11",
           "-movflags", "+faststart", out]
    subprocess.run(cmd, check=True)
    made.append(out)
    print(f"만듦: {out} ({en - st:.0f}초)", flush=True)

print("\n완료:", len(made), "개")
```

```bash
cd /tmp/shorts && python3 make_shorts.py "<영상 경로>" /tmp/shorts/job "<결과 폴더>"
```

다 되면 각 쇼츠의 첫 장면(`-ss 0`)에 설교 화면이 나오는지 확인하고, 한 장면을 `ffmpeg -ss 5 -i <쇼츠> -frames:v 1 -vf scale=360:-1 <그림.png>` 로 뽑아 직접 보고, 자막이 잘리거나 겹치거나 글자가 깨졌는지 확인한다. 문제가 있으면 고쳐서 다시 만든다.

## 6. 전해 드리기

만든 쇼츠 파일을 드리고, 아래처럼 짧게 말씀드린다.

> 쇼츠 3개를 만들었습니다.
> 1. 무거운 짐, 혼자 지지 마세요 (52초) — 설교 12분쯤
> 2. ...
> 자막 글자나 고를 부분을 바꾸고 싶으시면 "2번 자막에서 ○○를 △△로 고쳐줘", "1번을 조금 더 길게"처럼 말씀해 주세요.

고쳐 달라고 하시면 clips.json 만 바꿔서 5단계를 그 쇼츠만 다시 한다 (받아쓰기는 다시 하지 않는다). 유튜브에 올리는 일은 목사님이 직접 하시도록 하고, 대신 올리거나 게시하지 않는다.