# Runs inside swift:6.4.4: which functions are left, and where positions are still computed.
set -u
P=PrimeSwift/solution_1/PrimeSwift_1bitStriped_u8; X=experiment/integer-generics; v=$1
cat > /tmp/main.swift <<'M'
let s = PrimeSieve(limit: 1_000_000); s.runSieve(); print(s.primes().count)
M
mkdir -p /tmp/s; cp $X/$v.swift /tmp/s/PrimeSieve.swift; cp /tmp/main.swift /tmp/s/
F="$(cat $X/$v.flags 2>/dev/null)"
swiftc -O -whole-module-optimization -target-cpu native $F /tmp/s/*.swift -o /tmp/s/a && /tmp/s/a
objdump -d --no-show-raw-insn /tmp/s/a | swift demangle --simplified > /tmp/s/asm
echo "by kind: functions, instructions, variable shifts"
awk '/^[0-9a-f]+ <.*>:$/ { f=$0; sub(/^[0-9a-f]+ </,"",f); k=f; gsub(/<[0-9]+>|#[0-9]+|[0-9]+/,"N",k); on = f ~ /PrimeSieve|Dense|mark/; if (on) n[k]++; next }
  on && NF > 1 { i[k]++; if ($0 ~ /\t(shlx|shrx|sarx|btsq?|bts)|(shl|shr|sar)[qlwb]? +%cl|\t(lsl|lsr|lslv|lsrv)[ \t]+[xw][0-9]+, [xw][0-9]+, [xw][0-9]+/) s[k]++ }
  END { for (k in n) printf "%5d %7d %6d  %s\n", n[k], i[k], s[k], substr(k,1,200) }' /tmp/s/asm | sort -k3nr | head -14
swiftc -O -whole-module-optimization -target-cpu native $F -emit-sil /tmp/s/*.swift 2>/dev/null | swift demangle --simplified > /tmp/s/sil
echo "SIL calls left inside Dense functions:"
awk '/^sil / { on = $0 ~ /Dense/ ; next } /^\/\/ / { name=$0 } on && /function_ref/ { sub(/.*function_ref /,""); gsub(/[0-9]+/,"N"); c[$0]++ } END { for (k in c) printf "%6d %s\n", c[k], substr(k,1,200) }' /tmp/s/sil | sort -nr | head -12
