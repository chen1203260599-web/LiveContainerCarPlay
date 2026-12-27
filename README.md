# LiveContainer CarPlay

Patch for the decrypted LiveContainer 3.8.0 IPA that adds CarPlay navigation-category discovery and a CarPlay template scene.

- `Sources/LCCarPlay.m`: injected dylib with `LCCarPlaySceneDelegate` (`CPMapTemplate` + app list) and a runtime swizzle so LiveContainer's `AppDelegate` returns the CarPlay scene delegate for `CPTemplateApplicationSceneSessionRoleApplication`.
- `scripts/patch_ipa.py`: injects `@executable_path/Frameworks/LCCarPlay.dylib`, adds the CarPlay scene to `Info.plist`, sets `LSApplicationCategoryType` to `public.app-category.navigation`.
- `entitlements.plist`: original LiveContainer entitlements plus `com.apple.developer.carplay-maps`.
- `.github/workflows/build.yml`: builds the dylib with `macos-15-intel`, patches, `ldid` signs, packages `LiveContainer_CarPlay.ipa`.

Note: CarPlay renders template UI only; arbitrary LiveContainer guest app screens cannot be mirrored directly to CarPlay.
