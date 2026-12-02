#!/usr/bin/env bash

# This script formats the codebase using Prettier.
# Usage: ./scripts/format.sh

# Pin Prettier, because formatting output differs between minor releases (for
# example how blank lines inside fenced code blocks are handled). CI installs
# this exact version, so using another one locally produces a diff that fails
# the `check-format-rules` job.
PRETTIER_VERSION="3.10.1"

# Check if Prettier is installed
if ! command -v prettier &> /dev/null; then
  echo "Prettier could not be found. Please install it. For more information visit https://prettier.io/docs/install"
  echo "npm install -g prettier@${PRETTIER_VERSION}"
  exit 1
fi

INSTALLED_VERSION="$(prettier --version)"
if [[ "$INSTALLED_VERSION" != "$PRETTIER_VERSION" ]]; then
  echo "Prettier ${INSTALLED_VERSION} is installed, but this repository formats with ${PRETTIER_VERSION}."
  echo "Different Prettier versions format some files differently, which fails CI."
  echo "npm install -g prettier@${PRETTIER_VERSION}"
  exit 1
fi

# Format the codebase using Prettier
echo "Formatting codebase with Prettier..."
prettier --write .
