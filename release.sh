#!/bin/bash

# Usage: ./release.sh v1.2.0 "Fixed boot issue"

VERSION=$1
NOTES=$2
RELEASE_FOLDER="releases/$VERSION"  # adjust path as needed

if [ -z "$VERSION" ]; then
  echo "Usage: ./release.sh v1.2.0 \"Release notes\""
  exit 1
fi

echo "Creating release $VERSION..."
gh release create "$VERSION" "$RELEASE_FOLDER"/* \
  --title "$VERSION" \
  --notes "$NOTES"

echo "Done! https://github.com/$(gh repo view --json nameWithOwner -q .nameWithOwner)/releases/tag/$VERSION"
