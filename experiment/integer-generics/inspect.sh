# usage: inspect.sh SOURCE, inside swift:6.4.4: the time of each part of a pass.
set -u
mkdir /tmp/s; cp experiment/integer-generics/$1.swift /tmp/s/PrimeSieve.swift; echo 'PrimeSieve.pieces(passes: 20001)' > /tmp/s/main.swift
swiftc -O -whole-module-optimization -target-cpu native /tmp/s/*.swift -o /tmp/s/a && for n in 1 2 3 4; do /tmp/s/a; done
