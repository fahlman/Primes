# usage: check.sh VERSION PART, inside swift:6.4.4. Runs one part of the full checks on a
# copy of the repository that holds this version's sieve. VERSION.flags has its compiler
# flags; a version without a source of its own is a setting of chosen.swift. A shell script
# because it only starts compilers and the built programs.
set -euo pipefail
version=$1; part=$2; X=experiment/integer-generics
source=$X/$version.swift; [ -f $source ] || source=$X/chosen.swift
flags=$(cat $X/$version.flags)
rm -rf /tmp/c; mkdir /tmp/c; cp -a PrimeSwift fork /tmp/c/
package=/tmp/c/PrimeSwift/solution_1/PrimeSwift_1bitStriped_u8; phase=/tmp/c/fork/swift/phase-split
sieve=$package/Sources/PrimeSieveSwift/PrimeSieve.swift
cp $source $sieve; cp $X/chosen.package $package/Package.swift; cp $X/GenerateMarkTrace.swift $phase/
release="-O -whole-module-optimization -target-cpu native $flags"; asan="-O -sanitize=address $flags"
case $part in
verify)  # every prime list and storage case
  swiftc $asan $sieve $package/Tools/Verify.swift -o /tmp/a & one=$!
  swiftc $release $sieve $package/Tools/Verify.swift -o /tmp/r & two=$!
  wait $one; wait $two; /tmp/a & one=$!; /tmp/r & two=$!; wait $one; wait $two ;;
phases)  # raw flags against the kept 8f108f5 reference
  swiftc $asan $sieve $phase/PhaseSieve.swift $phase/PhaseVerify.swift -o /tmp/a & one=$!
  swiftc $release $sieve $phase/PhaseSieve.swift $phase/PhaseVerify.swift -o /tmp/r & two=$!
  wait $one; wait $two; /tmp/a & one=$!; /tmp/r & two=$!; wait $one; wait $two ;;
order)   # every mark in ascending order, once per multiple
  mkdir /tmp/order; swift $phase/GenerateMarkTrace.swift $sieve /tmp/order/main.swift
  swiftc -O -whole-module-optimization $flags /tmp/order/main.swift -o /tmp/order/check; /tmp/order/check ;;
current) # partial sweeps, stopped after each factor
  cd /tmp/c/fork/swift; git -C /tmp/c init -q; touch /tmp/primes-timing.lock; mkdir -p .build
  sed -i "s/^swiftc -O -whole-module-optimization -I/swiftc $flags -O -whole-module-optimization -I/" phase-split/build-current.sh
  grep -q -- "^swiftc $flags" phase-split/build-current.sh
  sh phase-split/build-current.sh .build/phase; .build/phase/phase-current --check
  build() { swiftc $1 $sieve .build/phase/inputs/CurrentPhaseSieve.swift .build/phase/inputs/CurrentPhaseIdentity.swift \
    phase-split/PhaseSourceGuard.swift phase-split/PhaseSieve.swift phase-split/CurrentPhaseVerify.swift -o $2; }
  build "$asan" .build/phase/a & one=$!; build "$release" .build/phase/r & two=$!; wait $one; wait $two
  # Foundation leaks 32 bytes here on Linux, with or without this change (Codex-F1 on #74).
  ASAN_OPTIONS=detect_leaks=0 .build/phase/a & one=$!; .build/phase/r & two=$!; wait $one; wait $two ;;
runner)  # the package's own program, as the image builds it, with the setting it picks here
  swift build -v -c release --package-path $package -Xswiftc -O -Xswiftc -whole-module-optimization -Xswiftc -target-cpu -Xswiftc native > /tmp/build.log 2>&1 || { tail -30 /tmp/build.log; exit 1; }
  echo "setting: $(grep -o -- '-DCHUNKS_[0-9A-Z_]*' /tmp/build.log | sort -u | tr '\n' ' ')"
  grep 'warning:' /tmp/build.log | sort -u | head -5 || true
  cd /tmp/c; swift fork/swift/check-striped-runner.swift $package/.build/release/PrimeSieveSwift ;;
esac
echo "PART PASSED: $version $part on $(uname -m), peak memory $(( $(cat /sys/fs/cgroup/memory.peak) / 1000000 )) MB"
