#!/usr/bin/env sh
# Generates matched Android Gradle wrapper/settings on CI via `flutter create`
# in a temporary directory and overlays our clean-room manifest, Gradle build,
# MainActivity, and launcher resources.
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

flutter create --platforms=android --org app.best --project-name best_app "$TMP/skeleton"

cp -n "$TMP/skeleton/android/gradlew" "$ROOT/android/"
cp -n "$TMP/skeleton/android/gradlew.bat" "$ROOT/android/"
chmod +x "$ROOT/android/gradlew"
mkdir -p "$ROOT/android/gradle/wrapper"
cp -rn "$TMP/skeleton/android/gradle/wrapper/"* "$ROOT/android/gradle/wrapper/"
cp -n "$TMP/skeleton/android/settings.gradle.kts" "$ROOT/android/"
cp -n "$TMP/skeleton/android/build.gradle.kts" "$ROOT/android/"
cp -n "$TMP/skeleton/android/gradle.properties" "$ROOT/android/"

echo "Android Gradle wrapper bootstrapped cleanly."
