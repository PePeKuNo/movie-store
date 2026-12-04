Review = Data.define(:critic, :outlet, :score, :text) do
  def self.tone(score)
    if score >= 7 then :positive
    elsif score >= 4 then :mixed
    else :negative
    end
  end
end
