# Twin launch film

`Twin-Launch.mp4` (a smaller copy is in [`../media/film.mp4`](../media/film.mp4)): 33 seconds, 1920 × 1080, 60 fps, stereo. Code makes the picture and the sound. There are no clips or samples.

## Render

```bash
python3 -m venv .venv && .venv/bin/pip install -r requirements.txt
npm install
swift export-icons.swift
./render.sh
```

The icons come from this Mac, so ChatGPT and Claude must be installed.

After a change in `score.py` only, run `./render.sh sound`. It keeps the picture.

`render.sh` draws four parts at the same time, joins them with the sound and runs `check.py`. Results: `proof/check.json` and `proof/frames.png`.

## Change

| File | Contents |
| --- | --- |
| `cues.json` | All times, in seconds. Picture and sound both read it. |
| `scenes.js` | The seven scenes and all headlines. |
| `mac.js` | Windows, menu bar, Twin's list and dialog. Sizes and words follow `../Sources`. |
| `kit.js` | Drawing helpers and colours. |
| `score.py` | Soft music and quiet sound effects. `ECHO` and `ECHO_SECONDS` set the room. |
| `export-icons.swift` | Writes `icons/` again after an icon change. |

Look at single pictures: `node film.js stills 9.9 14.9` writes them to `work/`.
