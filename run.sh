#!/bin/sh
set -e

make
cd dist
npx --yes live-server
