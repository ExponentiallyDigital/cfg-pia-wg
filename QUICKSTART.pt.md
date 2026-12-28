<h1>
  <img src="./assets/icon/splash_detail.png" alt="cfg-pia-wg" width="150" align="middle" />
  &nbsp;CFG-PIA-WG
</h1>

[العربية](QUICKSTART.ar.md) | [Deutsch](QUICKSTART.de.md) | [English](QUICKSTART.md) | [Español](QUICKSTART.es.md) | [Français](QUICKSTART.fr.md) | [Italiano](QUICKSTART.it.md) | [日本語](QUICKSTART.ja.md) | [Nederlands](QUICKSTART.nl.md) | **Português** | [Русский](QUICKSTART.ru.md) | [简体中文](QUICKSTART.zh.md) | [繁體中文](QUICKSTART.zh_Hant.md)

---

<a id="quick-start"></a>

## Início rápido

Todos os dispositivos da sua casa, privados e seguros, por meio de uma VPN em cerca de dez minutos. Duas partes: configure seu roteador e depois configure sua rede. Em dúvida sobre algum passo? Siga o link dele; tudo está explicado em [Leia-me](README.pt.md).

**Você vai precisar de:** uma assinatura existente da PIA (o app usa seu nome de usuário e senha da PIA, e você não paga nada a mais à PIA), e um roteador ASUS compatível com WireGuard (a maioria é, mas nem todos, com firmware ASUS ou Merlin). Com o firmware de fábrica, você também vai precisar de um pen drive USB. Instale o app ([3](README.pt.md#3-pre-built-release)). Não tem roteador ASUS? Pule para o passo 10.

> [!IMPORTANT]
> **Ver é grátis**. Alterar o roteador exige um desbloqueio vitalício, em compra única.
>
> - **Gratuito para todos, para sempre:** configurações INDEPENDENTE, a REDE e seus testes de velocidade, e a visualização das VPNs, dispositivos, DNS e registros do seu roteador. Você sempre pode DESATIVAR ou EXCLUIR uma VPN ou um watchdog, e remover tudo o que o app instalou no seu roteador; suas VPNs configuradas são mantidas.
> - **Precisa do desbloqueio:** fazer alterações no seu roteador. Na primeira vez que você tocar em algo que faça isso, o app oferece o desbloqueio. Uma compra única, vitalícia. Sem assinatura, nunca. Você compra no app, separadamente da sua assinatura da PIA. Nada é rastreado. Sem ID de publicidade e sem anúncios, nunca. Quer de graça? O código-fonte está no GitHub, com instruções de compilação. O que você paga é para não ter que compilá-lo você mesmo. Sua compra também ajuda a pagar o suporte e o desenvolvimento que mantêm o app funcionando.

> [!TIP]
>
> - Abra o **menu hambúrguer** ([5.12](README.pt.md#512-hamburger-menu)) em qualquer tela para ir rapidamente a itens como REGISTRO DO APP ou REGISTRO DO ROTEADOR, depois volte para onde você estava.
> - No **Android**, desative a otimização de bateria; no **iOS**, permaneça em qualquer tela que esteja aplicando **alterações** no seu roteador até que o indicador de progresso desapareça ([6](README.pt.md#6-notes)).

---

<a id="1-set-up-your-router"></a>

### 1. Configure seu roteador

Na interface web do roteador, pelo navegador ([4.1](README.pt.md#41-enabling-prerequisites)):

1. **Faça backup da configuração do roteador:** faça backup da configuração do roteador em Configurações avançadas → Administração → Restore/Save/Upload Setting → Save setting ([5](README.pt.md#5-using-the-app)). O arquivo guarda todas as senhas e chaves que o seu roteador mantém, então guarde-o em um lugar privado.
2. **Ative o SSH:** Configurações avançadas → Administração → Sistema → Serviço → Ativar SSH (LAN only), depois clique em **Aplicar**. Deixe a porta em 22, ou anote a que você escolher: você vai precisar dela no passo 5.
3. **Somente firmware de fábrica:** conecte ao roteador um pen drive USB com algumas centenas de MB livres (NTFS, FAT32 ou ext4, não exFAT, [4.1.2](README.pt.md#412-preparing-the-usb-stick)), clique em **Aplicativo USB** e instale o **Download Master** ([4.1.3](README.pt.md#413-installing-download-master)). Leva cerca de dois minutos, dependendo da sua velocidade de internet. Depois, não mexa mais nele.
4. **Somente firmware Merlin:** confirme que *Enable JFFS custom scripts and config* está ativado em Administração → Sistema → Basic Config.

<a id="2-set-up-your-network"></a>

### 2. Configure sua rede

Por que atribuir cada dispositivo? Um dispositivo atribuído usa o túnel dele ou nada, então não recorre à sua conexão com a internet sem VPN. A conexão padrão cuida, então, de qualquer dispositivo novo.

<div align="center">

```mermaid
%%{init: {"htmlLabels": false, "flowchart": {"wrappingWidth": 400}}}%%
flowchart LR
  P["SEUS DISPOSITIVOS"] -- "atribuídos" --> W5["wgc5: Melbourne"]
  N["NOVOS DISPOSITIVOS"] -- "padrão" --> W5
  T["TABLET"] -- "atribuído" --> W1["wgc1: Sydney"]

  classDef step fill:#1A1D2E,stroke:#3A3F55,color:#C8C8C8
  classDef wgc5 fill:#1A1D2E,stroke:#BBDC17,color:#BBDC17
  classDef wgc1 fill:#1A1D2E,stroke:#19D7F9,color:#19D7F9
  class P,N,T step
  class W5 wgc5
  class W1 wgc1
```

</div>

<p align="center"><em>Atribua tudo que você possui. A conexão padrão cuida de qualquer dispositivo novo até você atribuí-lo também.</em></p>

No seu celular, com o app instalado? Toque no nome da tela abaixo para abri-la.

5. **[WATCHDOG](https://www.exponentiallydigital.com/app/watchdog)**, no menu principal, verifica o túnel no intervalo que você escolher e, quando a chave da PIA expira periodicamente, reconstrói uma nova. Substitua o endereço já preenchido pelo endereço IP do seu roteador, por exemplo `192.168.50.1` (o endereço IP do seu roteador aparece na página web do roteador em LAN → IP DA LAN, no campo **IP address**), e digite o nome de usuário e a senha que você usa para entrar na interface web do roteador. Se você mudou a porta SSH, acrescente-a depois de dois-pontos: `192.168.50.1:2222`. Depois, toque em **CONECTAR AO ROTEADOR**. No firmware de fábrica, depois que o app for desbloqueado, ele pede para instalar dois pequenos programas auxiliares: permita ([4.1.4](README.pt.md#414-installing-the-helper-binaries)). Se você desbloquear em CRIAR/EDITAR, volte ao menu principal e abra WATCHDOG de novo para que ele possa pedir.
6. Escolha **wgc5** e depois **CRIAR/EDITAR**. Selecione uma região da PIA próxima, digite seu nome de usuário e senha da PIA, e mantenha os destinos de ping e os servidores DNS sugeridos. Se o seu roteador já usa Quad9, digite `1.1.1.1, 1.0.0.1` como servidores DNS no lugar dos sugeridos ([5.2.2](README.pt.md#522-dns-where-your-lookups-go)).

   - *Opcional*, **alertas por e-mail**: ative **Ativar alertas por e-mail**, depois preencha **De** e **Para** (seu endereço de e-mail), **Servidor SMTP** `smtp.gmail.com:465`, **Nome de usuário SMTP** (seu endereço de e-mail) e **Senha SMTP** (uma senha de app, não a sua senha normal, [5.3.1](README.pt.md#531-email-alerts)). Depois, toque em **E-MAIL DE TESTE**.

   Finalize com **SALVAR E INSTALAR** ([5.3](README.pt.md#53-watchdog---watchdog-wireguard-configuration)). O roteador guarda suas senhas da PIA e do e-mail, então o watchdog pode funcionar sem o app. Ele está pronto quando mostrar **● ATIVO** ([5.2](README.pt.md#52-manage---manage-router-pia-wireguard-configuration)).

> [!TIP]
> **Atribuindo um celular?** Desative o MAC aleatório dele na sua Wi-Fi de casa antes do passo 7 abaixo ([5.4.4](README.pt.md#544-phones-and-random-mac-addresses)).

7. **[DISPOSITIVOS](https://www.exponentiallydigital.com/app/devices)**: primeiro, ligue todos os seus dispositivos. No topo da tela, ajuste a **conexão padrão** para **wgc5** ([5.4.3](README.pt.md#543-the-default-connection)). Descendo pela tela, toque em cada dispositivo e selecione **wgc5**, depois em **APLICAR** na parte de baixo da tela. Se um dispositivo mostrar "conecte este dispositivo uma vez para atribuí-lo", volte a este passo na próxima vez em que ele estiver ligado. Um dispositivo não aparece? Faça-o usar sua rede, por exemplo abrindo uma página web nele, e depois toque em **ATUALIZAR** (no Merlin, puxe a lista para baixo, [5.4.5](README.pt.md#545-where-the-device-list-comes-from)). O app pode dar a um dispositivo um endereço fixo, para que a atribuição continue com ele ([5.4.2](README.pt.md#542-a-practical-how-to)). Ao mudar a **conexão padrão**, todos os túneis são reiniciados, e a operação leva até um minuto para terminar (depois disso, mover um dispositivo é quase imediato).
8. **[REDE](https://www.exponentiallydigital.com/app/network)**: mostra por onde sai cada túnel e o endereço que este dispositivo está usando, então você não precisa de uma página web externa. Um dispositivo atribuído deve mostrar sua região da PIA, e não seu provedor de internet, e seus sites e logins de costume funcionam normalmente. Quer medir a velocidade? **TESTAR VELOCIDADE** no cartão do roteador mede sua conexão com a internet sem a VPN, e **TESTAR VELOCIDADE** no cartão de um túnel mede essa VPN. Cada teste usa bastante dados e pede sua confirmação antes ([5.5](README.pt.md#55-network---public-addresses)).
9. *Opcional*, **[CONFIGURAÇÕES DE DNS](https://www.exponentiallydigital.com/app/dns-settings)**: escolha um resolvedor em **RESOLVEDOR** (não o Quad9, se a sua VPN o usar, como acontece por padrão), confira a **CRIPTOGRAFIA** e depois toque em **SALVAR**. Em seguida, o app testa uma consulta DNS e restaura suas configurações antigas se a consulta falhar ([5.6](README.pt.md#56-dns---where-your-routers-lookups-go-and-every-dns-option)). Mais detalhes em [ROUTER-DNS.md](ROUTER-DNS.md).

**Chegou um dispositivo novo?** Ele usa o wgc5 assim que se conecta, mas atribua-o também. Até você fazer isso, ele pode acessar a internet sem a VPN se esse túnel estiver desativado ou sendo reconstruído.

**Quer um dispositivo em outra região?** Crie um segundo watchdog no **wgc1** e atribua esse dispositivo a ele.

---

**Não tem roteador ASUS?**

10. **[INDEPENDENTE](https://www.exponentiallydigital.com/app/standalone)** cria uma configuração WireGuard no seu celular para qualquer dispositivo ou roteador. Copie ou compartilhe-a em um app WireGuard ([5.1](README.pt.md#51-standalone---generate-a-pia-wireguard-configuration)). É gratuito.

---
