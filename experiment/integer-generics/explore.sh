# Runs inside swift:6.4.4. A shell script because it only starts compilers and the built programs.
set -u
P=PrimeSwift/solution_1/PrimeSwift_1bitStriped_u8; X=experiment/integer-generics; O=/tmp/out; mkdir -p $O
build() { # name, source, extra flags
  rm -rf /tmp/$1; cp -a $P /tmp/$1; cp "$2" /tmp/$1/Sources/PrimeSieveSwift/PrimeSieve.swift
  # The sieve alone first, to time its own compilation.
    flags=""; for f in ${3:-}; do flags="$flags -Xswiftc $f"; done
  swift build -c release --package-path /tmp/$1 -Xswiftc -O -Xswiftc -whole-module-optimization -Xswiftc -target-cpu -Xswiftc native $flags > $O/$1.log 2>&1 \
    && cp /tmp/$1/.build/release/PrimeSieveSwift $O/$1 || { echo "BUILD FAILED $1"; tail -5 $O/$1.log; }
}
verify() {
  swiftc -O -whole-module-optimization -target-cpu native $(cat $X/$1.flags 2>/dev/null) "$2" $P/Tools/Verify.swift -o $O/$1-verify > $O/$1.verr 2>&1 || grep -m5 error $O/$1.verr
  $O/$1-verify 2>&1 | tail -3 | sed "s/^/verify $1: /"
}
shifts() { # variable shifts and instructions in the marking functions
  objdump -d --no-show-raw-insn $O/$1 | awk -v n=$1 '
    /^[0-9a-f]+ <.*>:$/ { f=$2; on = f ~ /PrimeSieve/ && f ~ /mark|Dense|runSieve/; if (on) fn++ ; next }
    on && NF > 1 { i++; if ($0 ~ /\t(shlx|shrx|sarx|btsq?|bts)|(shl|shr|sar)[qlwb]? +%cl|\t(lsl|lsr|lslv|lsrv)[ \t]+[xw][0-9]+, [xw][0-9]+, [xw][0-9]+/) { s++; if (f != last) { g++; last = f } } }
    END { printf "code %s: %d marking functions, %d instructions, %d variable shifts in %d of them\n", n, fn, i, s, g }'
}
merged=$P/Sources/PrimeSieveSwift/PrimeSieve.swift
# One version in each job, beside the merged one.
v=$1
build merged $merged & build $v $X/$v.swift "$(cat $X/$v.flags 2>/dev/null)" & verify $v $X/$v.swift & wait
shifts merged; shifts $v
for round in 1 2 3; do for b in merged $v; do
  [ -x $O/$b ] && echo "round=$round variant=$b :: $($O/$b --time 2 2>&1 | tr '\n' ' ')"
done; done
# The compiler's time for the sieve and a small program, alone on the machine.
echo 'let s = PrimeSieve(limit: 1_000_000); s.runSieve(); print(s.primes().count)' > /tmp/main.swift
for b in merged $v; do
  mkdir -p /tmp/alone-$b; cp /tmp/main.swift /tmp/alone-$b/; [ $b = merged ] && cp $merged /tmp/alone-$b/PrimeSieve.swift || cp $X/$b.swift /tmp/alone-$b/PrimeSieve.swift
  s=$(date +%s%N); swiftc -O -whole-module-optimization -target-cpu native $(cat $X/$b.flags 2>/dev/null) /tmp/alone-$b/*.swift -o /tmp/alone-$b/a; e=$(date +%s%N); echo "code $b: compile alone $(( (e - s) / 1000000 )) ms"
done
