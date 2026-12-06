# نشر أرزقي سات على جوجل بلاي

## 1. مفتاح التوقيع (مرة واحدة بس)
المفتاح بيخلّي كل نسخة جديدة تتثبّت فوق القديمة، وهو كمان «مفتاح الرفع» (upload key) لجوجل بلاي.

1. افتح **Settings → Secrets and variables → Actions** في الريبو:
   https://github.com/AhmedHassanAbdallah/Satalite-channels-editor/settings/secrets/actions
2. دوس **New repository secret** وضيف اتنين:

   | Name | Secret |
   |---|---|
   | `ANDROID_KEYSTORE_BASE64` | محتوى ملف `ANDROID_KEYSTORE_BASE64.txt` كله |
   | `ANDROID_KEYSTORE_PASSWORD` | محتوى ملف `ANDROID_KEYSTORE_PASSWORD.txt` |

   الاسم المستعار (alias) هو `arzoqi`. لو عملت مفتاح باسم مستعار تاني، ضيف secret تالت اسمه `ANDROID_KEY_ALIAS`.
3. **احتفظ بملف `arzoqi-sat-upload.jks` وكلمة السر في مكان آمن** (درايف خاص مثلاً).
   - متحطّهمش في الريبو، ومتبعتهمش لحد.
   - لو ضاعوا، النسخ اللي برّه جوجل بلاي مش هتتحدّث فوق بعض تاني.
   - على جوجل بلاي، تقدر تطلب تغيير مفتاح الرفع من الدعم.

بعد كده، كل دمج في الفرع الرئيسي بيعمل release فيها:
- `arzoqi-sat.apk`: للتثبيت المباشر، وكل نسخة بتتثبّت فوق اللي قبلها.
- `arzoqi-sat-play.aab`: ده اللي بيترفع على جوجل بلاي. التحديثات في النسخة دي بتيجي من المتجر.

لو الـ secrets مش موجودة، الـ build بيطلع تحذير، والـ APK بيتوقّع بمفتاح مؤقت ومش هيتثبّت فوق القديم.

## 1.5 الريبو العام `arzoqi-sat` (اللي التطبيق بينزّل منه)
الريبو ده (`Satalite-channels-editor`) ممكن يبقى خاص. التطبيق بينزّل الملفات الجاهزة وملفات الرسيفرات والقاموس والتحديثات من الريبو العام https://github.com/AhmedHassanAbdallah/arzoqi-sat ، وكل نسخة جديدة بتنزل على صفحة Releases بتاعته.

- `.github/workflows/publish_data.yml` بينسخ `ready_files/` و `receiver_files/` و `assets/data/` وسياسة الخصوصية للريبو العام، مع كل تعديل فيهم.
- `build.yml` بينزّل الـ APK والـ AAB هناك.
- الاتنين محتاجين secret اسمه `DATA_REPO_TOKEN`:
  1. افتح https://github.com/settings/personal-access-tokens/new
  2. Token name: `arzoqi-sat-data`. Expiration: أطول مدة متاحة، واكتب في النوتة امتى هيخلص عشان تجدّده.
  3. Repository access → **Only select repositories** → `arzoqi-sat`.
  4. Permissions → Repository permissions → **Contents: Read and write**.
  5. **Generate token**، وانسخه.
  6. في الريبو ده: **Settings → Secrets and variables → Actions → New repository secret**. الاسم `DATA_REPO_TOKEN`، والقيمة هي التوكن.

لو التوكن خلص أو اتمسح: الـ build بيطلع تحذير، والنسخة بتنزل في الريبو ده بدل العام، والتطبيق مش هيشوفها. لما تحصل، اعمل توكن جديد وحطه مكان القديم.

## 1.6 أكواد التفعيل (الاشتراكات)
التطبيق بيدّي كل موبايل **رقم جهاز** (زي `K3ZA-BZPW`) بيظهر في المزيد ← اشتراكي، وفي شاشة القفل. بعد الفترة التجريبية التطبيق بيقفل لحد ما العميل يكتب كود إنت عملته لرقم جهازه. الكود شغال على الجهاز ده بس، ومحدش يقدر يعمل كود غيرك.

**ملف المفتاح** `arzoqi-license-private.pem` هو اللي بيعمل الأكواد:
- احتفظ بيه في مكان آمن (درايف خاص). لو ضاع، مش هتقدر تعمل أكواد تاني غير بنسخة جديدة من التطبيق بمفتاح جديد.
- متحطّهوش في الريبو، ومتبعتهوش لحد.

**تعمل كود إزاي (اختار طريقة):**
1. **من موبايلك:** المزيد ← دوس ضغطة طويلة على سطر «© أرزقي سات» تحت خالص ← اختار ملف المفتاح. هيظهر «إصدار أكواد التفعيل»: اكتب رقم جهاز العميل، اختار المدة (يوم، أسبوع، شهر، 3 شهور، 6 شهور، سنة، مدى الحياة، أو عدد أيام)، ودوس «اعمل الكود» ← «ابعته». موبايلك نفسه بيبقى مفتوح على طول.
2. **من GitHub:** ضيف secret اسمه `LICENSE_PRIVATE_KEY` وقيمته محتوى ملف المفتاح كله (افتحه بأي محرر نصوص وانسخ كل السطور). بعدين **Actions → Activation Code → Run workflow**، والكود بيظهر في صفحة التشغيل.
3. **من الكمبيوتر:** `python3 tool/license_code.py arzoqi-license-private.pem K3ZA-BZPW M` (محتاج `pip install cryptography`).

**التحكم من غير نسخة جديدة** (`assets/data/app_config.json` في الريبو العام، الجزء `license`):

| الخانة | معناها |
|---|---|
| `enabled` | `false` يفتح التطبيق للكل |
| `trial_days` | أيام مجانية من أول تشغيل على الموبايل |
| `message` | كلام شاشة القفل (فاضي = الكلام العادي) |
| `contact` | رقم واتساب أو لينك، بيظهر زرار «اطلب كود من المطوّر» وبيبعت رقم الجهاز لوحده |
| `contact_name` | اسمك على الزرار: «اطلب كود من م. أحمد حسن» |
| `free` | أرقام أجهزة مش محتاجة كود، مثلاً `["K3ZA-BZPW"]` |
| `blocked` | أرقام أجهزة ممنوعة خالص |
| `revoked` | إلغاء كود جهاز: `[{"id": "K3ZA-BZPW", "before": "2026-12-06"}]` بيلغي أي كود اتفعّل قبل التاريخ ده |
| `revoke_all_before` | نفس الكلام لكل الأجهزة |
| `play` | `true` يطلب كود في نسخة جوجل بلاي كمان. **جوجل بلاي بيمنع بيع مميزات جوه التطبيق بره نظام الدفع بتاعه**، فسيبها `false` |

تغيير الساعة في الموبايل لورا مش بيطوّل الاشتراك.

## 2. حساب مطوّر
- اعمل حساب على https://play.google.com/console (رسوم مرة واحدة 25 دولار، وتأكيد هوية).
- **الحسابات الشخصية الجديدة لازم تعمل اختبار مغلق** (Closed testing) فيه 12 مختبِر على الأقل، مشتركين لمدة 14 يوم متواصلين، قبل ما تقدر تنشر للكل.

## 3. إنشاء التطبيق
**Create app:**
- الاسم: أرزقي سات - محرر قنوات الرسيفر
- اللغة الافتراضية: العربية
- النوع: App
- مجاني: Free

## 4. الرفع
1. **Testing → Internal testing** (أو Closed testing) **→ Create new release**.
2. وافق على **Play App Signing**: جوجل بتحتفظ بمفتاح التطبيق، وإنت بترفع بمفتاح الرفع بتاعك.
3. ارفع `arzoqi-sat-play.aab` من آخر release:
   https://github.com/AhmedHassanAbdallah/arzoqi-sat/releases/latest
4. رقم النسخة (versionCode) هو رقم البناء، وبيزيد لوحده مع كل دمج.

## 4.5 حماية نسخة جوجل بلاي (بعد أول رفع)
التطبيق بيتأكد إنه متوقّع بمفتاحك، ولو حد عدّله ووقّعه بمفتاح تاني بيقفل. جوجل بلاي بيوقّع التطبيق بمفتاح جوجل نفسه، فلازم التطبيق يعرف المفتاح ده:
1. في Play Console: **Test and release → App integrity → App signing**.
2. انسخ **SHA-256 certificate fingerprint** اللي تحت **App signing key certificate**. خد بالك: ده مش اللي تحت Upload key.
3. في الريبو افتح **Settings → Secrets and variables → Actions → تبويب Variables → New repository variable**:
   - Name: `PLAY_CERT_SHA256`
   - Value: البصمة اللي نسختها (مثلاً `AB:CD:...`).
4. أي بناء بعد كده هيفحص المفتاح ده. من غيره، نسخة جوجل بلاي بتفحص اسم التطبيق بس.

**مهم:** لو البصمة دي اتكتبت غلط، نسخة جوجل بلاي هتقفل عند الناس كلها. انسخها بالظبط، وجرّب في الاختبار الداخلي (Internal testing) الأول.

## 5. صفحة المتجر
كل النصوص والصور في `store/play/listing.md` والفولدر `store/play/`.

## 6. App content (الإجابات)
- **Privacy policy:** https://github.com/AhmedHassanAbdallah/arzoqi-sat/blob/main/privacy-policy.md
- **Ads:** No, my app does not contain ads.
- **App access:** All functionality is available without special access (مفيش تسجيل دخول، والأكواد مقفولة في نسخة جوجل بلاي طول ما `play` بـ `false`).
- **Content rating:**
  - الفئة: Utility / Productivity / Tools.
  - جاوب No على كل أسئلة العنف والمحتوى. النتيجة المتوقعة: للجميع (Everyone / PEGI 3).
- **Target audience:** 18 and over. ده بيبعد التطبيق عن سياسة تطبيقات الأطفال.
- **News app:** No.
- **Data safety:**
  - Does your app collect or share any of the required user data types? → **No**.
    - ملفات القنوات والموقع بيتعالجوا على الموبايل بس، ومش بيتبعتوا لأي سيرفر.
    - حسب تعريف جوجل، البيانات اللي بتتعالج على الموبايل بس مش بتتحسب «جمع بيانات».
  - Is all data encrypted in transit? → Yes.
- **Government app / Financial features / Health:** No.
- **Foreground services:** مفيش. شيلنا خدمات الإضافات اللي مش مستخدمة من الـ manifest.

## 7. الإرسال للمراجعة
بعد ما الاختبار المغلق يكمّل 14 يوم: **Production → Create new release** → ارفع نفس الـ AAB أو أحدث منه → **Send for review**.
