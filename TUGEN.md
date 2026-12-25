# TUGEN fork of @sbaiahmed1/react-native-blur

Локальный форк пакета `@sbaiahmed1/react-native-blur` с патчем запускалки TUGEN
(патч-источник: `bak/tugen.launcher/patches/@sbaiahmed1+react-native-blur+5.0.0.patch`).

## Откуда ответвлено

- Upstream: https://github.com/sbaiahmed1/react-native-blur.git (remote `upstream`)
- Тег upstream: `v5.0.0` (`package.json` → `"version": "5.0.0"`)
- Коммит upstream: `1e2680f8ac8504905d109c96489c5373fd602543` (`chore: release 5.0.0`, `git rev-parse v5.0.0^{commit}`;
  сам тег `v5.0.0` аннотированный, его объект — `0c5a29444f9f9ae9db83678d37985ee2dcb97e5a`)
- Ветка форка: `tugen-desktop`
- Тег форка: `v5.0.0-tugen-desktop.1` (легковесный, на HEAD ветки `tugen-desktop`)

Remote `origin` у этого репозитория не настроен намеренно: upstream переименован в `upstream`,
чтобы не запушить случайно. Репозиторий форка на GitHub нужно создать отдельно и добавить как
`origin` вручную.

## TUGEN-изменения

Коммит `TUGEN: macOS port and horizontal progressive blur direction` (ветка `tugen-desktop`):

1. **Порт ProgressiveBlurView на macOS** (`macos/ReactNativeProgressiveBlurView.{h,mm}`,
   `macos/ReactNativeBlurPassthroughViews.mm`, `ReactNativeBlur.podspec`, `package.json`).
   Логика та же, что на iOS: пропсы `blurAmount`, `blurType`, `direction`, `startOffset`,
   `reducedTransparencyFallbackColor`, маска-градиент по направлению и запасной цвет при
   «уменьшить прозрачность». Отличаются только вызовы отрисовки: вместо `UIVisualEffectView` —
   приватный `CABackdropLayer` (слой, на котором построен `NSVisualEffectView`) с тем же приватным
   фильтром `CAFilter` `"variableBlur"` и маской; если приватный класс или фильтр недоступны —
   деградация до равномерного `NSVisualEffectView` внутри окна под той же маской-градиентом
   (по аналогии с Android). Риск тот же, что на iOS: приватный API Core Animation, но доступ по
   имени и с защитой, при отсутствии ключа/класса будет fallback, а не падение.
   В `macos/ReactNativeBlurPassthroughViews.mm` — заглушки остальных четырёх Fabric-компонентов
   библиотеки (`BlurView`, `VibrancyView`, `LiquidGlassView`, `LiquidGlassContainer`): они
   рендерят детей как обычный `View`, но должны существовать, потому что codegen
   (`RCTThirdPartyComponentsProvider`) регистрирует имена из `package.json`
   `codegenConfig.ios.componentProvider` через `NSClassFromString`, а отсутствие класса в
   словаре дало бы `nil` и падение приложения на старте.
   Подспек: `s.platforms = { :ios => min_ios_version_supported, :osx => "14.0" }`,
   `s.osx.source_files = "macos/**/*.{h,m,mm}"`, frameworks `AppKit`, `QuartzCore`;
   в `package.json` `files` добавлена папка `macos`.

2. **Новое направление `blurredLeftAndRightClearCenter`** (`src/ProgressiveBlurView.tsx`,
   `src/ReactNativeProgressiveBlurViewNativeComponent.ts`, а также собранные файлы в `lib/`:
   `lib/module/ReactNativeProgressiveBlurViewNativeComponent.ts`,
   `lib/typescript/src/ProgressiveBlurView.d.ts`,
   `lib/typescript/src/ReactNativeProgressiveBlurViewNativeComponent.d.ts`).
   Блюр у левого и правого краёв, центр чёткий — горизонтальный аналог
   `blurredCenterClearTopAndBottom` с инвертированной маской; `startOffset` задаёт половину
   ширины чёткого центра. Используется вкладками UI-kit. В iOS- и Android-части пакета
   направление не реализовано.

> Файлы в `lib/` в upstream генерируются через bob и лежат в `.gitignore`; в форке три
> пропатченных файла добавлены принудительно (`git add -f`), чтобы содержимое форка совпадало
> с пропатченным пакетом в `node_modules` и его можно было использовать как локальную зависимость
> без пересборки.

**Windows не входит в форк.** Windows-реализация `ProgressiveBlurComponent.h` («Windows-реализация
ProgressiveBlurComponent живёт в лаунчере и в форк не входит») — компонент с именем
`ReactNativeProgressiveBlurView` на C++/WinRT (`CompositionBackdropBrush` → Direct2D
GaussianBlur → `CompositionMaskBrush`) лежит в самом лаунчере:
`tugen.launcher/windows/epiclauncher/ProgressiveBlurComponent.h`. В форке только macOS-порт и
общий JS/TS-интерфейс.

## Как перебазировать на новый upstream

```bash
cd forks/tugen-react-native-blur-desktop
git fetch upstream --tags
# проверить, что в новом теге действительно ожидаемая версия
git show vX.Y.Z:package.json | grep '"version"'
git checkout tugen-desktop
git rebase vX.Y.Z
```

При конфликтах в `macos/`, `ReactNativeBlur.podspec`, `package.json` и `src/` сверить с
актуальным upstream и, если нужно, пересобрать патч для лаунчера
(`bak/tugen.launcher/patches/@sbaiahmed1+react-native-blur+<версия>.patch`, путь внутри патча —
`node_modules/@sbaiahmed1/react-native-blur/...`, применять с `-p4`). После ребаза проверить,
что сгенерированные файлы `lib/` (после `yarn build` / bob) содержат новое направление
`blurredLeftAndRightClearCenter` и что macOS-файлы на месте, затем поставить новый тег
`vX.Y.Z-tugen-desktop.1` на HEAD ветки `tugen-desktop`.
