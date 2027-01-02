# Runs inside swift:6.4.4. A shell script because it only starts compilers and the built programs.
set -u
P=PrimeSwift/solution_1/PrimeSwift_1bitStriped_u8; X=experiment/integer-generics; O=/tmp/out; mkdir -p $O
build() { # name, source, extra flags
  rm -rf /tmp/$1; cp -a $P /tmp/$1; cp "$2" /tmp/$1/Sources/PrimeSieveSwift/PrimeSieve.swift
  # The sieve alone first, to time its own compilation.
  s=$(date +%s%N); swiftc -O -whole-module-optimization -target-cpu native -parse-as-library -emit-object "$2" -o $O/$1.o ${3:-} > $O/$1.err 2>&1 || { echo "COMPILE FAILED $1"; grep -E 'error|Stack dump|^[0-9]+\.' $O/$1.err | head -20; return; }
  e=$(date +%s%N); echo "compile $1: $(( (e - s) / 1000000 )) ms, $(size $O/$1.o | tail -1 | awk '{print $4}') bytes"
  flags=""; for f in ${3:-}; do flags="$flags -Xswiftc $f"; done
  swift build -c release --package-path /tmp/$1 -Xswiftc -O -Xswiftc -whole-module-optimization -Xswiftc -target-cpu -Xswiftc native $flags > $O/$1.log 2>&1 \
    && cp /tmp/$1/.build/release/PrimeSieveSwift $O/$1 || { echo "BUILD FAILED $1"; tail -5 $O/$1.log; }
}
verify() {
  swiftc -O -whole-module-optimization -target-cpu native "$2" $P/Tools/Verify.swift -o $O/$1-verify > $O/$1.verr 2>&1 || grep -m5 error $O/$1.verr
  $O/$1-verify 2>&1 | tail -3 | sed "s/^/verify $1: /"
}
shifts() { # variable shifts and instructions in the marking functions
  objdump -d --no-show-raw-insn $O/$1 | awk -v n=$1 '
    /^[0-9a-f]+ <.*>:$/ { f=$2; on = f ~ /PrimeSieve/ && f ~ /mark|Dense|runSieve/; if (on) fn++ ; next }
    on && NF > 1 { i++; if ($0 ~ /\t(shlx|shrx|sarx|btsq?|bts)|(shl|shr|sar)[qlwb]? +%cl|\t(lsl|lsr|lslv|lsrv)[ \t]+[xw][0-9]+, [xw][0-9]+, [xw][0-9]+/) { s++; if (f != last) { g++; last = f } } }
    END { printf "code %s: %d marking functions, %d instructions, %d variable shifts in %d of them\n", n, fn, i, s, g }'
}
merged=$P/Sources/PrimeSieveSwift/PrimeSieve.swift
swift --version 2>&1 | head -1
build merged $merged & build generics $X/generics.swift & wait
build plain $X/plain.swift & build loops $X/loops.swift & wait
build loops-flags $X/loops.swift "-Xllvm -unroll-threshold=1000000 -Xllvm -unroll-max-iteration-count-to-analyze=256 -Xllvm -unroll-max-upperbound=64"
verify generics $X/generics.swift & verify plain $X/plain.swift & wait
for v in merged generics plain loops loops-flags; do [ -x $O/$v ] && shifts $v; done
for round in 1 2 3; do for v in merged generics plain loops-flags loops; do
  [ -x $O/$v ] && echo "round=$round variant=$v :: $($O/$v --time 2 2>&1 | tr '\n' ' ')"
done; done
# One group of one factor, to read.
objdump -d --no-show-raw-insn $O/generics | awk '/^[0-9a-f]+ <.*Dense.*>:$/ { c++ } c == 2 && n < 90 { print "asm " $0; n++ }'
nm --defined-only $O/generics | grep -i 'PrimeSieve' | head -12 | sed 's/^/sym /'
