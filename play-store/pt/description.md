As chaves WireGuard da PIA expiram, muitas vezes de madrugada, e um túnel pode parecer conectado sem passar tráfego algum. No firmware de fábrica da ASUS, os dispositivos em um túnel que caiu passam então a usar o seu provedor de internet, mostrando o seu endereço IP real.

O cfg-pia-wg mantém os túneis WireGuard da PIA ativos no seu roteador ASUS, com firmware de fábrica ou Merlin, pelo seu celular.

Configure uma única vez

Um watchdog roda no seu roteador e faz uma verificação em cada túnel com a frequência que você escolher. Quando uma chave expira, ele obtém uma nova, reconstrói o túnel e envia um e-mail para você.

Dispositivos, não perfis

Escolha um dispositivo e defina para onde ele vai: a TV por um servidor do Reino Unido, o notebook do trabalho direto para a internet. Veja qual dispositivo usa qual VPN. Você também pode renomear um dispositivo ou cortar o acesso dele à internet.

Um dispositivo em um túnel continua nele

Um dispositivo atribuído usa o seu túnel ou nada. Se o túnel cair ou estiver sendo reconstruído, o dispositivo fica sem internet até ele voltar. O firmware de fábrica da ASUS não tem kill switch de VPN, então o app cria um, para IPv4. No Merlin, ele também mantém o dispositivo bloqueado quando você desativa um túnel.

Seu DNS

Escolha o resolvedor DNS do seu roteador, a criptografia e o bloqueio de malware, e veja para onde vão as consultas DNS de cada dispositivo e quem pode lê-las.

Também

▶ Uma nova configuração da PIA gravada em um perfil do roteador, com o servidor mais rápido da sua região
▶ Túneis verificados com tráfego real
▶ Mais do que as duas VPNs que a ASUS permite por padrão
▶ Arquivos .conf independentes para qualquer cliente WireGuard, grátis

Privacidade

Sem rastreamento, sem anúncios, sem ID de publicidade. Seus logins ficam só na memória e nunca são registrados. Desinstalar remove apenas o que o app criou. O código-fonte é aberto, sob a GPL v3.

Quanto custa

Ver é grátis: perfis, dispositivos, DNS, status e registros. Configurações independentes são grátis. Alterar o seu roteador pelo app é um desbloqueio de compra única de US$6.99, sem assinatura.

Você vai precisar de

Uma assinatura da PIA e um roteador ASUS com suporte a cliente WireGuard e com SSH ativado. Os alertas por e-mail chegam em todos os idiomas do app; os registros do roteador são em inglês.

Não é afiliado, endossado nem associado à Private Internet Access, WireGuard ou ASUS. WireGuard® é uma marca registrada de Jason A. Donenfeld. PIA e ASUS são marcas de seus respectivos proprietários.

© 2026 Andrew Newbury, Exponentially Digital
