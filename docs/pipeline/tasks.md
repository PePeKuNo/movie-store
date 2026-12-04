# Задачи

- [x] T-01 Каркас Rails 8.1 без ActiveRecord, faker/wavefile/rubyzip
- [x] T-02 SeedStream, ShowcaseParams, Region, Catalog + Faker::MovieStore
- [x] T-03 Словари en-US и uk (12 жанров × 25 фраз, слоганы, рецензии, тизеры, студии)
- [x] T-04 UI: тулбар, таблица с раскрытием и пагинацией, галерея с lazy-батчами
- [x] T-05 TrailerRecipe + Soundtrack (детерминизм покрыт тестами)
- [x] T-06 TrailerRenderer, TrailersController, ExportsController (код написан, не прогнан: нет ffmpeg)
- [x] T-07 clips:fetch (код написан, не прогнан: нет ffmpeg и PIXABAY_API_KEY)
- [x] T-08 Dockerfile + ffmpeg, render.yaml, README
- [x] T-09 Скачать пак клипов: `PIXABAY_API_KEY=… bin/rails clips:fetch`
      DoD: в config/clips.yml ≥ 150 клипов, vendor/clips ≤ 90 МБ
      Исполнитель: главный цикл. Блокер: ffmpeg + ключ от пользователя
- [x] T-10 Спайк S-01 + отладка рендера: первый живой трейлер, правка фильтр-графа
      DoD: AC-7 (mp4 H.264+AAC, 6–12 с, одинаковый sha256 у двух рендеров), постер с названием;
           замер времени рендера при 1 ядре и при 0.1 ядра (taskset/cpulimit)
      Исполнитель: главный цикл
- [x] T-11 Тест рендера (skip без ffmpeg), AC-8 экспорт ZIP
- [x] T-12 Посмотреть illustration (2).mp4, подогнать стиль трейлеров (+ синопсис, нумерованная пагинация)
- [ ] T-13 Коммит, пуш на GitHub, деплой на Render, AC-9

## Итог 2026-12-04
- Пак: 264 клипа Pixabay, 43 МБ, 33 тега по 8–9.
- Рендер: на 1 CPU трейлер ~4–5 с, постер ~0.2 с; на 0.5 CPU ~22 с / ~2 с; на 0.1 CPU ~100 с / ~3 с.
- Блокер T-13: выбор хостинга (бесплатный Render 0.1 CPU слишком медленный) + разрешение на коммит и пуш.
