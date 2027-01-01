# Releasing Glyo

`make release` builds a universal Glyo, signs it with Developer ID, notarizes and staples the DMG, and writes a signed Sparkle update feed. It never uploads, pushes or publishes anything. Those steps are done by hand, at the end of this page.

## One-time setup (Ashik)

These involve your Apple ID, passwords and keys, so only you do them. Nobody else ever sees the passwords or the private key.

1. **Developer ID certificate.** Xcode → Settings → Accounts → select your team → Manage Certificates… → **+** → **Developer ID Application**.
   If Xcode says "This operation can only be performed by the Account Holder" (it can misread an Individual account's role), make it on the website instead: create a key and request with `openssl req -new -newkey rsa:2048 -nodes`, upload the request at developer.apple.com → Certificates → **+** → Developer ID Application (G2 Sub-CA), download the `.cer`, then `security import` the key and the certificate into the login keychain and delete the key file. (Done this way on Nov 20, 2026; valid until Dec 20, 2027.)
   Check it worked: `security find-identity -v -p codesigning` lists a "Developer ID Application" line.
2. **Notarization: sign in to Xcode.** Xcode → Settings → Accounts → **+** → Apple Account. The release script asks Xcode to sign the app with Developer ID and send it to Apple's notary service with that account (`Config/ExportOptions-DeveloperID.plist`), so no password is stored for it. If Xcode later says "No Accounts", remove the account there and sign in again.
   *Optional:* a `glyo-notary` notarytool profile (`xcrun notarytool store-credentials glyo-notary --apple-id "<your Apple ID email>" --team-id HVFYWZDVQH`, with an app-specific password) also notarizes the DMG itself. Without it only the app inside is notarized, which is what Gatekeeper checks when Glyo opens. (On Nov 20 and Dec 3, 2026 Apple refused the app-specific passwords with HTTP 401, so 1.0.0 shipped without it.)
3. **Update signing key.** Run Sparkle's key tool once (after `make build` has downloaded Sparkle):
   ```sh
   "$(find build -path '*artifacts/sparkle/Sparkle/bin/generate_keys' | head -1)"
   ```
   Glyo's key lives under the Keychain account name `glyo` (add `--account glyo` to every `generate_keys` call; the release script passes it to `generate_appcast`). It saves the private key in your Keychain and prints a public key. Put that public key in `Config/Glyo.xcconfig`:
   ```
   GLYO_SPARKLE_PUBLIC_KEY = <the printed public key>
   ```
   Back up the private key (`generate_keys -x glyo-update-key.txt`, then store the file somewhere safe and delete it). If it's lost, existing copies of Glyo can never update again.
4. **GitHub.** Create the public repository `foreignerfromjupiter/glyo` and push `main`. Then create a branch `gh-pages` holding just `appcast.xml`, and turn on Pages (Settings → Pages → Deploy from branch → `gh-pages`, `/ (root)`). The feed address Glyo checks is `https://foreignerfromjupiter.github.io/glyo/appcast.xml` (`GLYO_FEED_URL` in `Config/Glyo.xcconfig`).

## Each release

1. Raise `MARKETING_VERSION` (for example 1.0.1) **and** `CURRENT_PROJECT_VERSION` (always +1) in `Config/Glyo.xcconfig`. Sparkle compares the second one.
2. Write `docs/release-notes/<version>.md`. It's shown in the update window.
3. Run:
   ```sh
   APPCAST=path/to/gh-pages/appcast.xml make release
   ```
   Leave out `APPCAST` for the very first release. The script stops at the first problem and says which step failed. A dry run that needs no certificates is `make release-dry`.
4. Install `build/release/Glyo-<version>.dmg` on your Mac and check that it opens with no warning.

### A test build first

Steps 1 to 4 are also how Ashik gets a build to try before it's out: they publish nothing. The version has to be raised first, or the DMG calls itself the version that's already out. Ashik follows part 1 of that version's checklist in `docs/testing.md` (a copy of the settings first, then the DMG over the installed Glyo; same Developer ID and bundle ID, so settings and permissions stay).

Then publish **that same file**. If anything changes after the test, raise `CURRENT_PROJECT_VERSION` again before building: Sparkle only offers a higher number, so Ashik's Mac would stay on the test build.

## Publishing (by hand)

1. Tag the commit: `git tag v<version>` and push the tag.
2. On GitHub, create a release for the tag `v<version>`, paste the release notes, and attach `build/release/Glyo-<version>.dmg`. The file name must match, because the feed points at `releases/download/v<version>/Glyo-<version>.dmg`.
3. Copy `build/release/appcast.xml` into the `gh-pages` branch, commit and push. Copies of Glyo see the update within a day (or right away with **Check for Updates…**).
4. Homebrew: in the tap repo `ForeignerfromJupiter/homebrew-glyo`, set `version` and `sha256` in `Casks/glyo.rb` (`shasum -a 256 build/release/Glyo-<version>.dmg`), commit and push. Check with `brew audit --cask --online foreignerfromjupiter/glyo/glyo`; Homebrew 7 needs `brew tap` and `brew trust --cask` first (set `XDG_CONFIG_HOME` to a temporary folder to leave your own trust list alone). Since the cask says `auto_updates true`, Homebrew users also get Sparkle updates; the cask only matters for new installs.

## What the script checks

- Both Apple Silicon and Intel code are in the app (`lipo`).
- Every part is signed by your team, with the hardened runtime and a secure timestamp. Sparkle's helpers are signed inside out, as Sparkle's docs describe.
- The Apple events entitlement is present (Now Playing, browser tabs, video seek).
- The version in the app matches `Config/Glyo.xcconfig`, and the update key is set.
- Apple notarized the app, the ticket is stapled, and Gatekeeper accepts it (and the DMG too, when the optional `glyo-notary` profile exists).

## The website

`site/` is the download page. It shares the `gh-pages` branch with the update feed, so copy the contents of `site/` next to `appcast.xml` and `.nojekyll`, and never delete or change those two: every installed Glyo reads `appcast.xml`. The page reads the newest version and its download link from that same feed, so a release needs no change to the page.

The ring recording is made with `scripts/recording/take.sh`.
