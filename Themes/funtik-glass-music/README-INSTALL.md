# Funtik Glass Music — вариант Funtik Glass со светомузыкой на баре

**Быстрый путь:** распаковать архив и запустить `./install.sh`.
Скрипт сам: сделает бэкапы (суффикс `.bak-funtik-<дата>`), установит тему
и плагины, сольёт `shell-keys.json` в ваш `shell.json`, допишет сниппет
в `~/.config/hypr/looknfeel.lua`, перезапустит шелл и применит тему
(терминал может перезапуститься — это нормально).

Ручной путь — ниже.

Пакет: тема `funtik-glass-music/` + плагины `funtik.*` (док, бар
`funtik.musicbar`, индикаторы `funtik.indicators`, виджеты) +
`shell-keys.json` + этот README. Оригинальная тема `funtik-glass` и её
архив не затрагиваются.

## Светомузыка на верхней панели

- Бар `funtik.musicbar` — это `funtik.bar` с оверлеем, который окрашивает
  фон панели по 24 полосам частот от `cava` (raw ascii, 30 fps).
- Палитра по диапазонам: НЧ — от светло-красного к тёмно-красному,
  СЧ — от светло-зелёного к тёмно-зелёному, ВЧ — от голубого к
  тёмно-синему. В каждом диапазоне два «облака» (светлая и тёмная
  половина полос) выдыхаются от центра панели к краям и обратно; их
  ширина, яркость и цвет зависят от громкости. Цвета складываются и
  смешиваются: красный с зелёным дают жёлто-оранжевые участки, зелёный
  с синим — бирюзовые, красный с синим — розово-фиолетовые; в тихих
  местах облака узкие и прозрачные, в громких — широкие и перекрываются.
- Белого и пастельного в гамме нет: у каждого пикселя полностью
  вычитается общий белый компонент, поэтому даже тройное наложение
  остаётся насыщенным. Яркость ограничена по WCAG-светимости (не выше
  0.12), чтобы светлый текст панели (`#d6e2ee`) сохранял контраст около
  5:1 и оставался читаемым в любой громкости.
- Выключатель — иконка ноты в скрытой зоне индикаторов по центру, слева
  от дня недели (зона появляется при наведении на индикаторы). Клик
  переключает светомузыку; состояние хранится в
  `~/.local/state/omarchy/funtik-musicbar-enabled` (`on`/`off`).
- Нужен `cava` в PATH: `sudo pacman -S cava` (или собрать и положить в
  `~/.local/bin/cava`). Конфиг: `plugins/funtik.musicbar/cava.conf`.
- Требуется поддержка `FileView.watchChanges` в Quickshell (Omarchy
  текущих версий). Если `cava` не запущена, иконка показывает подсказку
  об ошибке.

## Скорость сети на верхней панели

Виджет `funtik.netspeed` показывает на верхней панели входящую и
исходящую скорость выбранного интерфейса (`↓ …/с  ↑ …/с`). ЛКМ открывает
список интерфейсов, выбор сразу сохраняется в
`~/.config/omarchy/shell.json` и переживает перезапуск шелла; ПКМ
циклически переключает интерфейс без открытия списка. В настройках
виджета доступен параметр `interface` (имя интерфейса, например `wlo1`);
пустое значение — автоматический выбор по маршруту по умолчанию.
Скорость считается по `/proc/net/dev` раз в секунду, поэтому виджет не
зависит от внешних утилит.

## 1. Тема (цвета, обои, тонкие границы)

```bash
cp -r funtik-glass-music ~/.config/omarchy/themes/funtik-glass-music
omarchy theme set "Funtik Glass Music"
```

Тема содержит: палитру Lumon-производную, 4 тёмных космических обоя,
`shell.*.toml`-секции (тонкий неоновый кант accent→foreground у всех
меню/попапов/уведомлений/polkit/lock — переживает даже git-установку) и
`hyprland.lua` (1px неоновый кант окон + внутреннее accent-свечение +
мягкая нейтральная тень).

> Если ставите тему git-клоном (`omarchy theme install <url>`), Omarchy
> выбросит `hyprland.lua` (все *.lua). Тогда для окон добавьте в свой
> `~/.config/hypr/looknfeel.lua` блок из этого файла (border_size=1,
> col.active/inactive_border, decoration.glow, decoration.shadow) — цвета
> там совпадают с темой. Границы интерфейса (shell) при этом уже заданы
> shell-секциями.

## 2. Плагины рабочего стола (необязательно, для полного вида)

Скопируйте папки с префиксом `funtik.` в `~/.config/omarchy/plugins/`:

```bash
cp -r plugins/funtik.* ~/.config/omarchy/plugins/
```

Затем впишите ключи из `shell-keys.json` в ваш `~/.config/omarchy/shell.json`
(раздел целиком не заменяйте — там ваши виджеты от superwhisper и т.п.):
- `bar.id` = `funtik.musicbar`, `bar.background` = `glassy`, layout с id `funtik.*`;
- `dock`: position bottom, visibility always, background glassy, pinned по вкусу;
- `plugins`: добавить `funtik.dock`, `funtik.notifications`;
- `disabledPlugins`: добавить `omarchy.dock`, `omarchy.notifications`.

Перезапустите шелл: `omarchy restart shell`.

Hyprland blur за выезжающими панелями уже включён темой через
`hyprland.lua`? Нет — для блюра попапов нужен layer-rule из основного
looknfeel автора: добавьте в `~/.config/hypr/looknfeel.lua`:

```lua
require("default.hypr.glass")()
hl.layer_rule({
  match = { namespace = "^omarchy-keyboard-panel$" },
  blur = true,
  ignore_alpha = 0.3,
})
hl.layer_rule({
  match = { namespace = "^omarchy-notifications$" },
  blur = true,
  ignore_alpha = 0.3,
})
```

## 3. Восемь рабочих столов

Тема и `looknfeel-snippet.lua` делают рабочие столы 6–8 постоянными
(`persistent = true`), поэтому в баре виджета рабочих столов видны
восемь пузырьков. Переключение — `Super + 1…8`, перенос окна —
`Super + Shift + 1…8`.

## Проверка

`omarchy theme set "Funtik Glass Music"`, затем открыть главное меню и погоду:
рамки тонкие светлые, окна — 1px обводка с мягкой тенью.
Wallpapers: wolf nebula / Milky Way / earth+moon / dark cube (из коллекции автора).
