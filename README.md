# Appcircle Badge

Add badge to your `.png` files.

Required Input Variables
- `$AC_ICONS_PATH`: Specifies path of icon files. 

For example:

- iOS Native: `MyProject/Assets.xcassets/AppIcon.appiconset`
- Android Native `app/src/main/res/`
- React Native iOS: `ios//MyProject/Assets.xcassets/AppIcon.appiconset/`
- React Native Android: `android/app/src/main/res/`
- Flutter iOS: `ios/Runner/Assets.xcassets/AppIcon.appiconset`
- Flutter Android: `android/app/src/main/res/`
- Smartface iOS: `images/iOS/AppIcon.appiconset`
- Smartface Android: `images/Android`

**Note:** The glob pattern can be used to select multiple image paths. For example: `app/src/main/res/mipmap*` adds badges all pngs under mipmap in this file path.

Optional Input Variables
- `$AC_BADGE_TEXT`: Badge text. `Beta` by default
- `$AC_BADGE_VERSION`: Version or build number that will appear at the bottom. **TIP**: You can use "\n" in your string for a new line. `1.0` by default
- `$AC_BADGE_BGCOLOR`: Badge background color. You can use full color name (blue,orange,...), hex codes(#0000FF,#FFA500,...) or rgb values(rgb(0,0,255),rgb(255,165,0),...) `orange` by default
- `$AC_BADGE_TEXTCOLOR`: Badge version text color. You can use full color name (blue,orange,...), hex codes(#0000FF,#FFA500,...) or rgb values(rgb(0,0,255),rgb(255,165,0),...) `white` by default
- `$AC_BADGE_CORNER_SHIFT`: This value defines how much the top-right badge should shift toward the bottom-left, based on a percentage of the image dimensions. The default value is `5`.

## Running tests

Unit tests use [bats-core](https://github.com/bats-core/bats-core) and live in `test/test_main.bats`.

```bash
brew install bats-core   # or: npm install -g bats
bats test/
```

`main.sh` can be sourced without running, so the tests load its functions directly. ImageMagick is stubbed, so you don't need it installed, and tests only write to a temporary directory.

Example
---
|Original|Modified|
|--------|------|
|![Original Image](assets/original.png?raw=true)|![Modified Image](assets/badged.png?raw=true")|