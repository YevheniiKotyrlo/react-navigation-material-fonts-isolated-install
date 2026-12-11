# react-navigation-material-fonts-isolated-install

`bash reproduce.sh` configures `ReproducerApp`'s Android build (`./gradlew :app:assembleDebug --dry-run`) twice: over a hoisted install (`yarn install`), then over Bun's isolated install (`bun install --linker isolated`), where the app's `node_modules/@react-navigation/native` is a link into Bun's store. The app depends on `@react-navigation/native` and on `@react-native/gradle-plugin`, which an isolated install needs as a direct dependency.

It needs `bash`, Node, Yarn 1, Bun, a JDK and the Android SDK, and shows the failure on Windows. It exits 1 while the first configuration passes and the second stops creating `:react-navigation_native:copyMaterialFonts`, 0 once both pass, and 2 when another step fails.
