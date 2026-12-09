# Contributing

Thanks for helping improve `dicom_tags`.

1. Open an issue first for larger changes.
2. Fork, then create a branch.
3. Run the checks before opening a pull request:

   ```sh
   dart pub get
   dart format .
   dart analyze --fatal-infos
   dart test
   ```

4. Add or update tests and doc comments for any public API change, and add a
   line to `CHANGELOG.md`.
5. Keep the package dependency-free and the public API backward compatible.

Tests must use synthetic data only (see `test/support/builder.dart`). Never
attach or commit real patient data.
