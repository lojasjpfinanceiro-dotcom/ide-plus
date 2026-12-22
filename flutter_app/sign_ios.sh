#!/usr/bin/env bash
# Executado exclusivamente em um runner macOS autorizado, após flutter create.
# Nunca gravar os certificados ou suas senhas no repositório.
set -euo pipefail
: "${APPLE_TEAM_ID:?Configure APPLE_TEAM_ID}"
: "${APPLE_BUNDLE_ID:?Configure APPLE_BUNDLE_ID}"
: "${APPLE_CERTIFICATE_BASE64:?Configure o certificado Apple Distribution}"
: "${APPLE_CERTIFICATE_PASSWORD:?Configure a senha do certificado}"
: "${APPLE_PROFILE_BASE64:?Configure o perfil App Store Connect}"
: "${BUILD_NUMBER:?Configure o número de compilação}"
umask 077
TMP="$(mktemp -d)"
KEYCHAIN="$TMP/ide-signing.keychain-db"
PROFILE=""
LEGACY_PROFILE=""
cleanup() {
  security delete-keychain "$KEYCHAIN" >/dev/null 2>&1 || true
  if [ -n "$PROFILE" ]; then rm -f "$PROFILE"; fi
  if [ -n "$LEGACY_PROFILE" ]; then rm -f "$LEGACY_PROFILE"; fi
  rm -rf "$TMP"
}
trap cleanup EXIT
export SIGNING_TMP="$TMP"
python3 - <<'PY'
import base64,os,pathlib,re
p=pathlib.Path(os.environ['SIGNING_TMP'])
for key,file in [('APPLE_CERTIFICATE_BASE64','distribution.p12'),('APPLE_PROFILE_BASE64','app.mobileprovision')]:
    (p/file).write_bytes(base64.b64decode(os.environ[key],validate=True))
if not re.fullmatch(r'[A-Z0-9]{10}',os.environ['APPLE_TEAM_ID']):
    raise SystemExit('Team ID inválido.')
if not re.fullmatch(r'[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+',os.environ['APPLE_BUNDLE_ID']):
    raise SystemExit('Bundle ID inválido.')
PY
security cms -D -i "$TMP/app.mobileprovision" > "$TMP/profile.plist"
python3 - <<'PY'
import os,plistlib,pathlib,datetime
p=pathlib.Path(os.environ['SIGNING_TMP'])
with (p/'profile.plist').open('rb') as f: data=plistlib.load(f)
team=os.environ['APPLE_TEAM_ID']
bundle=os.environ['APPLE_BUNDLE_ID']
ent=data['Entitlements']
if team not in data.get('TeamIdentifier',[]) or ent.get('application-identifier')!=team+'.'+bundle:
    raise SystemExit('Perfil não corresponde ao Team ID e Bundle ID.')
if data.get('ProvisionedDevices') or data.get('ProvisionsAllDevices') or ent.get('get-task-allow'):
    raise SystemExit('Use um perfil de distribuição App Store Connect, não Ad Hoc ou desenvolvimento.')
if data['ExpirationDate'].replace(tzinfo=datetime.timezone.utc)<=datetime.datetime.now(datetime.timezone.utc):
    raise SystemExit('Perfil expirado.')
(p/'uuid').write_text(data['UUID'])
(p/'profile-name').write_text(data['Name'])
with (p/'ExportOptions.plist').open('wb') as f:
    plistlib.dump({'method':'app-store-connect','destination':'export','signingStyle':'manual',
        'teamID':team,'signingCertificate':'Apple Distribution','provisioningProfiles':{bundle:data['UUID']},
        'manageAppVersionAndBuildNumber':False},f)
PY
KEYCHAIN_PASSWORD="$(openssl rand -hex 24)"
security create-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
security set-keychain-settings -lut 21600 "$KEYCHAIN"
security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
security import "$TMP/distribution.p12" -P "$APPLE_CERTIFICATE_PASSWORD" -A -t cert -f pkcs12 -k "$KEYCHAIN"
security set-key-partition-list -S apple-tool:,apple: -s -k "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
security list-keychains -d user -s "$KEYCHAIN"
security find-identity -v -p codesigning "$KEYCHAIN"
PROFILE="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles/$(cat "$TMP/uuid").mobileprovision"
LEGACY_PROFILE="$HOME/Library/MobileDevice/Provisioning Profiles/$(cat "$TMP/uuid").mobileprovision"
mkdir -p "$(dirname "$PROFILE")" "$(dirname "$LEGACY_PROFILE")"
cp "$TMP/app.mobileprovision" "$PROFILE"
cp "$TMP/app.mobileprovision" "$LEGACY_PROFILE"
export PROFILE_UUID="$(cat "$TMP/uuid")"
# Alterar somente o target principal, não os targets dos plugins/Pods.
ruby -rxcodeproj -e '
  project=Xcodeproj::Project.open("ios/Runner.xcodeproj")
  target=project.targets.find{|t| t.name=="Runner"} or abort("Runner ausente")
  target.build_configurations.each do |config|
    s=config.build_settings
    s["PRODUCT_BUNDLE_IDENTIFIER"]=ENV.fetch("APPLE_BUNDLE_ID")
    s["DEVELOPMENT_TEAM"]=ENV.fetch("APPLE_TEAM_ID")
    s["CODE_SIGN_STYLE"]="Manual"
    s["CODE_SIGN_IDENTITY"]="Apple Distribution"
    s["PROVISIONING_PROFILE_SPECIFIER"]=ENV.fetch("PROFILE_UUID")
  end
  project.save
'
unset APPLE_CERTIFICATE_BASE64 APPLE_CERTIFICATE_PASSWORD APPLE_PROFILE_BASE64 KEYCHAIN_PASSWORD
flutter build ipa --release --build-number="$BUILD_NUMBER" --dart-define=IDE_API_URL=https://ide-plus.onrender.com --export-options-plist="$TMP/ExportOptions.plist"
test -n "$(find build/ios/ipa -maxdepth 1 -name '*.ipa' -print -quit)"
echo "IPA exportado para distribuição App Store Connect. Nenhum upload foi realizado."
