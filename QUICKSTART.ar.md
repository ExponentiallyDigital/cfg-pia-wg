<h1>
  <img src="./assets/icon/splash_detail.png" alt="cfg-pia-wg" width="150" align="middle" />
  &nbsp;CFG-PIA-WG
</h1>

**العربية** | [Deutsch](QUICKSTART.de.md) | [English](QUICKSTART.md) | [Español](QUICKSTART.es.md) | [Français](QUICKSTART.fr.md) | [Italiano](QUICKSTART.it.md) | [日本語](QUICKSTART.ja.md) | [Nederlands](QUICKSTART.nl.md) | [Português](QUICKSTART.pt.md) | [Русский](QUICKSTART.ru.md) | [简体中文](QUICKSTART.zh.md) | [繁體中文](QUICKSTART.zh_Hant.md)

---

<a id="quick-start"></a>

## البداية السريعة

كل جهاز في منزلك، خاص وآمن، عبر نفق VPN في نحو عشر دقائق. جزءان: إعداد راوترك، ثم إعداد شبكتك. لست متأكدًا من خطوة؟ اتبع رابطها، فكل شيء مشروح في [README](README.ar.md).

**ما تحتاجه:** اشتراك PIA قائم (يستخدم التطبيق اسم مستخدم PIA وكلمة مروره، ولا تدفع لـPIA أي مبلغ إضافي)، وراوتر ASUS يدعم WireGuard (معظمها يدعمه، لا كلها، ببرنامج ASUS الثابت أو Merlin). وعلى برنامج المصنع الثابت ستحتاج أيضًا إلى ذاكرة USB. ثبّت التطبيق ([3](README.ar.md#3-pre-built-release)). لا يوجد راوتر ASUS؟ انتقل إلى الخطوة 10.

> [!IMPORTANT]
> تغيير راوترك يحتاج إلى فتح الميزات بشراء واحد مدى الحياة.
>
> - **مجاني للجميع إلى الأبد:** تكوينات [الوضع المستقل](https://www.exponentiallydigital.com/app/standalone)، و[الشبكة](https://www.exponentiallydigital.com/app/network) واختبارات سرعتها، والاطلاع على شبكات VPN في راوترك عبر [إدارة](https://www.exponentiallydigital.com/app/manage)، و[الأجهزة](https://www.exponentiallydigital.com/app/devices)، و[DNS](https://www.exponentiallydigital.com/app/dns)، و[سجل الراوتر](https://www.exponentiallydigital.com/app/router-log). ويمكنك دائمًا «إيقاف» أو «حذف» شبكة [VPN](https://www.exponentiallydigital.com/app/manage) أو [المراقب](https://www.exponentiallydigital.com/app/watchdog)، وإزالة كل ما وضعه التطبيق على راوترك عبر [إلغاء التثبيت](https://www.exponentiallydigital.com/app/settings)؛ وتبقى شبكات VPN المُعدّة لديك محفوظة.
> - **يحتاج إلى فتح الميزات:** كتابة التغييرات على راوترك. ومن أول مرة تضغط فيها شيئًا يفعل ذلك، يعرض عليك التطبيق فتح الميزات. دفعة واحدة مدى الحياة. دون اشتراك، أبدًا. تشتريه داخل التطبيق، منفصلًا عن اشتراكك في PIA. لا يُتتبَّع شيء. لا معرّف إعلانات ولا إعلانات، أبدًا.
> - **تريد كل شيء مجانًا؟** ابنِ التطبيق بنفسك: الشيفرة المصدرية على GitHub مع تعليمات البناء. لا تفضّل ذلك؟ افتح الميزات مرة واحدة، وفي نحو عشر دقائق وبثمن فنجانين من القهوة، يمكن أن يكون كل جهاز في منزلك على شبكة VPN تعيد بناء نفسها عند انتهاء صلاحية مفتاح PIA. وستساعد أيضًا على استمرار الدعم والتطوير.

> [!TIP]
>
> - افتح **القائمة ذات الأسطر الثلاثة** ([5.12](README.ar.md#512-hamburger-menu)) على أي شاشة للانتقال إلى أشياء مثل «سجل التطبيق» أو «سجل الراوتر»، ثم ارجع إلى المكان الذي كنت فيه.
> - على **Android** أوقف تحسين البطارية، وعلى **iOS** ابقَ على أي شاشة تُطبّق **تغييرات** على راوترك حتى يختفي المؤشر الدوّار ([6](README.ar.md#6-notes)).

---

<a id="1-set-up-your-router"></a>

### 1. إعداد راوترك

في واجهة الويب للراوتر عبر المتصفح ([4.1](README.ar.md#41-enabling-prerequisites)):

1. **انسخ إعدادات راوترك احتياطيًا:** خذ نسخة احتياطية من إعدادات الراوتر عبر Advanced Settings ← Administration ← Restore/Save/Upload Setting ← Save setting ([5](README.ar.md#5-using-the-app)). يحتوي الملف على كل كلمة مرور ومفتاح يحتفظ به راوترك، فاحفظه في مكان خاص.
2. **شغّل SSH:** «Advanced Settings» ← «Administration» ← «System» ← «Service» ← «Enable SSH» (على الشبكة المحلية فقط)، ثم اضغط **«Apply»**. اترك المنفذ 22، أو سجّل المنفذ الذي تختاره: ستحتاجه في الخطوة 5.
3. **برنامج المصنع الثابت فقط:** ضع ذاكرة USB بها بضع مئات الميغابايتات فارغة في الراوتر (NTFS أو FAT32 أو ext4، لا exFAT، [4.1.2](README.ar.md#412-preparing-the-usb-stick))، ثم انقر على **«USB Application»** وثبّت **«Download Master»** ([4.1.3](README.ar.md#413-installing-download-master)). يستغرق ذلك نحو دقيقتين، حسب سرعة إنترنتك. ولا تلمسه بعد ذلك.
4. **برنامج Merlin فقط:** تأكد من أن *«Enable JFFS custom scripts and config»* مُشغَّل في Administration ← System ← Basic Config.

<a id="2-set-up-your-network"></a>

### 2. إعداد شبكتك

لماذا تُعيّن كل جهاز؟ الجهاز المعيّن يستخدم نفقه أو لا شيء، فلا يعود إلى اتصال الإنترنت دون VPN. ثم يتولى الاتصال الافتراضي أي جهاز جديد.

<div align="center">

```mermaid
%%{init: {"htmlLabels": false, "flowchart": {"wrappingWidth": 400}}}%%
flowchart LR
  P["أجهزتك"] -- "معيّنة" --> W5["wgc5: Melbourne"]
  N["الأجهزة الجديدة"] -- "افتراضي" --> W5
  T["الجهاز اللوحي"] -- "معيّن" --> W1["wgc1: Sydney"]

  classDef wgc5 fill:#1A1D2E,stroke:#BBDC17,color:#BBDC17
  classDef wgc1 fill:#1A1D2E,stroke:#19D7F9,color:#19D7F9
  classDef askP fill:#BBDC17,stroke:#BBDC17,color:#1A1D2E
  classDef askN fill:#FD55AC,stroke:#FD55AC,color:#1A1D2E
  classDef askT fill:#19D7F9,stroke:#19D7F9,color:#1A1D2E
  class W5 wgc5
  class W1 wgc1
  class P askP
  class N askN
  class T askT
  linkStyle 0 stroke:#809710,stroke-width:2px
  linkStyle 1 stroke:#FD41A2,stroke-width:2px
  linkStyle 2 stroke:#059CB7,stroke-width:2px
```

</div>

<p align="center"><em>عيّن كل ما تملكه. يتولى الاتصال الافتراضي أي جهاز جديد إلى أن تعيّنه هو أيضًا.</em></p>

على هاتفك، ومعك التطبيق مثبّتًا؟ اضغط اسم الشاشة أدناه لفتحها.

5. **[المراقب](https://www.exponentiallydigital.com/app/watchdog)**، في القائمة الرئيسية، يفحص النفق بالفاصل الزمني الذي تختاره، وحين تنتهي صلاحية مفتاح PIA دوريًا، يبني مفتاحًا جديدًا. استبدل العنوان المعبّأ مسبقًا بعنوان IP الخاص براوترك، مثل `192.168.50.1` (يُدرج عنوان IP الخاص براوترك في صفحة الويب تحت LAN ← LAN IP، في الحقل **«IP address»**)، وأدخل اسم المستخدم وكلمة المرور اللذين تستخدمهما لتسجيل الدخول إلى صفحة الويب الخاصة بالراوتر. وإن غيّرت منفذ SSH، فأضفه بعد نقطتين: `192.168.50.1:2222`. ثم اضغط **«الاتصال بالراوتر»**. على برنامج المصنع الثابت، بعد فتح ميزات التطبيق يطلب تثبيت برنامجين مساعدين صغيرين: اسمح بذلك ([4.1.4](README.ar.md#414-installing-the-helper-binaries)). وإن فتحت الميزات من «إنشاء/تعديل»، فارجع إلى القائمة الرئيسية وافتح «المراقب» مرة أخرى حتى يتمكن من الطلب.
6. اختر **wgc5**، ثم **«إنشاء/تعديل»**. اختر منطقة PIA قريبة، وأدخل اسم مستخدم PIA وكلمة مروره، واحتفظ بهدفي ping وخوادم DNS التي يقترحها. وإن كان راوترك يستخدم Quad9 بالفعل، فأدخل `1.1.1.1, 1.0.0.1` بدلًا منها كخوادم DNS ([5.2.2](README.ar.md#522-dns-where-your-lookups-go)).

   - *اختياري*، **التنبيهات بالبريد الإلكتروني**: شغّل **«تشغيل التنبيهات بالبريد الإلكتروني»**، ثم املأ **«من»** و**«إلى»** (عنوان بريدك الإلكتروني)، و**«خادم SMTP (المضيف:المنفذ)»** `smtp.gmail.com:465`، و**«اسم مستخدم SMTP»** (عنوان بريدك الإلكتروني)، و**«كلمة مرور SMTP»** (كلمة مرور تطبيق، لا كلمة مرورك العادية، [5.3.1](README.ar.md#531-email-alerts))، ثم اضغط **«رسالة اختبار»**.

   أنهِ بـ**«حفظ وتثبيت»** ([5.3](README.ar.md#53-watchdog---watchdog-wireguard-configuration)). يحتفظ الراوتر بكلمتي مرور PIA والبريد الإلكتروني، فيستطيع المراقب العمل دون التطبيق. يصبح جاهزًا حين يُظهر **«● يعمل»** ([5.2](README.ar.md#52-manage---manage-router-pia-wireguard-configuration)).

> [!TIP]
> **هل تُعيّن هاتفًا؟** أوقف خاصية عنوان MAC العشوائي لهاتفك على شبكة Wi-Fi المنزلية قبل الخطوة 7 أدناه ([5.4.4](README.ar.md#544-phones-and-random-mac-addresses)).

7. **[الأجهزة](https://www.exponentiallydigital.com/app/devices)**: شغّل جميع أجهزتك أولًا. في أعلى الشاشة، اضبط **«الاتصال الافتراضي»** على **wgc5** ([5.4.3](README.ar.md#543-the-default-connection)). انزل في الشاشة، واضغط كل جهاز واختر **wgc5**، ثم اضغط **«تطبيق»** في أسفل الشاشة. إن ظهرت عبارة «صِل هذا الجهاز بالشبكة مرة واحدة ليُتاح تعيينه.»، فعُد إلى هذه الخطوة حين يكون الجهاز مشغّلًا في المرة القادمة. لا يظهر جهاز؟ اجعله يستخدم شبكتك، مثلًا بفتح صفحة ويب عليه، ثم اضغط **«تحديث البيانات»** (على Merlin، اسحب القائمة إلى الأسفل، [5.4.5](README.ar.md#545-where-the-device-list-comes-from)). قد يمنح التطبيق الجهاز عنوانًا ثابتًا حتى يبقى تعيينه معه ([5.4.2](README.ar.md#542-a-practical-how-to)). يعيد تغيير **«الاتصال الافتراضي»** تشغيل كل نفق، ويستغرق ذلك دقيقة على الأكثر (بعد ذلك، نقل الجهاز يتم تقريبًا فورًا).
8. **[الشبكة](https://www.exponentiallydigital.com/app/network)**: تُظهر مكان خروج كل نفق، والعنوان الذي يستخدمه هذا الجهاز، فلا تحتاج إلى صفحة ويب خارجية. ينبغي أن يُظهر الجهاز المعيّن منطقة PIA الخاصة بك، لا مزوّد إنترنتك، وتعمل مواقعك المعتادة وتسجيلات دخولك كالمعتاد. وما سرعته؟ **«اختبار السرعة»** على بطاقة «الراوتر» يقيس اتصال إنترنتك دون VPN، و**«اختبار السرعة»** على بطاقة النفق يقيس ذلك الـVPN. يستهلك كل اختبار بيانات كثيرة، ويسألك قبل أن يبدأ ([5.5](README.ar.md#55-network---public-addresses)).

**لا يتبع DNS ببساطة بقية حركة بياناتك.** قبل أن يتمكن أي جهاز من فتح موقع ويب، يستعلم عن عنوان الموقع. ولهذا الاستعلام خوادمه الخاصة، وإعداداته الخاصة، وأحيانًا مساره الخاص. فيما يلي إعداد موصى به:

<div align="center">

```mermaid
%%{init: {"htmlLabels": false, "flowchart": {"wrappingWidth": 400}}}%%
%%{init: {"layout": "dagre", "flowchart": {"minNodeWidth": 109, "nodeSpacing": 10, "rankSpacing": 36}}}%%
flowchart TB
  Q["⁧استعلام DNS⁩<br/>من يسأل؟"]
  Q --> AW5["أجهزتك<br/>(معيّنة)"]
  Q --> AW1["الجهاز اللوحي<br/>(معيّن)"]
  Q --> ADH["كل<br/>مراقب"]
  Q --> AS["الأجهزة الجديدة،<br/>الراوتر"]
  AW5 --> W5["wgc5: Melbourne<br/>(الاتصال الافتراضي)<br/>Quad9"]
  AW1 --> W1["wgc1:<br/>Sydney<br/>Quad9"]
  ADH --> DH["خادم<br/>DoH<br/>Cloudflare"]
  AS --> S["⁧محلّل DNS⁩<br/>(التشفير مُشغَّل)<br/>Cloudflare"]
  W5 -.-> WD(["يُضبط في<br/>المراقب"])
  W1 -.-> WD
  DH -.-> WD
  S -.-> DS(["يُضبط في<br/>⁧إعدادات DNS⁩"])

  classDef step fill:#1A1D2E,stroke:#3A3F55,color:#C8C8C8
  classDef wgc5 fill:#1A1D2E,stroke:#BBDC17,color:#BBDC17
  classDef wgc1 fill:#1A1D2E,stroke:#19D7F9,color:#19D7F9
  classDef resolver fill:#1A1D2E,stroke:#FD55AC,color:#C8C8C8
  classDef doh fill:#1A1D2E,stroke:#699CFC,color:#C8C8C8
  classDef watchdog fill:#1A1D2E,stroke:#699CFC,color:#699CFC
  classDef dns fill:#1A1D2E,stroke:#FD55AC,color:#FD55AC
  class Q step
  class S resolver
  class W5 wgc5
  class W1 wgc1
  class DH doh
  class WD watchdog
  class DS dns
  classDef askW5 fill:#BBDC17,stroke:#BBDC17,color:#1A1D2E
  class AW5 askW5
  classDef askW1 fill:#19D7F9,stroke:#19D7F9,color:#1A1D2E
  class AW1 askW1
  classDef askDH fill:#699CFC,stroke:#699CFC,color:#1A1D2E
  class ADH askDH
  classDef askS fill:#FD55AC,stroke:#FD55AC,color:#1A1D2E
  class AS askS
  linkStyle 0 stroke:#809710,stroke-width:2px
  linkStyle 1 stroke:#059CB7,stroke-width:2px
  linkStyle 2 stroke:#4A7FE0,stroke-width:2px
  linkStyle 3 stroke:#FD41A2,stroke-width:2px
  linkStyle 4 stroke:#809710,stroke-width:2px
  linkStyle 5 stroke:#059CB7,stroke-width:2px
  linkStyle 6 stroke:#4A7FE0,stroke-width:2px
  linkStyle 7 stroke:#FD41A2,stroke-width:2px
  linkStyle 8 stroke:#809710,stroke-width:2px
  linkStyle 9 stroke:#059CB7,stroke-width:2px
  linkStyle 10 stroke:#4A7FE0,stroke-width:2px
  linkStyle 11 stroke:#FD41A2,stroke-width:2px
```

</div>

<p align="center"><em>من يسأل هو الذي يحدّد خوادم DNS التي تجيب (برنامج المصنع الثابت: على Merlin، تستخدم الأجهزة الجديدة wgc5).</em></p>

9. *اختياري*، **[إعدادات DNS](https://www.exponentiallydigital.com/app/dns-settings)**: اختر محلّلًا تحت **«محلّل DNS»** (لا Quad9 إن كانت شبكة VPN لديك تستخدمه، كما تفعل افتراضيًا)، وتحقّق من **«التشفير»**، ثم اضغط **«حفظ»**. يختبر التطبيق بعدها استعلام اسم، ويعيد إعداداتك القديمة إن فشل ([5.6](README.ar.md#56-dns---where-your-routers-lookups-go-and-every-dns-option)). للمزيد، انظر [ROUTER-DNS.md](ROUTER-DNS.md).

**هل لديك جهاز جديد؟** سيستخدم الجهاز wgc5 بمجرد انضمامه، لكن عيّنه أيضًا. وإلى أن تفعل، يمكنه الخروج إلى الإنترنت دون VPN إذا كان ذلك النفق مُوقَفًا أو يُعاد بناؤه.

**هل تريد جهازًا واحدًا في منطقة أخرى؟** أنشئ مراقبًا ثانيًا على **wgc1**، وعيّن ذلك الجهاز إليه.

---

**لا يوجد راوتر ASUS؟**

10. **[الوضع المستقل](https://www.exponentiallydigital.com/app/standalone)** يُنشئ تكوين WireGuard على هاتفك لأي جهاز أو راوتر. انسخه أو شاركه إلى تطبيق WireGuard ([5.1](README.ar.md#51-standalone---generate-a-pia-wireguard-configuration)). وهو مجاني.

---
