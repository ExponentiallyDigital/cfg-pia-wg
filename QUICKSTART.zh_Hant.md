<h1>
  <img src="./assets/icon/splash_detail.png" alt="cfg-pia-wg" width="150" align="middle" />
  &nbsp;CFG-PIA-WG
</h1>

[العربية](QUICKSTART.ar.md) | [Deutsch](QUICKSTART.de.md) | [English](QUICKSTART.md) | [Español](QUICKSTART.es.md) | [Français](QUICKSTART.fr.md) | [Italiano](QUICKSTART.it.md) | [日本語](QUICKSTART.ja.md) | [Nederlands](QUICKSTART.nl.md) | [Português](QUICKSTART.pt.md) | [Русский](QUICKSTART.ru.md) | [简体中文](QUICKSTART.zh.md) | **繁體中文**

---

<a id="quick-start"></a>

## 快速入門

大約十分鐘內，讓家中的每一台裝置都透過 VPN 享有私密與安全的保護。分為兩個部分：先設定您的路由器，再設定您的網路。對某個步驟不確定嗎？請點選它的連結，所有說明都在 [README](README.zh_Hant.md) 中。

**您需要：** 一個現有的 PIA 訂閱（本應用程式使用您的 PIA 使用者名稱與密碼，您不必另外向 PIA 付費），以及一台支援 WireGuard 的 ASUS 路由器（大多數都支援，但並非全部，無論搭配 ASUS 或 Merlin 韌體皆然）。若使用原廠韌體，您還需要一支 USB 隨身碟。請先安裝本應用程式（[3](README.zh_Hant.md#3-pre-built-release)）。沒有 ASUS 路由器？請直接跳到第 10 步。

> [!IMPORTANT]
> 更改路由器是一次付費、永久解鎖。
>
> - **對所有人永久免費：** [獨立設定](https://www.exponentiallydigital.com/app/standalone)的設定、[網路](https://www.exponentiallydigital.com/app/network)及其測速，以及透過[管理](https://www.exponentiallydigital.com/app/manage)查看路由器的 VPN、查看[裝置](https://www.exponentiallydigital.com/app/devices)、[DNS](https://www.exponentiallydigital.com/app/dns) 和[路由器記錄](https://www.exponentiallydigital.com/app/router-log)。您隨時都可以「停用」或「刪除」[VPN](https://www.exponentiallydigital.com/app/manage) 或[看門狗](https://www.exponentiallydigital.com/app/watchdog)，並透過[解除安裝](https://www.exponentiallydigital.com/app/settings)移除應用程式放到路由器上的所有東西；您已設定的 VPN 會保留。
> - **需要解鎖：** 將變更寫入您的路由器。您第一次點選任何會執行此動作的項目時，應用程式會提供解鎖。一次付費，永久使用，永遠不需要訂閱。您是在應用程式內購買，與您的 PIA 訂閱分開。不會進行任何追蹤。沒有廣告識別碼，也永遠沒有廣告。
> - **想全部免費嗎？** 自己建置：原始碼在 GitHub 上，並附有建置說明。不想自己動手？只要解鎖一次，大約十分鐘，花上幾杯咖啡的錢，您家中的每台裝置就都可以使用 VPN，而且當 PIA 的金鑰到期時，它會自動重建。這也有助於支援與開發繼續下去。

> [!TIP]
>
> - 在任何畫面上開啟**漢堡選單**（[5.12](README.zh_Hant.md#512-hamburger-menu)），即可跳到「應用程式記錄」或「路由器記錄」等項目，然後返回您原本所在的位置。
> - 在 **Android** 上請關閉電池最佳化；在 **iOS** 上，當畫面正在將**變更**寫入您的路由器時，請停留在該畫面，直到轉圈圖示消失為止（[6](README.zh_Hant.md#6-notes)）。

---

<a id="1-set-up-your-router"></a>

### 1. 設定您的路由器

在瀏覽器中開啟路由器網頁管理介面（[4.1](README.zh_Hant.md#41-enabling-prerequisites)）：

1. **備份路由器設定：** 透過進階設定 -> 系統管理 -> 還原/匯出/上傳設定 -> 匯出設定，備份您的路由器設定（[5](README.zh_Hant.md#5-using-the-app)）。這個檔案包含路由器儲存的每一個密碼與金鑰，請把它放在私密的地方。
2. **開啟 SSH：** 進階設定 -> 系統管理 -> 系統設定 -> 服務 -> 啟動 SSH（僅限 LAN），然後點**套用**。連接埠保持 22，或記下您選擇的連接埠：第 5 步會用到。
3. **僅限原廠韌體：** 將一支可用空間至少有幾百 MB 的 USB 隨身碟插入路由器（NTFS、FAT32 或 ext4，不可用 exFAT，[4.1.2](README.zh_Hant.md#412-preparing-the-usb-stick)），點選 **USB 相關應用**，並安裝**下載大師**（[4.1.3](README.zh_Hant.md#413-installing-download-master)）。視您的網速而定，大約需要兩分鐘。之後請不要再動它。
4. **僅限 Merlin 韌體：** 請確認在系統管理 -> 系統設定 -> 基本設定中，已開啟 *Enable JFFS custom scripts and config*。

<a id="2-set-up-your-network"></a>

### 2. 設定您的網路

為什麼要指定每一台裝置？指定的裝置只會使用它的通道或完全不能上網，因此不會退回到您不經 VPN 的網際網路連線。之後，預設連線會涵蓋任何新裝置。

<div align="center">

```mermaid
%%{init: {"htmlLabels": false, "flowchart": {"wrappingWidth": 400}}}%%
flowchart LR
  P["您的裝置"] -- "指定" --> W5["wgc5: Melbourne"]
  N["新裝置"] -- "預設" --> W5
  T["平板"] -- "指定" --> W1["wgc1: Sydney"]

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

<p align="center"><em>請指定您擁有的所有裝置。在您也指定它之前，預設連線會涵蓋任何新裝置。</em></p>

手機上已安裝本應用程式嗎？請點選下方的畫面名稱以開啟它。

5. **[看門狗](https://www.exponentiallydigital.com/app/watchdog)**（位於主選單上）會依您選定的間隔檢查通道，並且在 PIA 的金鑰定期過期時建立新的金鑰。將預先填好的位址換成您路由器的 IP 位址，例如 `192.168.50.1`（路由器網頁的區域網路 -> 「區域網路 IP」下，於 **IP 位址** 欄位中列出您的路由器 IP 位址），並輸入您用來登入路由器網頁的使用者名稱與密碼。如果您改過 SSH 連接埠，請在後面加上冒號與連接埠：`192.168.50.1:2222`。然後點**連線至路由器**。在原廠韌體上，應用程式解鎖後會詢問是否安裝兩個小型輔助程式：請允許它（[4.1.4](README.zh_Hant.md#414-installing-the-helper-binaries)）。如果您是在「建立/編輯」時解鎖，請返回主選單並再次開啟「看門狗」，讓它有機會詢問。
6. 選擇 **wgc5**，然後點**建立/編輯**。選取附近的 PIA 地區，輸入您的 PIA 使用者名稱與密碼，並保留它建議的 ping 目標與「DNS 伺服器」。如果您的路由器已經使用 Quad9，請改為輸入 `1.1.1.1, 1.0.0.1` 作為「DNS 伺服器」（[5.2.2](README.zh_Hant.md#522-dns-where-your-lookups-go)）。

   - *選用*，**電子郵件通知**：開啟**啟用電子郵件通知**，然後填寫**寄件者**與**收件人**（您的電子郵件位址）、**SMTP 伺服器** `smtp.gmail.com:465`、**SMTP 使用者名稱**（您的電子郵件位址），以及**SMTP 密碼**（應用程式密碼，不是您平常使用的密碼，[5.3.1](README.zh_Hant.md#531-email-alerts)）。然後點**傳送測試郵件**。

   最後點**儲存並部署**（[5.3](README.zh_Hant.md#53-watchdog---watchdog-wireguard-configuration)）。路由器會儲存您的 PIA 與電子郵件密碼，因此看門狗不必依賴應用程式也能運作。當它顯示 **● 運作中** 時，即表示已經就緒（[5.2](README.zh_Hant.md#52-manage---manage-router-pia-wireguard-configuration)）。

> [!TIP]
> **要指定手機嗎？** 在下方的第 7 步之前，請先為您的家用 Wi-Fi 關閉手機的隨機 MAC 位址（[5.4.4](README.zh_Hant.md#544-phones-and-random-mac-addresses)）。

7. **[裝置](https://www.exponentiallydigital.com/app/devices)**：請先開啟所有裝置的電源。在畫面最上方，將**預設連線**設為 **wgc5**（[5.4.3](README.zh_Hant.md#543-the-default-connection)）。接著由上往下，點一下每部裝置並選擇 **wgc5**，然後點畫面底部的**套用**。如果某部裝置顯示「讓此裝置連線一次後才能指定它」，請等它下次開機時再回到這個步驟。有裝置沒出現嗎？請讓它使用您的網路，例如在該裝置上開啟一個網頁，然後點**重新整理**（在 Merlin 上，請將清單往下拉，[5.4.5](README.zh_Hant.md#545-where-the-device-list-comes-from)）。應用程式可能會給裝置一個固定位址，讓它的指定一直跟著它（[5.4.2](README.zh_Hant.md#542-a-practical-how-to)）。變更**預設連線**會重新啟動每個通道，最多需要一分鐘才會完成（之後再把某部裝置改到其他通道，幾乎立即生效）。
8. **[網路](https://www.exponentiallydigital.com/app/network)**：顯示每條通道的出口，以及這台裝置正在使用的位址，因此不需要外部網頁。指定過的裝置應該顯示您的 PIA 地區而非網路業者，您常用的網站與登入也會照常運作。速度如何？路由器卡片上的**測速**會測量您不經 VPN 的網際網路連線；通道卡片上的**測速**則會測量該 VPN。每次測試都會用掉大量流量，並且會先詢問您（[5.5](README.zh_Hant.md#55-network---public-addresses)）。

**DNS 並不只是跟著您的其他流量走。** 裝置在開啟網站之前，會先查詢該網站的位址。這種查詢有自己的伺服器、自己的設定，有時還有自己的路徑。以下是建議的設定：

<div align="center">

```mermaid
%%{init: {"htmlLabels": false, "flowchart": {"wrappingWidth": 400}}}%%
%%{init: {"layout": "dagre", "flowchart": {"minNodeWidth": 109, "nodeSpacing": 10, "rankSpacing": 36}}}%%
flowchart TB
  Q["DNS 查詢<br/>誰在查詢？"]
  Q --> AW5["您的裝置<br/>（已指定）"]
  Q --> AW1["平板<br/>（已指定）"]
  Q --> ADH["各個<br/>看門狗"]
  Q --> AS["新裝置、<br/>路由器"]
  AW5 --> W5["wgc5: Melbourne<br/>（預設連線）<br/>Quad9"]
  AW1 --> W1["wgc1:<br/>Sydney<br/>Quad9"]
  ADH --> DH["DoH<br/>伺服器<br/>Cloudflare"]
  AS --> S["解析器<br/>（加密已開啟）<br/>Cloudflare"]
  W5 -.-> WD(["設定位置：<br/>看門狗"])
  W1 -.-> WD
  DH -.-> WD
  S -.-> DS(["設定位置：<br/>DNS 設定"])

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

<p align="center"><em>由哪些 DNS 伺服器回應，取決於是誰在查詢（原廠韌體；在 Merlin 上，新裝置使用 wgc5）。</em></p>

9. *選用*，**[DNS 設定](https://www.exponentiallydigital.com/app/dns-settings)**：在**解析器**下選擇一個解析器（如果您的 VPN 使用 Quad9，就不要選 Quad9；VPN 預設使用的正是它），確認**加密**，然後點**儲存**。應用程式接著會測試一次名稱查詢，如果失敗，就會把您原本的設定放回去（[5.6](README.zh_Hant.md#56-dns---where-your-routers-lookups-go-and-every-dns-option)）。更多說明請見 [ROUTER-DNS.md](ROUTER-DNS.md)。

**有新裝置嗎？** 一加入網路就會使用 wgc5，但也請把它指定好。在您指定之前，如果該通道已停用或正在重建，它仍可能不經 VPN 就對外連線。

**想讓一台裝置使用另一個地區嗎？**在 **wgc1** 上建立第二個看門狗，並將該裝置指定到它。

---

**沒有 ASUS 路由器？**

10. **[獨立設定](https://www.exponentiallydigital.com/app/standalone)** 會在您的手機上為任何裝置或路由器產生 WireGuard 設定。將它複製或分享到 WireGuard 應用程式中（[5.1](README.zh_Hant.md#51-standalone---generate-a-pia-wireguard-configuration)）。這是免費的。

---
