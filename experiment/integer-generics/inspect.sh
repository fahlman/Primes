# usage: inspect.sh SOURCE, inside swift:6.4.4: builds and runs the per-factor timing program.
set -eu
mkdir /tmp/s; cp experiment/integer-generics/$1.swift /tmp/s/PrimeSieve.swift; echo 'PrimeSieve.table(passes: 4001)' > /tmp/s/main.swift
s=$SECONDS; swiftc -O -whole-module-optimization -target-cpu native /tmp/s/*.swift -o /tmp/s/a; echo "built in $((SECONDS - s)) s"
/tmp/s/a; /tmp/s/a
