<h1>
  <img src="./assets/icon/splash_detail.png" alt="cfg-pia-wg" width="150" align="middle" />
  &nbsp;CFG-PIA-WG
</h1>

[العربية](QUICKSTART.ar.md) | [Deutsch](QUICKSTART.de.md) | [English](QUICKSTART.md) | [Español](QUICKSTART.es.md) | [Français](QUICKSTART.fr.md) | [Italiano](QUICKSTART.it.md) | [日本語](QUICKSTART.ja.md) | [Nederlands](QUICKSTART.nl.md) | **Português** | [Русский](QUICKSTART.ru.md) | [简体中文](QUICKSTART.zh.md) | [繁體中文](QUICKSTART.zh_Hant.md)

<a id="quick-start"></a>

## Início rápido

Dez minutos, uma vez só. Tudo abaixo é explicado em detalhes no [Leia-me](README.pt.md): se você tiver qualquer dúvida sobre um passo, siga o link dele.

**Você vai precisar de:** uma assinatura existente da PIA (o app usa seu nome de usuário e senha da PIA, e você não paga nada a mais à PIA), e um roteador ASUS com WireGuard no VPN Fusion: firmware de fábrica 3.0.0.4.388 ou posterior, ou Asuswrt-Merlin. Não tem um roteador ASUS? Pule para o passo 11.

> [!IMPORTANT]
> **Ver é grátis. Alterar o roteador exige um desbloqueio vitalício, em compra única.**
>
> - **Gratuito para todos, para sempre:** configurações INDEPENDENTE, a REDE e seus testes de velocidade, e a visualização das VPNs, dispositivos, DNS e registros do seu roteador. Você sempre pode DESATIVAR ou EXCLUIR uma VPN ou um watchdog, e remover tudo o que o app instalou no seu roteador; suas VPNs configuradas são mantidas.
> - **Precisa do desbloqueio:** criar, ativar ou editar uma VPN (passo 6) ou um watchdog (passo 7), APLICAR em DISPOSITIVOS (passo 8), SALVAR em CONFIGURAÇÕES DE DNS (passo 10), INICIALIZAÇÃO SEGURA, MÁX. DE VPNS ATIVAS e GERAR para a CHAVE DO WIDGET. Na primeira vez que você tocar em um desses, o app oferece o desbloqueio. Uma compra única. Sem assinatura, nunca.
>
> Você compra no app, separadamente da sua assinatura da PIA. Nada é rastreado. Sem anúncios, sem ID de publicidade. O código-fonte está no GitHub, e as instruções de compilação são boas o bastante para seguir: o que você paga é para não ter que fazer isso.

> [!TIP]
> **Vale saber:**
> - Abra o **menu hambúrguer** ([5.12](README.pt.md#512-hamburger-menu)) em qualquer tela para ir rapidamente a itens como REGISTRO DO APP ou REGISTRO DO ROTEADOR, depois use o botão voltar do seu celular/tablet para retornar ao ponto em que estava.
> - **Atalho do watchdog** - se você instalar um watchdog em um perfil vazio, isso também criará a configuração desse perfil em um só passo ([6](README.pt.md#6-notes)).
> - No **Android**, desative a otimização de bateria; no **iOS**, permaneça em qualquer tela que esteja aplicando **alterações** no seu roteador até que o indicador de progresso desapareça ([6](README.pt.md#6-notes)).
> - **Mova** os dispositivos em DISPOSITIVOS ([5.4](README.pt.md#54-devices---assign-rename-disable-and-delete)), e não na interface web do roteador, que deixa os dispositivos desprotegidos enquanto são movidos.
> - Desative o **IPv6** no roteador: o app protege somente o IPv4, e DISPOSITIVOS avisa você se ele estiver ligado.
> - **CONFIGURAÇÕES DE DNS** (DNS no menu principal, [5.6](README.pt.md#56-dns---where-your-routers-lookups-go-and-every-dns-option)) configura o DNS do seu roteador a partir do app, então você não precisa da interface web do roteador. Veja [4.2](README.pt.md#42-router-dns-settings) para configurações que não entregam suas consultas DNS ao provedor de internet. O DNS é explicado em detalhes em [ROUTER-DNS.md](ROUTER-DNS.md), com diagramas também!

---

<a id="step-by-step"></a>

## Passo a passo

**No roteador, uma vez** ([4.1](README.pt.md#41-enabling-prerequisites)) na interface web:

1. **Ative o SSH:** Configurações avançadas → Administração → Sistema → Serviço → Ativar SSH, LAN only, depois clique em **Aplicar**. Deixe a porta em 22, ou anote a que você escolher: você vai precisar dela no passo 5.
2. **Firmware de fábrica:** coloque no roteador um pen drive USB com algumas centenas de MB livres (NTFS, FAT32 ou ext4, não exFAT, [4.1.2](README.pt.md#412-preparing-the-usb-stick)), e em **Aplicativo USB** instale o **Download Master** ([4.1.3](README.pt.md#413-installing-download-master)). Leva cerca de dois minutos, dependendo da sua velocidade de internet. Depois, não mexa mais nele.
3. **Firmware Merlin:** confirme que *Enable JFFS custom scripts and config* está ativado em Administração → Sistema → Basic Config.
4. **Faça backup da configuração do roteador:** antes de usar `GERENCIAR`, `WATCHDOG` ou `DISPOSITIVOS` pela primeira vez, faça um backup da configuração do roteador pela interface web -> Configurações avançadas -> Administração -> Restore/Save/Upload Setting -> Save setting ([5](README.pt.md#5-using-the-app)). O arquivo guarda todas as senhas e chaves que o seu roteador mantém, então guarde-o em um lugar privado.

**No app:**

5. **GERENCIAR:** substitua o endereço já preenchido pelo endereço IP do seu roteador, por exemplo `192.168.50.1` (o endereço IP do seu roteador aparece na página web do roteador em LAN → IP DA LAN, no campo **IP address**), e digite o nome de usuário e a senha que você usa para entrar na interface web do roteador. Se você mudou a porta SSH, acrescente-a depois de dois-pontos: `192.168.50.1:2222`. Depois, toque em **CONECTAR**. No firmware de fábrica, o app vai pedir para instalar dois pequenos programas auxiliares: permita ([4.1.4](README.pt.md#414-installing-the-helper-binaries)). Ele pede isso só depois que o app for desbloqueado, então talvez você não veja isso até o passo 7.
6. **CRIAR** uma VPN no **wgc5**: escolha uma região, digite seu nome de usuário e senha da PIA quando solicitado, mantenha os dois destinos de ping sugeridos e depois **ATIVAR**. Dê à VPN servidores DNS diferentes dos do roteador; caso contrário, um túnel parado pode interromper as consultas DNS de todos os dispositivos ([5.2.2](README.pt.md#522-dns-where-your-lookups-go)). Ela está pronta quando mostrar **● ATIVO** ([5.2](README.pt.md#52-manage---manage-router-pia-wireguard-configuration)).
7. **WATCHDOG** (no menu principal): ele faz verificações do túnel no intervalo que você escolher e, quando a chave da PIA expira periodicamente, reconstrói uma nova. Escolha **wgc5** e **CRIAR/EDITAR**. (Opcional) ative os alertas por e-mail para ser avisado quando isso acontecer: preencha De e Para (seu e-mail), servidor SMTP `smtp.gmail.com:465`, nome de usuário SMTP (seu e-mail) e uma **senha de app** ([5.3.1](README.pt.md#531-email-alerts)), não a sua senha normal, depois toque em **E-MAIL DE TESTE**. Finalize com **SALVAR E INSTALAR** ([5.3](README.pt.md#53-watchdog---watchdog-wireguard-configuration)). O roteador guarda suas senhas da PIA e do e-mail, então o watchdog pode funcionar sem o app.
8. **DISPOSITIVOS**: toque em um dispositivo, escolha **wgc5**, role até o final e toque em **APLICAR**. Pode aparecer uma mensagem dizendo que o dispositivo receberá um endereço fixo: o roteador guarda o endereço para que o dispositivo o mantenha, porque a atribuição segue o endereço, e não o dispositivo ([5.4.2](README.pt.md#542-a-practical-how-to)). Um dispositivo atribuído a um túnel usa esse túnel ou nada, e não a conexão com a internet sem VPN ([5.4](README.pt.md#54-devices---assign-rename-disable-and-delete)). Com o firmware de fábrica, ele ainda pode acessar a internet por alguns segundos enquanto o roteador reinicia, a menos que você ative a **INICIALIZAÇÃO SEGURA** em CONFIGURAÇÕES; e um celular usando dados móveis não passa de forma alguma pelo seu roteador. Quer que todo o resto também use a VPN? Ajuste a **conexão padrão** no topo ([5.4.3](README.pt.md#543-the-default-connection)). Ao mudar isso, todos os túneis são reiniciados, e os dispositivos em uma VPN ficam sem internet por até um minuto.
9. **Confira:** abra **REDE** no app. Ela mostra por onde sai cada túnel e o endereço que este dispositivo está usando, então você não precisa de uma página web externa. Um dispositivo atribuído deve mostrar sua região da PIA, e não seu provedor de internet, e seus sites e logins de costume funcionam normalmente. Quer medir a velocidade? **TESTAR VELOCIDADE** no cartão **ROTEADOR** mede sua conexão com a internet sem a VPN, e **TESTAR VELOCIDADE** no cartão de um túnel mede essa VPN. Cada teste usa bastante dados e pede sua confirmação antes ([5.5](README.pt.md#55-network---public-addresses)).
10. **DNS (opcional):** no menu principal, abra **DNS** e depois **CONFIGURAÇÕES DE DNS**. Escolha um resolvedor em **RESOLVEDOR**, confira a **CRIPTOGRAFIA** e depois toque em **SALVAR**. Em seguida, o app testa uma consulta DNS e restaura suas configurações antigas se a consulta falhar ([5.6](README.pt.md#56-dns---where-your-routers-lookups-go-and-every-dns-option)). Para configurações sugeridas, veja [4.2](README.pt.md#42-router-dns-settings).

**Não tem roteador ASUS?**

11. **INDEPENDENTE** cria uma configuração WireGuard no seu celular para qualquer dispositivo ou roteador. Copie ou compartilhe-a em um app WireGuard ([5.1](README.pt.md#51-standalone---generate-a-pia-wireguard-configuration)). É gratuito.

---
