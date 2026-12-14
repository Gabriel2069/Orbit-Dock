# Orbit Dock 1.1.3 · restauração da validação de bibliotecas

Base funcional confirmada pelo usuário: 1.1.2 (061b9e7078576abe5bfa8a6100a3689a34a4980e). A exceção temporária de library validation não deve permanecer no processo principal, que tem acesso a captura e acessibilidade.

## Implementação
- Remove MediaRemoteAdapter do vínculo e das dependências SwiftPM do executável. O cliente Swift usa somente mensagens JSON e comandos enumerados através de stdin/stdout.
- Compila o componente Objective-C da mesma revisão fixada 5b6afde3f501a3da567e23bf7f23d562938a1809, em biblioteca separada sob Contents/Helpers. O script Perl original é empacotado como recurso. Licença BSD-3-Clause do projeto original ungive/mediaremote-adapter incluída; atribuições originais mantidas. Não carrega a biblioteca no processo UI.
- Perl é chamado por caminho absoluto e ambiente restrito, sem shell; arquivos esperados têm SHA-256 registrados no Info.plist selado. Cliente rejeita caminhos desviados e hashes incorretos, limita mensagens e arte, invalida eventos tardios, limita reinícios e desliga listener quando recurso desativado. Sem privilégios elevados ou novas permissões.
- Restaura hardened runtime com library validation; não configura exceção de carregamento no executável. O CI rejeita vínculos dinâmicos não-sistema e presença da exceção no pacote final. Confere assinatura, hashes, carregamento do helper no Perl, símbolos e teste de protocolo/execução do aplicativo montado no DMG e extraído do ZIP.
- Mantém a 1.1.2 publicada sem sobrescrever.

## Limites
O helper continua usando APIs privadas e Perl do sistema, como no upstream. Isolamento de processo não equivale a sandbox ou garantia contra abuso de permissões do usuário; hashes e assinatura ad hoc não são autenticação independente contra comprometimento de toda a distribuição. Não há notarização, certificado pago, auditoria integral ou benchmark. Chave de assinatura de atualizações independente exige provisionamento seguro sob controle do mantenedor, não incluído nesta rodada. Teste físico de reprodução, alternância de faixas, seek, retomada após suspensão e funcionamento de miniaturas continua necessário. Build/CI ainda a verificar.

Referência: https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.cs.disable-library-validation

## Ajuste de CI
A primeira execução compilou e assinou o binário, mas parou no awk do macOS por uma expressão regular inválida. O filtro foi extraído para um script portátil, com testes positivos, negativos e de entrada vazia antes da compilação. A exigência de ausência de dependências dinâmicas não autorizadas permanece. O pacote final ainda precisa passar pelo CI.
