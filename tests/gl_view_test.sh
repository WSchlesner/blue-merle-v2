#!/bin/sh
# Host test for the page in GL's web interface. Needs node.
cd "$(dirname "$0")/.." && node tests/gl_view_test.js
