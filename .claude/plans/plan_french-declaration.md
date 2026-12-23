# The French encryption declaration (ID-462): draft

Drafted 2026-12-23 from the decree, ANSSI's online procedure and the code. It is not legal advice. Personal details are left as `[...]` because this file is tracked; fill them in on the form only.

**Not filed.** On 2026-12-23 Andrew decided to assume the exemption below and sell in France without a declaration (ID-462). This draft is kept in case Apple or ANSSI asks.

## What to file, and where

- Online: <https://demarche.numerique.gouv.fr/commencer/declaration-relative-a-un-moyen-de-cryptologie> (procedure 127585). ANSSI says about 30 minutes. It needs an account on that site, which only Andrew can create.
- ANSSI: controle@ssi.gouv.fr, 01 71 75 80 11, 51 boulevard de La Tour-Maubourg, 75700 Paris 07 SP.
- Time: file at least one month before supplying. If ANSSI says nothing for one month, the declarant may go ahead; it may also issue an attestation (decree 2007-663, articles 4 and 5).
- Then upload what ANSSI sends back in App Store Connect, under App Information, App Encryption Documentation. Apple says it reviews in about two business days and gives the code for `ITSEncryptionExportComplianceCode`.

## Read first: two things that may change the plan

1. **A possible exemption.** Decree 2007-663, Annex 1, category 11 covers cryptology specially designed and limited to administering, managing or configuring an information system, encrypting only the data needed for that. It exempts supply, intra-EU transfer and import. This app configures a router, and encrypts the router login and commands, the PIA login, and the email settings. It does not encrypt the user's internet traffic: the router's WireGuard does. That reads as a fit, but it is our reading only. Apple's table asks for a French declaration whatever French law exempts, so filing is the surer route; the question can be put to ANSSI in the same message.
2. **The decree is about supply in France, not about the App Store.** If the Android app is already offered in France on Google Play, the same rule would reach it. That has not been checked: Play Console shows the countries.

## Documents to attach

| ANSSI's name | In English | Who |
| --- | --- | --- |
| Document général présentant la société | A short description of the company or person | Text below |
| Extrait K bis, or the equivalent for a foreign company | Proof of registration, under three months old | Andrew: the business name record from ASIC, with the ABN |
| Brochure commerciale | Sales description | Text below |
| Brochure technique | Technical description | Text below |
| Manuel utilisateur, si disponible | User manual | The README, or QUICKSTART, as PDF |
| Guide administrateur, si disponible | Administrator guide | None separate |

## The form

| Field | Answer |
| --- | --- |
| Formality to tick | Declaration of supply, intra-EU transfer, import and export (the declaration box, not the authorisation ones) |
| Declarant | A natural person (section A.2), since Andrew publishes as an individual with a business name: `[name, nationality, address, phone, email]`, with the business name Exponentially Digital |
| Administrative and technical contact | `[name, address, phone, email]` |
| Désignation générique | Exponentially Digital - cfg-pia-wg |
| Version | 0.8 |
| Référence commerciale | cfg-pia-wg (App Store bundle `com.exponentiallydigital.cfgpiawg`) |
| Date de mise sur le marché | 2026-10-01 (Google Play); iOS `[date of the first App Store release]` |
| Manufacturer | The declarant |
| Type | Logiciel (software) |
| Main function | Réseau (network): configuring a router |
| Functions | Authentification, Intégrité, Confidentialité, Signature (checking one) |
| Secure protocols | SSH, SSL/TLS; other: WireGuard key generation |
| Category 3 of Annex 2 (section C) | Proposed: tick, with the three answers below. Andrew decides |

### Description générale du moyen

> L'application n'ajoute ni n'étend aucune fonction de chiffrement : elle pilote des fonctions qui existent déjà dans le routeur. Le chiffrement du VPN est celui du routeur. L'application n'utilise que des protocoles standards pour protéger ses propres connexions.
>
> Application mobile (Android et iOS) qui permet à un particulier de configurer son propre routeur ASUS pour utiliser le service VPN WireGuard de Private Internet Access, et d'installer sur le routeur un script de surveillance qui rétablit la connexion. L'application se connecte au routeur par SSH. Elle ne chiffre pas le trafic Internet de l'utilisateur : ce chiffrement est assuré par le routeur.

In English, the first paragraph: the app neither adds nor extends any encryption function; it drives functions the router already has. The VPN's encryption is the router's. The app uses only standard protocols to protect its own connections.

The second: a mobile app (Android and iOS) that lets a person configure their own ASUS router to use Private Internet Access's WireGuard VPN, and install on it a script that restores the connection. The app connects to the router over SSH. It does not encrypt the user's internet traffic: the router does.

### Fonctionnalités cryptographiques

> 1. Session SSH avec le routeur de l'utilisateur, pour l'administration et la configuration. 2. Connexion HTTPS (TLS) aux serveurs de Private Internet Access pour obtenir la liste des serveurs et enregistrer une clé. 3. Génération de paires de clés WireGuard (X25519), installées sur le routeur. 4. Vérification de la signature de la liste des serveurs. 5. Clé Ed25519 du widget, pour s'authentifier auprès du routeur.

In English: 1. An SSH session with the user's router, for administration and configuration. 2. HTTPS (TLS) to Private Internet Access to get the server list and register a key. 3. Generating WireGuard key pairs (X25519), installed on the router. 4. Checking the signature on the server list. 5. The widget's Ed25519 key, to sign in to the router.

### Algorithms and key lengths

| Algorithme | Mode | Taille de clé maximale (bits) | Fonction |
| --- | --- | --- | --- |
| AES | GCM, CTR | 256 | Confidentialité (SSH, TLS) |
| ChaCha20-Poly1305 | AEAD | 256 | Confidentialité et intégrité (SSH, TLS) |
| HMAC-SHA2 | SHA-256, SHA-512 | 512 | Intégrité (SSH) |
| ML-KEM-768 with X25519 | hybrid key exchange | ML-KEM-768; 255 | Échange de clés (SSH) |
| X25519 | ECDH | 255 | Échange de clés (SSH, TLS); clés WireGuard |
| ECDH P-256, P-384, P-521 | ECDH | 521 | Échange de clés (SSH) |
| Diffie-Hellman group 14 | SHA-256 | 2048 | Échange de clés (SSH) |
| Ed25519 | EdDSA | 255 | Authentification, signature |
| RSA | SHA-256, SHA-512 | 4096 | Authentification du serveur (SSH, TLS); vérification de la liste PIA (2048) |
| ECDSA P-256, P-384, P-521 | SHA-2 | 521 | Authentification du serveur (SSH) |

The SSH lists are the app's own (`kRouterSshAlgorithms`, `router_slot_service.dart`) and dartssh2 4.5.0's defaults. TLS is Dart's, built into Flutter; its cipher list was not read. The SSH libraries are dartssh2, pointycastle and pinenacl: published standard algorithms, nothing proprietary.

### Category 3 answers, if ticked

- Mode de commercialisation: > Vendue au grand public, par téléchargement depuis Google Play et l'App Store d'Apple. Le code source est public (GPLv3).
  In English: sold to the general public, downloaded from Google Play and Apple's App Store; the source is public.
- Pourquoi la fonction cryptographique ne peut pas être modifiée facilement: > Les algorithmes sont intégrés à l'application ; aucun réglage ne permet à l'utilisateur de les choisir ni de les changer.
  In English: the algorithms are built in; no setting lets the user choose or change them. (The source being public means someone could build a changed copy.)
- Installation sans assistance: > Installation depuis le magasin d'applications, sans intervention du fournisseur.
  In English: installed from the app store, with nothing from the supplier.

## Brochure commerciale

> cfg-pia-wg configure les tunnels WireGuard de Private Internet Access sur un routeur ASUS, avec le micrologiciel d'origine ou Asuswrt-Merlin, depuis un téléphone. Un script sur le routeur surveille chaque tunnel, obtient une nouvelle clé quand l'ancienne expire et peut envoyer une alerte par courriel. Les appareils du réseau peuvent être attribués à un tunnel. Code source : https://github.com/ExponentiallyDigital/cfg-pia-wg

In English: cfg-pia-wg sets up Private Internet Access WireGuard tunnels on an ASUS router, with stock or Asuswrt-Merlin firmware, from a phone. A script on the router watches each tunnel, gets a new key when the old one expires and can send an email alert. Devices on the network can be assigned to a tunnel.

## Brochure technique

Use the two sections above, "Fonctionnalités cryptographiques" and the algorithm table, with this opening:

> L'application est écrite avec Flutter (Dart). Aucun algorithme n'est propriétaire. Les clés et mots de passe restent sur le téléphone, dans le magasin sécurisé du système, et sur le routeur de l'utilisateur ; l'éditeur ne reçoit aucune donnée.

In English: the app is written with Flutter (Dart). No algorithm is proprietary. Keys and passwords stay on the phone, in the system's secure store, and on the user's router; the publisher receives no data.

Check that last sentence against the privacy page before filing: purchases go through RevenueCat.

## After ANSSI answers

Set `ITSAppUsesNonExemptEncryption` to YES and add `ITSEncryptionExportComplianceCode` in `ios/Runner/Info.plist`, then tick France in App Store Connect (the rest of ID-462).
