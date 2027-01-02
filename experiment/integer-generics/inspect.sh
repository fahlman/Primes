# usage: inspect.sh SOURCE, inside swift:6.4.4: builds and runs the per-factor timing programs.
set -u
mkdir /tmp/s; cp experiment/integer-generics/$1.swift /tmp/s/PrimeSieve.swift; echo 'PrimeSieve.table(passes: 4001)' > /tmp/s/main.swift
s=$SECONDS
for w in 64 128 256 512; do swiftc -O -whole-module-optimization -target-cpu native -D W$w /tmp/s/*.swift -o /tmp/s/a$w & done; wait
echo "built in $((SECONDS - s)) s"
for n in 1 2 3; do for w in 64 128 256 512; do /tmp/s/a$w; done; done
