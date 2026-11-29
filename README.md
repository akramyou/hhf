# نماء | دراسات توسع التجزئة

تطبيق Flutter عربي لدراسة توسع الفروع في السعودية. **Android ARM64 فقط**. تأتي معه لقطة سعودية من OpenStreetMap ويعمل بملف الماستر الذي تختاره من جهازك، دون حساب أو مفتاح API أو إعداد عناوين خدمات.

## الاستخدام

1. ثبّت ملف **namaa-android-arm64-v8a.apk** من [تنزيل APK](https://raw.githubusercontent.com/aalhitari-ops/akram/android-downloads/namaa-android-arm64-v8a.apk).
2. من **البيانات ← اختر ملف الماستر**، افتح مصنف Saudi_Retail_National_Master_Compact.xlsx من الجهاز. احذف نسخة التطبيق أو استبدلها من الشاشة نفسها.
3. افتح **استكشف** لاختيار منطقة أو محافظة أو مركز أو مدينة أو حي. يمكنك إدخال إحداثيات أو تحديد نقطة على الخريطة بالضغط المطول.
4. أضف أسماء المنافسين والعبارات بالعربية والإنجليزية. تعرض الدراسة عدد المطابقات لكل عبارة والفئة والمصدر. تعمل اللقطة المحلية تلقائيًا، ويتاح تحديث اختياري من Overpass.
5. احفظ تقريرك لمقارنته بدراسات أخرى أو شارك ملف CSV للمنشآت. أضف معاينة الموقع والإيجار والتكاليف والهامش لحساب مبيعات التعادل الشهرية.

الحدود والخرائط وأزمنة الوصول تحتاج الإنترنت. يعمل الحصر الجوي من اللقطة وملف Excel حتى عند تعذر تحديث OpenStreetMap. ملفك ودراساتك محليان. تتلقى الخدمات العامة إحداثيات الدراسة اللازمة لاستعلاماتها وطلبات الخرائط. لا يحتوي المشروع ولا ملف APK على مصنف العمل الخاص.

المنافسون الظاهرون هم المنشآت المكتشفة. غياب نتائج عبارة أو منافسين من المنطقة قد يعني نقص التغطية. ترتيب الأحياء السكاني فرز أولي. نقاط الاستكشاف تحتاج معاينة وبيانات إيجار وتحققًا من التوافر قبل الالتزام بالموقع. [المنهجية ومراجعة المستودعات](docs/methodology-ar.md) · [بيان بيانات الخريطة](assets/osm/NOTICE.md)

## التطوير

Flutter 3.50.1 وAndroid SDK 36 وJDK 21.

```sh
flutter pub get
flutter analyze
flutter test
flutter build apk --release --target-platform android-arm64 --split-per-abi
```

مرّر المسار المحلي للمصنف في NAMAA_TEST_WORKBOOK لتشغيل اختبار الاستيراد على البيانات الحقيقية. APK الإصدار الشخصي يستخدم توقيع Android التطويري لدعم التثبيت المباشر. استخدم مفتاح توقيع خاصًا عند اعتماد قناة توزيع دائمة.

لبناء لقطة أحدث ثبّت osmium وshapely في Python، ثم مرّر [مستخلص دول الخليج من Geofabrik](https://download.geofabrik.de/asia/gcc-states.html) و[حدود Natural Earth](https://github.com/nvkelso/natural-earth-vector/blob/master/geojson/ne_10m_admin_0_countries.geojson) إلى أداة التحديث.

```sh
python tools/build_osm_snapshot.py gcc-states-latest.osm.pbf ne_10m_admin_0_countries.geojson assets/osm/saudi-pois.json.gz
```
