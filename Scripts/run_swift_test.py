#!/usr/bin/env python3
"""Run native SwiftPM selection with the shared test-process containment."""

import os
from pathlib import Path
import sys
import tempfile

from ci_swift_test_by_suite import containment_support_error, run_command


def main() -> int:
    try:
        timeout = int(os.environ.get("CODEXBAR_TEST_NATIVE_TIMEOUT", "1800"))
        if timeout <= 0:
            raise ValueError
    except ValueError:
        print("CODEXBAR_TEST_NATIVE_TIMEOUT must be a positive integer", file=sys.stderr)
        return 2

    error = containment_support_error()
    if error is not None:
        print(error, file=sys.stderr)
        return 2
    arguments = sys.argv[1:]
    environment = os.environ.copy()
    if arguments[:1] == ["--edit-files"]:
        if sys.platform != "darwin":
            print("File-scoped CodexBarTests builds require macOS.", file=sys.stderr)
            return 2
        if len(arguments) not in (2, 4) or (len(arguments) == 4 and arguments[2] != "--filter"):
            print("Usage: make test-edit FILES='FirstTests SecondTests' [FILTER=...]", file=sys.stderr)
            return 2
        names = sorted({name.removesuffix(".swift") for name in arguments[1].split()})
        if not names or any(not name or "/" in name for name in names):
            print("Pass FILES with file names from Tests/CodexBarTests.", file=sys.stderr)
            return 2
        environment["CODEXBAR_EDIT_TEST_FILES"] = " ".join(names)
        scratch = Path(__file__).resolve().parent.parent / ".build/test-edit"
        arguments = ["--scratch-path", str(scratch), "--disable-index-store",
                     "-debug-info-format", "none", *arguments[2:]]
        print(f"Building selected test files: {', '.join(names)}", flush=True)

    # Like serial groups, the whole invocation, including its build, gets temporary HOME and
    # CFFIXED_USER_HOME values instead of the caller's.
    with tempfile.TemporaryDirectory(prefix="codexbar-native-test-home-") as home:
        return run_command(["swift", "test", "--no-parallel", *arguments], timeout=timeout,
                           environment=environment | {"HOME": home, "CFFIXED_USER_HOME": home})


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except KeyboardInterrupt:
        raise SystemExit(130) from None
