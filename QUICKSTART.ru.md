<h1>
  <img src="./assets/icon/splash_detail.png" alt="cfg-pia-wg" width="150" align="middle" />
  &nbsp;CFG-PIA-WG
</h1>

[العربية](QUICKSTART.ar.md) | [Deutsch](QUICKSTART.de.md) | [English](QUICKSTART.md) | [Español](QUICKSTART.es.md) | [Français](QUICKSTART.fr.md) | [Italiano](QUICKSTART.it.md) | [日本語](QUICKSTART.ja.md) | [Nederlands](QUICKSTART.nl.md) | [Português](QUICKSTART.pt.md) | **Русский** | [简体中文](QUICKSTART.zh.md) | [繁體中文](QUICKSTART.zh_Hant.md)

---

<a id="quick-start"></a>

## Быстрый старт

Каждое устройство в вашем доме, приватное и защищённое, через VPN примерно за десять минут. Две части: настройте роутер, затем настройте сеть. Сомневаетесь в каком-то шаге? Перейдите по ссылке: всё подробно объяснено в [Прочти меня](README.ru.md).

**Понадобится:** действующая подписка PIA (приложение использует ваши имя пользователя и пароль PIA, а платить PIA ничего дополнительно не нужно) и роутер ASUS с поддержкой WireGuard (большинство, но не все, с прошивкой ASUS или Merlin). На заводской прошивке также понадобится USB-флешка. Установите приложение ([3](README.ru.md#3-pre-built-release)). Нет роутера ASUS? Перейдите к шагу 10.

> [!IMPORTANT]
> Изменение роутера требует разблокировки: одна покупка, навсегда.
>
> - **Бесплатно для всех и навсегда:** конфигурации [ОТДЕЛЬНЫЙ ФАЙЛ](https://www.exponentiallydigital.com/app/standalone), раздел [СЕТЬ](https://www.exponentiallydigital.com/app/network) с проверками скорости, а также просмотр VPN вашего роутера в разделе [УПРАВЛЕНИЕ](https://www.exponentiallydigital.com/app/manage) и разделов [УСТРОЙСТВА](https://www.exponentiallydigital.com/app/devices), [DNS](https://www.exponentiallydigital.com/app/dns) и [ЖУРНАЛ РОУТЕРА](https://www.exponentiallydigital.com/app/router-log). Вы всегда можете ОТКЛЮЧИТЬ или УДАЛИТЬ [VPN](https://www.exponentiallydigital.com/app/manage) или [СТОРОЖ](https://www.exponentiallydigital.com/app/watchdog), а также убрать с помощью [УДАЛИТЬ ВСЁ](https://www.exponentiallydigital.com/app/settings) всё, что приложение установило на роутер; ваши настроенные VPN сохраняются.
> - **Нужна разблокировка:** запись изменений на роутер. При первом нажатии на кнопку, которая это делает, приложение предложит разблокировку. Один платёж на всё время, подписки не будет никогда. Купить её можно в приложении, отдельно от подписки PIA. Ничего не отслеживается. Никакого рекламного идентификатора и никакой рекламы, никогда.
> - **Хотите всё бесплатно?** Соберите приложение сами: исходный код есть на GitHub, там же инструкции по сборке. Не хотите? Разблокируйте его один раз, и примерно за десять минут и по цене пары чашек кофе каждое устройство в вашем доме сможет работать через VPN, который сам перестраивается, когда истекает ключ PIA. Вы также поможете продолжать поддержку и разработку.

> [!TIP]
>
> - На любом экране откройте **меню** ([5.12](README.ru.md#512-hamburger-menu)), чтобы быстро перейти, например, к ЖУРНАЛУ ПРИЛОЖЕНИЯ или ЖУРНАЛУ РОУТЕРА, а затем вернитесь туда, где вы были.
> - На **Android** выключите оптимизацию батареи, на **iOS** оставайтесь на любом экране, который применяет **изменения** к роутеру, пока индикатор загрузки не исчезнет ([6](README.ru.md#6-notes)).

---

<a id="1-set-up-your-router"></a>

### 1. Настройте роутер

В веб-интерфейсе роутера через браузер ([4.1](README.ru.md#41-enabling-prerequisites)):

1. **Сделайте резервную копию настроек роутера:** создайте копию настроек через Дополнительные настройки → Администрирование → Restore/Save/Upload Setting → Save setting ([5](README.ru.md#5-using-the-app)). Файл содержит все пароли и ключи, которые хранит роутер, поэтому храните его в надёжном месте, где его не увидят посторонние.
2. **Включите SSH:** Дополнительные настройки → Администрирование → Система → Служба → Включить SSH (LAN only), затем нажмите **Применить**. Оставьте порт 22 или запомните тот, который выберете: он понадобится на шаге 5.
3. **Только заводская прошивка:** вставьте в роутер USB-флешку с несколькими сотнями МБ свободного места (NTFS, FAT32 или ext4, но не exFAT, [4.1.2](README.ru.md#412-preparing-the-usb-stick)), затем нажмите **USB-приложение** и установите **Download Master** ([4.1.3](README.ru.md#413-installing-download-master)). Это займёт около двух минут, в зависимости от скорости интернета. После этого оставьте всё как есть.
4. **Только прошивка Merlin:** убедитесь, что опция *Enable JFFS custom scripts and config* включена в разделе Администрирование → Система → Basic Config.

<a id="2-set-up-your-network"></a>

### 2. Настройте сеть

Зачем назначать каждое устройство? Назначенное устройство выходит в интернет через свой туннель или не выходит вовсе, поэтому не переходит на обычное подключение к интернету без VPN. Подключение по умолчанию затем берёт на себя всё новое.

<div align="center">

```mermaid
%%{init: {"htmlLabels": false, "flowchart": {"wrappingWidth": 400}}}%%
flowchart LR
  P["ВАШИ УСТРОЙСТВА"] -- "назначены" --> W5["wgc5: Melbourne"]
  N["НОВЫЕ УСТРОЙСТВА"] -- "по умолчанию" --> W5
  T["ПЛАНШЕТ"] -- "назначен" --> W1["wgc1: Sydney"]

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

<p align="center"><em>Назначьте все свои устройства. Подключение по умолчанию принимает всё новое, пока вы не назначите и его.</em></p>

Читаете это на телефоне, где установлено приложение? Нажмите на название экрана ниже, чтобы его открыть.

5. **[СТОРОЖ](https://www.exponentiallydigital.com/app/watchdog)** в главном меню проверяет туннель с интервалом, который вы выбрали, и, когда ключ PIA периодически истекает, создаёт новый. Замените заранее заполненный адрес на IP-адрес вашего роутера, например `192.168.50.1` (IP-адрес роутера указан на его веб-странице в разделе LAN → IP LAN, в поле **IP address**), и введите имя пользователя и пароль, которые вы используете для входа в веб-интерфейс роутера. Если вы меняли порт SSH, добавьте его через двоеточие: `192.168.50.1:2222`. Затем нажмите **ПОДКЛЮЧИТЬСЯ К РОУТЕРУ**. На заводской прошивке, когда приложение будет разблокировано, оно предложит установить две небольшие вспомогательные программы: разрешите это ([4.1.4](README.ru.md#414-installing-the-helper-binaries)). Если вы разблокировали приложение при нажатии СОЗДАТЬ/ИЗМЕНИТЬ, вернитесь в главное меню и снова откройте СТОРОЖ, чтобы приложение могло это предложить.
6. Выберите **wgc5**, затем нажмите **СОЗДАТЬ/ИЗМЕНИТЬ**. Выберите ближайший регион PIA, введите имя пользователя и пароль PIA и оставьте предложенные приложением адреса для проверки связи и DNS-серверы. Если ваш роутер уже использует Quad9, укажите вместо предложенных DNS-серверов `1.1.1.1, 1.0.0.1` ([5.2.2](README.ru.md#522-dns-where-your-lookups-go)).

   - *По желанию*, **уведомления по почте**: включите **Включить уведомления по почте**, затем заполните **От кого** и **Кому** (ваш адрес эл. почты), **SMTP-сервер** `smtp.gmail.com:465`, **Имя пользователя SMTP** (ваш адрес эл. почты) и **Пароль SMTP** (пароль приложения, а не обычный пароль, [5.3.1](README.ru.md#531-email-alerts)). Затем нажмите **ПРОБНОЕ ПИСЬМО**.

   Завершите, нажав **СОХРАНИТЬ И УСТАНОВИТЬ** ([5.3](README.ru.md#53-watchdog---watchdog-wireguard-configuration)). Роутер хранит ваши пароли PIA и пароли эл. почты, поэтому сторож может работать без приложения. Туннель готов, когда на экране появится **● РАБОТАЕТ** ([5.2](README.ru.md#52-manage---manage-router-pia-wireguard-configuration)).

> [!TIP]
> **Назначаете телефон?** Перед шагом 7 выключите на нём случайный MAC-адрес для домашней Wi-Fi-сети ([5.4.4](README.ru.md#544-phones-and-random-mac-addresses)).

7. **[УСТРОЙСТВА](https://www.exponentiallydigital.com/app/devices)**: сначала включите все свои устройства. Вверху экрана задайте **Подключение по умолчанию** как **wgc5** ([5.4.3](README.ru.md#543-the-default-connection)). Прокручивая экран вниз, нажмите каждое устройство и выберите **wgc5**, затем **ПРИМЕНИТЬ** внизу экрана. Если устройство показывает «подключите это устройство хотя бы раз, чтобы назначить его», вернитесь к этому шагу, когда оно будет включено в следующий раз. Устройство не появляется в списке? Заставьте его использовать вашу сеть, например откройте на нём веб-страницу, затем нажмите **ОБНОВИТЬ** (на Merlin потяните список вниз, [5.4.5](README.ru.md#545-where-the-device-list-comes-from)). Приложение может выдать устройству постоянный адрес, чтобы назначение сохранялось за ним ([5.4.2](README.ru.md#542-a-practical-how-to)). Изменение **подключения по умолчанию** перезапускает все туннели, и это может занять до минуты (после этого перенос устройства происходит почти мгновенно).
8. **[СЕТЬ](https://www.exponentiallydigital.com/app/network)**: показывает, откуда выходит каждый туннель и какой адрес использует это устройство, поэтому внешние сайты не нужны. Назначенное устройство должно показывать ваш регион PIA, а не интернет-провайдера, а ваши обычные сайты и входы работают как обычно. Какая скорость? **ПРОВЕРИТЬ СКОРОСТЬ** на карточке роутера измеряет подключение к интернету без VPN, а **ПРОВЕРИТЬ СКОРОСТЬ** на карточке туннеля измеряет этот VPN. Каждая проверка тратит много трафика, и приложение сначала спросит вас ([5.5](README.ru.md#55-network---public-addresses)).

**DNS не просто следует за остальным вашим трафиком.** Прежде чем открыть сайт, устройство запрашивает его адрес. У этого запроса свои серверы, свои настройки и иногда свой маршрут. Ниже показана рекомендуемая настройка:

<div align="center">

```mermaid
%%{init: {"htmlLabels": false, "flowchart": {"wrappingWidth": 400}}}%%
%%{init: {"layout": "dagre", "flowchart": {"minNodeWidth": 117, "nodeSpacing": 10, "rankSpacing": 36}}}%%
flowchart TB
  Q["DNS-ЗАПРОС<br/>кто спрашивает?"]
  Q --> AW5["ВАШИ<br/>УСТРОЙСТВА<br/>(назначены)"]
  Q --> AW1["ПЛАНШЕТ<br/>(назначен)"]
  Q --> ADH["ВСЕ<br/>СТОРОЖА"]
  Q --> AS["НОВЫЕ<br/>УСТРОЙСТВА,<br/>РОУТЕР"]
  AW5 --> W5["wgc5: Melbourne<br/>(по умолчанию)<br/>Quad9"]
  AW1 --> W1["wgc1:<br/>Sydney<br/>Quad9"]
  ADH --> DH["DoH-<br/>сервер<br/>Cloudflare"]
  AS --> S["РЕЗОЛВЕР<br/>(с шифрованием)<br/>Cloudflare"]
  W5 -.-> WD(["задаётся в разделе<br/>СТОРОЖ"])
  W1 -.-> WD
  DH -.-> WD
  S -.-> DS(["задаётся в разделе<br/>НАСТРОЙКИ DNS"])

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

<p align="center"><em>Какие DNS-серверы ответят, зависит от того, кто спрашивает (заводская прошивка: на Merlin новые устройства используют wgc5).</em></p>

9. *Необязательно*, **[НАСТРОЙКИ DNS](https://www.exponentiallydigital.com/app/dns-settings)**: выберите DNS-резолвер в разделе **РЕЗОЛВЕР** (не Quad9, если ваш VPN использует его, как это сделано по умолчанию), проверьте **ШИФРОВАНИЕ**, затем нажмите **СОХРАНИТЬ**. Затем приложение проверяет DNS-запрос и, если проверка не удалась, возвращает прежние настройки ([5.6](README.ru.md#56-dns---where-your-routers-lookups-go-and-every-dns-option)). Подробнее в [ROUTER-DNS.md](ROUTER-DNS.md).

**Появилось новое устройство?** Оно использует wgc5, как только подключается к сети, но его тоже нужно назначить. Пока вы этого не сделаете, оно может выйти в интернет без VPN, если туннель отключён или пересоздаётся.

**Нужно одно устройство в другом регионе?** Создайте второй сторож на **wgc1** и назначьте на него это устройство.

---

**Нет роутера ASUS?**

10. **[ОТДЕЛЬНЫЙ ФАЙЛ](https://www.exponentiallydigital.com/app/standalone)** создаёт на телефоне конфигурацию WireGuard для любого устройства или роутера. Скопируйте её или передайте в приложение WireGuard ([5.1](README.ru.md#51-standalone---generate-a-pia-wireguard-configuration)). Это бесплатно.

---
