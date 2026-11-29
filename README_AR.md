# Skybound Explorer — Unreal Engine 5 / Android

مشروع أولي للعبة استكشاف حر ثلاثية الأبعاد على Android. لا توجد مهام أو قصة إجبارية؛ قدرات اللاعب المستهدفة: الحركة السريعة، القفز الخارق والطيران.

## الموجود في المستودع
- مشروع Unreal Engine بصيغة .uproject ووحدة C++.
- ملفات Game وEditor Target في مجلد Source.
- GameMode يعيّن ExplorerCharacter كشخصية افتراضية ويولّد الحي الإجرائي عند بدء المستوى.
- شخصية منظور ثالث مع كاميرا Spring Arm، طيران، قفز خارق، ومدخلات لوحة مفاتيح/يد تحكم قابلة للربط بواجهة لمس.
- مولّد حي حضري إجرائي أولي: طرق، أرصفة، مبانٍ، نوافذ، أشجار، سيارات وحديقة.
- إعدادات Android أولية وسجل للأصول والتراخيص.

## إصدار المحرك
ملفات Target تستهدف Unreal Engine 5.4 أو أحدث. يجب أن يطابق إصدار المحرك ونسخة Android SDK/NDK إعدادات جهاز البناء.

## التشغيل محلياً
افتح SkyboundExplorer.uproject في Unreal Engine 5.4+، ثم ولّد ملفات المشروع وابنِ وحدة C++ من بيئة تطوير تدعم Unreal Build Tool. شغّل المشروع في المحرر بعد التحقق من خريطة البدء وإعدادات Android. واجهة اللمس النهائية غير مكتملة؛ راجع ANDROID_TOUCH_SETUP_AR.md.

## بناء APK من GitHub Actions
يوجد Workflow يدوي في `.github/workflows/android-package.yml`. لا يستخدم GitHub-hosted runner لأن Unreal Engine وAndroid toolchain يحتاجان تثبيتاً محلياً وترخيصاً/إعداداً مناسباً.

لتشغيله يلزم:
1. تسجيل Windows self-hosted runner للمستودع.
2. إضافة Labels التالية حرفياً: `unreal-engine` و`android` (إضافة إلى Windows وX64 الافتراضيتين).
3. تثبيت Unreal Engine 5.4+ مع Android SDK/NDK المطابقين لإصدار المحرك على ذلك الجهاز.
4. إنشاء Repository Variable باسم `UE_ROOT` وقيمته مسار تثبيت Unreal Engine، مثل `C:\\Program Files\\Epic Games\\UE_5.4`.
5. من تبويب Actions شغّل **Android package (Unreal Engine)**. عند نجاح البناء يظهر ملف APK ضمن Artifact باسم `SkyboundExplorer-Android-Shipping`.

إذا لم يكن Runner متصلاً ومجهزاً بهذه المتطلبات، سيبقى الـWorkflow منتظراً ولن ينتج APK.

## جودة Android
الإعدادات نقطة انطلاق وليست ضماناً للتوافق. لا يعتمد المشروع على Nanite أو Lumen كمتطلبات للهاتف. اختبر Mobile Forward وMobile Deferred حسب إصدار UE والجهاز. يجب ضبط SDK/NDK وفق وثائق Epic لإصدار المحرك المستخدم.

## حدود حالية مهمة
هذه نسخة Prototype وليست لعبة مكتملة. المولد يستخدم مجسمات Unreal الأساسية وخامات لونية، وليست نماذج بشرية أو مبانٍ فوتوغرافية جاهزة. لم تُضمّن أصول GLB خارجية أو أصوات أو مستوى لعب نهائي أو Widget لمس مكتمل. لم يتم بناء APK أو اختبار الأداء على جهاز Android في هذه البيئة.

## مصادر أصول مقترحة
- Poly Haven (CC0): https://polyhaven.com/
- ambientCG (CC0): https://ambientcg.com/
- Kenney: https://kenney.nl/assets
- Sketchfab: https://sketchfab.com/ — تحقق من ترخيص كل نموذج قبل الاستخدام التجاري.

راجع ASSET_LICENSE_REGISTER.csv لتسجيل المصدر والترخيص الدقيق لكل أصل قبل النشر.
