<p align="center">
  <img src="Resources/AppIcon-1024.png" width="128" alt="DaVinci Storage icon">
</p>

<h1 align="center">DaVinci Storage</h1>

<p align="center">
  A native macOS app that shows how much disk space every DaVinci Resolve project really takes —<br>
  cache, backups, stills, Magic Mask, proxies — and safely moves what you no longer need to the Trash.
</p>

<p align="center">
  <a href="#english">English</a> · <a href="#українська">Українська</a>
</p>

![DaVinci Storage — projects view](docs/images/screenshot.jpg)

---

## English

### Why

DaVinci Resolve leaves a lot behind: render cache, project backups, gallery stills, Magic Mask files, proxies and its own service caches. After a few months this easily grows to tens of gigabytes, and disk analyzers such as DaisyDisk only show folders named with random IDs like `585bbd4a-ba19-…` — impossible to tell which project they belong to.

DaVinci Storage reads your Resolve project libraries and links every one of those folders back to a project by name.

### Features

- **Projects** — sortable table of every project in every disk library: last modified date and the space taken by cache, backups, stills, Magic Mask and proxies. Select a row to see each file and folder in the inspector, with *Reveal in Finder*.
- **Mark old projects** — one click selects everything that belongs *only* to projects untouched for 1 / 3 / 6 / 12 months.
- **Deleted projects & duplicates** — leftovers of projects that no longer exist in any library, plus copied Magic Mask folders.
- **Library backup before every cleanup** — each project library's `Resolve Projects` folder is copied to `~/DAVINCI_DATA_BASE/_BACKUPS/2026-12-03 11-05 · DaVinci Resolve Studio 21.2.1/<library>/`, verified file by file, and only the last 10 backups are kept. The folder name carries the Resolve version and edition (Studio is detected from its licence file, since the free and Studio apps share one name), so you always know which Resolve can open a backup.
- **Old project backups** — Resolve keeps backups even for live projects; one click selects everything except the newest 3 versions of `Project.db` and of every timeline.
- **LUT duplicates** — byte-identical LUTs across your LUT packs. Copies used by a project, a PowerGrade or a DCTL are locked, and the last copy of a LUT can never be removed.
- **Magic Mask check** — the inspector shows the Magic Mask folder from *Project Settings* and whether it exists on disk.
- **«Не чіпати» (protected)** — protected projects are never picked by automatic selection.
- **Disconnected libraries** — libraries that appear in Resolve's recent projects (`recentprojects.conf`) but are no longer connected are detected. Until you resolve them, a banner is shown, automatic selection is off and «deleted» leftovers are marked uncertain. In *Settings → «Додаткові бази»* you can either **point to the library folder** (it is then scanned read-only like a connected library, protected from cleanup and included in the backup) or **ignore** it if the library is gone for good.
- **Compatibility check** — *File → «Перевірка сумісності»*, and a banner after every DaVinci update. Six read-only checks (✓/✗): Resolve version, library list, disconnected libraries, project reading, project format version, zstd. If Resolve ever changes its database format (currently version 17), the app switches to uncertain mode on its own instead of guessing. Also available as `davinci-storage check`.
- **Service caches** — Resolve's compiled LUT cache (`.LUT`), app cache, DaVinci logs and crash reports, with an explanation of what is safe to remove. Most of the app cache is macOS's machine-learning model cache (`com.apple.e5rt`) used by Resolve's AI tools: safe to remove while Resolve is closed, macOS rebuilds it, the first AI run afterwards is just slower.
- **Settings** (⌘,) — backup folder, how many library backups and project backup versions to keep, protected projects, additional (disconnected) libraries.
- **Search, keyboard shortcuts** (⌘R rescan, ⌘⌫ move to Trash), light and dark mode.

### Safety first

- Project databases (`Project.db`, `User.db`) are opened **read-only** and never modified.
- Nothing is deleted — items are **moved to the Trash**, so everything can be restored.
- **Every project library is backed up first**; if the backup or its verification fails, nothing is moved at all. Old backups are rotated only among folders the app created itself (marked with `.davinci-storage-backup`), and a backup connected back into Resolve as a library is never rotated.
- Cleanup is **disabled while DaVinci Resolve is running**; after Resolve quits the selection is cleared and the disk re-scanned.
- Right before moving anything the app **re-scans** and skips items that changed since you selected them.
- It only touches known DaVinci locations, never anything inside or containing a project library, and follows no symlinks out of them.
- User galleries (PowerGrades) are recognised and never offered for deletion.
- A LUT is removable only if no project database, PowerGrade or DCTL refers to it; if any database can't be read, **all LUTs are locked**.
- A disconnected library that is not resolved in settings, or a project format the app was not checked against, also turns on uncertain mode.
- If a library, a project database or the settings can't be read, results are marked **«неточно» (uncertain)**, automatic selection is turned off, and the confirmation sheet warns about every affected item.

### How it links folders to projects

| What | Where | Linked by |
|---|---|---|
| Libraries | `~/Library/Preferences/Blackmagic Design/DaVinci Resolve/dblist.conf` + libraries added in settings | — |
| Disconnected libraries | `recentprojects.conf` in the same folder | library name not in `dblist.conf` |
| Projects | `<library>/Resolve Projects/Users/*/Projects/**/Project.db` | project UUID |
| Render cache | `CacheClip/<UUID>` in the default and project-configured cache folders | project UUID |
| Backups | `Resolve Project Backups/<UUID>` | project UUID |
| Stills | `~/Movies/.gallery/<UUID>`, legacy `.gallery/<still>.dpx` | project / still UUID |
| Magic Mask | paths stored in the project (clip records and *Project Settings → Working Folders*) | path from the project |
| Proxies | `ProxyMedia` / `OptimizedMedia` | folder name (marked uncertain) |
| LUT duplicates | `/Library/Application Support/Blackmagic Design/DaVinci Resolve/LUT` | SHA-256 of the content; usage from `Project.db`, `User.db` (PowerGrades) and DCTL folders |

Clip records inside `Project.db` are zstd-compressed; the app uses the system's `libzstd` (Homebrew) when it is installed and otherwise marks Magic Mask results as uncertain.

### Requirements

- macOS 14 or later (developed on macOS 27, Apple Silicon)
- Xcode **Command Line Tools** (Swift 6) — full Xcode is not required
- Optional: `brew install zstd` for exact Magic Mask detection
- DaVinci Resolve with **disk** project libraries (PostgreSQL and cloud libraries are not scanned); checked with Resolve 20 – 21.2.1 (project format 17). The app reads the databases directly and does not use the Resolve scripting API, so Resolve must not be running for cleanup and External Scripting is not needed.

### Build & run

```bash
git clone https://github.com/ARTveli/davinci-storage.git
cd davinci-storage
./scripts/build-app.sh          # builds and installs ~/Applications/DaVinci Storage.app
open ~/Applications/"DaVinci Storage.app"
```

Command-line report and compatibility check (no window, nothing is changed):

```bash
swift run davinci-storage report
swift run davinci-storage check   # exit code 0 = all ✓, 2 = something needs attention
```

Tests:

```bash
swift test
```

Change the icon: replace `Resources/AppIcon-1024.png` (1024×1024, transparent background), then run `swift scripts/make-icon.swift` and `scripts/build-app.sh`.

### Project layout

```
Sources/StorageCore/       scanning, project reader, analyzer, safe cleaner (no UI)
Sources/davinci-storage/   CLI report
Sources/DaVinciStorageApp/ SwiftUI app
Tests/StorageCoreTests/    Swift Testing suite
docs/                      design spec, implementation plan, decision ledger
scripts/                   app bundle + icon build scripts
```

### Notes

The app is ad-hoc signed for personal use. The interface is in Ukrainian.

---

## Українська

### Навіщо

DaVinci Resolve залишає по собі багато файлів: кеш рендеру, бекапи проєктів, стіли галереї, Magic Mask, проксі та власні службові кеші. За кілька місяців це легко виростає до десятків гігабайтів, а DaisyDisk та схожі програми показують лише папки з випадковими назвами на кшталт `585bbd4a-ba19-…`, і зрозуміти, якому проєкту вони належать, неможливо.

DaVinci Storage читає бази проєктів DaVinci й прив'язує кожну таку папку до проєкту за назвою.

### Можливості

- **Проєкти** — таблиця всіх проєктів з усіх баз на диску: дата останньої зміни та скільки займають кеш, бекапи, стіли, Magic Mask і проксі. Клацни рядок — праворуч з'являться всі файли й папки проєкту з кнопкою «Показати у Finder».
- **Позначити старі** — одним кліком вибирає все, що належить *лише* проєктам, яких не відкривали 1 / 3 / 6 / 12 місяців.
- **Видалені проєкти і дублі** — залишки проєктів, яких уже немає в жодній базі, та скопійовані папки Magic Mask.
- **Бекап баз перед кожним очищенням** — папка `Resolve Projects` кожної бази копіюється в `~/DAVINCI_DATA_BASE/_BACKUPS/2026-12-03 11-05 · DaVinci Resolve Studio 21.2.1/<база>/`, копія звіряється з оригіналом, зберігаються останні 10 бекапів. У назві папки є версія DaVinci і редакція (Studio визначається за файлом ліцензії, бо безкоштовна версія і Studio мають однакову назву програми), тож завжди видно, яка версія відкриє бекап.
- **Старі бекапи проєктів** — DaVinci зберігає бекапи навіть для живих проєктів; одним кліком вибирається все, крім 3 останніх версій `Project.db` і кожного таймлайну.
- **Дублі LUT** — однакові за вмістом LUT у різних паках. Копії, які використовують проєкти, PowerGrade чи DCTL, заблоковані, а останню копію LUT видалити неможливо.
- **Перевірка Magic Mask** — у деталях проєкту видно папку Magic Mask із *Project Settings* і чи існує вона на диску.
- **«Не чіпати»** — такі проєкти ніколи не потрапляють в автоматичний вибір.
- **Відключені бази** — програма знаходить бази, які є в недавніх проєктах DaVinci (`recentprojects.conf`), але вже не підключені. Поки з ними не розібралися, показується попередження, автовибір вимкнено, а «видалені» позначено «неточно». У *Налаштування → «Додаткові бази»* можна **вказати папку бази** (тоді вона читається, як і підключені, захищена від очищення і потрапляє в бекап) або **ігнорувати** її, якщо базу видалено назавжди.
- **Перевірка сумісності** — *Файл → «Перевірка сумісності»* та банер після кожного оновлення DaVinci. Шість перевірок лише читанням (✓/✗): версія DaVinci, список баз, відключені бази, читання проєктів, формат проєктів, zstd. Якщо DaVinci колись змінить формат бази (зараз це версія 17), програма сама перейде в режим «неточно» й нічого не вгадуватиме. Те саме в Терміналі: `davinci-storage check`.
- **Службові кеші** — скомпільований кеш LUT (`.LUT`), кеш програми, логи DaVinci і звіти про збої з поясненням, що безпечно видаляти. Більшість кешу програми — це кеш моделей машинного навчання macOS (`com.apple.e5rt`) для AI-функцій DaVinci: його безпечно видаляти при закритому DaVinci, macOS збере його знову, просто перший запуск AI-інструментів буде повільнішим.
- **Налаштування** (⌘,) — папка бекапів, скільки бекапів баз і версій бекапів проєктів тримати, список «Не чіпати», додаткові (відключені) бази.
- **Пошук і гарячі клавіші** (⌘R — сканувати знову, ⌘⌫ — у Кошик), світла й темна тема.

### Безпека насамперед

- Бази проєктів (`Project.db`, `User.db`) відкриваються **лише для читання** і ніколи не змінюються.
- Нічого не видаляється назавжди — усе **переміщується в Кошик** і може бути відновлене.
- **Спершу робиться бекап усіх баз**; якщо бекап чи його перевірка не вдались, нічого не переміщується. Старі бекапи прибираються лише серед папок, які створила сама програма (з файлом `.davinci-storage-backup`), а бекап, підключений у DaVinci як база, ніколи не прибирається.
- Поки **DaVinci Resolve відкритий, очищення вимкнене**; після закриття DaVinci вибір скидається, а диск сканується заново.
- Безпосередньо перед переміщенням програма **сканує ще раз** і пропускає все, що змінилося після вибору.
- Програма працює лише з відомими папками DaVinci, ніколи не чіпає бази проєктів і папки, що їх містять, і не переходить за символьними посиланнями.
- Галереї користувача (PowerGrades) розпізнаються й ніколи не пропонуються до видалення.
- LUT можна видалити, лише якщо на нього не посилається жоден проєкт, PowerGrade чи DCTL; якщо якусь базу не вдалося прочитати, **блокуються всі LUT**.
- Невирішена відключена база або формат проєктів, з яким програму ще не перевірено, теж вмикають режим «неточно».
- Якщо базу, проєкт чи налаштування не вдалося прочитати, результати позначаються **«неточно»**, автовибір вимикається, а вікно підтвердження попереджає про кожен такий об'єкт.

### Як програма знаходить, чиї це папки

| Що | Де | Як прив'язується |
|---|---|---|
| Бази | `~/Library/Preferences/Blackmagic Design/DaVinci Resolve/dblist.conf` + бази, додані в налаштуваннях | — |
| Відключені бази | `recentprojects.conf` у тій самій папці | назва бази, якої немає в `dblist.conf` |
| Проєкти | `<база>/Resolve Projects/Users/*/Projects/**/Project.db` | ID проєкту |
| Кеш рендеру | `CacheClip/<ID>` у стандартній і заданій у проєкті папці кешу | ID проєкту |
| Бекапи | `Resolve Project Backups/<ID>` | ID проєкту |
| Стіли | `~/Movies/.gallery/<ID>`, старий формат `.gallery/<стіл>.dpx` | ID проєкту / стілу |
| Magic Mask | шляхи, записані в проєкті (записи кліпів і *Project Settings → Working Folders*) | шлях із проєкту |
| Проксі | `ProxyMedia` / `OptimizedMedia` | назва папки (позначка «неточно») |
| Дублі LUT | `/Library/Application Support/Blackmagic Design/DaVinci Resolve/LUT` | SHA-256 вмісту; використання з `Project.db`, `User.db` (PowerGrade) і папок DCTL |

Записи кліпів у `Project.db` стиснуті zstd. Програма використовує системну `libzstd` (з Homebrew), якщо вона встановлена; інакше результати для Magic Mask позначаються «неточно».

### Вимоги

- macOS 14 або новіша (розроблено на macOS 27, Apple Silicon)
- Xcode **Command Line Tools** (Swift 6) — повний Xcode не потрібен
- Бажано: `brew install zstd` для точного визначення Magic Mask
- DaVinci Resolve з базами проєктів **на диску** (бази PostgreSQL і хмарні не скануються); перевірено з DaVinci 20 – 21.2.1 (формат проєктів 17). Програма читає бази напряму й не використовує scripting API DaVinci, тому для очищення DaVinci має бути закритий, а External Scripting не потрібен.

### Збирання та запуск

```bash
git clone https://github.com/ARTveli/davinci-storage.git
cd davinci-storage
./scripts/build-app.sh          # збирає й встановлює ~/Applications/DaVinci Storage.app
open ~/Applications/"DaVinci Storage.app"
```

Звіт і перевірка сумісності в Терміналі (без вікна, нічого не змінюють):

```bash
swift run davinci-storage report
swift run davinci-storage check   # код виходу 0 — усе ✓, 2 — щось потребує уваги
```

Тести:

```bash
swift test
```

Змінити іконку: замінити `Resources/AppIcon-1024.png` (1024×1024, прозорий фон), потім запустити `swift scripts/make-icon.swift` і `scripts/build-app.sh`.

### Структура

```
Sources/StorageCore/       сканування, читання проєктів, аналіз, безпечне очищення (без інтерфейсу)
Sources/davinci-storage/   звіт у Терміналі
Sources/DaVinciStorageApp/ програма на SwiftUI
Tests/StorageCoreTests/    тести (Swift Testing)
docs/                      дизайн, план реалізації, журнал рішень
scripts/                   збирання програми та іконки
```

### Примітки

Програма підписана локально (ad-hoc) для особистого використання. Інтерфейс — українською.

---

<p align="center">
  Made by Artem · artveli.color — colorist, DaVinci Resolve<br>
  <a href="https://www.instagram.com/artveli.color">Instagram @artveli.color</a>
</p>
