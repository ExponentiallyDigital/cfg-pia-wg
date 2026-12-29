<h1>
  <img src="./assets/icon/splash_detail.png" alt="cfg-pia-wg" width="150" align="middle" />
  &nbsp;CFG-PIA-WG
</h1>

[العربية](QUICKSTART.ar.md) | [Deutsch](QUICKSTART.de.md) | [English](QUICKSTART.md) | [Español](QUICKSTART.es.md) | **Français** | [Italiano](QUICKSTART.it.md) | [日本語](QUICKSTART.ja.md) | [Nederlands](QUICKSTART.nl.md) | [Português](QUICKSTART.pt.md) | [Русский](QUICKSTART.ru.md) | [简体中文](QUICKSTART.zh.md) | [繁體中文](QUICKSTART.zh_Hant.md)

---

<a id="quick-start"></a>

## Démarrage rapide

Chaque appareil de votre maison, privé et sécurisé, à travers un VPN en une dizaine de minutes. En deux parties : configurer votre routeur, puis votre réseau. Un doute sur une étape ? Suivez son lien, tout est expliqué dans le [README](README.fr.md).

**Il vous faut :** un abonnement PIA existant (l'appli utilise votre nom d'utilisateur et votre mot de passe PIA, et vous ne payez rien de plus à PIA), et un routeur ASUS compatible WireGuard (la plupart le sont, mais pas tous, avec le firmware ASUS ou Merlin). Avec le firmware d'usine, il vous faudra aussi une clé USB. Installez l'appli ([3](README.fr.md#3-pre-built-release)). Pas de routeur ASUS ? Passez à l'étape 10.

> [!IMPORTANT]
> Modifier votre routeur demande un déverrouillage unique à vie.
>
> - **Gratuit pour tous, pour toujours :** les configurations [AUTONOME](https://www.exponentiallydigital.com/app/standalone) ; [RÉSEAU](https://www.exponentiallydigital.com/app/network), avec ses tests de débit ; et la consultation des VPN de votre routeur dans [GÉRER](https://www.exponentiallydigital.com/app/manage), [APPAREILS](https://www.exponentiallydigital.com/app/devices), [DNS](https://www.exponentiallydigital.com/app/dns) et votre [JOURNAL ROUTEUR](https://www.exponentiallydigital.com/app/router-log). Vous pouvez toujours DÉSACTIVER ou SUPPRIMER un [VPN](https://www.exponentiallydigital.com/app/manage) ou un [CHIEN DE GARDE](https://www.exponentiallydigital.com/app/watchdog), et retirer avec [DÉSINSTALLER](https://www.exponentiallydigital.com/app/settings) tout ce que l'appli a mis sur votre routeur ; vos VPN configurés sont conservés.
> - **Nécessite le déverrouillage :** écrire des changements sur votre routeur. La première fois que vous touchez un élément qui fait cela, l'appli propose le déverrouillage. Un seul paiement à vie. Aucun abonnement, jamais. Vous l'achetez dans l'appli, séparément de votre abonnement PIA. Rien n'est suivi. Aucun identifiant publicitaire, aucune publicité, jamais.
> - **Vous voulez tout gratuitement ?** Compilez votre propre version : le code source est sur GitHub, avec les instructions de compilation. Vous préférez éviter ? Déverrouillez l'appli une seule fois et, en une dizaine de minutes et pour le prix de deux ou trois tasses de café, chaque appareil de votre maison peut passer par un VPN qui se reconstruit tout seul quand la clé de PIA expire. Vous aiderez aussi le support et le développement à se poursuivre.

> [!TIP]
>
> - Ouvrez le **menu hamburger** ([5.12](README.fr.md#512-hamburger-menu)) sur n'importe quel écran pour aller à des écrans comme JOURNAL APPLI ou JOURNAL ROUTEUR, puis revenez là où vous étiez.
> - Sur **Android**, désactivez l'optimisation de la batterie ; sur **iOS**, restez sur tout écran qui applique des **changements** à votre routeur jusqu'à ce que l'indicateur de chargement disparaisse ([6](README.fr.md#6-notes)).

---

<a id="1-set-up-your-router"></a>

### 1. Configurer votre routeur

Dans l'interface web du routeur, via un navigateur ([4.1](README.fr.md#41-enabling-prerequisites)) :

1. **Sauvegardez la configuration du routeur :** faites une sauvegarde de la configuration de votre routeur via Advanced Settings → Administration → Restore/Save/Upload Setting → Save setting ([5](README.fr.md#5-using-the-app)). Le fichier contient tous les mots de passe et clés que garde votre routeur : rangez-le en lieu sûr.
2. **Activez SSH :** Advanced Settings → Administration → System → Service → Enable SSH (LAN only), puis cliquez sur **Apply**. Laissez le port 22, ou notez celui que vous choisissez : il vous le faudra à l'étape 5.
3. **Firmware d'usine uniquement :** branchez dans le routeur une clé USB avec quelques centaines de Mo libres (NTFS, FAT32 ou ext4, pas exFAT, [4.1.2](README.fr.md#412-preparing-the-usb-stick)), cliquez sur **USB Application** et installez **Download Master** ([4.1.3](README.fr.md#413-installing-download-master)). Cela prend environ deux minutes, selon votre connexion Internet. Ensuite, n'y touchez plus.
4. **Firmware Merlin uniquement :** vérifiez que *Enable JFFS custom scripts and config* est activé dans Administration → System → Basic Config.

<a id="2-set-up-your-network"></a>

### 2. Configurer votre réseau

Pourquoi attribuer chaque appareil ? Un appareil attribué utilise son tunnel ou rien, donc il ne se rabat pas sur votre connexion Internet sans VPN. La connexion par défaut prend ensuite en charge tout nouvel appareil.

<div align="center">

```mermaid
%%{init: {"htmlLabels": false, "flowchart": {"wrappingWidth": 400}}}%%
flowchart LR
  P["VOS APPAREILS"] -- "attribués" --> W5["wgc5: Melbourne"]
  N["NOUVEAUX APPAREILS"] -- "par défaut" --> W5
  T["TABLETTE"] -- "attribuée" --> W1["wgc1: Sydney"]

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

<p align="center"><em>Attribuez tout ce qui vous appartient. La connexion par défaut prend en charge tout nouvel appareil tant que vous ne l'attribuez pas aussi.</em></p>

Sur votre téléphone, avec l'appli installée ? Touchez le nom de l'écran ci-dessous pour l'ouvrir.

5. **[CHIEN DE GARDE](https://www.exponentiallydigital.com/app/watchdog)**, dans le menu principal, vérifie le tunnel à l'intervalle choisi et, quand la clé de PIA expire périodiquement, en construit une nouvelle. Remplacez l'adresse préremplie par l'adresse IP de votre routeur, par exemple `192.168.50.1` (elle est indiquée dans la page web du routeur sous LAN → LAN IP, dans le champ **IP address**), et saisissez le nom d'utilisateur et le mot de passe avec lesquels vous vous connectez à l'interface web du routeur. Si vous avez changé le port SSH, ajoutez-le après deux-points : `192.168.50.1:2222`. Puis **SE CONNECTER AU ROUTEUR**. En firmware d'usine, une fois l'appli déverrouillée, elle demande d'installer deux petits programmes auxiliaires : laissez-la faire ([4.1.4](README.fr.md#414-installing-the-helper-binaries)). Si vous déverrouillez depuis CRÉER/MODIFIER, revenez au menu principal et rouvrez CHIEN DE GARDE pour qu'elle puisse le demander.
6. Choisissez **wgc5**, puis **CRÉER/MODIFIER**. Sélectionnez une région PIA proche, saisissez votre nom d'utilisateur et votre mot de passe PIA, et gardez les cibles de ping et les serveurs DNS qu'elle propose. Si votre routeur utilise déjà Quad9, saisissez `1.1.1.1, 1.0.0.1` comme serveurs DNS à la place ([5.2.2](README.fr.md#522-dns-where-your-lookups-go)).

   - *Facultatif*, **alertes par e-mail** : activez **Activer les alertes par e-mail**, puis remplissez **De** et **À** (votre adresse e-mail), **Serveur SMTP** `smtp.gmail.com:465`, **Nom d'utilisateur SMTP** (votre adresse e-mail) et **Mot de passe SMTP** (un mot de passe d'application, pas votre mot de passe habituel, [5.3.1](README.fr.md#531-email-alerts)). Puis touchez **TESTER L'E-MAIL**.

   Terminez par **ENREGISTRER ET DÉPLOYER** ([5.3](README.fr.md#53-watchdog---watchdog-wireguard-configuration)). Le routeur garde vos mots de passe PIA et e-mail, pour que le chien de garde fonctionne sans l'appli. Il est prêt quand il affiche **● ACTIF** ([5.2](README.fr.md#52-manage---manage-router-pia-wireguard-configuration)).

> [!TIP]
> **Vous attribuez un téléphone ?** Désactivez son MAC aléatoire pour votre Wi-Fi domestique avant l'étape 7 ci-dessous ([5.4.4](README.fr.md#544-phones-and-random-mac-addresses)).

7. **[APPAREILS](https://www.exponentiallydigital.com/app/devices)** : allumez d'abord tous vos appareils. En haut de l'écran, réglez la **Connexion par défaut** sur **wgc5** ([5.4.3](README.fr.md#543-the-default-connection)). En descendant l'écran, touchez chaque appareil et sélectionnez **wgc5**, puis **APPLIQUER** en bas de l'écran. Si un appareil affiche « connectez cet appareil une fois pour l'attribuer », revenez à cette étape quand il sera de nouveau allumé. Un appareil n'apparaît pas ? Faites-le utiliser votre réseau, par exemple en ouvrant une page web sur lui, puis touchez **ACTUALISER** (sur Merlin, tirez la liste vers le bas, [5.4.5](README.fr.md#545-where-the-device-list-comes-from)). L'appli peut donner à un appareil une adresse fixe pour que son attribution reste avec lui ([5.4.2](README.fr.md#542-a-practical-how-to)). Modifier la **connexion par défaut** redémarre tous les tunnels et prend jusqu'à une minute pour s'achever (ensuite, déplacer un appareil est presque immédiat).
8. **[RÉSEAU](https://www.exponentiallydigital.com/app/network)** : montre par où sort chaque tunnel et l'adresse qu'utilise cet appareil, sans page web externe. Un appareil attribué devrait montrer votre région PIA, pas votre FAI, et vos sites et connexions habituels fonctionnent normalement. Quelle vitesse ? **TESTER LE DÉBIT** sur la carte du routeur mesure votre connexion Internet sans VPN, et **TESTER LE DÉBIT** sur la carte d'un tunnel mesure ce VPN. Chaque test consomme beaucoup de données et vous demande d'abord confirmation ([5.5](README.fr.md#55-network---public-addresses)).

**Le DNS ne suit pas simplement le reste de votre trafic.** Avant de pouvoir ouvrir un site web, un appareil demande l'adresse du site. Cette requête a ses propres serveurs, ses propres réglages et, parfois, son propre chemin. Voici une configuration recommandée :

<div align="center">

```mermaid
%%{init: {"htmlLabels": false, "flowchart": {"wrappingWidth": 400}}}%%
%%{init: {"layout": "dagre", "flowchart": {"minNodeWidth": 121, "nodeSpacing": 10, "rankSpacing": 36}}}%%
flowchart TB
  Q["REQUÊTE DNS<br/>qui demande ?"]
  Q --> AW5["VOS<br/>APPAREILS<br/>(attribués)"]
  Q --> AW1["TABLETTE<br/>(attribuée)"]
  Q --> ADH["LES CHIENS<br/>DE GARDE"]
  Q --> AS["NOUVEAUX<br/>APPAREILS,<br/>LE ROUTEUR"]
  AW5 --> W5["wgc5: Melbourne<br/>(par défaut)<br/>Quad9"]
  AW1 --> W1["wgc1:<br/>Sydney<br/>Quad9"]
  ADH --> DH["Serveur<br/>DoH<br/>Cloudflare"]
  AS --> S["RÉSOLVEUR DNS<br/>(chiffrement activé)<br/>Cloudflare"]
  W5 -.-> WD(["se règle dans<br/>CHIEN DE GARDE"])
  W1 -.-> WD
  DH -.-> WD
  S -.-> DS(["se règle dans<br/>RÉGLAGES DNS"])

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

<p align="center"><em>Celui qui demande détermine quels serveurs DNS répondent (firmware d'usine : sous Merlin, les nouveaux appareils utilisent wgc5).</em></p>

9. *Facultatif*, **[RÉGLAGES DNS](https://www.exponentiallydigital.com/app/dns-settings)** : choisissez un résolveur sous **RÉSOLVEUR DNS** (pas Quad9 si votre VPN l'utilise, comme c'est le cas par défaut), vérifiez **CHIFFREMENT**, puis **ENREGISTRER**. L'appli teste ensuite une requête de nom et remet vos anciens réglages si elle échoue ([5.6](README.fr.md#56-dns---where-your-routers-lookups-go-and-every-dns-option)). Plus de détails dans [ROUTER-DNS.md](ROUTER-DNS.md).

**Un nouvel appareil ?** Il utilise wgc5 dès qu'il rejoint le réseau, mais attribuez-le aussi. Tant que vous ne l'avez pas fait, il peut sortir sur Internet sans le VPN si ce tunnel est désactivé ou en cours de reconstruction.

**Un appareil dans une autre région ?** Créez un second chien de garde sur **wgc1**, puis attribuez-y cet appareil.

---

**Pas de routeur ASUS ?**

10. **[AUTONOME](https://www.exponentiallydigital.com/app/standalone)** crée sur votre téléphone une configuration WireGuard pour n'importe quel appareil ou routeur. Copiez-la ou partagez-la vers une appli WireGuard ([5.1](README.fr.md#51-standalone---generate-a-pia-wireguard-configuration)). C'est gratuit.

---
