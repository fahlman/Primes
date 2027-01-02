# usage: inspect.sh SOURCE, inside swift:6.4.4: how long the compiler takes, and in which stage.
set -u
P=PrimeSwift/solution_1/PrimeSwift_1bitStriped_u8; X=experiment/integer-generics
[ "$1" = merged ] && f=$P/Sources/PrimeSieveSwift/PrimeSieve.swift || f=$X/$1.swift
mkdir /tmp/s; cp "$f" /tmp/s/PrimeSieve.swift
echo 'let s = PrimeSieve(limit: 1_000_000); s.runSieve(); print(s.primes().count)' > /tmp/s/main.swift
t() { n=$1; shift; s=$(date +%s%N); timeout 200 "$@" > /tmp/log 2>&1; c=$?; e=$(date +%s%N); echo "time $n: $(( (e - s) / 1000000 )) ms, exit $c"; }
O="-O -whole-module-optimization -target-cpu native"
t "warm up" swiftc -typecheck /tmp/s/PrimeSieve.swift
t "to SIL" swiftc $O -emit-sil /tmp/s/*.swift -o /tmp/s/sil
t "to LLVM IR before its passes" swiftc $O -emit-irgen /tmp/s/*.swift -o /tmp/s/ir
t "whole program" swiftc $O /tmp/s/*.swift -o /tmp/s/a
t "whole program again" swiftc $O /tmp/s/*.swift -o /tmp/s/a
/tmp/s/a; wc -l /tmp/s/sil /tmp/s/ir | head -2
