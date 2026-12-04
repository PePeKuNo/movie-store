# Контракты

## Параметры запроса (одни на все эндпоинты)
```ruby
# app/models/showcase_params.rb
ShowcaseParams = Data.define(:region, :seed, :likes, :reviews, :page)
#  region  String   код из config/regions.yml ("en-US", "uk"); неизвестный → первый регион
#  seed    Integer  0..2**64-1, по умолчанию 42; мусор → 0
#  likes   Float    0.0..10.0, клампится; по умолчанию 3.7
#  reviews Float    0.0..10.0, клампится; по умолчанию 2.0
#  page    Integer  >= 1
ShowcaseParams.parse(params) -> ShowcaseParams
ShowcaseParams#to_query(page: page) -> Hash   # для ссылок
```

## Детерминизм
```ruby
# app/models/seed_stream.rb — SplitMix64
SeedStream.derive(seed, region, index, stream, *extra) -> Integer  # 64-bit
SeedStream.random(...)                                          -> Random  # Random.new(derive(...))
# stream: :core (название, актёры, год, жанр), :likes, :review_count, :review (extra = номер рецензии), :trailer
```
Индекс записи (с 1) = (page-1)*PER_PAGE + i. Данные зависят только от (seed, region, index, stream).
Поэтому лайки и рецензии не трогают core, а N-я рецензия не зависит от их количества.

## Модели (PORO, без БД)
```ruby
Movie  = Data.define(:index, :title, :year, :genre_id, :genre, :director, :actors,
                     :runtime, :tagline, :likes, :reviews, :region, :seed)
Review = Data.define(:critic, :outlet, :score, :text)   # score 1..10

Catalog.new(params).movies            -> Array<Movie>  # PER_PAGE = 20 на страницу
Catalog.movie(params, index)          -> Movie
Catalog::PER_PAGE = 20
ProbabilisticCount.call(avg, rng)     -> Integer  # floor(avg) + (rng.rand < frac ? 1 : 0)
```

## Локальные данные
- `config/regions.yml`: `[{code:, label:}]`. Код = I18n/Faker-локаль.
- `config/locales/movie_store.<code>.yml` под `faker.movie_store`:
  `genres{id: name}`, `phrases{genre_id: [..]}`, `subtitles[]`, `sequels[]`, `title_patterns[]`
  (`format`-шаблоны `%{phrase}`, `%{subtitle}`, `%{sequel}`), `taglines{genre_id: [..]}`,
  `teasers[]`, `presents[]`, `outlets[]`, `review.{positive,mixed,negative}.{opening,body,verdict}[]`
  (плейсхолдеры `%{title}`, `%{actor}`, `%{director}`), `runtime_format`.
- `Faker::MovieStore < Faker::Base` (расширение Faker по его API): `genre_ids`, `genre(id)`, `phrase(id)`, ...
- Имена: `Faker::Name.name` в локали региона.
- Id жанров (`action`, `horror`, …) общие для всех языков, по ним выбирается стиль трейлера.

## Трейлер
```ruby
TrailerRecipe.for(movie) -> TrailerRecipe   # Data, детерминирован по seed/region/index
#  shots:   [{clip:, start:, duration:, speed:, zoom_from:, zoom_to:, grade:}]  2–3 шт
#  cards:   [{text:, style:, font:}]   тизер / актёр / название / слоган
#  transitions: [String]               имена xfade
#  music:   {key:, scale:, bpm:, mood:}
#  digest -> String (sha256 канонического JSON, ключ кэша)
TrailerRenderer.new(recipe).mp4_path    -> Pathname  # рендерит или берёт из кэша
TrailerRenderer.new(recipe).poster_path -> Pathname  # jpg-стоп-кадр с названием
Soundtrack.new(recipe).write(path)      # WAV через wavefile
```
- `config/clips.yml`: `[{file:, tags: [..], duration:}]`, клипы лежат в `vendor/clips/`.
- `config/trailer_styles.yml`: по genre_id: теги клипов, пресеты цветокора, переходы, шрифты, музыка.
- Кэш: `tmp/trailers/<digest>.mp4|.jpg`.

## HTTP
```
GET /                                         → полная страница (тулбар + таблица, стр. 1)
GET /movies?region&seed&likes&reviews&page&view=table|gallery → turbo-frame с батчем
GET /trailers/:region/:seed/:index.mp4        → video/mp4
GET /trailers/:region/:seed/:index.jpg        → image/jpeg (стоп-кадр)
GET /exports?region&seed&page                 → application/zip
```

## Секреты и окружение
- `PIXABAY_API_KEY`: нужен только скрипту `bin/rails clips:fetch` (один раз скачать пак).
  Берётся на pixabay.com/api/docs. В рантайме не используется.
- `SECRET_KEY_BASE`: на Render генерируется автоматически.
- `.env` в `.gitignore`, в репо лежит `.env.example`.
- ffmpeg: если его нет, трейлер-эндпоинты отвечают 503 с понятным текстом.

## Ошибки
- Невалидные параметры клампятся к допустимым, без 4xx (UI не должен ломаться).
- `TrailerRenderer::Error` (ffmpeg упал или его нет) → 503, в UI сообщение «trailer unavailable».
