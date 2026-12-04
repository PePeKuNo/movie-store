require "test_helper"

class CatalogTest < ActiveSupport::TestCase
  def params(**overrides)
    ShowcaseParams.parse({ region: "en-US", seed: "42", likes: "3.7", reviews: "2", page: "1" }.merge(overrides))
  end

  def core(movie)
    movie.to_h.except(:likes, :reviews)
  end

  test "same seed and page give identical movies" do
    assert_equal Catalog.new(params(page: "3")).movies, Catalog.new(params(page: "3")).movies
  end

  test "indexes are sequential across pages" do
    assert_equal (21..40).to_a, Catalog.new(params(page: "2")).movies.map(&:index)
  end

  test "different seed changes titles, returning to the seed restores them" do
    first = Catalog.new(params).movies.map(&:title)
    other = Catalog.new(params(seed: "43")).movies.map(&:title)
    refute_equal first, other
    assert_equal first, Catalog.new(params).movies.map(&:title)
  end

  test "likes extremes are exact" do
    assert Catalog.new(params(likes: "0")).movies.all? { it.likes.zero? }
    assert Catalog.new(params(likes: "10")).movies.all? { it.likes == 10 }
  end

  test "fractional likes hit the average probabilistically" do
    likes = (1..50).flat_map { Catalog.new(params(likes: "0.5", page: it.to_s)).movies.map(&:likes) }
    assert_equal [ 0, 1 ], likes.uniq.sort
    assert_in_delta 0.5, likes.sum.fdiv(likes.size), 0.05
  end

  test "changing likes or reviews keeps core data" do
    base = Catalog.new(params).movies.map { core(it) }
    assert_equal base, Catalog.new(params(likes: "9.2")).movies.map { core(it) }
    assert_equal base, Catalog.new(params(reviews: "7")).movies.map { core(it) }
  end

  test "raising review average only appends reviews" do
    two = Catalog.new(params(reviews: "2")).movies
    three = Catalog.new(params(reviews: "3")).movies
    two.zip(three).each do |a, b|
      assert_equal 2, a.reviews.size
      assert_equal 3, b.reviews.size
      assert_equal a.reviews, b.reviews.first(2)
    end
  end

  test "regions generate independently and in their own language" do
    uk = Catalog.new(params(region: "uk")).movies
    uk.each do |m|
      [ m.title, m.genre, m.plot, m.director, *m.actors, *m.reviews.map(&:text) ].each do |text|
        assert_match(/\p{Cyrillic}/, text)
        refute_match(/[A-Za-z]{3,}/, text, "Latin text leaked into uk: #{text}")
      end
    end
  end

  test "unknown region falls back to the first configured one" do
    assert_equal Region.all.first.code, params(region: "xx").region
  end

  test "params are clamped instead of failing" do
    p = params(likes: "99", reviews: "-3", seed: "abc", page: "-2")
    assert_equal [ 10.0, 0.0, 42, 1 ], [ p.likes, p.reviews, p.seed, p.page ]
  end
end
