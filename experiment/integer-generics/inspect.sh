# usage: inspect.sh SOURCE, inside swift:6.4.4: builds for the leaderboard's other processors, and compares with the merged version.
set -u
P=PrimeSwift/solution_1/PrimeSwift_1bitStriped_u8; X=experiment/integer-generics
[ "$(uname -m)" = x86_64 ] && cpus="westmere znver1 skylake" || cpus="cortex-a72"
f=$(cat $X/$1.flags 2>/dev/null)
for c in $cpus; do
  d=/tmp/$c; mkdir -p $d
  one() { swiftc -O -whole-module-optimization -target-cpu $c $4 $2 $3 -o $d/$1 2>&1 | grep error: | head -3; }
  # A small timing loop in place of the package's program, the same for both.
  cat > $d/main.swift <<'M'
import Foundation
let start = DispatchTime.now().uptimeNanoseconds
var passes = 0
while DispatchTime.now().uptimeNanoseconds - start < 2_000_000_000 { let s = PrimeSieve(limit: 1_000_000); s.runSieve(); passes += 1 }
print(passes / 2)
M
  s=$SECONDS; one new $X/$1.swift $d/main.swift "$f"; echo "cpu $c: built in $((SECONDS - s)) s, peak memory of all builds so far $(( $(cat /sys/fs/cgroup/memory.peak) / 1000000 )) MB"
  one merged $P/Sources/PrimeSieveSwift/PrimeSieve.swift $d/main.swift "" & one verify $X/$1.swift $P/Tools/Verify.swift "$f" & wait
  echo "cpu $c: $($d/verify 2>&1 | grep -c Passed) of 2 checks passed"
  [ $c = westmere ] && echo "cpu $c: $(objdump -d --no-show-raw-insn $d/new | awk '/^[0-9a-f]+ <.*>:$/ { on = /PrimeSieve|main/ } on && /[yz]mm/ { n++ } END { print n + 0 }') instructions wider than 128 bits"
  for n in 1 2 3; do echo "speed $c merged $($d/merged) new $($d/new)"; done
done
