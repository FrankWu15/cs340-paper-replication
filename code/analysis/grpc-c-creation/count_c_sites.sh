#!/bin/bash
# Count thread creation sites in gRPC-C (the gRPC-C row of the paper's Table 2)
# Usage: count_c_sites.sh <grpc source root>
set -u
R=${1:?need grpc source dir}
cd "$R" || exit 9

echo "## 1. Physical thread creation APIs (strict rule)"
echo "pthread_create:"
grep -rn "pthread_create" src include --include=*.c --include=*.cc --include=*.h --include=*.hpp 2>/dev/null | grep -v third_party | sed 's/^/  /'
echo "CreateThread:"
grep -rn "CreateThread" src include --include=*.c --include=*.cc --include=*.h --include=*.hpp 2>/dev/null | grep -v third_party | sed 's/^/  /'
echo "std::thread constructors (product code under src/):"
grep -rn "std::thread(\|new std::thread" src --include=*.cc --include=*.h 2>/dev/null | grep -v third_party | sed 's/^/  /'

echo
echo "## 2. Call sites of gRPC's own thread wrapper gpr_thd_new"
grep -rn "gpr_thd_new" src --include=*.c --include=*.cc --include=*.h 2>/dev/null | grep -v third_party | sed 's/^/  /'

echo
echo "## 3. Line counts (.c/.cc/.h/.hpp)"
cnt(){ find "$1" -type f \( -name "*.c" -o -name "*.cc" -o -name "*.h" -o -name "*.hpp" \) -print0 2>/dev/null | xargs -0 cat 2>/dev/null | wc -l; }
echo "src/all      $(cnt src)"
echo "src/core     $(cnt src/core)"
echo "src/cpp      $(cnt src/cpp)"
echo "include      $(cnt include)"
echo "src+include  $(( $(cnt src) + $(cnt include) ))"
