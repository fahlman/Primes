# Runs inside swift:6.4.4 on arm64: how the code for the two versions differs.
set -u
P=PrimeSwift/solution_1/PrimeSwift_1bitStriped_u8; X=experiment/integer-generics
echo 'let s = PrimeSieve(limit: 1_000_000); s.runSieve(); print(s.primes().count)' > /tmp/main.swift
one() { mkdir -p /tmp/$1; cp $2 /tmp/$1/PrimeSieve.swift; cp /tmp/main.swift /tmp/$1/
  swiftc -O -whole-module-optimization -target-cpu native /tmp/$1/*.swift -o /tmp/$1/a && objdump -d --no-show-raw-insn /tmp/$1/a > /tmp/$1/raw
  awk '/^[0-9a-f]+ <.*>:$/ { on=/PrimeSieve/; next } on && NF > 1 { c[$2]++ } END { for (k in c) print k, c[k] }' /tmp/$1/raw | sort > /tmp/$1/ops; }
one merged $P/Sources/PrimeSieveSwift/PrimeSieve.swift & one best $X/best.swift & wait
echo "instruction merged best"; join -a1 -a2 -e0 -o 0,1.2,2.2 /tmp/merged/ops /tmp/best/ops | sort -k2nr | head -45
loop() { awk -v k="$2" '/^[0-9a-f]+ <.*>:$/ { on=/PrimeSieve/ } on { l[++n]=$0; if (index($0, k)) { hit=n } } END { for (i=hit-70;i<=hit+14;i++) print l[i] }' /tmp/$1/raw; }
# p = 113: its group is 904 bytes; p = 37: 296 bytes.
for v in merged best; do echo "== $v, step 296"; loop $v ", #0x128" | cut -c1-90 | tail -84; done
