<h1>
  <img src="./assets/icon/splash_detail.png" alt="cfg-pia-wg" width="150" align="middle" />
  &nbsp;CFG-PIA-WG
</h1>

[العربية](QUICKSTART.ar.md) | [Deutsch](QUICKSTART.de.md) | [English](QUICKSTART.md) | [Español](QUICKSTART.es.md) | [Français](QUICKSTART.fr.md) | [Italiano](QUICKSTART.it.md) | [日本語](QUICKSTART.ja.md) | [Nederlands](QUICKSTART.nl.md) | [Português](QUICKSTART.pt.md) | [Русский](QUICKSTART.ru.md) | **简体中文** | [繁體中文](QUICKSTART.zh_Hant.md)

---

<a id="quick-start"></a>

## 快速入门

通过 VPN，约十分钟内让家中每台设备都私密、安全地上网。分两部分：先设置路由器，再设置网络。不确定某一步？请点击它的链接，所有内容都在 [README](README.zh.md) 中有详细说明。

**您需要：** 一个现有的 PIA 订阅（应用使用您的 PIA 用户名和密码，您无需向 PIA 额外付费），以及一台支持 WireGuard 的 ASUS 路由器（大多数都支持，但并非全部，无论是 ASUS 原厂固件还是 Merlin 固件）。使用原厂固件的话，您还需要一个 U 盘。请先安装应用（[3](README.zh.md#3-pre-built-release)）。没有 ASUS 路由器？请直接跳到第 10 步。

> [!IMPORTANT]
> 更改路由器需要一次性永久解锁。
>
> - **对所有人永久免费：** [独立配置](https://www.exponentiallydigital.com/app/standalone)、[网络](https://www.exponentiallydigital.com/app/network)及其测速，以及通过[管理](https://www.exponentiallydigital.com/app/manage)查看路由器的 VPN、查看[设备](https://www.exponentiallydigital.com/app/devices)、[DNS](https://www.exponentiallydigital.com/app/dns) 和[路由器日志](https://www.exponentiallydigital.com/app/router-log)。您随时可以停用或删除 [VPN](https://www.exponentiallydigital.com/app/manage) 或[看门狗](https://www.exponentiallydigital.com/app/watchdog)，并通过[卸载](https://www.exponentiallydigital.com/app/settings)删除应用放到路由器上的全部内容；您已配置的 VPN 会保留。
> - **需要解锁：** 向路由器写入更改。您第一次点按任何会执行此操作的功能时，应用会提供解锁。一次付费，永久使用。永不订阅。您在应用内购买，与您的 PIA 订阅分开。不做任何跟踪。没有广告 ID，也没有广告，永远如此。
> - **想全部免费？** 自己构建：源代码在 GitHub 上，附有构建说明。不想自己动手？只需解锁一次，大约十分钟，花上几杯咖啡的钱，您家中的每台设备就都可以使用 VPN，而且当 PIA 的密钥过期时，它会自动重建。这也有助于支持与开发继续下去。

> [!TIP]
>
> - 在任一页面打开**汉堡菜单**（[5.12](README.zh.md#512-hamburger-menu)），即可跳转到“应用日志”或“路由器日志”等页面，然后返回您原来所在的页面。
> - 在 **Android** 上请关闭电池优化；在 **iOS** 上，路由器正在**应用更改**时请留在该页面，直到转圈消失（[6](README.zh.md#6-notes)）。

---

<a id="1-set-up-your-router"></a>

### 1. 设置您的路由器

在路由器网页管理界面中，通过浏览器操作（[4.1](README.zh.md#41-enabling-prerequisites)）：

1. **备份路由器配置：** 通过 高级设置 → 系统管理 → 恢复/保存/上传设置 → 保存设置 备份路由器配置（[5](README.zh.md#5-using-the-app)）。该文件包含路由器保存的全部密码和密钥，请妥善保管。
2. **开启 SSH：** 高级设置 → 系统管理 → 系统设置 → 服务 → 启用 SSH（仅限 LAN），然后点**应用**。端口保持 22，或记下您选择的端口：第 5 步会用到。
3. **仅限原厂固件：** 将一个有几百 MB 可用空间的 U 盘插入路由器（NTFS、FAT32 或 ext4，不支持 exFAT，[4.1.2](README.zh.md#412-preparing-the-usb-stick)），点击 **USB 相关应用**，然后安装**下载大师**（[4.1.3](README.zh.md#413-installing-download-master)）。视网速而定，大约需要两分钟。之后保持原样即可。
4. **仅限 Merlin 固件：** 请确认系统管理 → 系统设置 → 基本配置中的 *Enable JFFS custom scripts and config* 已打开。

<a id="2-set-up-your-network"></a>

### 2. 设置您的网络

为什么要指定每台设备？指定的设备只能使用它的隧道，否则完全不能上网，因此不会退回到不经 VPN 的互联网连接。之后，默认连接会接管所有新设备。

<div align="center">

```mermaid
%%{init: {"htmlLabels": false, "flowchart": {"wrappingWidth": 400}}}%%
flowchart LR
  P["您的设备"] -- "已指定" --> W5["wgc5: Melbourne"]
  N["新设备"] -- "默认" --> W5
  T["平板"] -- "已指定" --> W1["wgc1: Sydney"]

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

<p align="center"><em>指定您拥有的每一台设备。在您也指定它之前，默认连接会接管所有新设备。</em></p>

如果您的手机上已安装应用，请点按下方的页面名称打开它。

5. **[看门狗](https://www.exponentiallydigital.com/app/watchdog)**，位于主菜单中，它按您选择的间隔检查隧道，当 PIA 的密钥定期过期时，就重新建立一个新的。将预先填写的地址替换为您路由器的 IP 地址，例如 `192.168.50.1`（路由器网页的 局域网 → 局域网 IP 中的 **IP 地址**一栏），并输入您登录路由器网页管理界面所用的用户名和密码。如果您更改过 SSH 端口，请在地址后用冒号加上端口号：`192.168.50.1:2222`。然后点**连接路由器**。在原厂固件上，应用解锁后会请求安装两个小的辅助程序：请允许（[4.1.4](README.zh.md#414-installing-the-helper-binaries)）。如果您在“创建/编辑”处解锁，请返回主菜单，再次打开看门狗，以便应用可以请求安装。
6. 选择 **wgc5**，然后点**创建/编辑**。选择附近的 PIA 地区，输入您的 PIA 用户名和密码，并保留它建议的 ping 目标和 DNS 服务器。如果您的路由器已在使用 Quad9，请改为在 DNS 服务器中填写 `1.1.1.1, 1.0.0.1`（[5.2.2](README.zh.md#522-dns-where-your-lookups-go)）。

   - *可选*，**邮件提醒**：开启**启用邮件提醒**，然后填写**发件人**和**收件人**（您的邮箱地址）、**SMTP 服务器** `smtp.gmail.com:465`、**SMTP 用户名**（您的邮箱地址）以及**SMTP 密码**（应用专用密码，而非您平常使用的密码，[5.3.1](README.zh.md#531-email-alerts)）。然后点击**发送测试邮件**。

   最后点击**保存并部署**（[5.3](README.zh.md#53-watchdog---watchdog-wireguard-configuration)）。路由器会保存您的 PIA 和邮箱密码，因此看门狗无需应用也能工作。显示 **● 运行中** 时即表示就绪（[5.2](README.zh.md#52-manage---manage-router-pia-wireguard-configuration)）。

> [!TIP]
> **要指定手机吗？** 在下方第 7 步之前，请为家中的 Wi-Fi 关闭手机的随机 MAC（[5.4.4](README.zh.md#544-phones-and-random-mac-addresses)）。

7. **[设备](https://www.exponentiallydigital.com/app/devices)**：先开启所有设备的电源。在屏幕顶部，把**默认连接**设为 **wgc5**（[5.4.3](README.zh.md#543-the-default-connection)）。向下滚动屏幕，点每台设备并选择 **wgc5**，然后点屏幕底部的**应用**。如果某台设备显示“让此设备连接一次后才能指定它”，请等它下次开机联网时再回到这一步。设备没有出现？让它使用您的网络，例如在它上面打开一个网页，然后点**刷新**（在 Merlin 固件上，向下拉动列表，[5.4.5](README.zh.md#545-where-the-device-list-comes-from)）。应用可能会给设备分配一个固定地址，使其指定保持有效（[5.4.2](README.zh.md#542-a-practical-how-to)）。更改**默认连接**会重启所有隧道，最长需要一分钟才能完成（之后再把某台设备改到其他隧道，几乎立即生效）。
8. **[网络](https://www.exponentiallydigital.com/app/network)**：显示每条隧道的出口以及此设备正在使用的地址，因此无需外部网页。指定的设备应显示您的 PIA 地区而非运营商，您常用的网站和登录照常可用。速度如何？路由器卡片上的**测速**测量不经 VPN 的互联网连接，隧道卡片上的**测速**测量该 VPN。每次测试都会用掉大量流量，并会先征求您同意（[5.5](README.zh.md#55-network---public-addresses)）。

**DNS 并不只是跟着您的其他流量走。** 设备在打开网站之前，会先查询该网站的地址。这种查询有自己的服务器、自己的设置，有时还有自己的路径。以下是推荐的设置：

<div align="center">

```mermaid
%%{init: {"htmlLabels": false, "flowchart": {"wrappingWidth": 400}}}%%
%%{init: {"layout": "dagre", "flowchart": {"minNodeWidth": 109, "nodeSpacing": 10, "rankSpacing": 36}}}%%
flowchart TB
  Q["DNS 查询<br/>谁在查询？"]
  Q --> AW5["您的设备<br/>（已指定）"]
  Q --> AW1["平板<br/>（已指定）"]
  Q --> ADH["各个<br/>看门狗"]
  Q --> AS["新设备、<br/>路由器"]
  AW5 --> W5["wgc5: Melbourne<br/>（默认连接）<br/>Quad9"]
  AW1 --> W1["wgc1:<br/>Sydney<br/>Quad9"]
  ADH --> DH["DoH<br/>服务器<br/>Cloudflare"]
  AS --> S["解析器<br/>（加密已开启）<br/>Cloudflare"]
  W5 -.-> WD(["设置位置：<br/>看门狗"])
  W1 -.-> WD
  DH -.-> WD
  S -.-> DS(["设置位置：<br/>DNS 设置"])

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

<p align="center"><em>由哪些 DNS 服务器应答，取决于是谁在查询（原厂固件；在 Merlin 上，新设备使用 wgc5）。</em></p>

9. *可选*，**[DNS 设置](https://www.exponentiallydigital.com/app/dns-settings)**：在**解析器**下选择一个（如果您的 VPN 使用 Quad9，就不要选 Quad9；VPN 默认使用的正是它），查看**加密**，然后点击**保存**。应用随后会测试一次域名查询，如果失败，会恢复您原来的设置（[5.6](README.zh.md#56-dns---where-your-routers-lookups-go-and-every-dns-option)）。更多内容见 [ROUTER-DNS.md](ROUTER-DNS.md)（英语）。

**有了新设备？**它一加入网络就会使用 wgc5，但也请将它指定到该隧道。在您这样做之前，如果该隧道被关闭或正在重建，它可能不经 VPN 就访问互联网。

**想让某台设备使用另一个地区？**请在 **wgc1** 上再创建一个看门狗，然后将该设备指定到它。

---

**没有 ASUS 路由器？**

10. **[独立配置](https://www.exponentiallydigital.com/app/standalone)**在手机上为任何设备或路由器生成 WireGuard 配置。把它复制或分享到 WireGuard 应用中（[5.1](README.zh.md#51-standalone---generate-a-pia-wireguard-configuration)）。免费。

---
