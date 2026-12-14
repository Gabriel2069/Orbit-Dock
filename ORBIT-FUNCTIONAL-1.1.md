# Orbit Dock 1.1.0 · revisão funcional

Base publicada: 6efd6ac0bff19a6e644720168259c6245c83907e (1.0.0).
Escopo: funcionalidade, eficiência e robustez, sem alterar geometria aprovada, paleta, composição ou animações de interface.

- Cache: busca de alterações por mapas indexados em vez de varreduras repetidas; descarte de PIDs vazios. Captura nominal limitada a 1600px no maior eixo, mantendo modo Best e escala escolhida. Pressão de memória libera imagens antigas mantendo metadados; em pressão não crítica preserva imagens de janelas minimizadas/ocultas. No modo crítico interrompe capturas gerenciadas e permite descartar também imagens antigas de janelas ocultas.
- Sessão: fecha prévias ao repouso/bloqueio e reconcilia permissão de captura ao voltar. Proteção contra ausência de monitor.
- Mídia: monitoramento universal somente quando controles especiais/mídia estão ligados e modo universal selecionado; callbacks tardios ignorados e estado descartado ao desligar.
- Pastas: cancelamento de leitura e resultados de ordenação/reload obsoletos descartados.
- Captura ao vivo: atualização de qualidade/FPS na reutilização; dimensões mínimas protegidas.
- Atualizador: aceita entradas de metadados usuais do ZIP do ditto sem relaxar verificação de caminhos externos. Preserva canal próprio, confirmação, digest e bundle ID.
- Distribuição: versão 1.1.0 separada, sem sobrescrever 1.0.0. Build e verificação de pacote por workflow já existente.

Critérios de aceite: compilação Release arm64, identificação/idioma e assinatura verificados, DMG íntegro e checksum. Teste físico de alternador, preview com muitas janelas, mídia ligada/desligada, pastas grandes, desconexão de monitor, repouso e atualização 1.0.0→1.1.0 continuam necessários. Sem benchmark ou certificação de segurança integral. Nenhum acabamento visual nesta rodada.
