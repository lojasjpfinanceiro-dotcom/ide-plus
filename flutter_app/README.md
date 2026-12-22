# IDE+ — piloto Flutter

Este cliente experimental usa a API Node.js/PostgreSQL existente. A branch main permanece separada. Alterações da API e migrações aditivas são mantidas na branch flutter-piloto. Não contém credenciais nem
acesso direto ao banco.

## Escopo
- Login CPF/e-mail e senha; JWT em memória (novo login após fechar/recarregar).
- Perfil real, nível 0–4 e troca obrigatória da senha provisória.
- Indicadores do fornecedor ou do painel conforme o nível.
- Prazo de 25 segundos por requisição e erro visível com opção de tentar novamente.
- Interface adaptável a computador e celular.
- Módulos iniciais de pessoas, equipes, cargos, estrutura, campanhas, discipulado, avaliações, materiais, relatórios e certificados implementados; a paridade completa e os testes reais continuam pendentes.

## Compilar e testar no Windows
Use Flutter SDK 3.38.9 (a versão fixada para o piloto): https://docs.flutter.dev/install

Na raiz deste repositório, faça checkout de flutter-piloto e execute em PowerShell:
```powershell
cd flutter_app
flutter create --platforms=web --project-name ide_plus_flutter --no-pub .
python brand_icons.py web
flutter pub get
flutter analyze
flutter test --dart-define=IDE_API_URL=https://example.com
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
O script opcional `bash flutter_app/build-render.sh` instala a versão fixada do SDK, executa os testes, compila e prepara os arquivos estáticos e dependências Node. Use-o como Build Command apenas depois de validar a branch e revisar o deploy; mantenha `npm start` como Start Command. O ambiente precisa ter Git, Bash, Python 3 e os requisitos Linux do SDK. Não altere o serviço atual sem aprovar o piloto.
A versão original continuará em / e o piloto em /flutter/index.html.
Não crie um segundo serviço apontado ao banco de produção sem revisar
as migrações automáticas do servidor. Não use dados reais em ambientes não autorizados.

## Aplicativos nativos — piloto Android e iOS
O workflow **IDE+ - aplicativos móveis piloto** gera um APK Android de depuração
e compila o aplicativo iOS sem assinatura. Os artefatos ficam no GitHub Actions
por 14 dias. Execute o workflow manualmente na branch flutter-piloto para gerar
uma nova versão; o código não é enviado às lojas automaticamente.

Android (Windows com Flutter 3.38.9, Android SDK, Java 17 e Python):
```powershell
cd flutter_app
flutter create --platforms=android --org br.com.ideplus.piloto --project-name ide_plus_flutter --no-pub .
python configure_mobile.py android
python brand_icons.py android
flutter pub get
flutter build apk --debug --dart-define=IDE_API_URL=https://ide-plus.onrender.com
```
Arquivo: build/app/outputs/flutter-apk/app-debug.apk. Use apenas em aparelhos de
teste autorizados. O pacote e a chave de depuração são provisórios; não use
esta compilação para distribuição pública ou como atualização de um app oficial.
Cada ambiente de build pode gerar uma chave de depuração diferente, impedindo
atualização sobre uma instalação anterior.

iOS (macOS/Xcode e Python):
```bash
cd flutter_app
flutter create --platforms=ios --org br.com.ideplus.piloto --project-name ide_plus_flutter --no-pub .
python3 configure_mobile.py ios
python3 brand_icons.py ios
flutter pub get
flutter build ios --release --no-codesign --dart-define=IDE_API_URL=https://ide-plus.onrender.com
```
O binário sem assinatura não pode ser instalado diretamente no iPhone. Para
TestFlight/App Store, defina o identificador definitivo, conta Apple Developer,
equipe, certificados e perfil de provisionamento no Xcode. Para Android público,
defina o identificador definitivo, assinatura de release, versão e AAB.
A configuração inclui internet HTTPS, nome IDE+ e justificativas de câmera e
galeria no iOS. Não solicita acesso ao microfone ou à localização.
A marca I+ em dourado sobre azul-marinho reproduz o conceito do favicon da versão original. Os ícones são gerados automaticamente para Android, iOS e web.
O aplicativo precisa de internet e usa a mesma API; não possui banco offline.
Antes de distribuir, valide login e níveis de acesso, câmera, galeria,
materiais, chamada, PDF e certificados com contas de teste autorizadas.


### Preparação TestFlight (conta Apple ativa)
O workflow `ios-testflight.yml` verifica Xcode 26, testes e compilação do iOS.
Por padrão ele **não assina nem envia** o app. Com autorização do titular e após
criar o registro do app no App Store Connect, configure no GitHub Actions:
- Variables: APPLE_TEAM_ID, APPLE_BUNDLE_ID (identificador explícito registrado na Apple).
- Secrets: APPLE_CERTIFICATE_BASE64 (P12 Apple Distribution com chave privada),
  APPLE_CERTIFICATE_PASSWORD, APPLE_PROFILE_BASE64 (perfil App Store Connect).
- Só depois de conferir os valores, habilite IDE_IOS_SIGNING_ENABLED=true.
Não envie os arquivos ou senhas pelo chat e não os grave no Git.
O script usa um keychain temporário, valida perfil/identificador/validade,
e exporta um IPA; o material de assinatura é removido ao final.
Para acionar o workflow na branch piloto, faça uma alteração autorizada em
`flutter_app/ios-testflight-request.txt`. O botão Run workflow poderá exigir que
o workflow também exista na branch padrão; a main não é alterada neste piloto.
O envio à Apple será uma etapa separada, com aprovação do titular; o workflow
não faz upload para App Store Connect automaticamente. Após upload, processamento
e requisitos da Apple, convide o usuário para testar pelo TestFlight.

## Roteiro de validação
- Entrar com CPF e e-mail válidos; testar senha inválida sem exceder o limite do servidor.
- Confirmar perfil, nível, denominação e cidade.
- Confirmar fluxo de senha provisória.
- Comparar indicadores da interface atual com o piloto, nos níveis 0 a 4.
- Verificar desconexão, timeout, tentativa de novo carregamento e saída.
- Confirmar que não há dados de outros usuários após sair.
- Verificar visual em celular estreito e desktop.
