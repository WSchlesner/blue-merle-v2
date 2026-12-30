#!/bin/sh
# Host test for the GL web interface calls. Needs lua5.1 and lua-cjson.
cd "$(dirname "$0")/.." && lua5.1 tests/gl_rpc_test.lua
