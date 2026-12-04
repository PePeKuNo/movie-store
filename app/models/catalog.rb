class Catalog
  PER_PAGE = 20
  # Fixed rather than Date.today: the same seed must give the same years on any date.
  LATEST_YEAR = 2026

  def self.movie(params, index)
    new(params).movie(index)
  end

  def initialize(params)
    @params = params
  end

  def movies
    first = (@params.page - 1) * PER_PAGE + 1
    (first...first + PER_PAGE).map { movie(it) }
  end

  def movie(index)
    core = with_faker(:core, index) { core_attributes }
    Movie.new(
      index:, **core,
      likes: ProbabilisticCount.call(@params.likes, rng(:likes, index)),
      reviews: reviews_for(index, core),
      region: @params.region, seed: @params.seed
    )
  end

  private

  def core_attributes
    random = Faker::Config.random
    genre_id = Faker::Base.sample(Faker::MovieStore.genre_ids)
    {
      genre_id:,
      genre: Faker::MovieStore.genre_name(genre_id),
      title: Faker::MovieStore.title(genre_id),
      year: LATEST_YEAR - (random.rand**1.6 * 50).floor,
      director: Faker::MovieStore.person,
      actors: Array.new(random.rand(2..4)) { Faker::MovieStore.person }.uniq,
      runtime: Faker::MovieStore.runtime(random.rand(82..164)),
      tagline: Faker::MovieStore.tagline(genre_id),
      plot: Faker::MovieStore.plot(genre_id)
    }
  end

  # The n-th review depends only on n, so raising the average appends reviews
  # and lowering it removes them without rewriting the rest.
  def reviews_for(index, core)
    count = ProbabilisticCount.call(@params.reviews, rng(:review_count, index))
    (1..count).map { |n| with_faker(:review, index, n) { review(core) } }
  end

  def review(core)
    score = Faker::Base.sample([ 1, 2, 3, 4, 5, 5, 6, 6, 7, 7, 7, 8, 8, 8, 9, 9, 10 ])
    tone = Review.tone(score)
    names = { title: core[:title], actor: core[:actors].first, director: core[:director] }
    text = %i[opening body verdict].map { Faker::MovieStore.review_sentence(tone, it, **names) }.join(" ")
    Review.new(critic: Faker::MovieStore.person, outlet: Faker::MovieStore.outlet, score:, text:)
  end

  def rng(stream, index, *extra)
    SeedStream.random(@params.seed, @params.region, index, stream, *extra)
  end

  def with_faker(stream, index, *extra, &)
    FakerScope.with(@params.region, rng(stream, index, *extra), &)
  end
end
