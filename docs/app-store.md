# Publishing on the Mac App Store

What is ready and what is left to do once there is a paid Apple Developer Program membership.

## Ready in the repository

- `Resources/Podpravka.entitlements`: App Sandbox, read and write access to files the user picks, and printing. Nothing else is needed: the clipboard, Vision background removal, and files opened from Finder all work inside the sandbox.
- `Resources/PrivacyInfo.xcprivacy`: no tracking, no collected data, and one required-reason API, `UserDefaults` (reason `CA92.1`, the app's own settings).
- `ITSAppUsesNonExemptEncryption = NO` in `Info.plist`, so App Store Connect does not ask about encryption on every upload.
- `scripts/build-app.sh` signs ad hoc and sandboxed by default. With the variables below it signs for the store and writes a `.pkg`.

The bundle ID is `app.podpravka.Podpravka`. The build is Apple silicon only (`arm64`). The store accepts that because `LSMinimumSystemVersion` is 14.0, above the required 12.0. A universal build needs `swift build --arch arm64 --arch x86_64`, which needs the full Xcode app.

## 1. Certificates

In Xcode → Settings → Accounts, or at developer.apple.com → Certificates, create two certificates and install them in the login keychain:

- **Apple Distribution**, which signs the app.
- **Mac Installer Distribution**, which signs the `.pkg`. In the keychain it shows up as `3rd Party Mac Developer Installer: …`.

Check that both are installed:

```bash
security find-identity -v -p codesigning
security find-identity -v -p basic | grep Installer
```

## 2. App ID and provisioning profile

1. At developer.apple.com → Identifiers, register the explicit App ID `app.podpravka.Podpravka`. It needs no capabilities.
2. At developer.apple.com → Profiles, create a **Mac App Store Connect** distribution profile for that App ID with the Apple Distribution certificate, and download it.
3. Note the Team ID from the Membership page.

## 3. Build and sign the package

```bash
SIGN_IDENTITY="Apple Distribution: Your Name (TEAMID)" \
TEAM_ID=TEAMID \
PROVISIONING_PROFILE=~/Downloads/Podpravka_Mac_App_Store.provisionprofile \
INSTALLER_IDENTITY="3rd Party Mac Developer Installer: Your Name (TEAMID)" \
./scripts/build-app.sh
```

The script adds `com.apple.application-identifier` and `com.apple.developer.team-identifier` to the entitlements, embeds the profile as `Contents/embedded.provisionprofile`, signs the app, and writes `build/Podpravka.pkg` with `productbuild`.

Check the result:

```bash
codesign -dv --entitlements - build/Podpravka.app
pkgutil --check-signature build/Podpravka.pkg
```

## 4. Upload

The Command Line Tools have no `altool`, so upload with the free **Transporter** app from the Mac App Store: sign in with the Apple ID of the developer account and drag `build/Podpravka.pkg` into it. Transporter validates the package before it sends it. `notarytool` is for apps distributed outside the store and is not used here.

Every upload needs a larger `CFBundleVersion` in `Resources/Info.plist` (1, 2, 3, …). Raise `CFBundleShortVersionString` (0.1 → 1.0) for each version users see; the first public release should probably be 1.0.

## 5. App Store Connect listing

- **New app**: platform macOS, name Podpravka, primary language English or Russian, bundle ID `app.podpravka.Podpravka`, any SKU such as `podpravka`.
- **Category**: Graphics & Design. **Age rating**: 4+, no restricted content. **Price**: free or a tier of your choice.
- **App Privacy**: "Data Not Collected". The app makes no network requests.
- **Privacy policy URL**: required even with no data collected. A short page is enough, for example a GitHub Pages page or a section of the README, saying that Podpravka collects no data, makes no network connections, and processes images only on the Mac.
- **Support URL**: the GitHub repository or its Issues page.
- **Screenshots**: 16:10, one of 1280×800, 1440×900, 2560×1600, or 2880×1800. The images in `docs/` are a starting point; crop them to 16:10.
- **Review notes**: "No account is needed. Paste an image with ⌘V or open one with ⌘O. Image → Remove Background uses Apple's Vision framework on the device."

Never name other companies' products in the name, subtitle, description, or keywords. Store reviewers reject listings that use third-party trademarks.

## Draft store text

### English

**Subtitle** (30 characters max): Quick image touch-ups

**Description**

> Podpravka is a small, fast image editor for quick fixes. Paste a picture with ⌘V, fix it, and copy it back out.
>
> • Pencil, brush, highlighter, spray, eraser, fill, and eyedropper
> • Thirteen shapes, from arrows to speech bubbles, that stay editable until you press Return
> • Text in any installed font
> • Rectangle and freeform selection; crop, rotate, flip, and resize
> • Layers with visibility and opacity
> • One-click background removal that runs on your Mac
> • Opens and saves PNG, JPEG, HEIC, TIFF, and BMP
> • Light and dark appearance, in English and Russian
>
> No account, no subscriptions, and no data leaves your Mac.

**Keywords** (100 characters max): `image editor,screenshot,annotate,crop,draw,arrow,background remover,markup,layers,brush,resize`

### Russian

**Подзаголовок**: Быстрые правки картинок

**Описание**

> Подправка — маленький быстрый редактор картинок для мелких правок. Вставьте картинку через ⌘V, поправьте и скопируйте обратно.
>
> • Карандаш, кисть, маркер, распылитель, ластик, заливка и пипетка
> • Тринадцать фигур, от стрелок до выносок; их можно двигать и менять, пока не нажмёте Return
> • Текст любым установленным шрифтом
> • Прямоугольное и произвольное выделение; обрезка, поворот, отражение и изменение размера
> • Слои с видимостью и прозрачностью
> • Удаление фона в один клик, прямо на вашем Mac
> • Открывает и сохраняет PNG, JPEG, HEIC, TIFF и BMP
> • Светлая и тёмная тема, русский и английский языки
>
> Без регистрации и подписок, данные не покидают ваш Mac.

**Ключевые слова**: `редактор,картинки,скриншот,обрезать,рисовать,стрелка,удалить фон,разметка,слои,кисть,размер`
