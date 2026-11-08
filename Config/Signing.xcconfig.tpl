// Copy to Signing.xcconfig (git-ignored) or run scripts/setup-signing.sh.
// Every dev build must use the same identity so macOS keeps the Accessibility grant.
CODE_SIGN_STYLE = Manual
CODE_SIGN_IDENTITY = Apple Development
DEVELOPMENT_TEAM = __TEAM_ID__
