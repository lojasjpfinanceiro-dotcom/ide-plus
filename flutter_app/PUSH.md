# IDE+ — Push (fase servidor)

O envio fica desligado sem FCM_SERVICE_ACCOUNT_JSON. Configure essa variável como segredo no Render, nunca no GitHub. Use uma conta de serviço do projeto Firebase com permissão de envio FCM HTTP v1.

A API autenticada PUT /api/nivel4/push/dispositivo recebe token e plataforma (ios/android/web). DELETE na mesma rota remove somente o token pertencente à sessão. A integração Flutter ainda deve solicitar autorização, obter e renovar o token, registrar após login, remover antes de logout e tratar abertura de notificações. Não usar tokens de teste em produção.

O comunicado e sua fila são gravados na mesma transação. O worker envia uma mensagem genérica, sem notas, nomes ou conteúdo privado na tela bloqueada. O estado ENVIADO significa aceito pelo FCM, não entregue ou lido. Há retentativas limitadas. A entrega pode ocorrer mais de uma vez em falhas entre o envio e a gravação do resultado.

Próximos passos: criar projeto Firebase; configurar apps Android/iOS e APNs, adicionar FlutterFire e validar em dispositivos reais. Web requer configuração própria e service worker. Não publicar antes dos testes.

## Fase Flutter nativa

Dependências FlutterFire adicionadas. A opção Ativar notificações aparece apenas em Android/iOS compilados com --dart-define=IDE_PUSH_ENABLED=true. Configure primeiro o projeto com FlutterFire CLI, os arquivos nativos do Firebase, permissões Android e capacidade Push Notifications/APNs no iOS. A inicialização usa a configuração nativa padrão. Não há chaves privadas no aplicativo. O usuário ativa explicitamente a cada sessão; o token é registrado, renovado e removido no logout. Se a desvinculação falhar, o logout solicita nova tentativa. A configuração de notificações web, tratamento de toque e restauração automática da preferência após reiniciar ainda não estão implementados. Validar em aparelhos reais antes de habilitar a flag.
