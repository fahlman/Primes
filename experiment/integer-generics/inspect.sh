# usage: inspect.sh SOURCE, inside swift:6.4.4: the time of each factor, merged and new, built for a processor without AVX.
set -u
P=PrimeSwift/solution_1/PrimeSwift_1bitStriped_u8; X=experiment/integer-generics; c=westmere
for v in merged $1; do
  d=/tmp/$v; mkdir $d; [ $v = merged ] && s=$P/Sources/PrimeSieveSwift/PrimeSieve.swift || s=$X/$v.swift
  { echo 'import Foundation'; cat $s $X/perfactor.txt; [ $v = merged ] && cat $X/perfactor-merged.txt; } > $d/PrimeSieve.swift; echo "PrimeSieve.table(\"$v\", passes: 4001)" > $d/main.swift
  swiftc $(cat $X/$1.flags) -O -whole-module-optimization -target-cpu $c $d/*.swift -o $d/a 2>&1 | grep error: | head -3 &
done; wait
for n in 1 2 3; do for v in merged $1; do /tmp/$v/a; done; done
