# Reelhouse: fake movie store showcase

An Itransition Task #5 (Ruby) app. It generates a storefront of fake movies with trailers,
all derived from a seed, and keeps nothing in a database.

**Live:** https://reelhouse-pdy2.onrender.com (free plan: the first visit wakes the server in about a minute, a new trailer takes 15–30 s, then it is cached)

## What it does

- Region (English USA, Українська), a 64-bit seed with a random button, and average likes
  and reviews per movie (0–10, fractional). Every change applies immediately.
- Table view with pagination and expandable rows, and a gallery with infinite scroll.
- Each movie has a title, actors, year, genre, director, runtime, tagline, likes, reviews
  and a trailer.
- Trailer: 2–3 real video clips from a fixed pack. Each gets a random grade, slow motion,
  a Ken Burns zoom and a flip. Clips are joined with ffmpeg `xfade` transitions and mixed
  with animated title cards ("THIS FALL", the studio, the cast, the title in one of 8
  animations) and a score synthesized in Ruby (chords, rhythm, cut impacts, a riser and a
  closing hit, chosen by genre mood).
- Export button: a ZIP with the trailers of the current table page, named after the movies.

## How the data stays reproducible

`SeedStream` (SplitMix64) derives a separate RNG from `(seed, region, record index, stream)`
for every concern: core data, likes, review count, each review and the trailer. That is why
changing likes never touches titles, adding reviews only appends new ones, and the same seed
gives the same page on any machine. The trailer recipe digest doubles as the render cache key.

## Where the words come from

Faker supplies the generator and the Ukrainian surnames. `Faker::MovieStore` extends it
through Faker's own API, reading `config/locales/movie_store.<locale>.yml`: genre-aware title
phrases, subtitles, taglines, trailer teasers, studios, outlets and review sentences, written
per language with AI help. Regions live in `config/regions.yml`. To add a region, add a YAML
file and a line there; no code changes.

## Run locally

Requires Ruby 4.0 and ffmpeg. The clip pack (264 clips, ~43 MB) is in `vendor/clips`.

```bash
bundle install
bin/rails server
bin/rails test
PIXABAY_API_KEY=... bin/rails clips:fetch   # only to rebuild the clip pack
```

On a slow CPU, render smaller trailers: `TRAILER_WIDTH=480 TRAILER_PRESET=superfast TRAILER_THREADS=1`.

## Deploy

Docker image with ffmpeg, listens on `$PORT`. On Render: New → Blueprint picks up
`render.yaml` (generates `SECRET_KEY_BASE` and sets a lighter trailer profile for the free
plan's 0.1 CPU).

## Credits

Video clips: [Pixabay](https://pixabay.com) contributors, Pixabay Content License (see `config/clips.yml`).
Fonts: Google Fonts, SIL Open Font License.
