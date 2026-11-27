# Package
version       = "0.3.0"
author        = "jasagiri"
description   = "G1: every spec ID an ADR declares has a test tagged with it, and every tag names a declared ID. G0: the table of a document's normative sentences ties each to a spec ID or a reason"
license       = "Apache-2.0"
srcDir        = "src"
bin           = @["spec_coverage", "spec_trace"]
binDir        = "bin"

# Dependencies
requires "nim >= 2.0.0"

task test, "Run the test suite":
  exec "nim test"
