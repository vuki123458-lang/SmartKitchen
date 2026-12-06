# SmartKitchen

**[Download SmartKitchen.apk for Android](https://github.com/vuki123458-lang/SmartKitchen/releases/download/v1.3.0/SmartKitchen.apk)**

SmartKitchen is a Flutter app for a fridge-mounted Android tablet and the phones in the same household. It opens in Serbian Latin. Use **Podešavanja → Prikaz → Jezik** to switch to English.

## Install the APK

1. Copy **SmartKitchen.apk** to the Android tablet and open it in Files. Android 7.0 (API 24) or later is required. The app supports portrait and landscape.
2. If Android prompts you, allow **Install unknown apps** for the app opening the APK, then complete installation. You can turn that permission back off after installing.
3. Open SmartKitchen. It starts with an example meal plan and 55 recipes. Add the household’s actual stock in **Moje namirnice / My ingredients**.
4. Use **Prikaz na frižideru / Fridge display** for the full-screen dashboard. The on-screen exit button and Android Back both leave this mode.

With USB debugging enabled on a development device, you can also run `adb install -r SmartKitchen.apk`. The supplied APK is a release build signed with an Android development certificate for direct installation. For future updates that preserve data, use the same signing key on subsequent builds or export and restore a backup when switching signatures.

## Build and test

Use Flutter **3.50.2**, JDK **21**, and the Android SDK with platform **36**. Android Studio can install the Android toolchain. The Android Gradle configuration also uses NDK **28.2.13676358** and Build Tools **36.0.0**.

```sh
flutter doctor
flutter doctor --android-licenses
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

The universal APK appears at `build/app/outputs/flutter-apk/app-release.apk`. Use `flutter run` for development on a connected tablet or emulator. For distribution, create your own release keystore and set `storeFile`, `storePassword`, `keyAlias`, and `keyPassword` in a local `android/key.properties` file. `storeFile` can be absolute or relative to `android/`. Keep the keystore and properties outside version control. Follow Flutter’s signing and release instructions. [Flutter Android release guide](https://docs.flutter.dev/deployment/android)

## Offline workflows

- From **Home** or **My ingredients**, open **Kuvaj od onoga što imaš / Cook with what I have**. Paste a comma-separated or multiline list such as `6 eggs, chicken 500 g, rice`. Choose whether to include saved inventory. Explicit amounts set the totals for that search in the same unit family. Names without amounts are marked for checking. Use **Ready now**, **30 min or less**, or **Use soon** to narrow the results. **Shop missing items** adds known shortages to the shopping list.
- **Review and save groceries** shows the old and new amounts for counted groceries. Confirm the rows you want to update. The app adjusts the total, uses the earliest-expiring lots first when reducing stock, and keeps dates on the existing lots. Use **My ingredients → Bulk add** when you are recording additional purchases.
- Open **Kako se sprema / How to make it** from a suggestion or a meal on the dashboard to read the preparation steps. **Read the steps** jumps straight to them from any recipe. **Start cooking** presents one step at a time with the timer controls.
- In **Meal planner**, navigate by week. Generate a plan, choose a replacement, change portions, lock a meal, drag it to another slot, or save the week as a template. Generation favors variety, usable stock, short-dated ingredients, favorite recipes, budget-friendly recipes, and preferred cuisines. Strict household allergies or dislikes can leave a slot empty when the catalog has no eligible recipe.
- In **Recipes**, filter by meal, cuisine, time, difficulty, ingredient availability, budget, vegetarian status, favorites, and household preferences. The recipe editor accepts a personal photograph and ingredient quantities. Recipe cards show percentage coverage based on actual quantities. Check packaged ingredients, substitutions, and cross-contact when managing allergies. [FoodSafety.gov cooking temperature chart](https://www.foodsafety.gov/food-safety-charts/safe-minimum-internal-temperatures)
- In **My ingredients**, enter individual lots with purchase and expiration dates and a minimum stock level. Scanning uses the bundled Android barcode engine. For a new code, enter the product name once. SmartKitchen remembers that association on the next scan. No product lookup service is needed.
- In **Shopping list**, generate the selected week’s shortages or add products manually. Estimates are per line in RSD. Check off purchases and confirm the transfer to inventory.
- **Cooking mode** shows steps, scaled ingredient amounts, and multiple timers. The tablet stays awake while cooking. Confirm the amounts actually used before the app deducts them from inventory. Android’s text-to-speech engine reads steps where the selected voice is installed.
- **Settings → Data** exports and restores household JSON, including custom recipe photos, plans, preferences, history, stock, and shopping entries. Device settings, keys, PINs, and sync tokens stay on the device. A restore replaces household data on that device.

Android permission settings govern camera access, notifications, and exact background alarms. The app has in-app countdowns, and background alarms may be delayed when exact alarms are unavailable. On supported Android versions dashboard startup can open the app after boot. On current Android versions the startup option uses a notification to open it because the operating system restricts launching activities from the background. [Android background activity rules](https://developer.android.com/guide/components/activities/background-starts)

## Optional cooking AI

The offline assistant handles pantry-based recipe suggestions, time limits, common substitutions, scheduling, and shopping-list commands in Serbian and English. It asks for confirmation before changing plans or lists.

In **Settings → AI provider**, enable an OpenAI-compatible endpoint, provide the base URL (usually ending in `/v1`) and the provider’s model ID, and enter its API key if needed. For **Ollama**, use the host address and the exact model identifier installed on that host. A local HTTP endpoint must use a private IP address or loopback and must be reachable from the tablet. Use HTTPS if sending a key. Ollama must listen on an interface the tablet can reach.

Turn on **Use configured AI provider** in the assistant to send a question. That request includes ingredient quantities, dates, household preferences, allergies, serving count, favorites, a bounded history, and any budget preference. Keys are encrypted with the Android Keystore and excluded from JSON backups. The assistant falls back to local suggestions when the selected provider is unavailable.

On **Cook with what I have**, choose **Ask AI for ideas** once the provider is enabled. It sends the typed list, serving count, selected meal type, and household food preferences. Saved inventory is included when **Include saved inventory** is on. The result includes quantities and preparation steps.

## Optional Supabase household sync

1. In a Supabase project, run [supabase/schema.sql](supabase/schema.sql) as the database administrator in SQL Editor.
2. In Supabase Auth, create an email/password account for each family member. Obtain each member’s user UUID.
3. Create a shared household row and add each account as a member. Run this in SQL Editor and use the actual UUIDs for your project.

```sql
insert into public.smartkitchen_households default values returning id;

insert into public.smartkitchen_members (household_id, user_id)
values ('YOUR_HOUSEHOLD_UUID', 'FIRST_AUTH_USER_UUID'),
       ('YOUR_HOUSEHOLD_UUID', 'SECOND_AUTH_USER_UUID');
```

4. On each device, open **Settings → Family sync**. Enter the project URL, its **publishable** key or legacy **anon** key, and the shared household ID. Select **Save and sign in** with that member’s account.
5. On the device that contains the desired first copy, select **Sync now**. On each later device, sync and choose **Use shared copy** if asked about a different initial copy. Enable **Sync while the app is open** for automatic polling.

Row-level security limits access to authenticated members of a household. The app merges edits to separate records. If devices edit the same record differently, automatic synchronization pauses on the conflicting versions. From **Sync now**, select the copy to keep after reviewing the data. Keep a JSON backup before replacing household data. Household data and custom photos travel in a versioned snapshot, bounded to 32 MiB and subject to your Supabase project’s request limits. [Supabase row-level security](https://supabase.com/docs/guides/database/postgres/row-level-security)

## Source layout

| Location | Responsibility |
| --- | --- |
| `lib/domain.dart` | Measurement conversion, quantity matching, substitutions, meal planning |
| `lib/store.dart` | SQLite migrations, validated records, transactional writes, backup handling |
| `lib/main.dart`, `lib/ui.dart` | Navigation, tablet layout, theming, Serbian Latin and English UI |
| `lib/planner.dart`, `lib/recipes.dart`, `lib/inventory.dart` | Dashboard, planner, recipes, cooking mode, inventory, shopping |
| `lib/settings.dart`, `lib/assistant.dart`, `lib/online.dart` | Family settings, offline assistant, optional HTTP integrations |
| `android/` | Native Android host, Keystore, notifications, speech, display and APK packaging |
| `test/` | Engine, persistence, merge, and responsive navigation tests |
| `assets/` | Starter recipes and photographs, bundled for offline use |

The SQLite database keeps separate tables for households, members, preferences, ingredients, inventory lots, recipes, ingredient lines, steps, meal plans, scheduled meals, shopping lists and shopping items, favorites, cooking history, and application settings. Versioned migrations run on open. The Flutter store validates relationships before applying atomic commits.

Photo provenance is listed in [Photo credits](PHOTO_CREDITS.md) and in the app. Wikimedia files retain their source links and license terms. Generated food images are credited as serving illustrations.
