# Runs inside swift:6.4.4: the code made for AMD's newer processors, without running it.
set -u
P=PrimeSwift/solution_1/PrimeSwift_1bitStriped_u8; X=experiment/integer-generics
echo 'let s = PrimeSieve(limit: 1_000_000); s.runSieve(); print(s.primes().count)' > /tmp/main.swift
one() { mkdir -p /tmp/$1; cp $2 /tmp/$1/PrimeSieve.swift; cp /tmp/main.swift /tmp/$1/
  swiftc -O -whole-module-optimization -target-cpu $3 /tmp/$1/*.swift -o /tmp/$1/$3 && objdump -d --no-show-raw-insn /tmp/$1/$3 | swift demangle --simplified > /tmp/$1/$3.asm
  awk -v n="$1 $3" '/^[0-9a-f]+ <.*>:$/ { on = /PrimeSieve/; next } on { i++; if (/zmm/) z++; if (/ymm/) y++; if (/xmm/) x++; if (/zmm.*\(.*\)$/ || /vmov.*zmm[0-9]+,.*\(/) zs++ } END { printf "%s: %d instructions, zmm %d (stores %d), ymm %d, xmm %d\n", n, i, z, zs, y, x }' /tmp/$1/$3.asm; }
one merged $P/Sources/PrimeSieveSwift/PrimeSieve.swift znver4 & one whole $X/whole.swift znver4 & wait
one merged $P/Sources/PrimeSieveSwift/PrimeSieve.swift graniterapids & one whole $X/whole.swift graniterapids & wait
echo "== whole, factor 7, znver4"; awk '/^[0-9a-f]+ <.*Dense<7>|^[0-9a-f]+ <.*#7>/ { on=1 } /^$/ { on=0 } on' /tmp/whole/znver4.asm | head -120
grep -E '^[0-9a-f]+ <.*Dense' /tmp/whole/znver4.asm | head -4
echo "== merged, wide groups, znver4"; awk '/^[0-9a-f]+ <.*markWideGroups/ { on=1 } /^$/ { on=0 } on' /tmp/merged/znver4.asm | head -150
grep -E '^[0-9a-f]+ <.*mark' /tmp/merged/znver4.asm
