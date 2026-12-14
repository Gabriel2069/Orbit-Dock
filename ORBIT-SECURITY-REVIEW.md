# Orbit Dock · segurança e privacidade

## Escopo e evidência
Revisão estática direcionada do fork, com inspeção do plist, entitlements, AppDelegate, UpdaterState, Links, DebugLogger, DebugTestHarness, ScriptCommands, SettingsBackupManager, WindowUtil, SpaceWindowCacheManager, WindowSeeder, DockObserver, PrivateApis, MediaRemoteService, LiveWindowCapture, workflows e lockfile SPM. Não é uma auditoria integral de todos os arquivos ou dependências.

## Mudanças
- Atualizações do upstream desligadas e chave/feed removidos anteriormente. Sem atualizador Orbit assinado por enquanto.
- AppleScript de entrada exige ativação explícita em Avançado > Privacidade e automação. Todos os handlers de NSScriptCommand guardados; exportação de imagens também verifica permissão de captura. Acesso de saída para mídia permanece.
- Importação de backup não reativa automação externa nem logs de depuração automaticamente.
- Logs de janela não incluem mais título naquele ponto de captura; unified log marcado privado; arquivo local com limite de 1 MiB, nome Orbit e permissões de proprietário. Não registrar ou compartilhar logs sem revisão.
- Harness DEBUG desativado por padrão, requer variável de ambiente explícita, namespace próprio e diretório temporário do usuário. Não entra em release.
- Identidade de pacote independente, sem uso de segredos do upstream.

## Riscos e pendências de aceite
Acessibilidade, captura de tela e automação são permissões sensíveis; o app usa APIs privadas do macOS e dependências externas, inclusive MediaRemoteAdapter. Lockfile fixa revisões mas isso não prova ausência de vulnerabilidades. Workflows upstream exigem revisão e configuração de runner; não executar ou assinar com credenciais de terceiros. Auditar código de dependências e verificar fluxos de rede em execução, permissões TCC, comportamento de scripts com toggle desligado/ligado, logs, restauração de backup, build release e assinatura própria. Não certificar ausência de malware ou publicar instalador antes da validação.
