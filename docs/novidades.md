# IDE+ — comunicação de novas implementações

A cada nova funcionalidade, incluir uma entrada em `src/novidades.json` no mesmo commit da implementação. Use um ID novo e permanente (nunca reutilize um ID conhecido), data de publicação, título curto, módulo, descrição em linguagem simples, instruções de uso, níveis destinatários (0 a 5) e rota de navegação quando disponível. O manifesto é entregue junto com o código; não publique antecipadamente uma funcionalidade ainda indisponível.

A confirmação individual fica em `ide_novidades_ciencia`. A leitura é mantida entre dispositivos; abrir o aviso ou a funcionalidade não equivale a confirmar. O botão Entendi registra ciência, não comprova uso real. Não marque ciência por outro usuário durante a atuação delegada.

O aplicativo sinaliza novidades pendentes no topo e no menu. Rotas inicialmente conectadas: usuarios e gestor-local. Para módulos novos, conecte o destino em `openNews` e o destaque no item de menu correspondente. A central permanece acessível após a confirmação.

Antes de publicar, verifique destinatários, confirmação de um usuário sem afetar outros, persistência após novo login e navegação móvel.
