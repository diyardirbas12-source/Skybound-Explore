# إعداد التحكم باللمس في Android

الكود يوفّر وظائف قابلة للاستدعاء من UMG، لكنه لا يتضمن Widget لمس نهائياً.

1. أنشئ Widget Blueprint باسم WBP_TouchHUD.
2. أضف عصا افتراضية يسار الشاشة للحركة ومنطقة سحب يمين الشاشة للكاميرا.
3. أضف أزرار Jump وSuperJump وFlight.
4. احصل على اللاعب عبر Get Player Character ثم Cast إلى ExplorerCharacter.
5. اربط Flight بـ ToggleFlight وSuperJump بـ SuperJump.
6. أرسل محوري العصا باستمرار إلى SetMoveInput(Forward, Right)، وأرسل (0,0) عند تركها.
7. اربط سحب الكاميرا بـ AddCameraInput(Yaw, Pitch).
8. أنشئ BP_ExplorerCharacter واجعله Default Pawn في GameMode.
9. أضف WBP_TouchHUD إلى Viewport من PlayerController.

يجب بناء المشروع واختباره في إصدار Unreal Engine المستهدف وعلى جهاز Android فعلي؛ لا يُعد هذا الدليل بديلاً عن الاختبار.
