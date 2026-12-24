# Video drafts

`video.html` draws any moment of either video from clip frames, Glyo's own artwork and captions. `render.mjs` captures it frame by frame and encodes it. Inputs and results are in `build/video/` (not in git).

1. Record the clips with `scripts/recording/take.sh` and `scripts/recording/scroll/`.
2. Put 30 fps JPEG frames of each clip in `build/video/edit/frames/<clip>/0001.jpg…` and the captions in `build/video/edit/captions.json` (`[{text, start, end}]`).
3. `PLAYWRIGHT=<node_modules with playwright> CHROME=<chrome-headless-shell> node scripts/video/render.mjs intro OUT.mp4 build/video/edit VOICE.m4a` (or `short OUT.mp4 build/video/edit`). A sixth argument such as `2,7,13` renders only those seconds as stills.

Crops (width:height:x:y in the 5088 × 2862 recordings): raw 2200:1402:240:730, glyo 2200:1402:2600:730, ring 3000:1688:1162:300, ringv 1278:1278:1860:438, settings pages 3480:1958:804:540.

The video player scene is drawn, not recorded: it stands in until there's a real clip.
