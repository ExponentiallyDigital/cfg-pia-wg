<h1>
  <img src="./assets/icon/splash_detail.png" alt="cfg-pia-wg" width="150" align="middle" />
  &nbsp;CFG-PIA-WG
</h1>

[العربية](QUICKSTART.ar.md) | [Deutsch](QUICKSTART.de.md) | [English](QUICKSTART.md) | [Español](QUICKSTART.es.md) | [Français](QUICKSTART.fr.md) | [Italiano](QUICKSTART.it.md) | **日本語** | [Nederlands](QUICKSTART.nl.md) | [Português](QUICKSTART.pt.md) | [Русский](QUICKSTART.ru.md) | [简体中文](QUICKSTART.zh.md) | [繁體中文](QUICKSTART.zh_Hant.md)

---

<a id="quick-start"></a>

## クイックスタート

家庭内のすべてのデバイスを、VPN を通して、約10分でプライベートかつ安全にします。作業は2つの部分からなります。ルーターを設定し、次にネットワークを設定します。手順で少しでも迷ったら、そのリンクをたどってください。すべて [README](README.ja.md) で詳しく説明しています。

**必要なもの:** 既存の PIA サブスクリプション（アプリは PIA のユーザー名とパスワードを使います。PIA への追加料金はかかりません）、そして WireGuard に対応した ASUS ルーター（ASUS ファームウェアでも Merlin ファームウェアでも、対応しているものがほとんどですが、すべてではありません）。純正ファームウェアの場合は、USB メモリーも必要です。アプリをインストールしてください([3](README.ja.md#3-pre-built-release))。ASUS ルーターをお持ちでない場合は、手順 10 にお進みください。

> [!IMPORTANT]
> ルーターを変更するための機能は、1回限りの購入（永続）でロック解除されます。
>
> - **全員、永久に無料:** [スタンドアロン](https://www.exponentiallydigital.com/app/standalone)の構成、[ネットワーク](https://www.exponentiallydigital.com/app/network)と速度テスト、[管理](https://www.exponentiallydigital.com/app/manage)でのルーターの VPN の閲覧、[デバイス](https://www.exponentiallydigital.com/app/devices)、[DNS](https://www.exponentiallydigital.com/app/dns)、[ルーターログ](https://www.exponentiallydigital.com/app/router-log)の閲覧。[VPN](https://www.exponentiallydigital.com/app/manage) や[ウォッチドッグ](https://www.exponentiallydigital.com/app/watchdog)は、いつでも「無効化」または「削除」できます。また、アプリがルーターに導入したものは、[アンインストール](https://www.exponentiallydigital.com/app/settings)ですべて削除できます。設定済みの VPN は残ります。
> - **ロック解除が必要な操作:** ルーターへの変更の書き込み。その操作を初めてタップすると、アプリがロック解除を提案します。支払いは一度だけです。サブスクリプションはなく、今後も発生しません。購入はアプリ内で行い、PIA のサブスクリプションとは別になります。一切追跡されません。広告も、広告 ID もありません。
> - **すべて無料で使いたいですか？** ご自分でビルドしてください。ソースコードは GitHub にあり、ビルド手順も付いています。それは避けたいですか？ 一度ロック解除すれば、約10分とコーヒー数杯分の値段で、ご家庭のすべてのデバイスを、PIA の鍵の期限が切れると自動で再構築される VPN に接続できます。サポートと開発の継続にも役立ちます。

> [!TIP]
>
> - どの画面でも**ハンバーガーメニュー**([5.12](README.ja.md#512-hamburger-menu))を開くと、「アプリログ」や「ルーターログ」などに移動できます。その後は、元の画面に戻ってください。
> - **Android** では、バッテリーの最適化をオフにし、**iOS** では、ルーターへの**変更**を適用している画面を、読み込み表示が消えるまで開いたままにしてください([6](README.ja.md#6-notes))。

---

<a id="1-set-up-your-router"></a>

### 1. ルーターを設定する

ブラウザーからルーターの Web 管理画面で、次の作業を行います([4.1](README.ja.md#41-enabling-prerequisites)):

1. **ルーター設定のバックアップ:** ルーターの Web 管理画面で、詳細設定 → 管理 → Restore/Save/Upload Setting → Save setting の順に進み、ルーターの設定をバックアップします([5](README.ja.md#5-using-the-app))。このファイルには、ルーターが保持しているすべてのパスワードと鍵が含まれるため、人目に触れない場所に保管してください。
2. **SSH を有効にする:** 詳細設定 → 管理 → システム → サービス → SSH を有効にする (LAN only)、次に**適用**をクリックします。ポートは 22 のままにするか、選んだポートを控えておいてください。手順 5 で必要になります。
3. **純正ファームウェアのみ:** 空き容量が数百 MB ある USB メモリーをルーターに差し込み (NTFS、FAT32、または ext4。exFAT は不可、[4.1.2](README.ja.md#412-preparing-the-usb-stick))、**USB アプリケーション**をクリックして**ダウンロードマスター**をインストールします([4.1.3](README.ja.md#413-installing-download-master))。インターネットの速度によりますが、約2分かかります。その後はそのままにしておいてください。
4. **Merlin ファームウェアのみ:** 管理 → システム → Basic Config で *Enable JFFS custom scripts and config* が有効になっていることを確認してください。

<a id="2-set-up-your-network"></a>

### 2. ネットワークを設定する

なぜすべてのデバイスを割り当てるのですか？ 割り当てたデバイスは、そのトンネルを使うか、まったく通信しないかのどちらかなので、VPN なしのインターネット接続に切り替わることはありません。新しくつながるデバイスは、既定の接続が受け持ちます。

<div align="center">

```mermaid
%%{init: {"htmlLabels": false, "flowchart": {"wrappingWidth": 400}}}%%
flowchart LR
  P["お使いのデバイス"] -- "割り当て済み" --> W5["wgc5: Melbourne"]
  N["新しいデバイス"] -- "既定" --> W5
  T["タブレット"] -- "割り当て済み" --> W1["wgc1: Sydney"]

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

<p align="center"><em>お持ちのデバイスはすべて割り当ててください。割り当てるまでは、新しく接続されたデバイスを既定の接続が受け持ちます。</em></p>

スマートフォンにアプリをインストールしていますか？ 以下の画面名をタップして開いてください。

5. **[ウォッチドッグ](https://www.exponentiallydigital.com/app/watchdog)**（メインメニュー）は、選択した間隔でトンネルをチェックし、PIA の鍵が定期的に期限切れになると新しい鍵を作成します。あらかじめ入力されているアドレスを、ルーターの IP アドレスに置き換えてください。例: `192.168.50.1`（ルーターの IP アドレスは、ルーターの Web 管理画面で LAN → LAN IP の **IP address** 欄に表示されています）。次に、ルーターの Web 管理画面へのサインインに使っているユーザー名とパスワードを入力します。SSH のポートを変更している場合は、コロンの後ろに追加してください: `192.168.50.1:2222`。そのあと**ルーターに接続**をタップします。純正ファームウェアの場合は、アプリのロック解除後に、小さな補助プログラムを2つインストールするよう求められます。許可してください([4.1.4](README.ja.md#414-installing-the-helper-binaries))。「作成/編集」でロック解除した場合は、メインメニューに戻り、もう一度「ウォッチドッグ」を開いてください。そうすると、補助プログラムのインストールを求められます。
6. **wgc5** を選び、次に**作成/編集**をタップします。近くの PIA のリージョンを選択し、PIA のユーザー名とパスワードを入力して、提案された ping 先と DNS サーバーはそのまま残してください。ルーターがすでに Quad9 を使っている場合は、代わりに DNS サーバーとして `1.1.1.1, 1.0.0.1` を入力してください([5.2.2](README.ja.md#522-dns-where-your-lookups-go))。

   - *任意*、**メール通知**: **メール通知を有効にする**をオンにしてから、**送信元**と**宛先**（ご自身のメールアドレス）、**SMTP サーバー** `smtp.gmail.com:465`、**SMTP ユーザー名**（ご自身のメールアドレス）、**SMTP パスワード**（通常のパスワードではなく、アプリ用パスワード([5.3.1](README.ja.md#531-email-alerts))）を入力します。そのあと**テストメール**をタップします。

   最後に**保存して導入**をタップします([5.3](README.ja.md#53-watchdog---watchdog-wireguard-configuration))。ルーターは PIA とメールのパスワードを保存しているため、ウォッチドッグはアプリがなくても動作できます。**● 有効**と表示されれば準備完了です([5.2](README.ja.md#52-manage---manage-router-pia-wireguard-configuration))。

> [!TIP]
> **スマートフォンを割り当てる場合:** 手順 7 の前に、ご自宅の Wi-Fi で、そのスマートフォンのランダム MAC をオフにしてください([5.4.4](README.ja.md#544-phones-and-random-mac-addresses))。

7. **[デバイス](https://www.exponentiallydigital.com/app/devices)**: まず、すべてのデバイスの電源を入れてください。画面の上部で、**既定の接続**を **wgc5** に設定します([5.4.3](README.ja.md#543-the-default-connection))。画面を下にスクロールし、各デバイスをタップして **wgc5** を選び、画面の一番下にある **適用** をタップします。デバイスに「割り当てるには、このデバイスを一度接続してください。」と表示された場合は、次回そのデバイスの電源を入れたときに、この手順に戻ってください。デバイスが表示されない場合は、Web ページを開くなどして、そのデバイスでネットワークを使ってから、**更新** をタップしてください(Merlin では、リストを下に引っ張ります([5.4.5](README.ja.md#545-where-the-device-list-comes-from)))。アプリは、割り当てがそのデバイスに残るように、デバイスに固定アドレスを割り当てる場合があります([5.4.2](README.ja.md#542-a-practical-how-to))。**既定の接続**を変更すると、すべてのトンネルが再起動し、完了までに最大1分かかります(その後、デバイスを移動する操作はほぼ即座に完了します)。
8. **[ネットワーク](https://www.exponentiallydigital.com/app/network)**: 各トンネルの出口と、このデバイスが使用しているアドレスが表示されるため、外部の Web ページは必要ありません。割り当てたデバイスには、プロバイダーではなく PIA のリージョンが表示されるはずです。普段お使いのサイトやログインも、いつも通り使えます。速度はどれくらいでしょうか？ ルーターのカードにある **速度をテスト** は、インターネット接続（VPN なし）の速度を測定し、トンネルのカードにある **速度をテスト** は、その VPN の速度を測定します。どちらのテストも多くのデータを使用するため、実行前に確認が表示されます([5.5](README.ja.md#55-network---public-addresses))。

**DNS は、ほかの通信と必ずしも同じ経路をたどるわけではありません。** デバイスはウェブサイトを開く前に、そのサイトのアドレスを問い合わせます。この問い合わせ（クエリ）には専用のサーバーと専用の設定があり、経路も別になることがあります。推奨する設定は次のとおりです：

<div align="center">

```mermaid
%%{init: {"htmlLabels": false, "flowchart": {"wrappingWidth": 400}}}%%
%%{init: {"layout": "dagre", "flowchart": {"minNodeWidth": 114, "nodeSpacing": 10, "rankSpacing": 36}}}%%
flowchart TB
  Q["DNS クエリ<br/>送信元は？"]
  Q --> AW5["お使いのデバイス<br/>（割り当て済み）"]
  Q --> AW1["タブレット<br/>（割り当て済み）"]
  Q --> ADH["ウォッチ<br/>ドッグ"]
  Q --> AS["新しいデバイス、<br/>ルーター"]
  AW5 --> W5["wgc5: Melbourne<br/>（既定の接続）<br/>Quad9"]
  AW1 --> W1["wgc1:<br/>Sydney<br/>Quad9"]
  ADH --> DH["DoH<br/>サーバー<br/>Cloudflare"]
  AS --> S["リゾルバー<br/>（暗号化オン）<br/>Cloudflare"]
  W5 -.-> WD(["設定場所：<br/>ウォッチドッグ"])
  W1 -.-> WD
  DH -.-> WD
  S -.-> DS(["設定場所：<br/>DNS 設定"])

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

<p align="center"><em>どの DNS サーバーが応答するかは、クエリの送信元によって決まります（純正ファームウェアの場合。Merlin では、新しいデバイスは wgc5 を使います）。</em></p>

9. *任意*、**[DNS 設定](https://www.exponentiallydigital.com/app/dns-settings)**: **リゾルバー** で DNS リゾルバーを選び（VPN が Quad9 を使っている場合は、Quad9 以外を選んでください。VPN は既定で Quad9 を使います）、**暗号化** を確認してから、**保存** をタップします。アプリはその後 DNS クエリのテストを行い、失敗した場合は元の設定に戻します([5.6](README.ja.md#56-dns---where-your-routers-lookups-go-and-every-dns-option))。詳しくは [ROUTER-DNS.md](ROUTER-DNS.md) を参照してください。

**新しいデバイスを追加しましたか？** そのデバイスは、ネットワークに参加するとすぐに wgc5 を使いますが、割り当ても行ってください。割り当てるまでは、そのトンネルが無効化されているか再構築中の場合、VPN なしのインターネット接続を使ってしまうことがあります。

**1台のデバイスを別のリージョンで使いたいですか？** **wgc1** に2つ目のウォッチドッグを作成し、そのデバイスを割り当ててください。

---

**ASUS ルーターをお持ちでない場合**

10. **[スタンドアロン](https://www.exponentiallydigital.com/app/standalone)** では、スマートフォン上で、任意のデバイスやルーター用の WireGuard 設定を生成します。WireGuard アプリにコピーまたは共有してください([5.1](README.ja.md#51-standalone---generate-a-pia-wireguard-configuration))。無料です。

---
