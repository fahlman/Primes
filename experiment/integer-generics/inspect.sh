# Runs inside swift:6.4.4: where the code for AMD's newer processors uses 512-bit registers.
set -u
P=PrimeSwift/solution_1/PrimeSwift_1bitStriped_u8; X=experiment/integer-generics
echo 'let s = PrimeSieve(limit: 1_000_000); s.runSieve(); print(s.primes().count)' > /tmp/main.swift
one() { # name, source, flags
  mkdir -p /tmp/$1; cp $2 /tmp/$1/PrimeSieve.swift; cp /tmp/main.swift /tmp/$1/
  timeout 100 swiftc -O -whole-module-optimization -target-cpu znver4 ${3:-} /tmp/$1/*.swift -o /tmp/$1/a || { echo "$1 failed"; return; }
  objdump -d --no-show-raw-insn /tmp/$1/a > /tmp/$1/raw
  { echo "== $1"; awk '/^[0-9a-f]+ <.*>:$/ { f=$2; on=f ~ /PrimeSieve/; k=f; sub(/Z.*/,"",k); next } on { i[k]++; if (/zmm/) z[k]++; if (/zmm/) m[k" "$2]++ }
    END { for (k in z) printf "%6d of %6d zmm in %s\n", z[k], i[k], k; for (k in m) if (m[k] > 40) printf "       %5d %s\n", m[k], k }' /tmp/$1/raw | sort | cut -c1-180; } > /tmp/$1/out; }
one merged $P/Sources/PrimeSieveSwift/PrimeSieve.swift & one always $X/always.swift & one noslp $X/whole.swift "-Xllvm -vectorize-slp=false" & one whole $X/whole.swift & wait
cat /tmp/{merged,always,noslp,whole}/out
awk '/^[0-9a-f]+ <.*>:$/ { on = /markGroups/; h=$0; n=0; next } on && /zmm/ && !(h in s) { if (++n == 1 && c < 1) { s[h]; c++; print h; p=90 } } p > 0 { print; p-- }' /tmp/always/raw
echo ==== start; awk '/^[0-9a-f]+ <.*>:$/ { on = /markStart/; h=$0; next } on && /zmm/ && c < 1 { c++; print h; p=50 } p > 0 { print; p-- }' /tmp/always/raw
echo ==== tail; awk '/^[0-9a-f]+ <.*>:$/ { on = /markTail/; h=$0; next } on && /zmm/ && c < 1 { c++; print h; p=50 } p > 0 { print; p-- }' /tmp/always/raw
