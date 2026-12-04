# Faker keeps locale and RNG per thread; scope them to one record so Puma threads
# and nested generators never see each other's state.
module FakerScope
  def self.with(locale, random)
    previous = [ Faker::Config.own_locale, Faker::Config.random ]
    Faker::Config.locale = locale
    Faker::Config.random = random
    yield
  ensure
    Faker::Config.locale, Faker::Config.random = previous
  end
end
