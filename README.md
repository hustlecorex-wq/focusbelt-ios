# Focus Belt for iPhone

Instagram without the feed, Reels, Explore or Search, and WhatsApp behind a gate. Instagram is
locked with Screen Time and its DMs open inside the app with the rest blocked. WhatsApp stays locked
until you take one breath, say who it is for and why, and an AI model accepts the reason. Then it
opens for 10 minutes, straight into that person's chat, and locks itself again. Five opens a day,
shut before 08:00, and an emergency door that always works after a one minute wait.

This repository is a build mirror. The source lives in a private repository; only the files the
iPhone build needs are copied here, so GitHub's free Mac runners for public repositories can build
it. Nothing here holds a key or a token: signing material and the AI key are GitHub Actions secrets.

- `FocusBelt/` the app and its extensions (XcodeGen `project.yml`)
- `scripts/ci-build.sh` the build script the workflow runs
- `.github/workflows/ios.yml` started by hand only: compile, screens or testflight
