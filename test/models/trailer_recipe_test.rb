require "test_helper"

class TrailerRecipeTest < ActiveSupport::TestCase
  FAKE_CLIPS = Array.new(60) { |i| { "file" => "c#{i}.mp4", "tags" => [ %w[fire rain space couple fog city_night][i % 6] ], "duration" => 4.5 } }

  setup { TrailerRecipe.instance_variable_set(:@clips, FAKE_CLIPS) }
  teardown { TrailerRecipe.instance_variable_set(:@clips, nil) }

  def movies(region: "en-US", seed: "42", likes: "3.7", page: "1")
    Catalog.new(ShowcaseParams.parse(region:, seed:, likes:, page:)).movies
  end

  test "same movie gives the same recipe" do
    a, b = movies.first, movies.first
    assert_equal TrailerRecipe.for(a).to_h, TrailerRecipe.for(b).to_h
  end

  test "likes and reviews do not change the trailer" do
    assert_equal movies.map { TrailerRecipe.for(it).digest }, movies(likes: "9").map { TrailerRecipe.for(it).digest }
  end

  test "seed and region change the trailer" do
    base = TrailerRecipe.for(movies.first).digest
    refute_equal base, TrailerRecipe.for(movies(seed: "43").first).digest
    refute_equal base, TrailerRecipe.for(movies(region: "uk").first).digest
  end

  test "trailer has the movie title, 2-3 different clips and lasts 6-12 seconds" do
    movies.each do |movie|
      recipe = TrailerRecipe.for(movie)
      clips = recipe.segments.filter_map { it.shot&.clip }
      assert_includes 2..3, clips.uniq.size
      assert_includes 6.0..12.0, recipe.duration
      assert recipe.segments.last.texts.any? { it.role == :title && it.text.casecmp?(movie.title) }
    end
  end

  test "50 trailers in a row never repeat the same clip set" do
    sets = (1..3).flat_map { movies(page: it.to_s) }.first(50).map { |m| TrailerRecipe.for(m).segments.filter_map { it.shot&.clip }.sort }
    assert_equal sets.size, sets.uniq.size
  end

  test "trailer text follows the region language" do
    recipe = TrailerRecipe.for(movies(region: "uk").first)
    recipe.segments.flat_map(&:texts).each { assert_match(/\p{Cyrillic}|^[\d\s·«».,!?-]+$/, it.text) }
  end

  test "soundtrack is deterministic and fills the whole trailer" do
    recipe = TrailerRecipe.for(movies.first)
    a, b = Soundtrack.new(recipe).render, Soundtrack.new(recipe).render
    assert_equal a, b
    assert_in_delta recipe.duration * Soundtrack::RATE, a.size, 1
    assert_operator a.map(&:abs).max, :>, 20_000
  end
end
