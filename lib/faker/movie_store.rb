module Faker
  # Extends Faker through its own API: all words come from faker.movie_store.* in
  # config/locales/movie_store.<locale>.yml, so a region is added without code changes.
  class MovieStore < Base
    class << self
      def genre_ids
        translate("faker.movie_store.genres").keys.map(&:to_s)
      end

      def genre_name(id)
        translate("faker.movie_store.genres.#{id}")
      end

      def title(genre_id)
        format(fetch("movie_store.title_patterns"),
               phrase: fetch("movie_store.phrases.#{genre_id}"),
               subtitle: fetch("movie_store.subtitles"),
               sequel: fetch("movie_store.sequels"))
      end

      def person
        parse("movie_store.person")
      end

      def male_first_name
        fetch("movie_store.male_first_names")
      end

      def female_first_name
        fetch("movie_store.female_first_names")
      end

      def last_name
        fetch("movie_store.last_names")
      end

      def plot(genre_id)
        "#{fetch("movie_store.plots.#{genre_id}.hook")} #{fetch("movie_store.plots.#{genre_id}.twist")}"
      end

      def tagline(genre_id)
        fetch("movie_store.taglines.#{genre_id}")
      end

      def teaser
        fetch("movie_store.teasers")
      end

      def presents
        format(fetch("movie_store.presents"), studio: fetch("movie_store.studios"))
      end

      def outlet
        fetch("movie_store.outlets")
      end

      def review_sentence(tone, part, **names)
        format(fetch("movie_store.review.#{tone}.#{part}"), **names)
      end

      def runtime(minutes)
        format(translate("faker.movie_store.runtime_format"), h: minutes / 60, m: minutes % 60)
      end

      def label(key)
        translate("faker.movie_store.labels.#{key}")
      end
    end
  end
end
