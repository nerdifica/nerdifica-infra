# shellcheck shell=bash
# Tiny assertion helpers, sourced by tests/*.test.sh.
FAILS=0
pass() { echo "  ok   $1"; }
fail() { echo "  FAIL $1"; FAILS=$((FAILS + 1)); }
assert_eq() { # name, expected, actual
  if [ "$2" = "$3" ]; then pass "$1"; else fail "$1 (expected '$2', got '$3')"; fi
}
assert_contains() { # name, haystack, needle
  case "$2" in *"$3"*) pass "$1" ;; *) fail "$1 (missing '$3')" ;; esac
}
assert_not_contains() { # name, haystack, needle
  case "$2" in *"$3"*) fail "$1 (found '$3')" ;; *) pass "$1" ;; esac
}
finish() { if [ "$FAILS" -ne 0 ]; then echo "$FAILS failure(s)"; exit 1; fi; }
