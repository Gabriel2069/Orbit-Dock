# Orbit Dock · captura ao vivo

Revisão de código (sem benchmark). Corrige risco de iniciar mais de um stream por instância após suspensão assíncrona. O encerramento invalida a geração de captura, solta referências às imagens e impede que frames atrasados repovoem a prévia. O gerenciador desconecta o conjunto antigo antes de aguardar o encerramento para não apagar novas capturas após reabertura. Captura de áudio explicitamente desativada; dimensões inválidas rejeitadas; espera de encerramento respeita cancelamento e limite defensivo de 1h. Opções de qualidade e retenção continuam disponíveis.

Crivo pendente em macOS: abrir e fechar rapidamente uma prévia, alternar vários apps e monitores, sair/reentrar em repouso, revogar captura durante uso, ativar/desativar vídeo, confirmar ausência de streams órfãos e comparar CPU/RAM com versão-base. Nenhuma medição executada nesta sessão.
