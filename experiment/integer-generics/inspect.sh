# usage: inspect.sh SOURCE, inside swift:6.4.4: builds and runs the per-factor timing program.
set -u
mkdir /tmp/s; cp experiment/integer-generics/$1.swift /tmp/s/PrimeSieve.swift; echo 'PrimeSieve.table(passes: 4001)' > /tmp/s/main.swift
s=$SECONDS; swiftc -enable-experimental-feature BuiltinModule -O -whole-module-optimization -target-cpu native /tmp/s/*.swift -o /tmp/s/a 2>&1 | grep error: | head; echo "built in $((SECONDS - s)) s, peak memory $(cat /sys/fs/cgroup/memory.peak 2>/dev/null)"
for n in 1 2 3; do /tmp/s/a; done
