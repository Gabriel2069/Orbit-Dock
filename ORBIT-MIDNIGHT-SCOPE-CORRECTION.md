# Orbit Dock 1.2.2 · correção de escopo

Decisão do usuário: aplicar Orbit Midnight exclusivamente à janela de ajustes e ao menu superior. Restaurar todas as visualizações anteriores ao revisual, usando a versão v1.1.3 (ec92b29bffc601cb7027a498f3e8bbde1d9b61b1) como fonte exata. Base da correção: 4868c188d4b11427ef46f132e4521a4382473eb2 (1.2.1).

Restaurados por SHA de blob original, sem reconstrução manual:
- DockDoor/Components/dockStyle.swift (bae271bf1a24ef91f6587942d910eee56ede2ad8)
- DockDoor/Views/Hover Window/CmdTabFocus Overlay/CmdTabFocusFullOverlayView.swift (e1851b1aaf8122b09cde20992a080bae2a6427cc)
- DockDoor/Views/Hover Window/CmdTabFocus Overlay/KeyHintRow.swift (b59f63cb014732d8a456d8015ae5e419cd55650a)
- DockDoor/Views/Hover Window/Shared Components/SharedHoverAppTitle.swift (c7e5c9751e1c08b3d84e828c2b8faf8b2748d840)
- DockDoor/Views/Hover Window/Special Hover Windows/Calendar/CalendarEventRow.swift (8d53dfc4dbf997cd35f2f23bea01c74c02675564)
- DockDoor/Views/Hover Window/Special Hover Windows/Folder/FolderWidgetView.swift (872447b29a1eaebe5df6be0b5c1d6a3c196e1e59)
- DockDoor/Views/Hover Window/Special Hover Windows/Media/MediaControlButton.swift (b5a0a6a92a18fb2a366752e5a6a020d126bb72f5)
- DockDoor/Views/Hover Window/Special Hover Windows/Media/MediaProgressBar.swift (1bf7d9655282d8b8c6c5c50b2f76c103e3194305)
- DockDoor/Views/Hover Window/WindowPreview.swift (aab0b9a1baeaf96943f4f6e3ed2b53e1da836701)
- DockDoor/Views/Hover Window/WindowPreviewCompact.swift (3eaae316e5223346c080cb87443afdde630fd218)
- DockDoor/Views/Settings/Shared Components/SettingsMockPreview.swift (602e8417595cc28c38f504ca767282ecaf47ccfe)

Os componentes Midnight necessários exclusivamente aos ajustes foram movidos para SettingsView.swift; o arquivo compartilhado dockStyle.swift foi restaurado integralmente. Mantidos os outros arquivos de ajustes da 1.2.1, o menu nativo com símbolos e as proteções/atualizador da 1.1.3. Nenhuma mudança em dados, preferências, capturas, dependências ou permissões. Registros das revisões anteriores mantidos como histórico, substituídos por esta decisão de escopo. Versão 1.2.2 com pipeline de distribuição existente. Compilação e conferência física pendentes.
