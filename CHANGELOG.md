# Changelog

## 0.2.0-beta.1 (2026-12-22)

### Changed
- Three sections: Apps, Leftovers, History. The Storage explorer and Junk Cleanup are gone: they
  were not about uninstalling and made the app hard to follow. Files a 0.1 development build moved
  with the Storage explorer stay listed, but must be put back from the Trash in Finder.
- The app list appears at once; sizes fill in afterwards. Sort by size, longest unused or name.
- Open an app with ⌘O or drop it on the window. After removal, Put Back is right there (⌘Z).
- Every file shows a certainty label and a reason. Only certain ones are ticked.

### Fixed and safer
- Files claimed by another installed app (prefix-colliding identifiers, helpers, vendor folders)
  are not offered. Data used by a second copy of an app, and group containers another app
  declares, are kept.
- Apps in one folder below Applications are found.
- If the app itself cannot be moved, its data stays.
- History is written before anything moves and repaired on the next launch if Banish quit mid-move.
- Put Back still works after a restart and says so when the Trash was emptied.
- Running apps move nothing; Banish asks them to quit and never forces it.

### Added
- Notes for system extensions, vendor uninstallers, package receipts and administrator-only files.
- Screenshots rendered offscreen from fake apps, and a release workflow with a checksum.
