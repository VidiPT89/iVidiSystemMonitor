# Validation

Verified on 2026-12-04 with Apple silicon and macOS 27.

- Release application compiled and locally ad hoc signed.
- Five XCTest checks passed, including live system sampling.
- Dashboard displayed real CPU, memory, storage, network and battery readings.
- Settings switched between English and Portuguese (Portugal) immediately.
- Light and dark appearance were checked in the running application.
- Memory cleanup confirmation displayed the scope and administrator requirement; cancellation was checked. The privileged purge itself was not executed during validation.
- A Portuguese sidebar label was adjusted to fit on one line after visual inspection.

The build is for the current host architecture. Intel hardware, older supported macOS versions, Developer ID signing and notarization have not been verified locally. GitHub Actions provides a separate macOS build and test job.
