# usage: inspect.sh SOURCE, inside swift:6.4.4: builds and runs the per-factor timing programs, two at a time to save memory.
set -u
mkdir /tmp/s; cp experiment/integer-generics/$1.swift /tmp/s/PrimeSieve.swift; echo 'PrimeSieve.table(passes: 4001)' > /tmp/s/main.swift
s=$SECONDS
one() { swiftc -enable-experimental-feature BuiltinModule -O -whole-module-optimization -target-cpu native -D W$1 /tmp/s/*.swift -o /tmp/s/a$1 || echo "BUILD FAILED $1"; }
one 256 & one 64 & wait; echo "built in $((SECONDS - s)) s"
for n in 1 2 3; do /tmp/s/a64; /tmp/s/a256; done
one 512 & one 128 & wait; echo "built in $((SECONDS - s)) s"
for n in 1 2 3; do /tmp/s/a128; /tmp/s/a512; done
