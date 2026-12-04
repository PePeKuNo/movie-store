# SplitMix64 over (seed, region, record index, stream): every record and every concern
# (core data, likes, reviews, trailer) gets its own RNG, so changing one parameter
# never shifts the random sequence of another.
module SeedStream
  MASK = 0xFFFF_FFFF_FFFF_FFFF
  STREAMS = { core: 1, likes: 2, review_count: 3, review: 4, trailer: 5 }.freeze

  module_function

  def mix(value)
    z = (value + 0x9E37_79B9_7F4A_7C15) & MASK
    z = ((z ^ (z >> 30)) * 0xBF58_476D_1CE4_E5B9) & MASK
    z = ((z ^ (z >> 27)) * 0x94D0_49BB_1331_11EB) & MASK
    z ^ (z >> 31)
  end

  def derive(seed, region, index, stream, *extra)
    parts = [ Zlib.crc32(region.to_s), index, STREAMS.fetch(stream), *extra ]
    parts.reduce(mix(seed & MASK)) { |acc, part| mix(acc ^ part) }
  end

  def random(...)
    Random.new(derive(...))
  end
end
