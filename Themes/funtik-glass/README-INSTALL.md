# Funtik Glass — установка на другой системе Omarchy

**Быстрый путь:** распаковать архив и запустить `./install.sh`.
Скрипт сам: сделает бэкапы (суффикс `.bak-funtik-<дата>`), установит тему
и плагины, сольёт `shell-keys.json` в ваш `shell.json`, допишет сниппет
в `~/.config/hypr/looknfeel.lua`, перезапустит шелл и применит тему
(терминал может перезапуститься — это нормально).

Ручной путь — ниже.

Пакет: тема `funtik-glass/` + плагины `funtik.*` (док/бар/виджеты) +
`shell-keys.json` (ключи для слияния в ваш shell.json) + этот README.

## 1. Тема (цвета, обои, тонкие границы)

```bash
cp -r funtik-glass ~/.config/omarchy/themes/funtik-glass
omarchy theme set "Funtik Glass"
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
- `bar.id` = `funtik.bar`, `bar.background` = `glassy`, layout с id `funtik.*`;
- `dock`: position bottom, visibility always, background glassy, pinned по вкусу;
- `plugins`: добавить `funtik.dock`, `funtik.notifications`, `funtik.background`, `funtik.image-picker` (последние два — замена штатных `omarchy.background` и `omarchy.image-picker` с сохранением прежнего вида пикера);
- `disabledPlugins`: добавить `omarchy.dock`, `omarchy.notifications`, `omarchy.background`, `omarchy.image-picker`.

Перезапустите шелл: `omarchy restart shell`.

### Обои для каждого рабочего стола (`funtik.background`, `funtik.image-picker`)

Выбор обоев в пикере (шестерёнка/фон рабочего стола) получил переключатель
«Куда поставить»: **Все столы** или **Только этот стол**. При выборе
«Только этот стол» обои применяются к активному рабочему столу (1–8) и
запоминаются при переключении столов и перезапуске шелла. По умолчанию
выбор, как и раньше, ставит обои на все столы. При смене темы
per-workspace обои сбрасываются вместе с новыми глобальными обоями.
Состояние хранится в `~/.local/state/omarchy/funtik-wallpapers.json`.
Переключение рабочих столов анимируется горизонтальным слайдом: обои
старого и нового стола сдвигаются вместе, поэтому смена обоев проходит без
мелькания. Направление слайда зависит от номера стола.
Плагины `funtik.background` и `funtik.image-picker` — клоны штатных
плагинов Omarchy; их нужно включать в `plugins`, а `omarchy.background` и
`omarchy.image-picker` — добавлять в `disabledPlugins`.

### Виджет скорости сети (`funtik.netspeed`)

Показывает на верхней панели входящую и исходящую скорость выбранного
сетевого интерфейса (`↓ …/с  ↑ …/с`). ЛКМ открывает список интерфейсов,
выбор сразу сохраняется в `~/.config/omarchy/shell.json` и переживает
перезапуск шелла; ПКМ циклически переключает интерфейс без открытия
списка. В настройках виджета доступен параметр `interface` (имя
интерфейса, например `wlo1`); пустое значение — автоматический выбор по
маршруту по умолчанию. Скорость считается по `/proc/net/dev` раз в
секунду, поэтому виджет не зависит от внешних утилит. Виджет оформлен как
стеклянная капля воды: подписи внутри неё работают как линза — слегка
увеличиваются и преломляются к краям капли (`lens.frag.qsb`). В меню
виджета (ЛКМ) можно снять галочку «Эффект капли» — тогда виджет остаётся
без стеклянного фона и линзы, как обычная иконка панели; выбор хранится в
`shell.json` (`dropEffect`).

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

`omarchy theme set "Funtik Glass"`, затем открыть главное меню и погоду:
рамки тонкие светлые, окна — 1px обводка с мягкой тенью.
Wallpapers: wolf nebula / Milky Way / earth+moon / dark cube (из коллекции автора).
