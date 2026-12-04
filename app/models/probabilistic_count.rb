module ProbabilisticCount
  def self.call(average, rng)
    whole = average.floor
    whole + (rng.rand < average - whole ? 1 : 0)
  end
end
