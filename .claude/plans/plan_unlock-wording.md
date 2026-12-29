# Plan: the unlock screens say what the quick start says (ID-1324)

Where it stands is ID-1324's own lines in BACKLOG.md or CHANGELOG.md, not here.

Andrew asked on 2026-12-29 for the unlock screens to match the new wording of `QUICKSTART.md`'s important section, once that was agreed (ID-1321, closed that day).

## What changes

Agreed by Andrew on 2026-12-29:

1. **His best line moves above the buy button**, from the foot of the screen, with what else a buyer gets: moving and managing devices, and setting it all up with taps on a phone or tablet. NOT NOW stays small and grey, as he likes it.
2. **Two opening sentences say what the buyer gets** (`pitchEdit`, `pitchWatchdogEnable`).
3. **A tick says it is bought once** and works on a phone and a tablet without paying again.
4. The third tick and the text under "What stays free" match the quick start.

A video of the app working is its own item, ID-1325.

## The wording and layout, agreed on 2026-12-29

Mock-up: `.claude/testing/notes/2026-12-29_unlock-screen-mock-up.png`, drawn as a web page in the app's colours and sizes. The buy button ends at 585 on a 360 wide phone after CREATE (369 today) and at 629 after WATCHDOG (522 today), so it is on the first screen of a phone 740 high.

- Above the ticks: "In about ten minutes, for the price of a couple of cups of coffee, every device in your home can be on a VPN that rebuilds itself when PIA's key expires." Then: "A few taps on your phone or tablet replace a maze of router settings: set it all up, move any device on or off a VPN, rename it or turn off its internet."
- Ticks: "One lifetime payment. No subscription, ever." "Buy once for all your Android devices: phone, tablet and future ones!" (Apple devices on an iPhone.) "Works offline once bought, and keeps working." "Nothing is tracked. No advertising id and no ads, ever."
- "Want everything for free?" is a heading of its own, in the style of "What stays free", with this under it: "Build your own: the source code is on GitHub with build instructions. Rather not? Unlock it once, and you'll also help support and development to continue."

### The look, chosen on 2026-12-29

The opening text is in a card (`kField`, a 1 px border, 8 px corners) with a title in its screen's colour and a border to match. Three phrases of his best line are teal ("about ten minutes", "a couple of cups of coffee", "rebuilds itself"), and the first phrase of each tick ("One lifetime payment", "Buy once", "Works offline", "Nothing is tracked"). The "few taps" paragraph stays white. Mock-up: phone 4 of `.claude/testing/notes/2026-12-29_unlock-screen-more-teal.png`, without the teal in that paragraph.

The eleven card texts were agreed the same day; all are below. The watchdog's no longer says "you weren't protected": with an expired key the devices have no internet, not an unprotected one (measured 2026-12-12, ID-844).

## What "buy once" rests on

RevenueCat's page on restore behaviour, read on 2026-12-29 (https://www.revenuecat.com/docs/projects/restore-behavior): when an anonymous user restores a purchase owned by another anonymous user, the two are merged and the purchase is shared. The app never logs anyone in, so every user is anonymous (`lib/entitlement.dart`), and it looks for the account's purchase at each launch. Both devices need the same store account, and Google Play and the App Store don't share purchases. It hasn't been seen on two devices at once here.

## Checks

The unlock screen is checked in every language at 320, 360 and 412 with `sh scripts/check-screens.sh`, since the text is longer than before. A drawn screen is looked at before he is told it is done.

## The new lines

`{brand}` is Android or Apple. Not yet approved in the eleven translations.

### New, en

- `paywallGet`: In about ten minutes, for the price of a couple of cups of coffee, every device in your home can be on a VPN that rebuilds itself when PIA's key expires.
- `paywallTaps`: A few taps on your phone or tablet replace a maze of router settings: set it all up, move any device on or off a VPN, rename it or turn off its internet.
- `paywallLineDevices`: Buy once for all your {brand} devices: phone, tablet and future ones!
- `paywallBuildTitle`: Want everything for free?
- `paywallBuildBody`: Build your own: the source code is on GitHub with build instructions. Rather not? Unlock it once, and you'll also help support and development to continue.

### New, ar

- `paywallGet`: في نحو عشر دقائق، وبثمن فنجانين من القهوة، يمكن أن يكون كل جهاز في منزلك على شبكة VPN تعيد بناء نفسها عند انتهاء صلاحية مفتاح PIA.
- `paywallTaps`: بضع ضغطات على هاتفك أو جهازك اللوحي تغنيك عن متاهة إعدادات الراوتر: أعدّ كل شيء، وانقل أي جهاز إلى شبكة VPN أو خارجها، وأعد تسميته أو أوقف الإنترنت عنه.
- `paywallLineDevices`: اشترِ مرة واحدة لجميع أجهزة {brand} لديك: الهاتف والجهاز اللوحي والأجهزة القادمة!
- `paywallBuildTitle`: تريد كل شيء مجانًا؟
- `paywallBuildBody`: ابنِ التطبيق بنفسك: الشيفرة المصدرية على GitHub مع تعليمات البناء. لا تفضّل ذلك؟ افتح الميزات مرة واحدة، وستساعد أيضًا على استمرار الدعم والتطوير.

### New, de

- `paywallGet`: In etwa zehn Minuten und für den Preis von ein paar Tassen Kaffee kann jedes Gerät in Ihrem Zuhause über ein VPN laufen, das sich selbst neu aufbaut, wenn der Schlüssel von PIA abläuft.
- `paywallTaps`: Ein paar Fingertipps auf Ihrem Handy oder Tablet ersetzen ein Labyrinth aus Router-Einstellungen: Richten Sie alles ein, nehmen Sie jedes Gerät in ein VPN auf oder heraus, benennen Sie es um oder schalten Sie sein Internet aus.
- `paywallLineDevices`: Einmal kaufen für alle Ihre {brand}-Geräte: Handy, Tablet und alle künftigen!
- `paywallBuildTitle`: Wollen Sie alles kostenlos?
- `paywallBuildBody`: Kompilieren Sie die App selbst: Der Quellcode steht auf GitHub, mit einer Anleitung zum Kompilieren. Lieber nicht? Schalten Sie sie einmal frei, und Sie helfen außerdem, dass Support und Entwicklung weitergehen.

### New, es

- `paywallGet`: En unos diez minutos y por el precio de un par de tazas de café, todos los dispositivos de tu casa pueden estar en una VPN que se reconstruye sola cuando caduca la clave de PIA.
- `paywallTaps`: Unos toques en tu teléfono o tableta sustituyen un laberinto de ajustes del router: configúralo todo, pon o quita cualquier dispositivo de una VPN, cámbiale el nombre o córtale internet.
- `paywallLineDevices`: Compra una sola vez para todos tus dispositivos {brand}: ¡teléfono, tableta y los que vengan!
- `paywallBuildTitle`: ¿Lo quieres todo gratis?
- `paywallBuildBody`: Compila tu propia versión: el código fuente está en GitHub, con instrucciones de compilación. ¿Prefieres no hacerlo? Desbloquéala una sola vez y también ayudarás a que el soporte y el desarrollo continúen.

### New, fr

- `paywallGet`: En une dizaine de minutes et pour le prix de deux ou trois tasses de café, chaque appareil de votre maison peut passer par un VPN qui se reconstruit tout seul quand la clé de PIA expire.
- `paywallTaps`: Quelques touches sur votre téléphone ou tablette remplacent un labyrinthe de réglages du routeur : configurez tout, mettez un appareil sur un VPN ou retirez-le, renommez-le ou coupez son accès à Internet.
- `paywallLineDevices`: Un seul achat pour tous vos appareils {brand} : téléphone, tablette et les prochains !
- `paywallBuildTitle`: Vous voulez tout gratuitement ?
- `paywallBuildBody`: Compilez votre propre version : le code source est sur GitHub, avec les instructions de compilation. Vous préférez éviter ? Déverrouillez l'appli une seule fois, et vous aiderez aussi le support et le développement à se poursuivre.

### New, it

- `paywallGet`: In circa dieci minuti e al prezzo di un paio di tazze di caffè, ogni dispositivo di casa può usare una VPN che si ricostruisce da sola quando la chiave di PIA scade.
- `paywallTaps`: Pochi tocchi sul telefono o sul tablet sostituiscono un labirinto di impostazioni del router: configura tutto, metti o togli un dispositivo da una VPN, rinominalo o disattiva il suo accesso a internet.
- `paywallLineDevices`: Un solo acquisto per tutti i tuoi dispositivi {brand}: telefono, tablet e quelli futuri!
- `paywallBuildTitle`: Vuoi tutto gratis?
- `paywallBuildBody`: Compila la tua versione: il codice sorgente è su GitHub, con le istruzioni di compilazione. Preferisci di no? Sblocca l'app una volta sola, e aiuterai anche l'assistenza e lo sviluppo a continuare.

### New, ja

- `paywallGet`: 約10分とコーヒー数杯分の値段で、ご家庭のすべてのデバイスを、PIA の鍵の期限が切れると自動で再構築される VPN に接続できます。
- `paywallTaps`: スマートフォンやタブレットを数回タップするだけで、迷路のようなルーター設定は不要になります。すべての設定、VPN へのデバイスの追加や解除、名前の変更、インターネットの遮断ができます。
- `paywallLineDevices`: 一度の購入で、お使いのすべての {brand} デバイスに：スマートフォン、タブレット、そしてこれからのデバイスにも！
- `paywallBuildTitle`: すべて無料で使いたいですか？
- `paywallBuildBody`: ご自分でビルドしてください。ソースコードは GitHub にあり、ビルド手順も付いています。それは避けたいですか？ 一度ロック解除すれば、サポートと開発の継続にも役立ちます。

### New, nl

- `paywallGet`: In ongeveer tien minuten, en voor de prijs van een paar koppen koffie, kan elk apparaat in uw huis een VPN gebruiken die zichzelf opnieuw opbouwt wanneer de sleutel van PIA verloopt.
- `paywallTaps`: Een paar tikken op uw telefoon of tablet vervangen een doolhof van routerinstellingen: stel alles in, zet elk apparaat op een VPN of haal het eraf, hernoem het of schakel het internet ervan uit.
- `paywallLineDevices`: Eén keer kopen voor al uw {brand}-apparaten: telefoon, tablet en toekomstige!
- `paywallBuildTitle`: Wilt u alles gratis?
- `paywallBuildBody`: Bouw de app zelf: de broncode staat op GitHub, met bouwinstructies. Liever niet? Ontgrendel de app één keer, en u helpt ook om de ondersteuning en ontwikkeling voort te zetten.

### New, pt

- `paywallGet`: Em cerca de dez minutos e pelo preço de umas duas xícaras de café, todos os dispositivos da sua casa podem estar em uma VPN que se reconstrói sozinha quando a chave da PIA expira.
- `paywallTaps`: Alguns toques no celular ou tablet substituem um labirinto de configurações do roteador: configure tudo, coloque ou tire qualquer dispositivo de uma VPN, renomeie-o ou desligue a internet dele.
- `paywallLineDevices`: Compre uma única vez para todos os seus dispositivos {brand}: celular, tablet e os futuros!
- `paywallBuildTitle`: Quer tudo de graça?
- `paywallBuildBody`: Compile sua própria versão: o código-fonte está no GitHub, com instruções de compilação. Prefere não fazer isso? Desbloqueie uma única vez, e você também ajuda o suporte e o desenvolvimento a continuar.

### New, ru

- `paywallGet`: Примерно за десять минут и по цене пары чашек кофе каждое устройство в вашем доме сможет работать через VPN, который сам перестраивается, когда истекает ключ PIA.
- `paywallTaps`: Несколько касаний на телефоне или планшете заменяют лабиринт настроек роутера: настройте всё, подключите любое устройство к VPN или отключите от него, переименуйте его или выключите ему интернет.
- `paywallLineDevices`: Одна покупка для всех ваших устройств {brand}: телефона, планшета и будущих!
- `paywallBuildTitle`: Хотите всё бесплатно?
- `paywallBuildBody`: Соберите приложение сами: исходный код есть на GitHub, там же инструкции по сборке. Не хотите? Разблокируйте его один раз, и вы также поможете продолжать поддержку и разработку.

### New, zh

- `paywallGet`: 大约十分钟，花上几杯咖啡的钱，您家中的每台设备就都可以使用 VPN，而且当 PIA 的密钥过期时，它会自动重建。
- `paywallTaps`: 在手机或平板上点按几下，就能取代迷宫般的路由器设置：完成全部设置，让任何设备使用或停用 VPN，给设备重命名，或关闭它的网络。
- `paywallLineDevices`: 一次购买，适用于您所有的 {brand} 设备：手机、平板，还有将来的设备！
- `paywallBuildTitle`: 想全部免费？
- `paywallBuildBody`: 自己构建：源代码在 GitHub 上，附有构建说明。不想自己动手？只需解锁一次，这也有助于支持与开发继续下去。

### New, zh_Hant

- `paywallGet`: 大約十分鐘，花上幾杯咖啡的錢，您家中的每台裝置就都可以使用 VPN，而且當 PIA 的金鑰到期時，它會自動重建。
- `paywallTaps`: 在手機或平板上點幾下，就能取代迷宮般的路由器設定：完成所有設定，讓任何裝置使用或停用 VPN，為裝置重新命名，或關閉它的網路。
- `paywallLineDevices`: 一次購買，適用於您所有的 {brand} 裝置：手機、平板，還有將來的裝置！
- `paywallBuildTitle`: 想全部免費嗎？
- `paywallBuildBody`: 自己建置：原始碼在 GitHub 上，並附有建置說明。不想自己動手？只要解鎖一次，這也有助於支援與開發繼續下去。

## The card's texts and new titles

Titles that aren't listed use words the app has. Not yet approved in the eleven translations.

### Card, en

- `pitchCreate`: Creating a VPN writes a new PIA configuration into a router slot and picks the fastest server in your region. No computer, no scripts, no keys to copy.
- `pitchEnable`: Enabling brings a tunnel up, then proves traffic is really flowing through it. You'll know it works.
- `pitchEdit`: Change this VPN's region or settings right here. No router web page needed.
- `pitchWatchdog`: The watchdog runs on your router and checks this tunnel for you. When PIA's key expires, it gets a new one, rebuilds the tunnel and emails you. Without it, your VPN stops when the key expires, and stays down until you fix it yourself.
- `pitchWatchdogEnable`: Turn the watchdog back on, and your router repairs this VPN by itself again. No more fixing it by hand.
- `pitchAssign`: Assigning sends this device through a VPN. Everything else on your network stays the same. It takes one tap for each device, and you do not need to know slot numbers. Changed your mind? Move it back just as easily.
- `pitchRedeploy`: Redeploying writes this app version's watchdog script to your router, so the fixes in your update reach the watchdog too. Everything else stays exactly as you set it.
- `pitchMaxVpns`: Run up to five VPNs at once, not just the two ASUS allows by default. One country for the TV, another for your phone.
- `pitchDnsOptions`: Saving writes your DNS choices to your router. The app backs up your old settings, then tests the new ones. If they don't work, it puts the old ones back for you.
- `pitchWidgetKey`: Generating a key puts it on your router, so the home screen widget can show your VPNs' status without you opening the app. That's all the key can do: it can't change a thing.
- `pitchSecureStartup`: Close the last gap: the few seconds while your router starts, when a ping from a device on a VPN could show your real address.
- `paywallTitleCreate`: CREATE A VPN
- `paywallTitleEnable`: ENABLE A VPN
- `paywallTitleEdit`: EDIT A VPN

### Card, ar

- `pitchCreate`: إنشاء شبكة VPN يكتب تكوين PIA جديدًا في ملف تعريف على الراوتر، ويختار أسرع خادم في منطقتك. بلا حاسوب، وبلا نصوص برمجية، وبلا مفاتيح تنسخها.
- `pitchEnable`: التفعيل يشغّل النفق، ثم يثبت أن البيانات تمر عبره فعلًا. ستعرف أنه يعمل.
- `pitchEdit`: غيّر منطقة شبكة VPN هذه أو إعداداتها من هنا مباشرة. لا حاجة إلى صفحة الويب الخاصة بالراوتر.
- `pitchWatchdog`: يعمل المراقب على راوترك ويفحص هذا النفق نيابةً عنك. عند انتهاء صلاحية مفتاح PIA، يحصل على مفتاح جديد ويعيد بناء النفق ويرسل إليك بريدًا إلكترونيًا. ومن دونه تتوقف شبكة VPN لديك عند انتهاء صلاحية المفتاح، وتبقى متوقفة حتى تصلحها بنفسك.
- `pitchWatchdogEnable`: أعد تشغيل المراقب، فيعود راوترك إلى إصلاح شبكة VPN هذه من تلقاء نفسه. لا مزيد من الإصلاح اليدوي.
- `pitchAssign`: تعيين الجهاز يمرّر هذا الجهاز عبر شبكة VPN، ويبقى كل شيء آخر في شبكتك كما هو. يتطلب ضغطة واحدة لكل جهاز، ولا تحتاج إلى معرفة أرقام ملفات التعريف. غيّرت رأيك؟ أعده بالسهولة نفسها.
- `pitchRedeploy`: تكتب إعادة التثبيت نص المراقب البرمجي لإصدار التطبيق هذا إلى الراوتر، حتى تصل إصلاحات التحديث إلى المراقب أيضًا. ويبقى كل شيء آخر كما ضبطته تمامًا.
- `pitchMaxVpns`: شغّل ما يصل إلى خمس شبكات VPN في وقت واحد، لا الاثنتين اللتين تسمح بهما ASUS افتراضيًا فقط. بلد للتلفاز، وآخر لهاتفك.
- `pitchDnsOptions`: الحفظ يكتب اختيارات DNS إلى راوترك. يحتفظ التطبيق بنسخة احتياطية من إعداداتك القديمة، ثم يختبر الجديدة. وإن لم تعمل، أعاد لك القديمة.
- `pitchWidgetKey`: توليد المفتاح يضعه على الراوتر، فتتمكن أداة الشاشة الرئيسية من عرض حالة شبكات VPN لديك دون أن تفتح التطبيق. هذا كل ما يستطيعه المفتاح: لا يمكنه تغيير أي شيء.
- `pitchSecureStartup`: أغلق الثغرة الأخيرة: الثواني القليلة أثناء بدء تشغيل راوترك، حين قد يكشف طلب ping من جهاز على شبكة VPN عنوانك الحقيقي.
- `paywallTitleCreate`: إنشاء شبكة VPN
- `paywallTitleEnable`: تفعيل شبكة VPN
- `paywallTitleEdit`: تعديل شبكة VPN

### Card, de

- `pitchCreate`: Beim Erstellen eines VPN wird eine neue PIA-Konfiguration in ein Profil des Routers geschrieben und der schnellste Server Ihrer Region ausgewählt. Kein Computer, keine Skripte, keine Schlüssel zum Kopieren.
- `pitchEnable`: Beim Aktivieren wird ein Tunnel aufgebaut und dann nachgewiesen, dass wirklich Daten hindurchfließen. Sie wissen, dass es funktioniert.
- `pitchEdit`: Ändern Sie die Region oder die Einstellungen dieses VPNs direkt hier. Die Webseite des Routers brauchen Sie nicht.
- `pitchWatchdog`: Der Watchdog läuft auf Ihrem Router und prüft diesen Tunnel für Sie. Wenn der Schlüssel von PIA abläuft, holt er einen neuen, baut den Tunnel neu auf und schickt Ihnen eine E-Mail. Ohne ihn fällt Ihr VPN aus, wenn der Schlüssel abläuft, und bleibt aus, bis Sie es selbst reparieren.
- `pitchWatchdogEnable`: Schalten Sie den Watchdog wieder ein, und Ihr Router repariert dieses VPN wieder von selbst. Kein Reparieren von Hand mehr.
- `pitchAssign`: Beim Zuweisen wird dieses Gerät durch ein VPN geleitet. Alles andere in Ihrem Netzwerk bleibt unverändert. Es genügt ein Tippen pro Gerät, und Sie müssen keine Profilnummern kennen. Anders überlegt? Machen Sie es genauso einfach rückgängig.
- `pitchRedeploy`: Beim erneuten Bereitstellen wird das Watchdog-Skript dieser App-Version auf Ihren Router geschrieben, sodass die Fehlerbehebungen Ihres Updates auch den Watchdog erreichen. Alles andere bleibt genau so, wie Sie es eingestellt haben.
- `pitchMaxVpns`: Lassen Sie bis zu fünf VPNs gleichzeitig laufen, nicht nur die zwei, die ASUS standardmäßig erlaubt. Ein Land für den Fernseher, ein anderes für Ihr Handy.
- `pitchDnsOptions`: Beim Speichern wird Ihre DNS-Auswahl auf Ihren Router geschrieben. Die App sichert Ihre alten Einstellungen und testet dann die neuen. Wenn sie nicht funktionieren, stellt sie die alten für Sie wieder her.
- `pitchWidgetKey`: Beim Erzeugen wird ein Schlüssel auf Ihrem Router abgelegt, damit das Widget auf dem Startbildschirm den Status Ihrer VPNs anzeigen kann, ohne dass Sie die App öffnen. Mehr kann der Schlüssel nicht: Er kann nichts ändern.
- `pitchSecureStartup`: Schließen Sie die letzte Lücke: die wenigen Sekunden, in denen Ihr Router startet und ein Ping von einem Gerät in einem VPN Ihre echte Adresse zeigen könnte.
- `paywallTitleCreate`: VPN ERSTELLEN
- `paywallTitleEnable`: VPN AKTIVIEREN
- `paywallTitleEdit`: VPN BEARBEITEN

### Card, es

- `pitchCreate`: Crear una VPN escribe una configuración nueva de PIA en una ranura del router y elige el servidor más rápido de tu región. Sin ordenador, sin scripts, sin claves que copiar.
- `pitchEnable`: Al activar se levanta un túnel y luego se demuestra que el tráfico pasa de verdad por él. Sabrás que funciona.
- `pitchEdit`: Cambia la región o los ajustes de esta VPN aquí mismo. No hace falta la página web del router.
- `pitchWatchdog`: El vigilante funciona en tu router y comprueba este túnel por ti. Cuando caduca la clave de PIA, consigue una nueva, reconstruye el túnel y te avisa por correo. Sin él, tu VPN se detiene cuando caduca la clave, y sigue caída hasta que la arregles tú mismo.
- `pitchWatchdogEnable`: Vuelve a activar el vigilante y tu router volverá a reparar esta VPN por sí solo. Se acabó arreglarla a mano.
- `pitchAssign`: Al asignar, este dispositivo sale por una VPN. Todo lo demás de tu red sigue igual. Basta un toque por dispositivo y no necesitas saber los números de ranura. ¿Has cambiado de idea? Vuelve atrás con la misma facilidad.
- `pitchRedeploy`: Volver a instalar escribe en tu router el script del vigilante de esta versión de la app, para que las correcciones de tu actualización lleguen también al vigilante. Todo lo demás queda exactamente como lo configuraste.
- `pitchMaxVpns`: Usa hasta cinco VPN a la vez, no solo las dos que ASUS permite por defecto. Un país para la tele, otro para tu teléfono.
- `pitchDnsOptions`: Guardar escribe en tu router lo que elegiste para el DNS. La app guarda una copia de tus ajustes anteriores y luego prueba los nuevos. Si no funcionan, repone los anteriores por ti.
- `pitchWidgetKey`: Generar una clave la instala en tu router, para que el widget de la pantalla de inicio muestre el estado de tus VPN sin abrir la app. Eso es todo lo que puede hacer la clave: no puede cambiar nada.
- `pitchSecureStartup`: Cierra la última brecha: los pocos segundos en que arranca tu router, cuando un ping desde un dispositivo en una VPN podría mostrar tu dirección real.
- `paywallTitleCreate`: CREAR UNA VPN
- `paywallTitleEnable`: ACTIVAR UNA VPN
- `paywallTitleEdit`: EDITAR UNA VPN

### Card, fr

- `pitchCreate`: Créer un VPN écrit une nouvelle configuration PIA dans un profil du routeur et choisit le serveur le plus rapide de votre région. Pas d'ordinateur, pas de script, pas de clé à copier.
- `pitchEnable`: Activer établit un tunnel, puis prouve que le trafic y passe vraiment. Vous saurez qu'il fonctionne.
- `pitchEdit`: Changez la région ou les réglages de ce VPN ici même. Pas besoin de la page web du routeur.
- `pitchWatchdog`: Le chien de garde fonctionne sur votre routeur et vérifie ce tunnel pour vous. Quand la clé de PIA expire, il en obtient une nouvelle, reconstruit le tunnel et vous envoie un e-mail. Sans lui, votre VPN s'arrête quand la clé expire, et reste coupé jusqu'à ce que vous le répariez vous-même.
- `pitchWatchdogEnable`: Réactivez le chien de garde, et votre routeur recommence à réparer ce VPN tout seul. Fini les réparations à la main.
- `pitchAssign`: Attribuer fait passer cet appareil par un VPN. Le reste de votre réseau ne change pas. Il suffit d'un geste par appareil, et inutile de connaître les numéros de profil. Vous changez d'avis ? Revenez en arrière tout aussi facilement.
- `pitchRedeploy`: Redéployer écrit sur votre routeur le script du chien de garde de cette version de l'appli, pour que les correctifs de votre mise à jour atteignent aussi le chien de garde. Tout le reste demeure exactement comme vous l'avez réglé.
- `pitchMaxVpns`: Faites tourner jusqu'à cinq VPN à la fois, pas seulement les deux qu'ASUS autorise par défaut. Un pays pour la télé, un autre pour votre téléphone.
- `pitchDnsOptions`: Enregistrer écrit vos choix DNS sur votre routeur. L'appli sauvegarde vos anciens réglages, puis teste les nouveaux. S'ils ne fonctionnent pas, elle remet les anciens pour vous.
- `pitchWidgetKey`: Générer une clé la place sur votre routeur, pour que le widget de l'écran d'accueil affiche l'état de vos VPN sans ouvrir l'appli. C'est tout ce que la clé peut faire : elle ne peut rien changer.
- `pitchSecureStartup`: Comblez la dernière faille : les quelques secondes où votre routeur démarre, pendant lesquelles un ping d'un appareil sur un VPN pourrait montrer votre véritable adresse.
- `paywallTitleCreate`: CRÉER UN VPN
- `paywallTitleEnable`: ACTIVER UN VPN
- `paywallTitleEdit`: MODIFIER UN VPN

### Card, it

- `pitchCreate`: Creare una VPN scrive una nuova configurazione PIA in un profilo del router e sceglie il server più veloce nella tua regione. Niente computer, niente script, nessuna chiave da copiare.
- `pitchEnable`: Attivare avvia un tunnel, poi dimostra che il traffico ci passa davvero. Saprai che funziona.
- `pitchEdit`: Cambia la regione o le impostazioni di questa VPN proprio qui. Non serve la pagina web del router.
- `pitchWatchdog`: Il watchdog funziona sul tuo router e controlla questo tunnel per te. Quando la chiave di PIA scade, ne ottiene una nuova, ricostruisce il tunnel e ti invia un'e-mail. Senza, la tua VPN si ferma quando la chiave scade, e resta ferma finché non la ripari tu.
- `pitchWatchdogEnable`: Riattiva il watchdog e il router tornerà a riparare questa VPN da solo. Basta riparazioni a mano.
- `pitchAssign`: Assegnando, questo dispositivo passa attraverso una VPN. Tutto il resto della rete rimane invariato. Serve un tocco per ogni dispositivo e non devi conoscere i numeri dei profili. Hai cambiato idea? Torna indietro con la stessa facilità.
- `pitchRedeploy`: Reinstallare scrive sul router la versione dello script watchdog di questa versione dell'app, così le correzioni dell'aggiornamento arrivano anche al watchdog. Tutto il resto rimane esattamente come lo hai impostato.
- `pitchMaxVpns`: Usa fino a cinque VPN contemporaneamente, non solo le due che ASUS consente per impostazione predefinita. Un paese per la TV, un altro per il telefono.
- `pitchDnsOptions`: Salvare scrive le tue scelte DNS sul router. L'app salva una copia delle vecchie impostazioni, poi prova quelle nuove. Se non funzionano, ripristina quelle vecchie per te.
- `pitchWidgetKey`: Generare una chiave la mette sul router, così il widget della schermata Home può mostrare lo stato delle tue VPN senza che tu debba aprire l'app. È tutto ciò che la chiave può fare: non può cambiare nulla.
- `pitchSecureStartup`: Chiudi l'ultima falla: i pochi secondi in cui il router si avvia, quando un ping da un dispositivo su una VPN potrebbe mostrare il tuo vero indirizzo.
- `paywallTitleCreate`: CREA UNA VPN
- `paywallTitleEnable`: ATTIVA UNA VPN
- `paywallTitleEdit`: MODIFICA UNA VPN

### Card, ja

- `pitchCreate`: VPN を作成すると、ルーターのプロファイルに新しい PIA 設定が書き込まれ、お使いのリージョンで最も速いサーバーが選ばれます。パソコンも、スクリプトも、鍵のコピーも不要です。
- `pitchEnable`: 有効にするとトンネルが確立され、実際に通信が流れていることを確認します。動作していることがはっきり分かります。
- `pitchEdit`: この VPN の地域や設定をここで直接変更できます。ルーターのウェブページは必要ありません。
- `pitchWatchdog`: ウォッチドッグはルーター上で動作し、このトンネルを代わりに確認します。PIA の鍵の期限が切れると、新しい鍵を取得し、トンネルを再構築して、メールでお知らせします。これがないと、鍵の期限が切れたときに VPN が止まり、ご自分で直すまで止まったままになります。
- `pitchWatchdogEnable`: ウォッチドッグを再び有効にすると、ルーターがこの VPN をまた自動で修復するようになります。もう手作業で直す必要はありません。
- `pitchAssign`: 割り当てると、このデバイスの通信は VPN を経由します。ネットワークのほかの部分は変わりません。デバイスごとに1回タップするだけで、プロファイル番号を知る必要はありません。気が変わりましたか？ 同じように簡単に元に戻せます。
- `pitchRedeploy`: 再導入すると、このアプリのバージョンのウォッチドッグスクリプトがルーターに書き込まれ、更新に含まれる修正もウォッチドッグに反映されます。ほかはすべて、設定したとおりのままです。
- `pitchMaxVpns`: ASUS の既定の2つだけでなく、最大5つの VPN を同時に使えます。テレビ用にある国、スマートフォン用に別の国を選べます。
- `pitchDnsOptions`: 「保存」すると、選択した DNS 設定がルーターに書き込まれます。アプリは元の設定をバックアップしてから、新しい設定をテストします。うまく動かなければ、元の設定に戻します。
- `pitchWidgetKey`: ウィジェットの鍵を生成すると、その鍵がルーターに置かれ、アプリを開かなくても、ホーム画面のウィジェットで VPN の状態を表示できます。この鍵にできるのはそれだけです。何も変更できません。
- `pitchSecureStartup`: 最後の隙間をふさぎます。ルーターが起動する数秒の間、VPN 上のデバイスからの ping で実際のアドレスが見えてしまう可能性があります。
- `paywallTitleCreate`: VPN を作成
- `paywallTitleEnable`: VPN を有効化
- `paywallTitleEdit`: VPN を編集

### Card, nl

- `pitchCreate`: Een VPN maken schrijft een nieuwe PIA-configuratie naar een profiel op de router en kiest de snelste server in uw regio. Geen computer, geen scripts, geen sleutels om te kopiëren.
- `pitchEnable`: Inschakelen brengt een tunnel tot stand en bewijst dan dat er echt verkeer doorheen gaat. U weet dat het werkt.
- `pitchEdit`: Wijzig de regio of instellingen van deze VPN gewoon hier. De webpagina van de router is niet nodig.
- `pitchWatchdog`: De watchdog draait op uw router en controleert deze tunnel voor u. Wanneer de sleutel van PIA verloopt, haalt hij een nieuwe op, bouwt de tunnel opnieuw op en stuurt u een e-mail. Zonder watchdog stopt uw VPN wanneer de sleutel verloopt, en blijft hij uit totdat u hem zelf herstelt.
- `pitchWatchdogEnable`: Zet de watchdog weer aan, en uw router repareert deze VPN weer vanzelf. Nooit meer met de hand herstellen.
- `pitchAssign`: Toewijzen stuurt dit apparaat via een VPN. Al het andere op uw netwerk blijft hetzelfde. Dat kost één tik per apparaat, en u hoeft geen profielnummers te kennen. Van gedachten veranderd? Zet het net zo makkelijk terug.
- `pitchRedeploy`: Opnieuw installeren schrijft het watchdog-script van deze appversie naar uw router, zodat de verbeteringen in uw update ook de watchdog bereiken. Al het andere blijft precies zoals u het hebt ingesteld.
- `pitchMaxVpns`: Gebruik tot vijf VPN's tegelijk, niet alleen de twee die ASUS standaard toestaat. Eén land voor de tv, een ander voor uw telefoon.
- `pitchDnsOptions`: Opslaan schrijft uw DNS-keuzes naar uw router. De app maakt een back-up van uw oude instellingen en test dan de nieuwe. Werken ze niet, dan zet de app de oude voor u terug.
- `pitchWidgetKey`: Een sleutel genereren zet die op uw router, zodat de startschermwidget de status van uw VPN's kan tonen zonder dat u de app opent. Meer kan de sleutel niet: hij kan niets wijzigen.
- `pitchSecureStartup`: Dicht het laatste gat: de paar seconden waarin uw router opstart, wanneer een ping van een apparaat op een VPN uw echte adres kan tonen.
- `paywallTitleCreate`: EEN VPN MAKEN
- `paywallTitleEnable`: EEN VPN INSCHAKELEN
- `paywallTitleEdit`: EEN VPN BEWERKEN

### Card, pt

- `pitchCreate`: Criar uma VPN grava uma nova configuração da PIA em um perfil do roteador e escolhe o servidor mais rápido da sua região. Sem computador, sem scripts, sem chaves para copiar.
- `pitchEnable`: Ativar estabelece um túnel e depois prova que o tráfego passa mesmo por ele. Você saberá que funciona.
- `pitchEdit`: Altere a região ou as configurações desta VPN aqui mesmo. Não precisa da página web do roteador.
- `pitchWatchdog`: O watchdog funciona no seu roteador e verifica este túnel para você. Quando a chave da PIA expira, ele obtém uma nova, reconstrói o túnel e envia um e-mail para você. Sem ele, sua VPN para quando a chave expira, e continua fora do ar até você mesmo consertar.
- `pitchWatchdogEnable`: Ative o watchdog de novo, e o seu roteador volta a consertar esta VPN sozinho. Chega de consertar à mão.
- `pitchAssign`: Atribuir envia este dispositivo por uma VPN. Todo o resto da sua rede continua igual. Basta um toque para cada dispositivo, e você não precisa saber os números dos perfis. Mudou de ideia? Volte atrás com a mesma facilidade.
- `pitchRedeploy`: Reinstalar grava o script do watchdog desta versão do app no seu roteador, para que as correções da atualização também cheguem ao watchdog. Todo o resto fica exatamente como você configurou.
- `pitchMaxVpns`: Use até cinco VPNs ao mesmo tempo, não só as duas que a ASUS permite por padrão. Um país para a TV, outro para o celular.
- `pitchDnsOptions`: Salvar grava suas escolhas de DNS no roteador. O app guarda uma cópia das configurações antigas e depois testa as novas. Se não funcionarem, ele restaura as antigas para você.
- `pitchWidgetKey`: Gerar uma chave a grava no roteador, para que o widget da tela inicial possa mostrar o status das suas VPNs sem que você abra o app. É só isso que a chave pode fazer: ela não pode alterar nada.
- `pitchSecureStartup`: Feche a última brecha: os poucos segundos em que o roteador inicia, quando um ping de um dispositivo em uma VPN poderia mostrar seu endereço real.
- `paywallTitleCreate`: CRIAR UMA VPN
- `paywallTitleEnable`: ATIVAR UMA VPN
- `paywallTitleEdit`: EDITAR UMA VPN

### Card, ru

- `pitchCreate`: Создание VPN записывает новую конфигурацию PIA в профиль роутера и выбирает самый быстрый сервер в вашем регионе. Без компьютера, без скриптов, без копирования ключей.
- `pitchEnable`: Включение поднимает туннель, а затем доказывает, что трафик действительно идёт через него. Вы будете знать, что он работает.
- `pitchEdit`: Измените регион или настройки этого VPN прямо здесь. Веб-страница роутера не нужна.
- `pitchWatchdog`: Сторож работает на вашем роутере и проверяет этот туннель за вас. Когда истекает ключ PIA, он получает новый, перестраивает туннель и отправляет вам письмо. Без него ваш VPN остановится, когда истечёт ключ, и не заработает, пока вы сами его не почините.
- `pitchWatchdogEnable`: Включите сторож снова, и роутер опять будет сам восстанавливать этот VPN. Больше не нужно чинить его вручную.
- `pitchAssign`: Назначение направляет это устройство через VPN. Всё остальное в вашей сети остаётся как прежде. Для каждого устройства нужно одно нажатие, и номера профилей знать не нужно. Передумали? Вернуть всё назад так же легко.
- `pitchRedeploy`: Повторная установка записывает скрипт сторожа этой версии приложения на ваш роутер, чтобы исправления из обновления тоже попали к сторожу. Всё остальное остаётся точно таким, как вы настроили.
- `pitchMaxVpns`: Используйте до пяти VPN одновременно, а не только два, которые ASUS разрешает по умолчанию. Одна страна для телевизора, другая для телефона.
- `pitchDnsOptions`: Сохранение записывает выбранные вами настройки DNS на роутер. Приложение сохраняет копию прежних настроек, а затем проверяет новые. Если они не работают, оно вернёт прежние.
- `pitchWidgetKey`: Создание ключа записывает его на роутер, чтобы виджет на главном экране мог показывать состояние ваших VPN без открытия приложения. Это всё, что может ключ: изменить он ничего не может.
- `pitchSecureStartup`: Закройте последнюю брешь: несколько секунд, пока роутер запускается, когда ping с устройства в VPN может показать ваш настоящий адрес.
- `paywallTitleCreate`: СОЗДАТЬ VPN
- `paywallTitleEnable`: ВКЛЮЧИТЬ VPN
- `paywallTitleEdit`: ИЗМЕНИТЬ VPN

### Card, zh

- `pitchCreate`: 创建 VPN 会把一份新的 PIA 配置写入路由器的配置文件，并挑选您所在地区最快的服务器。不需要电脑，不需要脚本，也不用复制密钥。
- `pitchEnable`: 启用会建立隧道，然后证明流量确实在通过它。您会清楚地知道它在工作。
- `pitchEdit`: 就在这里更改此 VPN 的地区或设置。无需路由器的网页。
- `pitchWatchdog`: 看门狗在您的路由器上运行，替您检查此隧道。当 PIA 的密钥过期时，它会获取新密钥、重建隧道，并给您发送电子邮件。没有它，密钥过期时您的 VPN 就会停止，并且一直中断，直到您自己修复。
- `pitchWatchdogEnable`: 重新启用看门狗，您的路由器就会恢复自动修复此 VPN。再也不用手动修复。
- `pitchAssign`: 指定会让此设备走 VPN。网络上的其他一切保持不变。每台设备点一下即可，无需知道配置文件编号。改主意了？同样轻松地改回来。
- `pitchRedeploy`: 重新部署会把此版本应用的看门狗脚本写入路由器，让更新中的修复也作用于看门狗。其他一切都与您的设置完全一样。
- `pitchMaxVpns`: 最多同时运行五个 VPN，而不只是 ASUS 默认允许的两个。电视用一个国家，手机用另一个。
- `pitchDnsOptions`: 保存会把您选择的 DNS 设置写入路由器。应用会备份您的旧设置，然后测试新设置。如果新设置不起作用，它会为您恢复旧设置。
- `pitchWidgetKey`: 生成密钥会把它放到路由器上，使主屏幕小组件无需打开应用就能显示 VPN 状态。密钥只能做到这些：它无法更改任何内容。
- `pitchSecureStartup`: 堵上最后的缺口：路由器启动的那几秒钟里，VPN 上设备发出的 ping 可能会暴露您的真实地址。
- `paywallTitleCreate`: 创建 VPN
- `paywallTitleEnable`: 启用 VPN
- `paywallTitleEdit`: 编辑 VPN

### Card, zh_Hant

- `pitchCreate`: 建立 VPN 會把一份新的 PIA 設定寫入路由器的設定內容，並挑選您所在地區最快的伺服器。不需要電腦，不需要指令碼，也不用複製金鑰。
- `pitchEnable`: 啟用會建立通道，然後證明流量確實在通過它。您會清楚知道它正在運作。
- `pitchEdit`: 就在這裡變更此 VPN 的地區或設定。不需要路由器的網頁。
- `pitchWatchdog`: 看門狗在您的路由器上執行，替您檢查此通道。當 PIA 的金鑰到期時，它會取得新金鑰、重建通道，並寄電子郵件給您。沒有它，金鑰到期時您的 VPN 就會停止，並且一直中斷，直到您自己修復。
- `pitchWatchdogEnable`: 重新啟用看門狗，您的路由器就會恢復自動修復此 VPN。再也不必手動修復。
- `pitchAssign`: 指定會讓此裝置透過 VPN 連線。網路上的其他一切都維持不變。每台裝置點一下即可，不需要知道設定檔編號。改變主意了？同樣輕鬆地改回來。
- `pitchRedeploy`: 重新部署會把目前應用程式版本的看門狗指令碼寫入路由器，讓更新中的修正也套用到看門狗。其他一切都與您的設定完全相同。
- `pitchMaxVpns`: 最多同時執行五個 VPN，而不只是 ASUS 預設允許的兩個。電視用一個國家，手機用另一個。
- `pitchDnsOptions`: 儲存會把您選擇的 DNS 設定寫入路由器。應用程式會備份您的舊設定，然後測試新設定。如果新設定無法運作，它會為您還原舊設定。
- `pitchWidgetKey`: 產生金鑰會把它放到路由器上，讓主畫面小工具無需開啟應用程式，也能顯示您的 VPN 狀態。金鑰只能做到這些：它無法變更任何內容。
- `pitchSecureStartup`: 補上最後的缺口：路由器啟動的那幾秒鐘裡，VPN 上裝置發出的 ping 可能會洩漏您的真實位址。
- `paywallTitleCreate`: 建立 VPN
- `paywallTitleEnable`: 啟用 VPN
- `paywallTitleEdit`: 編輯 VPN

## The third tick and "What stays free"

Taken from the quick start's approved section. Its last paragraph is replaced by `paywallGet`, `paywallBuildTitle` and `paywallBuildBody`.

### en

Tick: Nothing is tracked. No advertising id and no ads, ever.

> Free for everyone, forever: STANDALONE configurations, NETWORK and its speed tests, looking at your router's VPNs via MANAGE, DEVICES, DNS, and your ROUTER LOG.
>
> You can always DISABLE or DELETE a VPN or a WATCHDOG, and UNINSTALL everything the app put on your router; your configured VPNs are retained.
>
> Want everything for free? Build your own: the source code is on GitHub with build instructions. Rather not? Unlock it once and, in about ten minutes and for the price of a couple of cups of coffee, every device in your home can be on a VPN that rebuilds itself when PIA's key expires. You'll also help support and development to continue.

### ar

Tick: لا يُتتبَّع شيء. لا معرّف إعلانات ولا إعلانات، أبدًا.

> مجاني للجميع إلى الأبد: تكوينات الوضع المستقل، والشبكة واختبارات سرعتها، والاطلاع على شبكات VPN في راوترك عبر إدارة، والأجهزة، وDNS، وسجل الراوتر.
>
> ويمكنك دائمًا «إيقاف» أو «حذف» شبكة VPN أو المراقب، وإزالة كل ما وضعه التطبيق على راوترك عبر إلغاء التثبيت؛ وتبقى شبكات VPN المُعدّة لديك محفوظة.
>
> تريد كل شيء مجانًا؟ ابنِ التطبيق بنفسك: الشيفرة المصدرية على GitHub مع تعليمات البناء. لا تفضّل ذلك؟ افتح الميزات مرة واحدة، وفي نحو عشر دقائق وبثمن فنجانين من القهوة، يمكن أن يكون كل جهاز في منزلك على شبكة VPN تعيد بناء نفسها عند انتهاء صلاحية مفتاح PIA. وستساعد أيضًا على استمرار الدعم والتطوير.

### de

Tick: Nichts wird nachverfolgt. Keine Werbe-ID und niemals Werbung.

> Für alle kostenlos, für immer: STANDALONE-Konfigurationen, NETZWERK und seine Geschwindigkeitstests, das Ansehen der VPNs Ihres Routers über VERWALTEN, GERÄTE, DNS und Ihr ROUTER-PROTOKOLL.
>
> Sie können ein VPN oder einen WATCHDOG jederzeit DEAKTIVIEREN oder LÖSCHEN und mit ENTFERNEN alles entfernen, was die App auf Ihren Router gebracht hat; Ihre eingerichteten VPNs bleiben erhalten.
>
> Wollen Sie alles kostenlos? Kompilieren Sie die App selbst: Der Quellcode steht auf GitHub, mit einer Anleitung zum Kompilieren. Lieber nicht? Schalten Sie sie einmal frei, und in etwa zehn Minuten und für den Preis von ein paar Tassen Kaffee kann jedes Gerät in Ihrem Zuhause über ein VPN laufen, das sich selbst neu aufbaut, wenn der Schlüssel von PIA abläuft. Außerdem helfen Sie, dass Support und Entwicklung weitergehen.

### es

Tick: No se rastrea nada. Sin identificador publicitario ni anuncios, nunca.

> Gratis para todo el mundo, para siempre: las configuraciones de INDEPENDIENTE; RED, con sus pruebas de velocidad; y consultar las VPN de tu router en ADMINISTRAR, DISPOSITIVOS, DNS y tu REGISTRO DEL ROUTER.
>
> Siempre puedes DESACTIVAR o ELIMINAR una VPN o un VIGILANTE, y quitar con DESINSTALAR todo lo que la app puso en tu router; las VPN configuradas se conservan.
>
> ¿Lo quieres todo gratis? Compila tu propia versión: el código fuente está en GitHub, con instrucciones de compilación. ¿Prefieres no hacerlo? Desbloquéala una sola vez y, en unos diez minutos y por el precio de un par de tazas de café, todos los dispositivos de tu casa pueden estar en una VPN que se reconstruye sola cuando caduca la clave de PIA. También ayudarás a que el soporte y el desarrollo continúen.

### fr

Tick: Rien n'est suivi. Aucun identifiant publicitaire, aucune publicité, jamais.

> Gratuit pour tous, pour toujours : les configurations AUTONOME ; RÉSEAU, avec ses tests de débit ; et la consultation des VPN de votre routeur dans GÉRER, APPAREILS, DNS et votre JOURNAL ROUTEUR.
>
> Vous pouvez toujours DÉSACTIVER ou SUPPRIMER un VPN ou un CHIEN DE GARDE, et retirer avec DÉSINSTALLER tout ce que l'appli a mis sur votre routeur ; vos VPN configurés sont conservés.
>
> Vous voulez tout gratuitement ? Compilez votre propre version : le code source est sur GitHub, avec les instructions de compilation. Vous préférez éviter ? Déverrouillez l'appli une seule fois et, en une dizaine de minutes et pour le prix de deux ou trois tasses de café, chaque appareil de votre maison peut passer par un VPN qui se reconstruit tout seul quand la clé de PIA expire. Vous aiderez aussi le support et le développement à se poursuivre.

### it

Tick: Non viene tracciato nulla. Nessun ID pubblicitario e nessuna pubblicità, mai.

> Gratis per tutti, per sempre: le configurazioni STANDALONE; RETE, con i suoi test di velocità; e la visualizzazione delle VPN del router in GESTISCI, DISPOSITIVI, DNS e il REGISTRO DEL ROUTER.
>
> Puoi sempre DISATTIVARE o ELIMINARE una VPN o un WATCHDOG, e rimuovere con DISINSTALLA tutto ciò che l'app ha installato sul router; le VPN configurate restano conservate.
>
> Vuoi tutto gratis? Compila la tua versione: il codice sorgente è su GitHub, con le istruzioni di compilazione. Preferisci di no? Sblocca l'app una volta sola e, in circa dieci minuti e al prezzo di un paio di tazze di caffè, ogni dispositivo di casa può usare una VPN che si ricostruisce da sola quando la chiave di PIA scade. Aiuterai anche l'assistenza e lo sviluppo a continuare.

### ja

Tick: 一切追跡されません。広告も、広告 ID もありません。

> 全員、永久に無料: スタンドアロンの構成、ネットワークと速度テスト、管理でのルーターの VPN の閲覧、デバイス、DNS、ルーターログの閲覧。
>
> VPN やウォッチドッグは、いつでも「無効化」または「削除」できます。また、アプリがルーターに導入したものは、アンインストールですべて削除できます。設定済みの VPN は残ります。
>
> すべて無料で使いたいですか？ ご自分でビルドしてください。ソースコードは GitHub にあり、ビルド手順も付いています。それは避けたいですか？ 一度ロック解除すれば、約10分とコーヒー数杯分の値段で、ご家庭のすべてのデバイスを、PIA の鍵の期限が切れると自動で再構築される VPN に接続できます。サポートと開発の継続にも役立ちます。

### nl

Tick: Er wordt niets gevolgd. Geen advertentie-ID en nooit advertenties.

> Gratis voor iedereen, voor altijd: STANDALONE-configuraties, NETWERK en de snelheidstests, en het bekijken van de VPN's van uw router via BEHEREN, APPARATEN, DNS en uw ROUTERLOGBOEK.
>
> U kunt altijd een VPN of een WATCHDOG UITSCHAKELEN of VERWIJDEREN, en met DEÏNSTALLEREN alles verwijderen wat de app op uw router heeft gezet; uw ingestelde VPN's blijven bewaard.
>
> Wilt u alles gratis? Bouw de app zelf: de broncode staat op GitHub, met bouwinstructies. Liever niet? Ontgrendel de app één keer en in ongeveer tien minuten, en voor de prijs van een paar koppen koffie, kan elk apparaat in uw huis een VPN gebruiken die zichzelf opnieuw opbouwt wanneer de sleutel van PIA verloopt. Zo helpt u ook om de ondersteuning en ontwikkeling voort te zetten.

### pt

Tick: Nada é rastreado. Sem ID de publicidade e sem anúncios, nunca.

> Gratuito para todos, para sempre: configurações INDEPENDENTE, a REDE e seus testes de velocidade, e a visualização das VPNs do seu roteador em GERENCIAR, DISPOSITIVOS, DNS e no REGISTRO DO ROTEADOR.
>
> Você sempre pode DESATIVAR ou EXCLUIR uma VPN ou um WATCHDOG, e remover com DESINSTALAR tudo o que o app instalou no seu roteador; suas VPNs configuradas são mantidas.
>
> Quer tudo de graça? Compile sua própria versão: o código-fonte está no GitHub, com instruções de compilação. Prefere não fazer isso? Desbloqueie uma única vez e, em cerca de dez minutos e pelo preço de umas duas xícaras de café, todos os dispositivos da sua casa podem estar em uma VPN que se reconstrói sozinha quando a chave da PIA expira. Você também ajuda o suporte e o desenvolvimento a continuar.

### ru

Tick: Ничего не отслеживается. Никакого рекламного идентификатора и никакой рекламы, никогда.

> Бесплатно для всех и навсегда: конфигурации ОТДЕЛЬНЫЙ ФАЙЛ, раздел СЕТЬ с проверками скорости, а также просмотр VPN вашего роутера в разделе УПРАВЛЕНИЕ и разделов УСТРОЙСТВА, DNS и ЖУРНАЛ РОУТЕРА.
>
> Вы всегда можете ОТКЛЮЧИТЬ или УДАЛИТЬ VPN или СТОРОЖ, а также убрать с помощью УДАЛИТЬ ВСЁ всё, что приложение установило на роутер; ваши настроенные VPN сохраняются.
>
> Хотите всё бесплатно? Соберите приложение сами: исходный код есть на GitHub, там же инструкции по сборке. Не хотите? Разблокируйте его один раз, и примерно за десять минут и по цене пары чашек кофе каждое устройство в вашем доме сможет работать через VPN, который сам перестраивается, когда истекает ключ PIA. Вы также поможете продолжать поддержку и разработку.

### zh

Tick: 不做任何跟踪。没有广告 ID，也没有广告，永远如此。

> 对所有人永久免费： 独立配置、网络及其测速，以及通过管理查看路由器的 VPN、查看设备、DNS 和路由器日志。
>
> 您随时可以停用或删除 VPN 或看门狗，并通过卸载删除应用放到路由器上的全部内容；您已配置的 VPN 会保留。
>
> 想全部免费？ 自己构建：源代码在 GitHub 上，附有构建说明。不想自己动手？只需解锁一次，大约十分钟，花上几杯咖啡的钱，您家中的每台设备就都可以使用 VPN，而且当 PIA 的密钥过期时，它会自动重建。这也有助于支持与开发继续下去。

### zh_Hant

Tick: 不會進行任何追蹤。沒有廣告識別碼，也永遠沒有廣告。

> 對所有人永久免費： 獨立設定的設定、網路及其測速，以及透過管理查看路由器的 VPN、查看裝置、DNS 和路由器記錄。
>
> 您隨時都可以「停用」或「刪除」VPN 或看門狗，並透過解除安裝移除應用程式放到路由器上的所有東西；您已設定的 VPN 會保留。
>
> 想全部免費嗎？ 自己建置：原始碼在 GitHub 上，並附有建置說明。不想自己動手？只要解鎖一次，大約十分鐘，花上幾杯咖啡的錢，您家中的每台裝置就都可以使用 VPN，而且當 PIA 的金鑰到期時，它會自動重建。這也有助於支援與開發繼續下去。
