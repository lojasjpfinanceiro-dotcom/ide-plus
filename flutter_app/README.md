# IDE+ — piloto Flutter

Este cliente experimental usa a API Node.js/PostgreSQL existente. A branch main
e os arquivos do servidor não são modificados. Não contém credenciais nem
acesso direto ao banco.

## Escopo
- Login CPF/e-mail e senha; JWT em memória (novo login após fechar/recarregar).
- Perfil real, nível 0–4 e troca obrigatória da senha provisória.
- Indicadores do fornecedor ou do painel conforme o nível.
- Prazo de 25 segundos por requisição e erro visível com opção de tentar novamente.
- Interface adaptável a computador e celular.
- Cadastros, discipulado e demais módulos ainda não migrados.

## Compilar e testar no Windows
Instale o Flutter SDK estável: https://docs.flutter.dev/install

Na raiz deste repositório, faça checkout de flutter-piloto e execute em PowerShell:
```powershell
cd flutter_app
flutter create --platforms=web --project-name ide_plus_flutter --no-pub .
flutter pub get
flutter analyze
flutter test
flutter build web --release --base-href /flutter/
cd ..
New-Item -ItemType Directory -Force public/flutter
Copy-Item -Recurse -Force flutter_app/build/web/* public/flutter/
```

Com o servidor Node já configurado, execute npm start na raiz e acesse
http://localhost:3000/flutter/index.html. O Express existente serve essa pasta,
e o navegador usa a API na mesma origem (sem precisar liberar CORS).
Não copie o build para a branch main nem publique na produção antes da validação.

## Render
Primeiro aprove o piloto em ambiente de teste. Compile o Flutter Web e copie
build/web para public/flutter/ no processo de build do serviço Node.
O SDK Flutter precisa estar disponível no ambiente de compilação.
A versão original continuará em / e o piloto em /flutter/index.html.
Não crie um segundo serviço apontado ao banco de produção sem revisar
as migrações automáticas do servidor. Não use dados reais em ambientes não autorizados.

## Aplicativos nativos
Gere os arquivos de plataforma com flutter create --platforms=android,ios,windows .
Para execução nativa, configure --dart-define=IDE_API_URL=https://SEU-SERVIDOR
(substitua pelo endereço oficial HTTPS do IDE+). Verifique a permissão de internet
no AndroidManifest.xml de release. iOS exige macOS/Xcode para compilar e assinar.
A publicação nativa é uma etapa posterior.

## Roteiro de validação
- Entrar com CPF e e-mail válidos; testar senha inválida sem exceder o limite do servidor.
- Confirmar perfil, nível, denominação e cidade.
- Confirmar fluxo de senha provisória.
- Comparar indicadores da interface atual com o piloto, nos níveis 0 a 4.
- Verificar desconexão, timeout, tentativa de novo carregamento e saída.
- Confirmar que não há dados de outros usuários após sair.
- Verificar visual em celular estreito e desktop.
