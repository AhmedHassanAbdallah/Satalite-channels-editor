# Sat Master Editor v3 — النسخة الكاملة (5 صيغ + قائمة أساسية SQLite + مزامنة سحابية)

## الجديد في النسخة v3
1. **شاشة وإدارة «القائمة الأساسية» (`lib/ui/master_list_screen.dart` + `master_list_repository.dart`):**
   - حفظ دائم في `SQLite` على الموبايل.
   - ميزة **اعتماد أي ملف رسيفر مرتّب كقائمة أساسية بضغطة زر** (أو إضافة قنوات يدوياً وإعادة ترتيبها بالسحب والإفلات).
   - تطبيق قائمتك الأساسية على أي رسيفر (Sunplus / GX / SIPDB / Chmax) عبر المفتاح المركب `(Frequency ±2MHz + Polarity + SR + SID)`.
2. **المزامنة السحابية اليومية مجاناً (`cloud_sync/`):**
   - ارفع مجلد `cloud_sync/` كمستودع جديد على GitHub وفعل GitHub Pages من مجلد `/docs`.
   - سيعمل `sync_nilesat.yml` يومياً الساعة 5 صباحاً بتوقيت القاهرة لتحديث `nilesat_latest.json` تلقائياً من مستودع `OpenPLi/tuxbox-xml`.
   - ضع رابط GitHub Pages الخاص بك داخل `lib/core/sync/cloud_frequency_sync.dart` في المتغير `defaultFeedUrl`.

## تشغيل مشروع Flutter
```bash
flutter create sat_master_editor
# انسخ pubspec.yaml ومجلد lib/ إلى مشروعك
flutter pub get
flutter run
```
