# Skybound Explorer — Unreal Engine 5 / Android

مشروع أولي للعبة استكشاف حر ثلاثية الأبعاد على Android. لا توجد مهام أو قصة إجبارية؛ قدرات اللاعب المستهدفة: الحركة السريعة، القفز الخارق والطيران.

## الموجود في الحزمة
- مشروع Unreal Engine بصيغة .uproject ووحدة C++.
- شخصية منظور ثالث مع كاميرا Spring Arm، طيران، قفز خارق، ومدخلات قابلة للربط بواجهة لمس.
- مولّد حي حضري إجرائي أولي: طرق، أرصفة، مبانٍ، نوافذ، أشجار، سيارات وحديقة.
- إعدادات جودة أولية وسجل للأصول والتراخيص.

## التشغيل
افتح SkyboundExplorer.uproject في Unreal Engine 5، ولّد ملفات المشروع ثم ابنِ وحدة C++ من بيئة تطوير تدعم Unreal Build Tool. أضف ForeignTownGenerator إلى مستوى فارغ. أنشئ Blueprint مشتقاً من ExplorerCharacter واربط واجهة UMG وفق ANDROID_TOUCH_SETUP_AR.md.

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
