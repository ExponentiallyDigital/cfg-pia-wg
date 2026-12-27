<h1>
  <img src="./assets/icon/splash_detail.png" alt="cfg-pia-wg" width="150" align="middle" />
  &nbsp;CFG-PIA-WG
</h1>

[العربية](QUICKSTART.ar.md) | [Deutsch](QUICKSTART.de.md) | [English](QUICKSTART.md) | [Español](QUICKSTART.es.md) | [Français](QUICKSTART.fr.md) | [Italiano](QUICKSTART.it.md) | [日本語](QUICKSTART.ja.md) | [Nederlands](QUICKSTART.nl.md) | [Português](QUICKSTART.pt.md) | [Русский](QUICKSTART.ru.md) | [简体中文](QUICKSTART.zh.md) | **繁體中文**

## 快速入門

只需一次，大約十分鐘。下面的每一步在 [README](README.zh_Hant.md) 中都有詳細說明：如果對某一步不確定，請點它的連結。

**您需要：** 一個現有的 PIA 訂閱（本應用程式使用您的 PIA 使用者名稱與密碼，您不必另外向 PIA 付費），以及一台在 VPN Fusion 中支援 WireGuard 的 ASUS 路由器：原廠韌體 3.0.0.4.388 或更新版本，或 Asuswrt-Merlin。沒有 ASUS 路由器？請直接跳到第 11 步。

> [!IMPORTANT]
> **查看免費。更改路由器則是一次付費、永久解鎖。**
>
> - **對所有人永久免費：** 獨立設定、「網路」及其測速，以及查看路由器的 VPN、裝置、DNS 和記錄。您隨時可以「停用」或「刪除」VPN 或看門狗，並移除應用程式放到路由器上的所有東西；您已設定的 VPN 會保留。
> - **需要解鎖：** 「建立」、「啟用」或「編輯」VPN（第 6 步）或看門狗（第 7 步）、在「裝置」中「套用」（第 8 步）、在「DNS 設定」中「儲存」（第 10 步），以及「啟動防護」、「VPN 同時運作上限」，以及為小工具金鑰「產生」。您第一次點選其中任何一項時，應用程式會提供解鎖。一次付費，永久使用。永遠不需要訂閱。
>
> 您是在應用程式內購買，與您的 PIA 訂閱分開。不會進行任何追蹤。沒有廣告，也沒有廣告識別碼。原始碼在 GitHub 上，建置說明也夠清楚，足以照著做：您付的錢，是為了不必自己動手。

> [!TIP]
> **值得知道：**
> - 在任何畫面打開**漢堡選單**（[5.12](README.zh_Hant.md#512-hamburger-menu)），即可跳到應用程式記錄或路由器記錄等項目，然後用手機或平板的返回鍵回到原來的位置。
> - **看門狗捷徑** - 如果您在空的設定檔上部署看門狗，它會在同一步驟中，同時建立該設定檔的設定（[6](README.zh_Hant.md#6-notes)）。
> - 在 **Android** 上請關閉電池最佳化；在 **iOS** 上，當畫面正在**套用**變更到您的路由器時，請停留在該畫面，直到轉圈圖示消失為止（[6](README.zh_Hant.md#6-notes)）。
> - 請在「裝置」中**移動**裝置（[5.4](README.zh_Hant.md#54-devices---assign-rename-disable-and-delete)），而不要用路由器的網頁管理介面，因為後者在移動期間會讓裝置失去保護。
> - 請關閉路由器上的 **IPv6**：本應用程式只保護 IPv4，如果 IPv6 開啟，「裝置」會提醒您。
> - **DNS 設定**（主選單中的 DNS，[5.6](README.zh_Hant.md#56-dns---where-your-routers-lookups-go-and-every-dns-option)）可以在應用程式中為您的路由器設定 DNS，所以您不必打開路由器的網頁管理介面。若要設定不讓您的查詢交給網路業者的建議設定，請見 [4.2](README.zh_Hant.md#42-router-dns-settings)。DNS 在 [ROUTER-DNS.md](ROUTER-DNS.md) 中有更詳細的說明，還附有圖表！

---

## 逐步說明

**在路由器上，做一次即可**（[4.1](README.zh_Hant.md#41-enabling-prerequisites)），在網頁介面中：

1. **開啟 SSH：** 進階設定 -> 系統管理 -> 系統設定 -> 服務 -> 啟動 SSH，僅限 LAN，然後點**套用**。連接埠保持 22，或記下您選的連接埠：第 5 步會用到。
2. **原廠韌體：** 在路由器上插入一支至少有幾百 MB 可用空間的 USB 隨身碟（NTFS、FAT32 或 ext4，不可用 exFAT，[4.1.2](README.zh_Hant.md#412-preparing-the-usb-stick)），在 **USB 相關應用**中安裝**下載大師**（[4.1.3](README.zh_Hant.md#413-installing-download-master)）。視您的網速而定，大約需要兩分鐘。之後請不要再動它。
3. **Merlin 韌體：** 確認在系統管理 -> 系統設定 -> 基本設定中，已開啟 *Enable JFFS custom scripts and config*。
4. **備份路由器設定：** 第一次使用「**管理**」、「**看門狗**」或「**裝置**」之前，請透過網頁介面備份路由器設定：進階設定 -> 系統管理 -> 還原/匯出/上傳設定 -> 匯出設定（[5](README.zh_Hant.md#5-using-the-app)）。這個檔案包含路由器儲存的每一個密碼與金鑰，請把它放在私密的地方。

**在應用程式中：**

5. **管理：** 把預先填好的位址換成您路由器的 IP 位址，例如 `192.168.50.1`（路由器的網頁在 區域網路 -> 區域網路 IP 下，於 **IP 位址** 欄位中列出您的路由器 IP 位址），並輸入您用來登入路由器網頁的使用者名稱與密碼。如果您改過 SSH 連接埠，請在後面加上冒號與連接埠：`192.168.50.1:2222`。然後點**「連線至路由器」**。在原廠韌體上，應用程式會要求安裝兩個小型輔助程式：請允許它（[4.1.4](README.zh_Hant.md#414-installing-the-helper-binaries)）。它只有在應用程式解鎖後才會詢問，所以您可能要到第 7 步才會看到這個畫面。
6. 在 **wgc5** 上**建立**一個 VPN：選擇地區，依提示輸入您的 PIA 使用者名稱與密碼，保留它建議的兩個 ping 目標，然後點**啟用**。請給這個 VPN 與路由器自己不同的 DNS 伺服器，否則一旦通道停止，可能會讓所有裝置都無法解析名稱（[5.2.2](README.zh_Hant.md#522-dns-where-your-lookups-go)）。當它顯示 **● 運作中** 時，就表示已經就緒（[5.2](README.zh_Hant.md#52-manage---manage-router-pia-wireguard-configuration)）。
7. **看門狗**（在主選單上）：它會依您選定的間隔檢查通道，並且在 PIA 的金鑰定期過期時建立一份新的。選擇 **wgc5**，然後點**建立/編輯**。（選用）開啟電子郵件通知，讓它發生時通知您：填寫寄件人與收件人（您的電子郵件位址）、SMTP 伺服器 `smtp.gmail.com:465`、SMTP 使用者名稱（您的電子郵件位址），以及一個**應用程式密碼**（[5.3.1](README.zh_Hant.md#531-email-alerts)），不是您平常使用的密碼，然後點**傳送測試郵件**。最後點**儲存並部署**（[5.3](README.zh_Hant.md#53-watchdog---watchdog-wireguard-configuration)）。路由器會儲存您的 PIA 與電子郵件密碼，所以看門狗不必依賴應用程式也能運作。
8. **裝置**：點一台裝置，選擇 **wgc5**，捲動到最底下後點**套用**。它可能會說明會給該裝置一個固定位址：路由器會記住這個位址，讓裝置保持使用它，因為指定是跟著位址走，而不是跟著裝置走（[5.4.2](README.zh_Hant.md#542-a-practical-how-to)）。指定到某條通道的裝置，只會使用那條通道或完全不能上網，不會使用您未受保護的網際網路連線（[5.4](README.zh_Hant.md#54-devices---assign-rename-disable-and-delete)）。在原廠韌體上，路由器重新啟動的幾秒鐘內，它仍然可以 ping 通網際網路，除非您在「**設定**」中開啟**啟動防護**；而使用行動數據的手機，根本不會經過您的路由器。想讓其他所有裝置也走 VPN？請在頂端設定**預設連線**（[5.4.3](README.zh_Hant.md#543-the-default-connection)）。變更它會重新啟動每一條通道，因此使用 VPN 的裝置最多會斷線一分鐘。
9. **檢查：** 在應用程式中打開**網路**。它會顯示每條通道的出口，以及這台裝置正在使用的位址，所以您不需要外部網頁。指定過的裝置應該顯示您的 PIA 地區，而不是您的網路業者，您常用的網站與登入也會照常運作。速度如何？「**路由器**」卡片上的**測速**會測量您不經 VPN 的網際網路連線；通道卡片上的**測速**則測量該 VPN。每次測試都會用掉大量流量，並且會先詢問您（[5.5](README.zh_Hant.md#55-network---public-addresses)）。
10. **DNS（選用）：** 在主選單上打開 **DNS**，然後打開 **DNS 設定**。在**解析器**下選一個，檢查**加密**，然後點**儲存**。應用程式接著會測試一次名稱查詢，如果失敗，就會把您原本的設定放回去（[5.6](README.zh_Hant.md#56-dns---where-your-routers-lookups-go-and-every-dns-option)）。建議的設定請見 [4.2](README.zh_Hant.md#42-router-dns-settings)。

**沒有 ASUS 路由器？**

11. **獨立設定**會在您的手機上，為任何裝置或路由器產生一份 WireGuard 設定。把它複製或分享到 WireGuard 應用程式中（[5.1](README.zh_Hant.md#51-standalone---generate-a-pia-wireguard-configuration)）。這是免費的。

---
