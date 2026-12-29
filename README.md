# Bio-Cyber OS

Flutter приложение за следене на хранене, добавки, лекарства и симптоми.
Данните се пазят в Supabase. Интерфейсът е на български и английски.

## Стартиране

```
flutter pub get
flutter run --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...
```

Във VS Code стойностите идват от `.vscode/launch.json`. Използвайте само
публичния (publishable/anon) ключ, никога `service_role`.

## Проверки

```
flutter analyze
flutter test
```

`supabase/checks/rls_check.sql` показва дали таблиците са защитени с Row Level
Security. Пуска се в Supabase → SQL Editor и само чете.

## Настроение и сън в Check-In

Пуснете `supabase/migrations/20261229150000_mood_sleep_columns.sql` в Supabase →
SQL Editor. Дотогава приложението записва двете стойности като текст в бележките.

## Разпознаване на храна по снимка

Снимката минава през функцията `supabase/functions/analyze-meal` към Claude API.
Ключът стои само в Supabase, никога в приложението. Включва се еднократно:

1. Supabase → SQL Editor: пуснете
   `supabase/migrations/20261229120000_ai_photo_quota.sql`, после
   `supabase/migrations/20261229180000_ai_limits_and_estimates.sql`. Лимитите са
   30 снимки на ден за потребител и 100 за всички; числата са `user_limit` и
   `total_limit` във втория файл.
2. Claude Console: създайте API ключ и задайте месечен лимит на разходите.
3. Supabase → Edge Functions → Secrets: добавете `ANTHROPIC_API_KEY`.
4. Supabase → Edge Functions: създайте функция с име `analyze-meal` и поставете
   съдържанието на `supabase/functions/analyze-meal/index.ts`.

Без тези стъпки приложението казва, че разпознаването не е включено; всичко
останало работи.

## Release версия за Android

1. Създайте ключ (еднократно) и го пазете с резервно копие извън проекта:

   ```
   keytool -genkeypair -v -keystore C:\keys\biocyber.jks -keyalg RSA -keysize 2048 -validity 10000 -alias biocyber
   ```

2. Създайте `android/key.properties` (файлът е в `.gitignore`):

   ```
   storeFile=C:/keys/biocyber.jks
   storePassword=...
   keyAlias=biocyber
   keyPassword=...
   ```

3. За APK: `pwsh -File tool/build_release_apk.ps1`. Google Play изисква App
   Bundle: `flutter build appbundle --release` със същите `--dart-define`.

Без `key.properties` версията се подписва с debug ключ и Google Play я отказва.

## Правила в кода

- **Дати:** филтрирайте по ден само с `supabaseLocalDayUtcBounds`; денят е по
  местното време на устройството, не по UTC.
- **Парола:** пази се само в `FlutterSecureStorage` и само при включена биометрия.
- **Напомняния:** на Android минават през `AndroidAlarmManager` и се
  възстановяват след рестарт.
