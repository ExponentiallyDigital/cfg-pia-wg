<h1>
  <img src="./assets/icon/splash_detail.png" alt="cfg-pia-wg" width="150" align="middle" />
  &nbsp;CFG-PIA-WG
</h1>

[العربية](QUICKSTART.ar.md) | [Deutsch](QUICKSTART.de.md) | **Français** | [Italiano](QUICKSTART.it.md) | [日本語](QUICKSTART.ja.md) | [Nederlands](QUICKSTART.nl.md) | [English](QUICKSTART.md) | [Español](QUICKSTART.es.md) | [Português](QUICKSTART.pt.md) | [Русский](QUICKSTART.ru.md) | [简体中文](QUICKSTART.zh.md) | [繁體中文](QUICKSTART.zh_Hant.md)

## Démarrage rapide

Dix minutes, une seule fois. Tout ce qui suit est expliqué en détail dans le [README](README.fr.md) : au moindre doute sur une étape, suivez son lien.

**Il vous faut :** un abonnement PIA existant (l'appli utilise votre nom d'utilisateur et votre mot de passe PIA, et vous ne payez rien de plus à PIA), et un routeur ASUS avec WireGuard dans VPN Fusion : firmware d'usine 3.0.0.4.388 ou plus récent, ou Asuswrt-Merlin. Pas de routeur ASUS ? Passez à l'étape 11.

> [!IMPORTANT]
> **Consulter est gratuit. Modifier votre routeur demande un déverrouillage unique à vie.**
>
> - **Gratuit pour tous, pour toujours :** les configurations AUTONOMES, RÉSEAU et ses tests de débit, et la consultation des VPN, appareils, DNS et journaux de votre routeur. Vous pouvez toujours DÉSACTIVER ou SUPPRIMER un VPN ou un chien de garde, et retirer tout ce que l'appli a mis sur votre routeur ; vos VPN configurés sont conservés.
> - **Demande le déverrouillage :** créer, activer ou modifier un VPN (étape 6) ou un chien de garde (étape 7), APPLIQUER dans APPAREILS (étape 8), ENREGISTRER dans RÉGLAGES DNS (étape 10), DÉMARRAGE SÉCURISÉ, VPN ACTIFS MAX et GÉNÉRER pour la clé du widget. La première fois que vous en touchez un, l'appli propose le déverrouillage. Un seul paiement à vie. Aucun abonnement, jamais.
>
> Vous l'achetez dans l'appli, séparément de votre abonnement PIA. Rien n'est suivi. Aucune publicité, aucun identifiant publicitaire. Le code est sur GitHub et les instructions de compilation sont assez bonnes pour être suivies : vous payez pour ne pas avoir à le faire.

> [!TIP]
> **Bon à savoir :**
> - Ouvrez le **menu hamburger** ([5.12](README.fr.md#512-hamburger-menu)) sur n'importe quel écran pour aller à JOURNAL APPLI ou JOURNAL ROUTEUR, puis revenez avec le bouton retour de votre téléphone ou tablette.
> - **Raccourci du chien de garde** - déployer un chien de garde sur un profil vide crée aussi la configuration de ce profil en une étape ([6](README.fr.md#6-notes)).
> - Sur **Android**, désactivez l'optimisation de la batterie ; sur **iOS**, restez sur tout écran qui applique des **changements** à votre routeur jusqu'à la fin de l'attente ([6](README.fr.md#6-notes)).
> - **Déplacez** les appareils dans APPAREILS ([5.4](README.fr.md#54-devices---assign-rename-disable-and-delete)), pas dans l'interface web du routeur, qui les laisse sans protection pendant le déplacement.
> - Désactivez **IPv6** sur le routeur : l'appli ne protège que l'IPv4, et APPAREILS vous avertit s'il est activé.
> - **RÉGLAGES DNS** (DNS dans le menu principal, [5.6](README.fr.md#56-dns---where-your-routers-lookups-go-and-every-dns-option)) configure le DNS de votre routeur depuis l'appli, sans passer par son interface web. Voir [4.2](README.fr.md#42-router-dns-settings) pour des réglages qui ne livrent pas vos requêtes à votre FAI. Le DNS est traité en détail dans [ROUTER-DNS.md](ROUTER-DNS.md), avec des schémas !

---

## Pas à pas

**Sur le routeur, une fois** ([4.1](README.fr.md#41-enabling-prerequisites)) dans l'interface web :

1. **Activez SSH :** Advanced Settings → Administration → System → Service → Enable SSH, LAN only, puis cliquez sur **Apply**. Laissez le port 22, ou notez celui que vous choisissez : il vous le faudra à l'étape 5.
2. **Firmware d'usine :** mettez dans le routeur une clé USB avec quelques centaines de Mo libres (NTFS, FAT32 ou ext4, pas exFAT, [4.1.2](README.fr.md#412-preparing-the-usb-stick)), puis dans **USB Application** installez **Download Master** ([4.1.3](README.fr.md#413-installing-download-master)). Cela prend environ deux minutes, selon votre connexion. N'y touchez plus ensuite.
3. **Firmware Merlin :** vérifiez que *Enable JFFS custom scripts and config* est activé dans Administration → System → Basic Config.
4. **Sauvegardez la configuration du routeur :** avant d'utiliser `GÉRER`, `CHIEN DE GARDE` ou `APPAREILS` pour la première fois, sauvegardez la configuration de votre routeur par l'interface web -> Advanced Settings -> Administration -> Restore/Save/Upload Setting -> Save setting ([5](README.fr.md#5-using-the-app)). Le fichier contient tous les mots de passe et clés que garde votre routeur : rangez-le en lieu sûr.

**Dans l'appli :**

5. **GÉRER :** remplacez l'adresse préremplie par l'adresse IP de votre routeur, par exemple `192.168.50.1` (elle est indiquée dans la page web du routeur sous LAN → LAN IP, dans le champ **IP address**), et saisissez le nom d'utilisateur et le mot de passe avec lesquels vous vous connectez à cette page. Si vous avez changé le port SSH, ajoutez-le après deux-points : `192.168.50.1:2222`. Puis **SE CONNECTER AU ROUTEUR**. En firmware d'usine, l'appli demandera d'installer deux petits programmes auxiliaires : laissez-la faire ([4.1.4](README.fr.md#414-installing-the-helper-binaries)). Elle ne le demande qu'une fois l'appli déverrouillée, vous ne le verrez donc peut-être qu'à l'étape 7.
6. **CRÉER** un VPN sur **wgc5** : choisissez une région, saisissez votre nom d'utilisateur et votre mot de passe PIA quand on vous les demande, gardez les deux cibles de ping proposées, puis **ACTIVER**. Donnez au VPN des serveurs DNS différents de ceux du routeur, sinon un tunnel arrêté peut bloquer la résolution des noms pour tous les appareils ([5.2.2](README.fr.md#522-dns-where-your-lookups-go)). Il est prêt quand il affiche **● ACTIF** ([5.2](README.fr.md#52-manage---manage-router-pia-wireguard-configuration)).
7. **CHIEN DE GARDE** (dans le menu principal) : il vérifie le tunnel à l'intervalle choisi et, quand la clé de PIA expire périodiquement, en construit une nouvelle. Choisissez **wgc5** et **CRÉER/MODIFIER**. (Facultatif) activez les alertes par e-mail pour en être informé : remplissez De et À (votre adresse e-mail), le serveur SMTP `smtp.gmail.com:465`, le nom d'utilisateur SMTP (votre adresse) et un **mot de passe d'application** ([5.3.1](README.fr.md#531-email-alerts)), pas votre mot de passe normal, puis touchez **TESTER L'E-MAIL**. Terminez par **ENREGISTRER ET DÉPLOYER** ([5.3](README.fr.md#53-watchdog---watchdog-wireguard-configuration)). Le routeur garde vos mots de passe PIA et e-mail, pour que le chien de garde fonctionne sans l'appli.
8. **APPAREILS** : touchez un appareil, choisissez **wgc5**, descendez jusqu'en bas et **APPLIQUER**. Il peut annoncer qu'il donnera à l'appareil une adresse fixe : votre routeur retient l'adresse pour que l'appareil la garde, car une attribution suit l'adresse et non l'appareil ([5.4.2](README.fr.md#542-a-practical-how-to)). Un appareil attribué à un tunnel a ce tunnel ou rien, pas votre Internet sans protection ([5.4](README.fr.md#54-devices---assign-rename-disable-and-delete)). En firmware d'usine, il peut encore faire des pings vers Internet pendant quelques secondes au redémarrage du routeur, sauf si vous activez **DÉMARRAGE SÉCURISÉ** dans RÉGLAGES ; et un téléphone en données mobiles ne passe pas du tout par votre routeur. Tout le reste sur le VPN aussi ? Réglez la **Connexion par défaut** en haut ([5.4.3](README.fr.md#543-the-default-connection)). La changer redémarre tous les tunnels : les appareils sur un VPN perdent Internet jusqu'à une minute.
9. **Vérifiez :** ouvrez **RÉSEAU** dans l'appli. Il montre par où sort chaque tunnel et l'adresse qu'utilise cet appareil, sans page web externe. Un appareil attribué doit montrer votre région PIA, pas votre FAI, et vos sites et connexions habituels fonctionnent normalement. Quelle vitesse ? **TESTER LE DÉBIT** sur la carte **Routeur** mesure votre connexion Internet sans VPN, et **TESTER LE DÉBIT** sur la carte d'un tunnel mesure ce VPN. Chaque test consomme beaucoup de données et demande d'abord ([5.5](README.fr.md#55-network---public-addresses)).
10. **DNS (facultatif) :** dans le menu principal, ouvrez **DNS**, puis **RÉGLAGES DNS**. Choisissez un résolveur sous **RÉSOLVEUR DNS**, vérifiez **CHIFFREMENT**, puis **ENREGISTRER**. L'appli teste ensuite une requête de nom et remet vos anciens réglages si elle échoue ([5.6](README.fr.md#56-dns---where-your-routers-lookups-go-and-every-dns-option)). Pour les réglages conseillés, voir [4.2](README.fr.md#42-router-dns-settings).

**Pas de routeur ASUS ?**

11. **AUTONOME** crée sur votre téléphone une configuration WireGuard pour n'importe quel appareil ou routeur. Copiez-la ou partagez-la vers une appli WireGuard ([5.1](README.fr.md#51-standalone---generate-a-pia-wireguard-configuration)). C'est gratuit.

---
