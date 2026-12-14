# Orbit Dock 1.1.1 · correção de inicialização

Base: a6b775f13ebeabd80d53d6bd88f2d41438a60abb. Relato da versão 1.0.0: dyld aborta antes de abrir a interface por incompatibilidade de Team IDs entre executável e Sparkle.framework. O framework estava vinculado embora o atualizador próprio Orbit já fosse usado.

Removidos vínculo Sparkle, pin, controlador legado e entitlements mach-lookup exclusivos do Sparkle. Mantidos atualizador Orbit, hardened runtime e library validation. Preservadas melhorias 1.1 e identidade aprovada. Novo instalador independente 1.1.1.

A distribuição rejeita vínculo/presença de Sparkle e executa o binário assinado em modo de prova de carregamento e inicialização do AppDelegate antes de criar DMG. Não comprova a interface completa, permissões ou atualização real. CI e teste físico ainda necessários. Assinatura ad hoc, sem notarização.
