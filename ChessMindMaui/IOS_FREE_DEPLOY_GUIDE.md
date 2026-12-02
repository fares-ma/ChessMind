# دليل تثبيت وتشغيل Lotus ChessMind على الآيفون مجانًا 100% ($0)

## نظرة عامة على الوضع الحالي

لتشغيل تطبيق `.NET MAUI` (`Lotus ChessMind` المستهدف لـ `net10.0-ios` بمعرّف `com.fares.chessmind`) على جهاز **iPhone شخصي مجانًا 100% ($0)** بدون حساب Apple Developer مدفوع ($99/سنة)، تشترط Apple وجود نظام **macOS + Xcode** لتجميع التطبيق (Compile) وبنائه.

يمكنك تحقيق ذلك باستخدام **MacBook Air M1** الخاص بصديقك عبر إحدى الطرق الثلاث التالية، **وتُعد الطريقة الأولى (`SideStore`) الأفضل للاستخدام اليومي** لأنها لا تتطلب استعارة الماك كل أسبوع.

---

## الطريقة الأولى (الأفضل للاستخدام اليومي بدون الماك كل أسبوع): `SideStore` + التجديد اللاسلكي

تعتمد هذه الطريقة على بناء ملف `.ipa` مرة واحدة على الماك (أو عبر GitHub Actions)، ثم تثبيته وتجديده كل 7 أيام **لاسلكيًا من الآيفون نفسه** دون الحاجة للماك مرة أخرى إلا عند تعديل الكود.

### الخطوة 1 (مرة واحدة على MacBook Air M1): تجهيز بيئة التطوير

1. ثبّت **Xcode** مجانًا من **Mac App Store**، ثم افتحه مرة واحدة للموافقة على اتفاقية الاستخدام.
2. افتح تطبيق **Terminal** على الماك ونفّذ الأوامر التالية لتثبيت أدوات سطر الأوامر و`.NET 10 SDK` وحزمة `maui-ios`:

```bash
# تفعيل أدوات Xcode والموافقة على الترخيص
xcode-select --install
sudo xcodebuild -license accept

# تثبيت .NET 10 SDK (أو تحميله مباشرة لـ Apple Silicon M1/arm64 من موقع Microsoft)
brew install --cask dotnet-sdk

# التحقق من الإصدار ثم تثبيت workload الخاص بـ iOS
dotnet --version
sudo dotnet workload install maui-ios
```

### الخطوة 2: بناء ملف `ChessMind.ipa` لـ `ios-arm64`

انتقل إلى مجلد المشروع على الماك وقم ببناء حزمة `.app` ثم ضغطها داخل مجلد `Payload/` لإنتاج ملف `ChessMind.ipa` (تطبيق `SideStore` يقوم بإعادة توقيع الـ `.ipa` بشهادتك المجانية تلقائيًا عند التثبيت):

```bash
cd /path/to/ChessMindMaui

# 1. استعادة حزم iOS
dotnet restore src/ChessMind.Maui/ChessMind.Maui.csproj --disable-parallel -p:TargetFramework=net10.0-ios

# 2. بناء حزمة .app لـ iPhone الحقيقي (ios-arm64)
dotnet build src/ChessMind.Maui/ChessMind.Maui.csproj -f net10.0-ios -c Release -r ios-arm64 -p:BuildIpa=false -p:EnableCodeSigning=false

# 3. تحويل .app إلى ملف ChessMind.ipa عبر مجلد Payload/
mkdir -p /tmp/ChessMindBuild/Payload
cp -R src/ChessMind.Maui/bin/Release/net10.0-ios/ios-arm64/ChessMind.Maui.app /tmp/ChessMindBuild/Payload/
cd /tmp/ChessMindBuild
zip -r -y ~/Desktop/ChessMind.ipa Payload
```

> **بديل مباشر عبر `dotnet publish` / `xcodebuild`:** إذا كان لديك شهادة توقيع مجانية مفعّلة مسبقًا على الماك، يمكنك استخدام:
> ```bash
> dotnet publish src/ChessMind.Maui/ChessMind.Maui.csproj -f net10.0-ios -c Release -r ios-arm64 -p:ArchiveOnBuild=true
> ```
> وسيتم إنشاء ملف `.ipa` داخل `src/ChessMind.Maui/bin/Release/net10.0-ios/ios-arm64/publish/`.

### الخطوة 3 (مرة واحدة بالكمبيوتر): تثبيت `SideStore` على الآيفون

1. على جهاز الكمبيوتر (Mac أو Windows)، ثبّت **AltServer** وحمّل ملف `SideStore.ipa` وأنشئ ملف الـ Pairing للآيفون (بحسب دليل SideStore الرسمي باستخدام `JitterbugPair` أو أداة الاقتران المرفقة).
2. وصّل الآيفون بالكابل واختر تثبيت `SideStore.ipa` عبر AltServer باستخدام حساب **Apple ID المجاني**.
3. على الآيفون، فعّل **Developer Mode**:
   - افتح **Settings** ← **Privacy & Security** ← **Developer Mode** ← فعّله وأعد تشغيل الآيفون ثم أكّد التفعيل.
4. ثق بشهادة المطور الخاصة بك:
   - افتح **Settings** ← **General** ← **VPN & Device Management** ← اختر حساب Apple ID الخاص بك ← اضغط **Trust**.
5. افتح تطبيق **SideStore** على الآيفون، واستورد ملف الـ Pairing مرة واحدة، وفعّل VPN المحلي المطلوب لعمل SideStore (مثل **StosVPN** أو WireGuard).

### الخطوة 4: إرسال وتثبيت `ChessMind.ipa` على الآيفون

1. أرسل ملف `ChessMind.ipa` من الماك إلى الآيفون عبر **AirDrop** أو **iCloud Drive** (واحفظه في تطبيق **Files**).
2. على الآيفون، تأكد من اتصال Wi-Fi وتشغيل الـ VPN المحلي لـ SideStore.
3. افتح **SideStore** ← تبويب **My Apps** ← اضغط زر **`+`** ← اختر ملف `ChessMind.ipa`.
4. سيقوم SideStore بتوقيع التطبيق وتثبيته على الآيفون خلال ثوانٍ.

### الميزة الكبرى: التجديد اللاسلكي كل 7 أيام بدون الماك

- كل **7 أيام** (أو قبل انتهاء المهلة)، افتح تطبيق **SideStore** على الآيفون (مع تشغيل Wi-Fi والـ VPN المحلي) واضغط **Refresh All**.
- **أتمتة التجديد:** يمكنك إنشاء Automation في تطبيق **iOS Shortcuts** يعمل تلقائيًا كل 5 أو 6 أيام لتشغيل الـ VPN المحلي ثم تنفيذ إجراء `Refresh All` في SideStore.
- بهذا لن تحتاج إلى استعارة **MacBook Air M1** مرة أخرى إلا عند تعديل الكود البرمجي للتطبيق!

---

## الطريقة الثانية (مباشرة عبر الكابل من Xcode / سطر الأوامر على MacBook Air M1): Free Provisioning

مناسبة إذا كنت تجلس بجانب MacBook Air M1 وتريد اختبار التعديلات مباشرة عبر الكابل.

### الخطوة 1: تفعيل Developer Mode على الآيفون
1. وصّل الآيفون بالماك عبر الكابل واضغط **Trust This Computer** على شاشة الآيفون.
2. على الآيفون: **Settings** ← **Privacy & Security** ← **Developer Mode** ← تفعيل وإعادة التشغيل.

### الخطوة 2: إضافة Apple ID المجاني في Xcode
1. افتح **Xcode** ← **Settings** (أو `⌘,`) ← تبويب **Accounts**.
2. اضغط **`+`** ← اختر **Apple ID** ← سجّل الدخول بحساب Apple المجاني (سيظهر كـ **Personal Team**).

### الخطوة 3: خدعة الـ Handshake الأولى في Xcode (مرة واحدة لتسجيل الآيفون)
1. في Xcode: **File** ← **New** ← **Project** ← **iOS App** (مشروع فارغ مؤقت).
2. ضع نفس الـ **Bundle Identifier** الخاص بمشروعنا:
   `com.fares.chessmind`
3. من تبويب **Signing & Capabilities**، فعّل **Automatically manage signing** واختر حسابك في **Team**.
4. اختر الآيفون الخاص بك من شريط الأجهزة بالأعلى واضغط **Run (`⌘R`)**.
   - هذه الخطوة تجبر Xcode على تسجيل **UDID** الخاص بآيفونك وإنشاء **Free Provisioning Profile** صالحة لـ 7 أيام على الماك تلقائيًا.
   - بعد تشغيل التطبيق الفارغ بنجاح، يمكنك إغلاق المشروع المؤقت وحذف التطبيق الفارغ من الآيفون.

### الخطوة 4: تشغيل مشروع `ChessMind.Maui` مباشرة من Terminal
اعرف معرّف الجهاز (`UDID`) ثم شغّل التطبيق مباشرة:

```bash
# عرض الأجهزة المتصلة ومعرّف UDID الخاص بالآيفون
xcrun xctrace list devices

# تشغيل تطبيق ChessMind.Maui مباشرة على الآيفون (استبدل <UDID> بالمعرف الحقيقي)
cd /path/to/ChessMindMaui
dotnet build src/ChessMind.Maui/ChessMind.Maui.csproj -t:Run -f net10.0-ios -p:_DeviceName=<UDID>
```

> يتم تجديد الشهادة كل 7 أيام بإعادة توصيل الآيفون بالماك وتشغيل أمر `dotnet build ... -t:Run` مجددًا.

---

## الطريقة الثالثة (بناء ملف `.ipa` تلقائيًا في السحابة مجانًا بدون لمس الماك): GitHub Actions (`macos-latest`)

إذا لم يكن MacBook Air M1 متاحًا معك لاحقًا عند تعديل الكود، يمكنك استخدام **GitHub Actions** مجانًا (**2,000 دقيقة مجانية شهريًا** للمستودعات الخاصة Private، ومجاني بلا حدود للمستودعات العامة Public) لبناء ملف `ChessMind.ipa` في السحابة ثم تنزيله على الآيفون وتثبيته عبر **SideStore**.

أضف الملف التالي داخل المستودع في المسار `.github/workflows/build-ios-ipa.yml`:

```yaml
name: Build iOS IPA (Free for SideStore)

on:
  workflow_dispatch:
  push:
    branches: [ main ]

jobs:
  build-ios:
    runs-on: macos-latest
    steps:
      - name: Checkout repository
        uses: actions/checkout@v4

      - name: Setup .NET 10
        uses: actions/setup-dotnet@v4
        with:
          dotnet-version: '10.0.x'

      - name: Install MAUI iOS workload
        run: dotnet workload install maui-ios

      - name: Restore & Build .app (ios-arm64)
        run: |
          dotnet restore src/ChessMind.Maui/ChessMind.Maui.csproj --disable-parallel -p:TargetFramework=net10.0-ios
          dotnet build src/ChessMind.Maui/ChessMind.Maui.csproj -f net10.0-ios -c Release -r ios-arm64 -p:BuildIpa=false -p:EnableCodeSigning=false

      - name: Package .ipa inside Payload/
        run: |
          mkdir -p build_ipa/Payload
          cp -R src/ChessMind.Maui/bin/Release/net10.0-ios/ios-arm64/ChessMind.Maui.app build_ipa/Payload/
          cd build_ipa
          zip -r -y ../ChessMind.ipa Payload

      - name: Upload ChessMind.ipa Artifact
        uses: actions/upload-artifact@v4
        with:
          name: ChessMind-iOS-IPA
          path: ChessMind.ipa
```

بعد اكتمال التشغيل في تبويب **Actions** على GitHub:
1. حمّل الـ Artifact المسمى `ChessMind-iOS-IPA` على الآيفون.
2. فك الضغط للحصول على `ChessMind.ipa`.
3. افتحه داخل **SideStore** لتثبيته فورًا.

---

## ملاحظة مهمة حول قيود حساب Apple المجاني (Free Provisioning)

1. **صلاحية 7 أيام فقط:** جميع التطبيقات الموقّعة بحساب مجاني تنتهي صلاحيتها بعد 7 أيام (تتجدد مجانًا تمامًا عبر **SideStore** لاسلكيًا أو عبر إعادة التثبيت من الماك).
2. **حد أقصى 3 تطبيقات Sideloaded:** لا يسمح نظام iOS بتفعيل أكثر من **3 تطبيقات** مثبّتة جانبيًا في الوقت نفسه على الحساب المجاني (يُحسب `SideStore` كتطبيق واحد، ويتبقى لك تطبيقان مثل `Lotus ChessMind` وتطبيق آخر)، مع حد 10 App IDs أسبوعيًا.
3. **الخدمات المدفوعة غير متاحة:** الحساب المجاني لا يدعم **Push Notifications** أو **iCloud / CloudKit** أو **Apple Pay** — وتطبيق **Lotus ChessMind** مصمّم ليعمل **100% محليًا ومجانيًا** بدون أي من هذه الخدمات، لذا لن يؤثر هذا القيد على أي ميزة في التطبيق.
