# Orbit Dock · revisão inicial

Base: 7d19f06b75604ac74112f82d6d867d46a456ac73 (DockDoor, GPL-3.0). Original preservado. Identidade própria em desenvolvimento.

## Alterações desta revisão
- Identificador de pacote próprio e nome de exibição Orbit Dock; nomes internos dos targets mantidos para preservar o build.
- Atualizador upstream não iniciado; feed e chave upstream removidos. Consulta manual por link ao repositório do fork. Não instalar atualizações automáticas antes de configurar assinatura independente.
- Promoção comercial e imagem promocional remota removidas dos painéis. Créditos e licença preservados.
- Aparência escura padrão, acento azul/violeta, cabeçalho de configurações e paleta Midnight. Realce radial estático substitui gradiente animado no contêiner de prévia.
- Prévia ao vivo opcional: qualidade baixa e 15 fps por padrão, em vez de alta/24 fps. Preferências existentes continuam valendo; imagem estática continua sendo o padrão.
- Catálogo upstream: 1283 entradas, 1280 com unidade pt-BR. Três ausências (chave vazia, sufixo " (hidden)", preço comercial). Tradução geral e interpolação ainda exigem revisão visual; catálogo Crowdin preservado. Novos textos do fork em português.
 
## Segurança: inspeção estática parcial
Permissões de acessibilidade, captura de tela, automação Apple Events e calendário são necessárias a funções selecionadas. Entitlements release não desativam validação de bibliotecas; debug original desativa. Dependências SPM com revisões registradas no lockfile, sem auditoria integral de código ou CVEs. APIs privadas de janela e Liquid Glass permanecem, com risco de compatibilidade. Captura de tela e eventos globais merecem auditoria de fluxo de dados, retenção e logs. Não declarar ausência de malware, nem publicar binário sem build e revisão em macOS. A atualização segura necessita chave própria, appcast e verificação de assinatura. 
 
## Crivo pendente
Build/testes Xcode 27, validação de permissões e isolamento de atualizações, revisão de idioma e ícones, teste de hover e alternador, perfil CPU/RAM ocioso e em uso, auditoria de dependências e workflows antes de distribuir DMG. Nenhuma medição ou compilação foi realizada nesta revisão.
