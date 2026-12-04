require "test_helper"

# Faker silently falls back to :en for a missing key, which would leak English
# into another region; every region must define the same keys.
class LocaleDataTest < ActiveSupport::TestCase
  def keys(hash, prefix = nil)
    hash.flat_map do |key, value|
      path = [ prefix, key ].compact.join(".")
      value.is_a?(Hash) ? keys(value, path) : [ path ]
    end
  end

  def data(code)
    I18n.t("faker.movie_store", locale: code)
  end

  # Name lists are exempt: how a person's name is built is language-specific (`person`).
  def shared_keys(code)
    keys(data(code)).grep_v(/_names\z/).sort
  end

  test "every region defines the same movie_store keys as the first one" do
    reference = shared_keys(Region.all.first.code)
    Region.all.drop(1).each { assert_equal reference, shared_keys(it.code), it.code }
  end

  test "each genre has phrases and taglines" do
    Region.all.each do |region|
      d = data(region.code)
      d[:genres].each_key do |id|
        assert_operator d[:phrases][id].size, :>=, 20, "#{region.code} #{id}"
        assert_operator d[:taglines][id].size, :>=, 5, "#{region.code} #{id}"
      end
    end
  end

  test "application code holds no region-specific words" do
    source = Dir[Rails.root.join("{app,lib}/**/*.{rb,erb,js}")].map { File.read(it) }.join
    refute_match(/\p{Cyrillic}/, source)
  end
end
