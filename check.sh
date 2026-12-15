#!/bin/zsh
set -eu
cd "${0:A:h}"
./build.sh LeafChecks
echo "Run LeafChecks.app for the isolated UI checks. Results go to Check.log."
