# Runs inside swift:6.4.4: which step of the partial-sweep check is slow. Each has a time limit.
set -u
X=experiment/integer-generics; mkdir /tmp/c; cp -a PrimeSwift fork /tmp/c/
package=/tmp/c/PrimeSwift/solution_1/PrimeSwift_1bitStriped_u8
sieve=$package/Sources/PrimeSieveSwift/PrimeSieve.swift; cp $X/$1.swift $sieve
step() { n=$1; shift; s=$SECONDS; timeout 120 "$@" > /tmp/log-$n 2>&1; c=$?; echo "step $n: exit $c after $((SECONDS - s)) s: $(tail -1 /tmp/log-$n | cut -c1-150)"; }
cd /tmp/c/fork/swift; git -C /tmp/c init -q; touch /tmp/primes-timing.lock; mkdir -p .build
step build-current sh phase-split/build-current.sh .build/phase
ls .build/phase .build/phase/inputs
step check .build/phase/phase-current --check
files="$sieve .build/phase/inputs/CurrentPhaseSieve.swift .build/phase/inputs/CurrentPhaseIdentity.swift phase-split/PhaseSourceGuard.swift phase-split/PhaseSieve.swift phase-split/CurrentPhaseVerify.swift"
step release swiftc -O -whole-module-optimization -target-cpu native $files -o /tmp/r &
step asan swiftc -O -sanitize=address $files -o /tmp/a & wait
step release-wmo-only swiftc -O -whole-module-optimization $files -o /tmp/w
[ -x /tmp/r ] && step run-release /tmp/r
[ -x /tmp/a ] && ASAN_OPTIONS=detect_leaks=0 step run-asan /tmp/a
