<h1>
  <img src="./assets/icon/splash_detail.png" alt="cfg-pia-wg" width="150" align="middle" />
  &nbsp;CFG-PIA-WG
</h1>

[العربية](QUICKSTART.ar.md) | [Deutsch](QUICKSTART.de.md) | [English](QUICKSTART.md) | [Español](QUICKSTART.es.md) | [Français](QUICKSTART.fr.md) | [Italiano](QUICKSTART.it.md) | [日本語](QUICKSTART.ja.md) | [Nederlands](QUICKSTART.nl.md) | [Português](QUICKSTART.pt.md) | [Русский](QUICKSTART.ru.md) | **简体中文** | [繁體中文](QUICKSTART.zh_Hant.md)

## 快速入门

只需一次，大约十分钟。下面的每一步在 [README](README.zh.md) 中都有详细说明：如果对某一步没有把握，请点它的链接。

**您需要：** 一个现有的 PIA 订阅（应用使用您的 PIA 用户名和密码，您无需向 PIA 多付任何费用），以及一台在 VPN Fusion 中支持 WireGuard 的 ASUS 路由器：原厂固件 3.0.0.4.388 或更高版本，或 Asuswrt-Merlin。没有 ASUS 路由器？请直接看第 11 步。

> [!IMPORTANT]
> **查看免费。更改路由器需要一次性永久解锁。**
>
> - **对所有人永久免费：** 独立配置、网络及其测速，以及查看路由器的 VPN、设备、DNS 和日志。您随时可以停用或删除 VPN 或看门狗，并删除应用放到路由器上的一切内容；您已配置的 VPN 会保留。
> - **需要解锁：** 创建、启用或编辑 VPN（第 6 步）或看门狗（第 7 步），在“设备”中点“应用”（第 8 步），在“DNS 设置”中点“保存”（第 10 步），“启动防护”、“最大活动 VPN 数”以及为小组件密钥点“生成”。第一次点其中任何一项时，应用会提供解锁。一次付费，永久使用。永不订阅。
>
> 解锁在应用内购买，与您的 PIA 订阅无关。不做任何跟踪。没有广告，没有广告 ID。源代码在 GitHub 上，构建说明足够清楚，照着就能做：您付费是为了不必自己动手。

> [!TIP]
> **值得知道：**
> - 在任何页面打开**汉堡菜单**（[5.12](README.zh.md#512-hamburger-menu)）即可跳到应用日志或路由器日志等页面，然后用手机或平板的返回键回到原来的位置。
> - **看门狗捷径**——如果在空的配置文件上部署看门狗，它会一步同时创建该配置文件的配置（[6](README.zh.md#6-notes)）。
> - **Android** 上请关闭电池优化；**iOS** 上，在路由器正在**应用更改**时请留在该页面，直到转圈消失（[6](README.zh.md#6-notes)）。
> - 请在“设备”中**移动**设备（[5.4](README.zh.md#54-devices---assign-rename-disable-and-delete)），不要用路由器的网页界面，否则移动过程中设备不受保护。
> - 请关闭路由器上的 **IPv6**：应用只保护 IPv4，如果 IPv6 开着，“设备”页面会提醒您。
> - **DNS 设置**（主菜单中的 DNS，[5.6](README.zh.md#56-dns---where-your-routers-lookups-go-and-every-dns-option)）可在应用中设置路由器的 DNS，无需打开路由器网页界面。不让运营商看到您查询的推荐设置见 [4.2](README.zh.md#42-router-dns-settings)。DNS 的详细说明（附图）见 [ROUTER-DNS.md](ROUTER-DNS.md)（英语）。

---

## 分步说明

**在路由器上，做一次即可**（[4.1](README.zh.md#41-enabling-prerequisites)），在网页管理界面中：

1. **开启 SSH：** 高级设置 → 系统管理 → 系统设置 → 服务 → 启用 SSH，仅限 LAN，然后点**应用**。端口保持 22，或记下您选的端口：第 5 步会用到。
2. **原厂固件：** 在路由器上插一个有几百 MB 可用空间的 U 盘（NTFS、FAT32 或 ext4，不支持 exFAT，[4.1.2](README.zh.md#412-preparing-the-usb-stick)），在 **USB 相关应用** 中安装**下载大师**（[4.1.3](README.zh.md#413-installing-download-master)）。视网速大约需要两分钟。之后保持原样即可。
3. **Merlin 固件：** 确认系统管理 → 系统设置 → 基本配置中已开启 *Enable JFFS custom scripts and config*。
4. **备份路由器配置：** 第一次使用“管理”、“看门狗”或“设备”之前，请在网页管理界面 → 高级设置 → 系统管理 → 恢复/保存/上传设置 → 保存设置 中备份路由器配置（[5](README.zh.md#5-using-the-app)）。该文件包含路由器保存的全部密码和密钥，请妥善保管。

**在应用中：**

5. **管理：** 把预填的地址换成您路由器的 IP 地址，例如 `192.168.50.1`（路由器网页的 局域网 → 局域网 IP 中的 **IP 地址**一栏），并填写登录路由器网页用的用户名和密码。如果改过 SSH 端口，在地址后用冒号加上：`192.168.50.1:2222`。然后点**连接路由器**。在原厂固件上，应用会请求安装两个小的辅助程序：请允许（[4.1.4](README.zh.md#414-installing-the-helper-binaries)）。它只在应用解锁后才询问，所以您可能到第 7 步才看到。
6. 在 **wgc5** 上**创建** VPN：选择地区，按提示填写 PIA 用户名和密码，保留它建议的两个 ping 目标，然后点**启用**。请让 VPN 的 DNS 服务器与路由器自己的不同，否则隧道一停，所有设备都可能无法解析域名（[5.2.2](README.zh.md#522-dns-where-your-lookups-go)）。显示 **● 运行中** 即表示就绪（[5.2](README.zh.md#52-manage---manage-router-pia-wireguard-configuration)）。
7. **看门狗**（主菜单中）：它按您选择的间隔检查隧道，当 PIA 的密钥定期过期时重新建立。选 **wgc5**，点**创建/编辑**。（可选）开启邮件提醒，这样发生时会告诉您：填写发件人和收件人（您的邮箱地址）、SMTP 服务器 `smtp.gmail.com:465`、SMTP 用户名（您的邮箱地址）以及一个**应用专用密码**（[5.3.1](README.zh.md#531-email-alerts)），而不是平常的密码，然后点**发送测试邮件**。最后点**保存并部署**（[5.3](README.zh.md#53-watchdog---watchdog-wireguard-configuration)）。路由器会保存您的 PIA 和邮箱密码，使看门狗不依赖应用也能工作。
8. **设备：** 点一台设备，选 **wgc5**，滚动到底部点**应用**。应用可能会提示将给设备分配固定地址：路由器记住这个地址让设备一直使用它，因为指定是跟着地址走，而不是跟着设备走（[5.4.2](README.zh.md#542-a-practical-how-to)）。指定到隧道的设备要么走那条隧道，要么不上网，不会走您裸露的互联网连接（[5.4](README.zh.md#54-devices---assign-rename-disable-and-delete)）。在原厂固件上，路由器重启的几秒内它仍能 ping 通互联网，除非在“设置”中开启**启动防护**；使用移动数据的手机则完全不经过您的路由器。想让其他一切也走 VPN？在顶部设置**默认连接**（[5.4.3](README.zh.md#543-the-default-connection)）。更改它会重启所有隧道，使用 VPN 的设备最长断网一分钟。
9. **检查：** 在应用中打开**网络**。它显示每条隧道的出口以及此设备正在使用的地址，因此不需要外部网页。指定过的设备应显示您的 PIA 地区而不是您的运营商，常用网站和登录照常可用。速度如何？**路由器**卡片上的**测速**测量不走 VPN 的互联网连接，隧道卡片上的**测速**测量该 VPN。每次测试会用掉大量流量，会先征求您同意（[5.5](README.zh.md#55-network---public-addresses)）。
10. **DNS（可选）：** 在主菜单打开 **DNS**，然后点 **DNS 设置**。在**解析器**下选一个，检查**加密**，然后点**保存**。应用随后测试一次域名查询，失败则恢复原设置（[5.6](README.zh.md#56-dns---where-your-routers-lookups-go-and-every-dns-option)）。推荐设置见 [4.2](README.zh.md#42-router-dns-settings)。

**没有 ASUS 路由器？**

11. **独立配置**在手机上为任何设备或路由器生成 WireGuard 配置。把它复制或分享到 WireGuard 应用中（[5.1](README.zh.md#51-standalone---generate-a-pia-wireguard-configuration)）。免费。

---
