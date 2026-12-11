# تشغيل ChessMind على آيفون حقيقي عبر MacBook (iOS Real Device Guide)

> **تنبيه مهم:** لا تنسخ مجلد `Chess` كما هو من Windows إلى فلاشة! مجلد `chessmind/build/` و`.dart_tool/` يحتويان أكثر من **4 جيجابايت** من ملفات Windows المؤقتة ومسارات `C:\...` التي تسبب أخطاء بناء على macOS.

---

## 1. نقل المشروع إلى الماك بوك (الحجم ~170 ميجابايت فقط)

جميع الملفات المطلوبة للعمل أوفلاين (بما فيها `nn-1a298aa575a0.nnue` بحجم 94 MB وقواعد البيانات والكتب والصوتيات) موجودة داخل Git مباشرة بدون Git LFS.

### الطريقة الأسرع (من GitHub مباشرة)
```bash
git clone --depth 1 https://github.com/fares-ma/ChessMind.git
cd ChessMind
```

### الطريقة البديلة أوفلاين (فلاشة USB)
على جهاز Windows نفّذ:
```powershell
git bundle create chessmind.bundle HEAD
```
انسخ ملف `chessmind.bundle` (~165 MB) على الفلاشة، وعلى الماك بوك نفّذ:
```bash
git clone chessmind.bundle ChessMind
cd ChessMind
```

---

## 2. متطلبات الماك بوك والآيفون

- **الماك بوك:**
  - **Xcode 16+** مع تشغيل الإعداد الأولي:
    ```bash
    sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer
    sudo xcodebuild -runFirstLaunch
    ```
  - **CocoaPods** (عن طريق Homebrew لتوافق Apple Silicon):
    ```bash
    brew install cocoapods
    ```
  - **Flutter SDK `>= 3.47.0`** (المشروع مبني على Flutter `3.50.1` / Dart `>= 3.14.0`):
    ```bash
    flutter channel stable && flutter upgrade
    flutter doctor -v
    ```
  - **Rust + هدف iOS ARM64** (اختياري لكن يُنصح به لتفعيل كامل سرعة الـ Cache ومدرب Bitboard وBoss Engine):
    ```bash
    curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh
    rustup target add aarch64-apple-ios
    ```
  - **اتصال إنترنت في أول Build** (CocoaPods + سكريبت `multistockfish_light` لتحميل `nn-61e7af4bb97d.nnue` بحجم 1.1 MB).

- **الآيفون:**
  - iOS **15.0** أو أحدث.
  - تفعيل وضع المطور: `Settings → Privacy & Security → Developer Mode → ON` (يتطلب إعادة تشغيل الآيفون).
  - توصيل الآيفون بكابل USB والضغط على **Trust This Computer**.

---

## 3. التجهيز والتشغيل بخطوة واحدة

من داخل مجلد المشروع `ChessMind`:
```bash
bash chessmind/ios/prepare_iphone_mac.sh
```

يقوم السكربت تلقائياً بـ:
1. بناء مكتبة Rust (`libchessmind_rs.a`) للآيفون وربطها في `Debug.xcconfig` و`Release.xcconfig` (أو إظهار تحذير أن التطبيق سيعمل بـ Dart fallback إذا لم يكن Rust مثبتاً).
2. تفعيل حزمة `assets/engine/` (Stockfish Big NNUE 94 MB) داخل `pubspec.yaml` لنسخة iOS.
3. تشغيل `flutter pub get` و`pod install --repo-update`.

بعدها:
1. افتح **`chessmind/ios/Runner.xcworkspace`** (لا تفتح `.xcodeproj` أبداً!):
   ```bash
   open chessmind/ios/Runner.xcworkspace
   ```
2. في Xcode: اضغط على مشروع **Runner** ← تبويب **Signing & Capabilities**:
   - تأكد من تفعيل **Automatically manage signing**.
   - اختر **Team** (حساب Apple ID الشخصي أو حساب المطور).
   - إذا ظهر خطأ في `com.chessmind.chessmind` مع حساب مجاني، غيّر Bundle Identifier إلى اسم فريد مثل `com.<yourname>.chessmind`.
3. اختر الآيفون من أعلى Xcode واضغط **Run (`Cmd + R`)**، أو شغّل من التيرمينال:
   ```bash
   cd chessmind && flutter run --release
   ```
4. عند أول تشغيل بحساب Apple ID مجاني، فعّل الوثوق بالشهادة على الآيفون:
   `Settings → General → VPN & Device Management` ← اضغط **Trust**.
