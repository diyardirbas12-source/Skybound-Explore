# دليل استيراد الأصول ثلاثية الأبعاد — Skybound Explorer

هذه الوثيقة تحدد شروط إدخال الأصول إلى اللعبة. وجود هذا الدليل لا يعني أن ملفات GLB النهائية موجودة بالفعل.

## 1. شخصية اللاعب البشرية

المسار المقترح:
- `assets/characters/player/`

الصيغة: GLB / glTF 2.0.

المتطلبات:
- شخصية بشرية واحدة كاملة، وليست صورة مسطحة أو مجسماً بدائياً.
- هيكل عظمي Humanoid rig واضح، مع عظام الجذع والرأس والذراعين والساقين واليدين.
- نقطة الأصل عند منتصف القدمين، واتجاه أمامي موحد نحو -Z أو توثيق انحراف الاتجاه في إعداد `model_yaw_offset_degrees`.
- مقياس واقعي: ارتفاع الشخصية قرابة 1.7–1.9 متر.
- خامات PBR ومواد متوافقة مع GL Compatibility على Android.
- تجنب الاعتماد على شفافية معقدة أو shaders خاصة بمنصة واحدة.
- تصادم اللاعب يبقى منفصلاً في CharacterBody3D، ولا تستخدم عظام النموذج كبديل عن تصادم الحركة.

الحركات المطلوبة:
- Idle
- Walk
- Run
- Jump أو Fall
- لاحقاً: Turn Left/Right، Crouch، Interact.

يجب تضمين AnimationPlayer داخل المشهد المستورد، أو توفير مشهد PackedScene يحتوي عليه. المتحكم الحالي يكتشف أسماء المقاطع التي تحتوي على الكلمات idle/stand وwalk وrun/sprint وjump/fall، ويمكن تجاوز الأسماء من Inspector.

## 2. معايير فحص الشخصية قبل اعتمادها

- التأكد من عدم وجود أجزاء مفقودة أو انعكاس في الهيكل العظمي.
- فحص اليدين والقدمين والكتفين أثناء جميع الحركات.
- التحقق من عدم انزلاق القدمين بشكل واضح عند المشي.
- التأكد من عدم اختراق الكاميرا للرأس أو الجسم.
- مطابقة حجم النموذج مع كبسولة التصادم، ثم ضبط `model_position_offset` و`model_yaw_offset_degrees`.
- اختبار الأداء على Android فعلي، لا الاكتفاء بعرض النموذج في المحرر.

## 3. أصول المباني والمدينة

المسارات المقترحة:
- `assets/environment/buildings/`
- `assets/environment/props/`
- `assets/environment/vegetation/`
- `assets/vehicles/`

يفضل استخدام وحدات معمارية modular قابلة لإعادة الاستخدام، مع LOD عند الحاجة، ومواد قليلة، ونسخ تصادم مبسطة. يجب أن تتضمن الأصول واجهات وأسقفاً وأبواباً ونوافذ وتفاصيل قابلة للتركيب، لا مجرد صناديق كبيرة.

## 4. التراخيص والإسناد

لا يُدمج أي أصل خارجي قبل تسجيل:
- الاسم والرابط الأصلي للمصدر.
- اسم المؤلف أو الجهة.
- الترخيص الدقيق وإصداره.
- شروط النسبة أو الإسناد.
- ما إذا كان يسمح بالتعديل وإعادة التوزيع والاستخدام التجاري.

الأولوية للأصول CC0 أو MIT أو CC-BY المتوافقة مع النشر. لا تفترض أن كل أصل مجاني قابل لإعادة التوزيع.

## 5. حالة التنفيذ الحالية

- تم تجهيز متحكم اللاعب لاستقبال PackedScene لشخصية GLB، وإخفاء الكبسولة الاحتياطية عند نجاح تحميل النموذج.
- تمت إضافة اكتشاف تلقائي لمقاطع AnimationPlayer الأساسية.
- لم تتم إضافة شخصية GLB بشرية نهائية إلى المستودع حتى الآن.
- المدينة الحالية blockout إجرائي وليست مجموعة مبانٍ فوتورياليستية.
- يجب تحديث هذا القسم فقط بعد إضافة الملفات فعلياً وفحص تراخيصها وتشغيلها.


## نماذج GLB المضافة فعلياً عبر مسار البناء
- Kenney City Kit Suburban: building-type-a.glb, building-type-b.glb, building-type-c.glb.
- مصدر النسخ المثبت: https://github.com/petroulacl/fps-buildings-env-kit/tree/1dd8e932402deb82422920df2e7fd079391e55d3/buildings/kenney-city-kit-suburban/Models/GLB%20format
- يتم تنزيلها في GitHub Actions إلى `assets/kenney_city_kit/` قبل استيراد Godot وتصدير Android.
- الطراز بصري مبسط منخفض التفاصيل؛ لا يُسوّق على أنه photorealistic.


## Poly Haven CC0 high-detail GLB integration
- The Android CI retrieves `street_lamp_01` and `tree_small_02` through the official Poly Haven files API at 2K.
- External glTF buffer and image dependencies are bundled into self-contained GLB files.
- Texture maps are capped at 1K for Android. The 31k-triangle street lamp keeps its source geometry; the 5M-triangle scanned tree is simplified with meshoptimizer before import.
- The city uses six Poly Haven street lamps as detailed hero fixtures and includes the Poly Haven tree as an additional park species. The existing lightweight tree/lamp variants remain for density and performance.
- Every asset is checked for valid source metadata, CC0 provenance, complete external dependencies, normalized Y-up ground bounds, successful Godot import and expected runtime instance counts.
