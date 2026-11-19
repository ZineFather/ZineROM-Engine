# ZineROM configs

* `targets.conf` - registry that maps short target folders to profile ids,
  exact model numbers and chipsets. The engine resolves a build request to a
  `target/<Short>/` folder through this file, so the build workflow can keep
  using model-based profile ids while the repository stays readable.
