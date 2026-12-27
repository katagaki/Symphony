#!/bin/sh
set -eu
cd "${CI_PRIMARY_REPOSITORY_PATH:-$(dirname "$0")/..}"
: "${GOOGLE_IOS_CLIENT_ID:?Set GOOGLE_IOS_CLIENT_ID in the Xcode Cloud workflow}"
: "${GITHUB_CLIENT_ID:?Set GITHUB_CLIENT_ID in the Xcode Cloud workflow}"

prefix=${GOOGLE_IOS_CLIENT_ID%.apps.googleusercontent.com}
case "$prefix" in
    ""|*[!A-Za-z0-9-]*|"$GOOGLE_IOS_CLIENT_ID") echo "Invalid GOOGLE_IOS_CLIENT_ID" >&2; exit 1 ;;
esac
case "$GITHUB_CLIENT_ID" in
    *[!A-Za-z0-9_-]*) echo "Invalid GITHUB_CLIENT_ID" >&2; exit 1 ;;
esac

umask 077
printf 'GOOGLE_IOS_CLIENT_PREFIX = %s\nGITHUB_CLIENT_ID = %s\n' "$prefix" "$GITHUB_CLIENT_ID" > OAuth.generated.xcconfig
