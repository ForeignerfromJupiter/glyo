# Glyo videos: scripts and shot list (draft, nothing made yet)

Two videos from one set of recordings.

| | Short | Introduction |
|---|---|---|
| Shape | Vertical, 1080 × 1920 | Wide, 1920 × 1080 |
| Length | 25 seconds | 92 seconds |
| For | YouTube Shorts, Reels, X | YouTube, README, launch posts |
| Job | Make someone feel the difference | Show what Glyo does and why to trust it |
| Sound | Music, big captions, no voice | Voice, light music, captions |

**The idea for both:** open on the problem, not the logo. Everyone with a mouse on a Mac knows the jerky scroll. Show it, then show the same page with Glyo.

**What's real and what's drawn:** scrolling, the ring, volume and Settings are real recordings of Glyo. The mouse, titles, captions and ending are animated from Glyo's own artwork.

## Short (25 seconds)

| Time | On screen | Caption |
|---|---|---|
| 0:00–0:03 | A long page jumping, step by step | A mouse on a Mac scrolls like this. |
| 0:03–0:07 | The same page gliding to a stop | With Glyo, it scrolls like this. |
| 0:07–0:14 | A button is held on the drawn mouse. The ring opens, the pointer moves to an app, it opens | Hold a button. Move. Let go. |
| 0:14–0:18 | Pointer over a video, wheel turns, the volume changes | The wheel is your volume. |
| 0:18–0:21 | Four differently shaped mice, one after another | Works with most mice. |
| 0:21–0:25 | Icon, name and address | Glyo. Download it free. |

## Introduction (92 seconds)

| Time | On screen | Voice |
|---|---|---|
| 0:00–0:09 | A page moving smoothly, then the same page jumping | On a trackpad, scrolling feels like touching the page. Plug in a mouse, and it feels like this. |
| 0:09–0:16 | Icon draws itself, then the name | This is Glyo. A small, free app that makes any mouse feel at home on a Mac. |
| 0:16–0:31 | Slow scroll, then a hard spin. The Feel page, with the curve changing | Glyo turns each click of the wheel into a smooth scroll that glides and settles. Go slowly, and it stays precise. Spin it, and it travels. Pick a feel, or tune your own. |
| 0:31–0:43 | The drawn mouse with its labels. A button opens Mission Control | Your extra buttons get real jobs too. Click, double-click, hold, or hold and drag. Open Mission Control, switch apps, or run a shortcut. |
| 0:43–0:58 | The ring opens. An app is picked. Then an app's windows fan out | This is the action ring. Hold a button, and your apps and actions open around the pointer. Move toward one, and let go. Rest on an app, and its windows fan out. |
| 0:58–1:07 | Pointer over a video: volume, then skipping | Watching something in your browser? The wheel over the player changes the volume. A side wheel skips back and forward. |
| 1:07–1:18 | Devices page with the MX Master 3S | On advanced mice like the MX Master 3S, Glyo goes even further, with the gesture button, the wheel and the sensor speed. |
| 1:18–1:27 | Four differently shaped mice line up, then three words: free, open source, no tracking | And Glyo works with most mice, whatever the brand. It's free, it's open source, and it never tracks you. |
| 1:27–1:32 | Icon, name, Download, address | Download Glyo, and enjoy your mouse again. |

End card: `foreignerfromjupiter.github.io/glyo`, macOS 14 or later.

### Voice

Ashik chose an AI voice (Dec 24): ElevenLabs, "Angelica", model `eleven_v4`. The script spells the name "Gly-oh" so it's said that way. It's joined from three takes and fits every shot. Ashik loves this voice, so keep it. The draft and its word timings are in `build/video/` (not in git).

**The draft is for private use only.** It was made on ElevenLabs' free plan, which has [no commercial licence and requires a credit when shared](https://elevenlabs.io/docs/help-center/legal/can-i-publish-the-content-i-generate-on-the-platform). Audio made before upgrading isn't covered either, so for a commercial licence the final voice has to be generated again on a paid plan.

### Links on YouTube

- **Introduction:** the download link goes in the description and a pinned comment, where links are normally clickable.
- **Short:** links in a Short's description and comments [aren't clickable](https://support.google.com/youtube/answer/13748639), so the address is on screen, and the Short points to the introduction as its related video.

## What Ashik records (Screen Studio)

Record the whole display, not one window, or the ring may be missing. Turn off automatic zoom, and turn on Do Not Disturb. Leave 2 still seconds at the start and end of each clip.

1. **Jerky scroll, 10 s.** Press ⌃⌥⌘G to pause Glyo. Scroll a long page slowly, then fast.
2. **Glyo scroll, 15 s.** Press ⌃⌥⌘G again. Same page, same place: slowly, then one hard spin, and let it glide to a full stop.
3. **Ring, 15 s.** Open the ring and pick an app. Do it twice.
4. **App fan, 10 s.** Open the ring, rest on an app until its windows fan out, and pick one.
5. **Video, 15 s.** In a browser, wheel over the player for volume, then the thumb wheel to skip.
6. **Button, 5 s.** Press the button that opens Mission Control, then close it.

**Before recording:**
- Use a page and apps with nothing private on screen: no Slack messages, client files, email or bookmarks bar. The fan shows real window titles, so check those too.
- For the video clip, use your own video or an openly licensed one such as Big Buck Bunny (CC BY, needs a credit). Not Netflix or someone's YouTube video.
- Record clip 2 with the glide you picked in Compare.

Settings screens don't need recording: Glyo can save its own window as an image.

## Claims to keep honest

- Glyo is for any mouse; Logitech is the bonus (Ashik, Dec 24). Name the MX Master 3S for the Logitech extras, because that's where they're tested. The G304 is the only other mouse tested, so say "most mice", never "every mouse".
- Say "side wheel", not "thumb wheel": skipping works with any mouse that has a sideways wheel.
- Draw the four mice as plain shapes, not real brands.
- Don't say "exactly like a trackpad". The Trackpad slow-down is a choice in 1.0.3; Classic is the default.
- Don't show or name other mouse apps, including Logitech's own (Ashik, Dec 24). The video doesn't say "Logitech" either: it says "advanced mice like the MX Master 3S".
- No Logitech logo or product photo. Use Glyo's own drawing.

## Clips already recorded (Dec 24)

- **Action ring:** `build/video/ring-master.mov` (5K, 12 s): ring opens, More fans out, Dictionary is picked and opens. Made with `scripts/recording/take.sh`; the ring is Glyo's own, the pointer is moved by a script. This can stand in for the ring clip on the list above.
- Scrolling, buttons, videos and the Devices page still need a real mouse in a real hand.
