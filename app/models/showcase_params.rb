ShowcaseParams = Data.define(:region, :seed, :likes, :reviews, :page, :view) do
  def self.parse(raw)
    new(
      region: Region.find(raw[:region].to_s).code,
      seed: raw[:seed].to_s[/\A\d{1,20}\z/] ? raw[:seed].to_i & SeedStream::MASK : 42,
      likes: average(raw[:likes], 3.7),
      reviews: average(raw[:reviews], 2),
      page: [ raw[:page].to_i, 1 ].max,
      view: raw[:view] == "gallery" ? "gallery" : "table"
    )
  end

  def self.average(value, default)
    Float(value.to_s).clamp(0.0, 10.0).round(1)
  rescue ArgumentError
    default.to_f
  end

  def to_query(**overrides)
    to_h.merge(overrides)
  end
end
