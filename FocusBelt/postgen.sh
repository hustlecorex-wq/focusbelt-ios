#!/usr/bin/env bash
# Runs on the CI runner after `xcodegen generate` wrote App/Info.plist (see scripts/ci-build.sh).
# Bakes the Claude key (his Console key, Haiku) into the app from the ANTHROPIC_API_KEY Actions secret. The value never
# touches git; it lives in the repo's Actions secrets and in the built app only.
#
# A missing secret writes nothing: the app then says it has no AI key and lets every reason through.
set -euo pipefail

PLIST="App/Info.plist"
[ -f "$PLIST" ] || { echo "postgen: $PLIST not found"; exit 1; }

if [ -z "${ANTHROPIC_API_KEY:-}" ]; then
  echo "postgen: ANTHROPIC_API_KEY not set, the app will let every reason through"
else
  plutil -replace FBClaudeKey -string "$ANTHROPIC_API_KEY" "$PLIST"
  echo "postgen: FBClaudeKey written"
fi

# The gym (WhatsApp locked) and the school (WhatsApp free), each "lat,lon,radius in metres". Kept
# in Actions secrets: they say where he is during the day, and the build mirror is public.
for pair in FBGym:FB_GYM FBSchool:FB_SCHOOL; do
  key="${pair%:*}"
  var="${pair#*:}"
  if [ -n "${!var:-}" ]; then
    plutil -replace "$key" -string "${!var}" "$PLIST"
    echo "postgen: $key written"
  else
    echo "postgen: $var not set, the app has no such place"
  fi
done
